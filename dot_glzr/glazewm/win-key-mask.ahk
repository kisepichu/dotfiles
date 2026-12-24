#Requires AutoHotkey v2.0
#SingleInstance Force
#NoTrayIcon

; Works around two problems with GlazeWM's lwin bindings. GlazeWM starts this
; from `startup_commands` after it has installed its keyboard hook, so this
; script's hook sees every key first.
;
; Start menu: Windows opens Start when LWin goes up without another key in
; between, and GlazeWM swallows the other key of an lwin binding, so a quick
; Win+2 or Win+Space can open Start (glazewm#1215). Sending an unassigned key
; (vkE8) as LWin goes down marks every Win press as a chord. A bare Win press
; therefore no longer opens Start; Ctrl+Esc and the Start button still do.
;
; SendEvent, not Send: Send defaults to SendInput, which takes the keyboard
; hook down around each send and puts it back only if the hook thread
; answered within 500 ms. Under heavy load it answers late, AHK skips the
; restore, and the late removal leaves the script without a hook until it
; restarts, so Start opens again. SendEvent never touches the hook.

~LWin::SendEvent("{Blind}{vkE8}")

; Key repeat: GlazeWM 3.10.1 runs a binding on every key-down, auto-repeat
; included, so holding Win+N sends `focus --workspace N` about 30 times a
; second. With toggle_workspace_on_refocus each one flips between N and the
; previous workspace, and the switches GlazeWM cannot keep up with queue up,
; so the flicker goes on after the key is released. Win+N and Win+Shift+N
; therefore reach GlazeWM once per press: the hotkey swallows the digit,
; sends one key-down on to GlazeWM's hook and swallows the repeats until the
; digit is physically released. Both variants share `held`, so pressing or
; releasing Shift while the digit is down does not send a second one.
Loop 10 {
    digit := String(A_Index - 1)
    Hotkey("$<#" digit, PassDigitOnce)
    Hotkey("$<#+" digit, PassDigitOnce)
}

PassDigitOnce(hotkeyName) {
    static held := Map()
    digit := SubStr(hotkeyName, -1)
    if held.Has(digit)
        return
    held[digit] := true
    SendEvent("{Blind}{" digit " down}")
    KeyWait(digit)
    ; The hook swallows the key-up of a swallowed key-down; send the one that
    ; reached the system before this script took the key.
    SendEvent("{Blind}{" digit " up}")
    held.Delete(digit)
}

; Restore the normal Win key once GlazeWM is gone (exit, crash, or restart;
; a restart starts a fresh copy through #SingleInstance Force).
SetTimer(() => ProcessExist("glazewm.exe") || ExitApp(), 5000)
