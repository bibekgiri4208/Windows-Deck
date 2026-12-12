using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;

namespace WinDeck.Agent.Native;

internal sealed record OpenAppWindow(string Title, string ClassName, string? Path, string? ProcessName, string? AppId);

internal static class OpenAppWindows
{
    private const int ExtendedStyle = -20;
    private const int ToolWindow = 0x80;
    private const int AppWindow = 0x40000;
    private const int Cloaked = 14;
    private const uint QueryLimitedInformation = 0x1000;

    public static List<OpenAppWindow> Read()
    {
        var windows = new List<OpenAppWindow>();
        var processes = new Dictionary<uint, (string? Path, string? Name, string? AppId)>();
        EnumWindows((window, _) =>
        {
            var style = GetWindowLong(window, ExtendedStyle);
            if (!IsWindowVisible(window) || (style & ToolWindow) != 0 ||
                (DwmGetWindowAttribute(window, Cloaked, out var cloaked, sizeof(int)) == 0 && cloaked != 0))
                return true;

            var title = new StringBuilder(512);
            GetWindowText(window, title, title.Capacity);
            var className = new StringBuilder(128);
            GetClassName(window, className, className.Capacity);
            var caption = title.ToString();
            var windowClass = className.ToString();
            if (caption.Length == 0 && (style & AppWindow) == 0 &&
                windowClass is not ("UnrealWindow" or "UnityWndClass" or "CabinetWClass" or "ExploreWClass"))
                return true;
            var (path, processName, appId) = ReadProcess(window);
            windows.Add(new OpenAppWindow(caption, windowClass, path, processName, appId));

            if (string.Equals(processName, "ApplicationFrameHost", StringComparison.OrdinalIgnoreCase))
            {
                // The visible top-level window may host a packaged app in a
                // different process (for example, older Calculator builds).
                EnumChildWindows(window, (child, _) =>
                {
                    var (childPath, childName, childId) = ReadProcess(child);
                    if (childId is not null) windows.Add(new OpenAppWindow(caption, windowClass, childPath, childName, childId));
                    return true;
                }, 0);
            }
            return true;
        }, 0);
        return windows;

        (string? Path, string? Name, string? AppId) ReadProcess(nint window)
        {
            GetWindowThreadProcessId(window, out var pid);
            if (processes.TryGetValue(pid, out var identity)) return identity;
            using var process = OpenProcess(QueryLimitedInformation, false, pid);
            if (process.IsInvalid) return processes[pid] = (null, ReadProcessName(pid), null);

            var path = new StringBuilder(1024);
            var pathLength = path.Capacity;
            var appId = new StringBuilder(256);
            var idLength = appId.Capacity;
            var fullPath = QueryFullProcessImageName(process, 0, path, ref pathLength) ? path.ToString() : null;
            return processes[pid] = (fullPath,
                fullPath is null ? ReadProcessName(pid) : Path.GetFileNameWithoutExtension(fullPath),
                GetApplicationUserModelId(process, ref idLength, appId) == 0 ? appId.ToString() : null);
        }
    }

    private static string? ReadProcessName(uint pid)
    {
        try
        {
            using var process = Process.GetProcessById((int)pid);
            return process.ProcessName;
        }
        catch (Exception error) when (error is ArgumentException or InvalidOperationException or Win32Exception)
        {
            return null;
        }
    }

    private delegate bool WindowCallback(nint window, nint parameter);

    [DllImport("user32.dll")]
    private static extern bool EnumWindows(WindowCallback callback, nint parameter);

    [DllImport("user32.dll")]
    private static extern bool EnumChildWindows(nint window, WindowCallback callback, nint parameter);

    [DllImport("user32.dll")]
    private static extern bool IsWindowVisible(nint window);

    [DllImport("user32.dll", EntryPoint = "GetWindowLongW")]
    private static extern int GetWindowLong(nint window, int index);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int GetWindowText(nint window, StringBuilder text, int length);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int GetClassName(nint window, StringBuilder name, int length);

    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(nint window, out uint processId);

    [DllImport("dwmapi.dll")]
    private static extern int DwmGetWindowAttribute(nint window, int attribute, out int value, int size);

    [DllImport("kernel32.dll")]
    private static extern SafeProcessHandle OpenProcess(uint access, bool inherit, uint processId);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
    private static extern bool QueryFullProcessImageName(SafeProcessHandle process, uint flags, StringBuilder path, ref int length);

    [DllImport("kernel32.dll", ExactSpelling = true, CharSet = CharSet.Unicode)]
    private static extern int GetApplicationUserModelId(SafeProcessHandle process, ref int length, StringBuilder appId);
}
