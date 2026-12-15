/**
 * Publish this omp session's state on its tmux pane, so tools outside omp (sv's
 * agent list and picker, the tmux status line) can show which agents wait for a
 * human and jump to them without reading the screen.
 *
 * Only the main session writes, and only when omp runs in a tmux pane
 * ($TMUX_PANE). It sets these pane user options:
 *
 *   @agent_state        <state>:<unix epoch seconds>, state one of
 *                       working | blocked | done | idle
 *   @agent_status_text  one line: the request while working, the question,
 *                       approval or plan while blocked, the reply when done
 *   @agent_display_name the session name (empty until omp titles it)
 *   @agent_session_id   the omp session id
 *
 * blocked and done are the states that wait for a human. A tmux hook turns done
 * into idle once someone focuses the pane, so an option is written only when
 * its own value changes. The epoch is when the state began; while working it is
 * renewed every 5 minutes so readers can tell a live agent from one that died
 * without cleaning up. On exit all four are unset.
 *
 * tmux runs in the background, one call at a time in order; a failure is
 * ignored and never holds omp up.
 */
import type { ExtensionAPI, ExtensionContext } from "@oh-my-pi/pi-coding-agent";

type State = "working" | "blocked" | "done" | "idle";

// Written in this order, so a reader that sees a new state sees the text that goes with it.
const OPTIONS = ["@agent_status_text", "@agent_display_name", "@agent_session_id", "@agent_state"] as const;
type Option = (typeof OPTIONS)[number];

// Set in this process's environment, so an omp started from this one's shell in
// the same pane (`omp -p` run by a tool) leaves the pane's state to this one
// instead of overwriting it and unsetting it when it exits. omp rebuilds the
// environment of the shells it runs from process.env after the session_start
// handlers, so the mark reaches them.
const OWNER_ENV = "OMP_TMUX_AGENT_STATE_OWNER";
const REFRESH_MS = 5 * 60_000;
const TEXT_MAX = 100;
const TMUX_TIMEOUT_MS = 5_000;
// The first question sits at the start of an ask form; searching only that far
// keeps the lazy matches below from going quadratic on a huge unclosed form.
const ASK_HTML_MAX = 16_384;
// Plan review choices that go on to run the plan.
const PLAN_RUNS: Record<string, true> = { execute: true, compact: true, keep: true, refine: true };

const ANSI_ESCAPE = /\x1b(?:\[[0-?]*[ -/]*[@-~]|\][^\x07\x1b]*(?:\x07|\x1b\\)?|[@-Z\\-_])/g;

/** One line without control characters, at most TEXT_MAX characters. */
function oneLine(text: string): string {
	const flat = text.replace(ANSI_ESCAPE, "").replace(/\p{Cc}/gu, " ").replace(/\s+/g, " ").trim();
	const chars = Array.from(flat);
	return chars.length > TEXT_MAX ? `${chars.slice(0, TEXT_MAX - 1).join("")}…` : flat;
}

/** tmux reads an argument ending in `;` as a command separator; `\;` keeps it. */
function tmuxArg(value: string): string {
	return value.endsWith(";") ? `${value.slice(0, -1)}\\;` : value;
}

const ENTITIES: Record<string, string> = { amp: "&", lt: "<", gt: ">", quot: '"', apos: "'", nbsp: " " };

function htmlText(html: string): string {
	return html
		.replace(/<[^>]*>/g, " ")
		.replace(/&(#x[0-9a-f]+|#\d+|[a-z]+);/gi, (entity, body: string) => {
			if (body[0] !== "#") return ENTITIES[body.toLowerCase()] ?? entity;
			const code = body[1] === "x" || body[1] === "X" ? Number.parseInt(body.slice(2), 16) : Number(body.slice(1));
			return code > 0 && code <= 0x10ffff ? String.fromCodePoint(code) : entity;
		});
}

/** The first question of an `ask` call: its form's first legend, heading, paragraph or label. */
function askQuestion(input: unknown): string {
	// ask takes { html }, the form itself as a string, or (older calls) { questions }.
	const fields = input as { html?: unknown; questions?: unknown } | null | undefined;
	const html = typeof input === "string" ? input : fields?.html;
	if (typeof html === "string") {
		const head = html.slice(0, ASK_HTML_MAX);
		for (const tag of ["legend", "h[1-6]", "p", "label"]) {
			const match = new RegExp(`<(${tag})\\b[^>]*>([\\s\\S]*?)</\\1\\s*>`, "i").exec(head);
			const text = match && oneLine(htmlText(match[2]));
			if (text) return text;
		}
		return oneLine(htmlText(head));
	}
	if (Array.isArray(fields?.questions)) {
		const question = (fields.questions[0] as { question?: unknown } | undefined)?.question;
		if (typeof question === "string") return oneLine(question);
	}
	return "";
}

