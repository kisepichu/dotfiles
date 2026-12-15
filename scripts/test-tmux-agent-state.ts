// Run by scripts/test-tmux-agent-state.sh, which starts a throwaway tmux server
// and points $TMUX and $TMUX_PANE at it.
//
// Drives the omp extension dot_omp/private_agent/extensions/tmux-agent-state.ts
// through omp's extension events with a stand-in ExtensionAPI, and checks the
// pane options it leaves: each state change, ask / approval / plan waits, runs
// that go on after a loop stops, subagent events left alone, the working
// refresh, one-line text, the tmux hook's idle kept, recovery from a failed
// tmux call, unset on shutdown, and the cases where it must report nothing.
import tmuxAgentState from "../dot_omp/private_agent/extensions/tmux-agent-state.ts";

type Kind = "main" | "sub";
type Handler = (event: Record<string, unknown>, ctx: unknown) => unknown;
type Handlers = Map<string, Handler[]>;

const OPTIONS = ["@agent_state", "@agent_status_text", "@agent_display_name", "@agent_session_id"];

const socket = process.env.TMUX_AGENT_STATE_TEST_SOCKET;
const pane = process.env.TMUX_PANE;
// The extension writes to whatever server $TMUX names: refuse to run against a live one.
if (!socket || !pane || !process.env.TMUX?.startsWith(`${socket},`)) {
	console.error("run scripts/test-tmux-agent-state.sh, which sets up a throwaway tmux server");
	process.exit(2);
}

function tmux(...args: string[]): string {
	const result = Bun.spawnSync(["tmux", "-S", socket, ...args]);
	if (result.exitCode !== 0) throw new Error(`tmux ${args.join(" ")}: ${result.stderr.toString()}`);
	return result.stdout.toString();
}

let failures = 0;
function check(label: string, ok: boolean, detail = "") {
	if (ok) console.log(`ok   ${label}`);
	else {
		failures++;
		console.log(`FAIL ${label}${detail}`);
	}
}

let now = 1_700_000_000;
Date.now = () => now * 1000;
let sessionName: string | undefined;
let sessionId = "session-1";
const ticks: (() => void)[] = [];

function load(): Handlers {
	const handlers: Handlers = new Map();
	const pi = {
		on(name: string, handler: Handler) {
			handlers.set(name, [...(handlers.get(name) ?? []), handler]);
		},
		getSessionName: () => sessionName,
	};
	tmuxAgentState(pi as never);
	return handlers;
}

function context(kind: Kind) {
	return {
		agent: { kind },
		sessionManager: { getSessionId: () => sessionId },
		setInterval(fn: () => void) {
			ticks.push(fn);
			return ticks.length;
		},
		clearTimer() {},
	};
}

const main = load();
async function emitTo(handlers: Handlers, type: string, event: Record<string, unknown>, kind: Kind) {
	for (const handler of handlers.get(type) ?? []) await handler({ type, ...event }, context(kind));
}
const emit = (type: string, event: Record<string, unknown> = {}, kind: Kind = "main") => emitTo(main, type, event, kind);

function read(): string[] | undefined {
	const shown = tmux("show-options", "-p", "-t", pane);
	if (!OPTIONS.some(option => shown.includes(option))) return undefined;
	const format = OPTIONS.map(option => `#{${option}}`).join("\x1f");
	return tmux("display-message", "-p", "-t", pane, format).replace(/\n$/, "").split("\x1f");
}

/** Wait for the pane to show [state:epoch, text, name, id], or no options at all. */
async function expectPane(label: string, expected: string[] | undefined) {
	const want = JSON.stringify(expected);
	const deadline = performance.now() + 2000;
	let actual = read();
	while (JSON.stringify(actual) !== want && performance.now() < deadline) {
		await Bun.sleep(10);
		actual = read();
	}
	check(label, JSON.stringify(actual) === want, `\n  expected ${want}\n  actual   ${JSON.stringify(actual)}`);
}

const assistant = (text: string) => ({ role: "assistant", content: [{ type: "text", text }], stopReason: "stop" });

const t0 = now;
await emit("session_start");
await expectPane("session_start: idle", [`idle:${t0}`, "", "", "session-1"]);

now += 5;
await emit("before_agent_start", { reason: "prompt", prompt: "Fix the\n\tbuild \x1b[31mnow\x1b[0m;" });
await emit("agent_start");
const request = "Fix the build now;";
await expectPane("agent_start: working on the one-line request", [`working:${now}`, request, "", "session-1"]);

now += 5;
const form =
	"<form><p>Context first.</p><fieldset><legend>Ship &amp; <b>tag</b> it?</legend>" +
	'<label><input type="radio" name="go" value="y"> Yes</label></fieldset></form>';
