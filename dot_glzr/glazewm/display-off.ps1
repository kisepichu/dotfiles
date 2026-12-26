# Turn the displays off and keep them off until a key press, mouse click or
# deliberate mouse movement on a real device.
#
# GlazeWM sends a synthetic mouse input (SendInput) every time it sets focus,
# and it sets focus whenever any window opens or closes. Windows counts that
# input as activity, so a window opening or closing while the displays are off
# wakes them. Raw input tells the two apart: input from a device carries its
# device handle, injected input does not. When the displays come back on
# without device input, this script turns them off again.
#
# A stray report from a real device, such as a mouse sensor picking up a few
# counts of movement from a bump, wakes the displays too, but must not end the
# script: once it exits, nothing turns the displays off again. Only a key
# press, a mouse button or wheel, or enough mouse movement within a second
# counts; a stray report gets the same re-off as an injected input.
#
# If the displays keep coming back on (5 times in 10 seconds), someone is
# probably trying to use the PC with input this script cannot see, such as a
# remote desktop session, so the script gives up. A wake right after GlazeWM's
# own input does not count: GlazeWM tags it with dwExtraInfo 6379
# (FOREGROUND_INPUT_IDENTIFIER in glazewm), and an app that keeps opening and
# closing windows, such as Unity reloading scripts, makes GlazeWM set focus
# that often. Giving up then would leave the displays on.
#
# Source: dot_glzr/glazewm/display-off.ps1 in the dotfiles repository. From
# WSL, `chezmoi apply` runs run_onchange_after_36-install-windows-glazewm-config.sh,
# which copies this file to %USERPROFILE%\.glzr\glazewm\ and points the Desktop
# shortcut "display off" at it. Edit the repository copy, not the installed one.
Add-Type -AssemblyName System.Windows.Forms
Add-Type -ReferencedAssemblies System.Windows.Forms @'
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public class DisplayOff : Form {
    [StructLayout(LayoutKind.Sequential)]
    struct RAWINPUTDEVICE { public ushort UsagePage; public ushort Usage; public uint Flags; public IntPtr Target; }
    [StructLayout(LayoutKind.Sequential)]
    struct RAWINPUTHEADER { public uint Type; public uint Size; public IntPtr Device; public IntPtr WParam; }
    [StructLayout(LayoutKind.Explicit)]
    struct RAWMOUSE {
        [FieldOffset(0)] public ushort Flags; [FieldOffset(4)] public ushort ButtonFlags; [FieldOffset(6)] public ushort ButtonData;
        [FieldOffset(8)] public uint RawButtons; [FieldOffset(12)] public int LastX; [FieldOffset(16)] public int LastY; [FieldOffset(20)] public uint ExtraInformation;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct RAWKEYBOARD { public ushort MakeCode; public ushort Flags; public ushort Reserved; public ushort VKey; public uint Message; public uint ExtraInformation; }
    [StructLayout(LayoutKind.Explicit)]
    struct RAWDATA { [FieldOffset(0)] public RAWMOUSE Mouse; [FieldOffset(0)] public RAWKEYBOARD Keyboard; }
    [StructLayout(LayoutKind.Sequential)]
    struct RAWINPUT { public RAWINPUTHEADER Header; public RAWDATA Data; }
    [StructLayout(LayoutKind.Sequential, Pack = 4)]
    struct POWERBROADCAST_SETTING { public Guid PowerSetting; public uint DataLength; public uint Data; }

    [DllImport("user32.dll", SetLastError = true)]
    static extern bool RegisterRawInputDevices(RAWINPUTDEVICE[] devices, uint count, uint size);
    [DllImport("user32.dll")]
    static extern uint GetRawInputData(IntPtr rawInput, uint command, out RAWINPUT data, ref uint size, uint headerSize);
    [DllImport("user32.dll", SetLastError = true)]
    static extern IntPtr RegisterPowerSettingNotification(IntPtr recipient, ref Guid setting, uint flags);

    const int WM_INPUT = 0x00FF;
    const int WM_POWERBROADCAST = 0x0218;
    const int PBT_POWERSETTINGCHANGE = 0x8013;
    const uint RID_INPUT = 0x10000003;
    const uint RIM_TYPEMOUSE = 0;
    const uint RIM_TYPEKEYBOARD = 1;
    const uint GlazeWmInput = 6379;
    const ushort MOUSE_MOVE_ABSOLUTE = 1;
    const ushort RI_KEY_BREAK = 1;
    // Raw mouse counts: about 3 mm at 800 DPI. A bump or sensor noise stays
    // well below it; moving the mouse to wake the PC passes it within a few
    // reports.
    const int WakeMovement = 100;
    const uint RIDEV_INPUTSINK = 0x100;
    static Guid ConsoleDisplayState = new Guid("6FE69556-704A-47A0-8F24-C28D936FDA47");

    readonly Timer reoff = new Timer();
    readonly Queue<DateTime> wakes = new Queue<DateTime>();
    DateTime movementStart;
    int movement;
    DateTime glazeWmInputAt;

    public void Run() {
        // Mouse (generic desktop page 1, usage 2) and keyboard (usage 6),
        // delivered here even though this window is never in the foreground.
        // Without them a real input could not end the script, so fail
        // before turning anything off.
        var devices = new RAWINPUTDEVICE[2];
        devices[0].UsagePage = 1; devices[0].Usage = 2; devices[0].Flags = RIDEV_INPUTSINK; devices[0].Target = Handle;
        devices[1].UsagePage = 1; devices[1].Usage = 6; devices[1].Flags = RIDEV_INPUTSINK; devices[1].Target = Handle;
        if (!RegisterRawInputDevices(devices, 2, (uint)Marshal.SizeOf(typeof(RAWINPUTDEVICE)))) throw new Win32Exception();
        if (RegisterPowerSettingNotification(Handle, ref ConsoleDisplayState, 0) == IntPtr.Zero) throw new Win32Exception();
        // A device input arriving with the wake gets this long to end the
        // script before the displays go off again.
        reoff.Interval = 250;
        reoff.Tick += delegate { reoff.Stop(); TurnOff(); };
        TurnOff();
        Application.Run();
    }

    void TurnOff() {
        // WM_SYSCOMMAND, SC_MONITORPOWER, 2 = off
        var message = Message.Create(Handle, 0x0112, (IntPtr)0xF170, (IntPtr)2);
        DefWndProc(ref message);
    }

    void DisplayStateChanged(uint state) {
        if (state == 0) { reoff.Stop(); return; }
        var now = DateTime.UtcNow;
        // GlazeWM's input wakes the displays about 0.3 seconds after it is
        // sent. Such a wake is a window changing focus, not someone at the PC.
        if (now - glazeWmInputAt > TimeSpan.FromSeconds(1)) {
            // Safety valve: if the displays keep coming back on, someone is
            // trying to use the PC and their input is not being recognised.
            wakes.Enqueue(now);
            while (now - wakes.Peek() > TimeSpan.FromSeconds(10)) wakes.Dequeue();
            if (wakes.Count >= 5) { Application.ExitThread(); return; }
        }
        reoff.Stop();
        reoff.Start();
    }

    bool IsDeliberate(RAWINPUT input) {
        if (input.Header.Type == RIM_TYPEKEYBOARD) {
            return (input.Data.Keyboard.Flags & RI_KEY_BREAK) == 0;
        }
        var mouse = input.Data.Mouse;
        if (mouse.ButtonFlags != 0 || (mouse.Flags & MOUSE_MOVE_ABSOLUTE) != 0) return true;
        var now = DateTime.UtcNow;
        if (now - movementStart > TimeSpan.FromSeconds(1)) { movementStart = now; movement = 0; }
        movement += Math.Abs(mouse.LastX) + Math.Abs(mouse.LastY);
        return movement >= WakeMovement;
    }

    protected override void WndProc(ref Message m) {
        if (m.Msg == WM_INPUT) {
            RAWINPUT input;
            uint size = (uint)Marshal.SizeOf(typeof(RAWINPUT));
            if (GetRawInputData(m.LParam, RID_INPUT, out input, ref size, (uint)Marshal.SizeOf(typeof(RAWINPUTHEADER))) != uint.MaxValue) {
                if (input.Header.Device != IntPtr.Zero) {
                    if (IsDeliberate(input)) Application.ExitThread();
                } else if (input.Header.Type == RIM_TYPEMOUSE && input.Data.Mouse.ExtraInformation == GlazeWmInput) {
                    glazeWmInputAt = DateTime.UtcNow;
                }
            }
        } else if (m.Msg == WM_POWERBROADCAST && m.WParam.ToInt64() == PBT_POWERSETTINGCHANGE) {
            var setting = (POWERBROADCAST_SETTING)Marshal.PtrToStructure(m.LParam, typeof(POWERBROADCAST_SETTING));
            if (setting.PowerSetting == ConsoleDisplayState) DisplayStateChanged(setting.Data);
        }
        base.WndProc(ref m);
    }
}
'@
# Let the click or key press that started this script finish first.
Start-Sleep -Seconds 2
(New-Object DisplayOff).Run()