interface MessageLike {
	role?: string;
	content?: string | readonly { type?: string; text?: unknown }[];
	stopReason?: string;
	errorMessage?: string;
}

/**
 * The start of the last assistant message's text, or its error. An aborted
 * run's errorMessage is not shown: omp aborts the run that opens a plan review
 * with an internal marker as the message.
 */
function replyText(messages: readonly MessageLike[]): string {
	for (let i = messages.length - 1; i >= 0; i--) {
		const message = messages[i];
		if (message.role !== "assistant") continue;
		const parts = Array.isArray(message.content) ? message.content : [];
		const text = parts
			.flatMap(part => (part.type === "text" && typeof part.text === "string" ? [part.text] : []))
			.join(" ");
		return oneLine(text || (message.stopReason === "error" && message.errorMessage) || "");
	}
	return "";
}

export default function tmuxAgentState(pi: ExtensionAPI): void {
	const pane = process.env.TMUX_PANE;
	// tmux finds the server through $TMUX; without it, the pane id would name a
	// pane of the default server.
	if (!pane || !process.env.TMUX) return;
	const owner = `${pane}:${process.pid}`;
	const inherited = process.env[OWNER_ENV];
	if (inherited?.startsWith(`${pane}:`) && inherited !== owner) return;
	process.env[OWNER_ENV] = owner;

	// The state outside a wait for the human: working, done or idle.
	let base: { state: Exclude<State, "blocked">; text: string } = { state: "idle", text: "" };
	let request = "";
	// What the human is asked right now, oldest first: ask calls, tool approvals
	// and plan reviews can overlap, and the newest one is on screen.
	const waits = new Map<string, string>();
	let shown: { state: State; since: number } | undefined;
	let closed = false;

	// The value last handed to tmux per option (undefined: unset), and the ones
	// not sent yet.
	const requested = new Map<Option, string | undefined>();
	let pending: Map<Option, string | undefined> | undefined;
	let sending = Promise.resolve();

	/** Set options (undefined unsets) after the writes before; values not sent yet go out in one tmux call. */
	function write(values: readonly (readonly [Option, string | undefined])[]): Promise<void> {
		for (const [option, value] of values) {
			if (requested.has(option) && requested.get(option) === value) continue;
			requested.set(option, value);
			if (!pending) {
				pending = new Map();
				sending = sending.then(send);
			}
			pending.set(option, value);
		}
		return sending;
	}

	async function send(): Promise<void> {
		const values = pending;
		pending = undefined;
		const args: string[] = [];
		for (const option of OPTIONS) {
			if (!values?.has(option)) continue;
			const value = values.get(option);
			if (args.length > 0) args.push(";");
			if (value === undefined) args.push("set-option", "-p", "-u", "-t", pane, option);
			else args.push("set-option", "-p", "-t", pane, option, tmuxArg(value));
		}
		let ok = false;
		try {
			const proc = Bun.spawn(["tmux", ...args], {
				stdin: "ignore",
				stdout: "ignore",
				stderr: "ignore",
				timeout: TMUX_TIMEOUT_MS,
			});
			ok = (await proc.exited) === 0;
		} catch {
			// No tmux on PATH, or no process to spare right now.
		}
		// Forget what did not arrive, so the next write sends it again.
		if (!ok) for (const [option, value] of values ?? []) if (requested.get(option) === value) requested.delete(option);
	}

	/** Write the current state; `refresh` renews its epoch even when the state is unchanged. */
	function publish(ctx: ExtensionContext, refresh = false): void {
		if (closed) return;
		let wait: string | undefined;
		for (const text of waits.values()) wait = text;
		const state = wait === undefined ? base.state : "blocked";
		const since = refresh || state !== shown?.state ? Math.floor(Date.now() / 1000) : shown.since;
		shown = { state, since };
		void write([
			["@agent_status_text", wait ?? base.text],
			["@agent_display_name", oneLine(pi.getSessionName() ?? "")],
			["@agent_session_id", ctx.sessionManager.getSessionId()],
			["@agent_state", `${state}:${since}`],
		]);
	}

	function start(ctx: ExtensionContext): void {
		closed = false;
		base = { state: "idle", text: "" };
		waits.clear();
		publish(ctx);
	}

	/** Asks and approvals end with the turn that made them, even when their end event never comes (a blocked call, an abort). */
	function dropToolWaits(): void {
		for (const key of waits.keys()) if (!key.startsWith("plan:")) waits.delete(key);
	}

	pi.on("session_start", (_event, ctx) => {
		if (ctx.agent.kind !== "main") return;
		start(ctx);
		// Cleared by omp on session_shutdown.
		ctx.setInterval(() => publish(ctx, base.state === "working" && waits.size === 0), REFRESH_MS);
	});

	// /new, /resume and the like: a different session in the same pane.
	pi.on("session_switch", (_event, ctx) => {
		if (ctx.agent.kind === "main") start(ctx);
	});

	pi.on("session_branch", (_event, ctx) => {
		if (ctx.agent.kind === "main") publish(ctx);
	});

	pi.on("before_agent_start", (event, ctx) => {
		if (ctx.agent.kind !== "main" || event.reason === "revive") return;
		request = oneLine(event.prompt);
		// A follow-up delivered while working starts no new agent_start.
		if (base.state === "working") {
			base = { state: "working", text: request };
			publish(ctx);
		}
	});

	pi.on("agent_start", (_event, ctx) => {
		if (ctx.agent.kind !== "main") return;
		base = { state: "working", text: request };
		publish(ctx);
	});

	// omp titles a session in the background during a turn.
	pi.on("turn_end", (_event, ctx) => {
		if (ctx.agent.kind !== "main") return;
		dropToolWaits();
		publish(ctx);
	});

	pi.on("agent_end", (event, ctx) => {
		if (ctx.agent.kind !== "main") return;
		dropToolWaits();
		// The loop stopped but the run goes on (a retry, compaction, queued input,
		// a background job or subagent): nobody waits for the human yet.
		if (!event.willContinue) base = { state: "done", text: replyText(event.messages as readonly MessageLike[]) };
		publish(ctx);
	});

	pi.on("tool_call", (event, ctx) => {
		if (ctx.agent.kind !== "main" || event.toolName !== "ask") return;
		waits.set(`ask:${event.toolCallId}`, oneLine(`ask: ${askQuestion(event.input)}`));
		publish(ctx);
	});

	pi.on("tool_result", (event, ctx) => {
		if (ctx.agent.kind !== "main" || event.toolName !== "ask") return;
		if (waits.delete(`ask:${event.toolCallId}`)) publish(ctx);
	});

	pi.on("tool_approval_requested", (event, ctx) => {
		if (ctx.agent.kind !== "main") return;
		waits.set(`approval:${event.approvalId}`, oneLine(`approval: ${event.toolName}`));
		publish(ctx);
	});

	pi.on("tool_approval_resolved", (event, ctx) => {
		if (ctx.agent.kind !== "main") return;
		if (waits.delete(`approval:${event.approvalId}`)) publish(ctx);
	});

	pi.on("plan_review_requested", (event, ctx) => {
		if (ctx.agent.kind !== "main") return;
		waits.set(`plan:${event.reviewId}`, oneLine(`plan: ${event.title ?? ""}`));
		publish(ctx);
	});

	pi.on("plan_review_resolved", (event, ctx) => {
		if (ctx.agent.kind !== "main" || !waits.delete(`plan:${event.reviewId}`)) return;
		// An approved plan starts its run right away (after compaction for
		// "compact"); count it as working until then rather than as waiting.
		// Dismissed, the state is what it was: done after the run that opened
		// the review, idle for one the human opened.
		if (event.choice !== undefined && PLAN_RUNS[event.choice]) base = { state: "working", text: request };
		publish(ctx);
	});

	pi.on("session_shutdown", async (_event, ctx) => {
		// A runner that never started a session (`omp models` loads extensions too) has nothing to clear.
		if (ctx.agent.kind !== "main" || shown === undefined) return;
		closed = true;
		shown = undefined;
		await write(OPTIONS.map(option => [option, undefined] as const));
	});
}