await emit("tool_call", { toolName: "ask", toolCallId: "call-ask", input: { html: form } });
await expectPane("ask: blocked on its first question", [`blocked:${now}`, "ask: Ship & tag it?", "", "session-1"]);
const asked = now;

now += 5;
await emit("tool_approval_requested", { approvalId: "approval-1", toolName: "bash" });
await expectPane("approval during an ask: the newest wait shows, the epoch stays", [
	`blocked:${asked}`,
	"approval: bash",
	"",
	"session-1",
]);
await emit("tool_approval_resolved", { approvalId: "approval-1", toolName: "bash", approved: true, by: "local" });
await expectPane("approval resolved: back to the ask", [`blocked:${asked}`, "ask: Ship & tag it?", "", "session-1"]);

now += 5;
await emit("tool_result", { toolName: "ask", toolCallId: "call-ask", input: {}, content: [], isError: false });
await expectPane("ask answered: working on the request again", [`working:${now}`, request, "", "session-1"]);

// A subagent runs the same handlers with ctx.agent.kind === "sub".
await emit("session_start", {}, "sub");
await emit("before_agent_start", { reason: "prompt", prompt: "subagent task" }, "sub");
await emit("agent_start", {}, "sub");
await emit("tool_call", { toolName: "ask", toolCallId: "call-sub", input: { html: "<p>sub?</p>" } }, "sub");
await emit("tool_approval_requested", { approvalId: "approval-sub", toolName: "edit" }, "sub");
await emit("agent_end", { messages: [assistant("sub done")] }, "sub");
await emit("session_shutdown", {}, "sub");
sessionName = "Build fix";
await emit("turn_end");
await expectPane("subagent events leave the main state alone", [`working:${now}`, request, "Build fix", "session-1"]);

now += 400;
for (const tick of ticks) tick();
await expectPane("refresh tick while working: new epoch", [`working:${now}`, request, "Build fix", "session-1"]);
const ticked = now;

now += 5;
await emit("agent_end", { messages: [assistant("Started the build job.")], willContinue: true, awaitingAsyncWork: true });
await expectPane("loop stopped, run goes on (background job): still working", [
	`working:${ticked}`,
	request,
	"Build fix",
	"session-1",
]);
await emit("agent_start");

now += 5;
const reply = `${"Done: ".padEnd(150, "x")}\nsecond line`;
await emit("agent_end", {
	messages: [
		{ role: "user", content: [{ type: "text", text: "Fix the build" }] },
		{ role: "assistant", content: [{ type: "thinking", thinking: "hm" }, { type: "text", text: reply }] },
	],
});
const replyLine = `${"Done: ".padEnd(99, "x")}…`;
await expectPane("run over: done with the reply cut to 100 characters", [
	`done:${now}`,
	replyLine,
	"Build fix",
	"session-1",
]);
const done = now;

now += 400;
for (const tick of ticks) tick();
await expectPane("refresh tick while done: epoch kept", [`done:${done}`, replyLine, "Build fix", "session-1"]);

// The tmux hook marks done as seen; a later rename must not bring done back.
tmux("set-option", "-p", "-t", pane, "@agent_state", `idle:${now}`);
const seen = now;
sessionName = "Build fixed";
now += 400;
for (const tick of ticks) tick();
await expectPane("rename after the hook's idle: only the name changes", [
	`idle:${seen}`,
	replyLine,
	"Build fixed",
	"session-1",
]);

now += 5;
await emit("plan_review_requested", { reviewId: "review-1", title: "Ship it" });
await expectPane("plan review: blocked", [`blocked:${now}`, "plan: Ship it", "Build fixed", "session-1"]);
now += 5;
await emit("plan_review_resolved", { reviewId: "review-1", choice: "execute", by: "local" });
await expectPane("plan approved: working", [`working:${now}`, request, "Build fixed", "session-1"]);

now += 5;
await emit("agent_end", {
	messages: [{ role: "assistant", content: [], stopReason: "error", errorMessage: "overloaded" }],
});
await expectPane("run failed: done with the error", [`done:${now}`, "overloaded", "Build fixed", "session-1"]);

// omp opens a plan review from a tool call and then aborts that run silently.
now += 5;
await emit("before_agent_start", { reason: "prompt", prompt: "plan it" });
await emit("agent_start");
await emit("plan_review_requested", { reviewId: "review-2", title: "Try again" });
const silentAbort = { role: "assistant", content: [], stopReason: "aborted", errorMessage: "__omp.silent_abort__" };
await emit("agent_end", { messages: [silentAbort] });
await expectPane("plan review outlives the run it ended", [`blocked:${now}`, "plan: Try again", "Build fixed", "session-1"]);
now += 5;
await emit("plan_review_resolved", { reviewId: "review-2", by: "local" });
await expectPane("plan dismissed: done, without the abort marker", [`done:${now}`, "", "Build fixed", "session-1"]);

