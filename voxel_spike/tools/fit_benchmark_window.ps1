param(
    [Parameter(Mandatory = $true)][long] $WindowHandle
)

$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

public static class LiyuanBenchmarkWindow {
    [StructLayout(LayoutKind.Sequential)]
    struct Rect { public int Left, Top, Right, Bottom; }

    [StructLayout(LayoutKind.Sequential)]
    struct Point { public int X, Y; }

    [StructLayout(LayoutKind.Sequential)]
    struct MonitorInfo { public int Size; public Rect Monitor, Work; public int Flags; }

    [DllImport("user32.dll")]
    static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
    [DllImport("user32.dll")]
    static extern IntPtr MonitorFromWindow(IntPtr window, uint flags);
    [DllImport("user32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    static extern bool GetMonitorInfo(IntPtr monitor, ref MonitorInfo info);
    [DllImport("user32.dll", SetLastError = true)]
    static extern bool GetWindowRect(IntPtr window, out Rect rect);
    [DllImport("user32.dll", SetLastError = true)]
    static extern bool GetClientRect(IntPtr window, out Rect rect);
    [DllImport("user32.dll", SetLastError = true)]
    static extern bool ClientToScreen(IntPtr window, ref Point point);
    [DllImport("user32.dll", SetLastError = true)]
    static extern bool SetWindowPos(IntPtr window, IntPtr after, int x, int y, int w, int h, uint flags);

    public static void Fit(long handle) {
        IntPtr window = new IntPtr(handle);
        IntPtr previousDpi = SetThreadDpiAwarenessContext(new IntPtr(-4));
        try {
            MonitorInfo info = new MonitorInfo { Size = Marshal.SizeOf(typeof(MonitorInfo)) };
            Rect outer, client;
            var origin = new Point();
            if (!GetMonitorInfo(MonitorFromWindow(window, 2), ref info) ||
                !GetWindowRect(window, out outer) || !GetClientRect(window, out client) ||
                !ClientToScreen(window, ref origin))
                throw new Win32Exception();
            int left = info.Monitor.Left + outer.Left - origin.X;
            int top = info.Monitor.Top + outer.Top - origin.Y;
            int width = outer.Right - outer.Left + info.Monitor.Right - info.Monitor.Left - client.Right;
            int height = outer.Bottom - outer.Top + info.Monitor.Bottom - info.Monitor.Top - client.Bottom;
            const uint NoActivate = 0x0010;
            if (!SetWindowPos(window, new IntPtr(-1), left, top, width, height, NoActivate))
                throw new Win32Exception();
        } finally {
            SetThreadDpiAwarenessContext(previousDpi);
        }
    }
}
'@

[LiyuanBenchmarkWindow]::Fit($WindowHandle)
