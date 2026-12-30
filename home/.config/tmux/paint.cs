// paint PID... — write stdin to the console each PID runs in. ~/.local/bin/tmux-paint
// compiles it on Windows, where a tmux client has no tty a script could open.
using System;
using System.IO;
using System.Runtime.InteropServices;

static class Paint {
    [DllImport("kernel32.dll")] static extern bool FreeConsole();
    [DllImport("kernel32.dll")] static extern bool AttachConsole(uint pid);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
    static extern IntPtr CreateFileW(string name, uint access, uint share, IntPtr sec, uint mode, uint flags, IntPtr template);
    [DllImport("kernel32.dll")] static extern bool GetConsoleMode(IntPtr h, out uint mode);
    [DllImport("kernel32.dll")] static extern bool SetConsoleMode(IntPtr h, uint mode);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
    static extern bool WriteConsoleW(IntPtr h, string s, uint n, out uint written, IntPtr reserved);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);

    static int Main(string[] pids) {
        string text = new StreamReader(Console.OpenStandardInput()).ReadToEnd();
        int failed = 0;
        foreach (string pid in pids) {
            FreeConsole();
            if (!AttachConsole(uint.Parse(pid))) { failed++; continue; }
            // Read and write, shared, an existing console.
            IntPtr h = CreateFileW("CONOUT$", 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero);
            uint mode, n;
            // 5: processed output and escape sequences.
            if (!GetConsoleMode(h, out mode) || !SetConsoleMode(h, mode | 5) ||
                !WriteConsoleW(h, text, (uint)text.Length, out n, IntPtr.Zero)) failed++;
            CloseHandle(h);
        }
        return failed;
    }
}