now += 5;
await emit("before_agent_start", { reason: "prompt", prompt: "ask something" });
await emit("agent_start");
await emit("tool_call", { toolName: "ask", toolCallId: "call-aborted", input: { questions: [{ question: "Old style?" }] } });
await expectPane("ask with the older questions shape", [`blocked:${now}`, "ask: Old style?", "Build fixed", "session-1"]);
now += 5;
// The run is aborted mid-ask and the ask's result never comes.
await emit("agent_end", { messages: [assistant("partial")] });
await expectPane("run ended mid-ask: done", [`done:${now}`, "partial", "Build fixed", "session-1"]);

now += 5;
await emit("before_agent_start", { reason: "prompt", prompt: "ask twice" });
await emit("agent_start");
const question = "Q".repeat(200);
await emit("tool_call", { toolName: "ask", toolCallId: "call-string", input: `<form><legend>${question}</legend></form>` });
await expectPane("ask with the form as a string, prefix and question cut to 100 characters", [
	`blocked:${now}`,
	`ask: ${"Q".repeat(94)}…`,
	"Build fixed",
	"session-1",
]);
now += 5;
// The call was blocked by another extension: no tool_result, but the turn ends.
await emit("turn_end");
await expectPane("turn over without the ask's result: working", [`working:${now}`, "ask twice", "Build fixed", "session-1"]);

// One tmux call fails to start (EAGAIN and the like); later writes resend what it carried.
now += 5;
const spawn = Bun.spawn;
Object.assign(Bun, {
	spawn: () => {
		Object.assign(Bun, { spawn });
		throw new Error("spawn failed");
	},
});
await emit("tool_approval_requested", { approvalId: "approval-2", toolName: "edit" });
const failed = now;
await Bun.sleep(100);
await expectPane("a failed tmux call leaves the pane as it was", [
	`working:${failed - 5}`,
	"ask twice",
	"Build fixed",
	"session-1",
]);
now += 5;
await emit("tool_approval_requested", { approvalId: "approval-3", toolName: "write" });
await expectPane("the next write resends the state the failed call carried", [
	`blocked:${failed}`,
	"approval: write",
	"Build fixed",
	"session-1",
]);
await emit("turn_end");
await emit("agent_end", { messages: [assistant("ok")] });

now += 5;
sessionId = "session-2";
sessionName = undefined;
await emit("session_switch", { reason: "new" });
await expectPane("/new: idle in the new session", [`idle:${now}`, "", "", "session-2"]);

now += 5;
await emit("plan_review_requested", { reviewId: "review-4", title: "Mine" });
now += 5;
await emit("plan_review_resolved", { reviewId: "review-4", by: "local" });
await expectPane("a review the human opened and closed: idle again", [`idle:${now}`, "", "", "session-2"]);

await emit("before_agent_start", { reason: "prompt", prompt: "a;b;" });
await emit("agent_start");
await expectPane("text ending in ; survives tmux's command parsing", [`working:${now}`, "a;b;", "", "session-2"]);

// `omp models` and the like load extensions and shut down without a session.
await emitTo(load(), "session_shutdown", {}, "main");
await Bun.sleep(100);
await expectPane("shutdown of a runner that never started: nothing unset", [`working:${now}`, "a;b;", "", "session-2"]);

await emit("plan_review_requested", { reviewId: "review-3", title: "Late" });
await emit("session_shutdown");
await expectPane("session_shutdown: all four unset", undefined);
await emit("plan_review_resolved", { reviewId: "review-3", by: "local" });
await Bun.sleep(100);
await expectPane("events after shutdown write nothing", undefined);

// An omp started from this one's shell in the same pane inherits the owner mark.
process.env.OMP_TMUX_AGENT_STATE_OWNER = `${pane}:1`;
check("an omp inside another omp's pane registers nothing", load().size === 0);
process.env.OMP_TMUX_AGENT_STATE_OWNER = "%999999:1";
check("an owner mark for another pane is ignored", load().size > 0);
delete process.env.TMUX;
check("without $TMUX nothing is registered", load().size === 0);
process.env.TMUX = `${socket},0,0`;
delete process.env.TMUX_PANE;
check("outside a tmux pane nothing is registered", load().size === 0);

process.exit(failures === 0 ? 0 : 1);
