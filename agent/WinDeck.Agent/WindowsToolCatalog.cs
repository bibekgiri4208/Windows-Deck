using System.Diagnostics;

namespace WinDeck.Agent;

internal sealed record WindowsToolDefinition(
    string Key, string Name, string FileName, string[] Arguments, string IconPath);

/// <summary>Fixed Windows entry points; saved shortcuts never supply commands or arguments.</summary>
internal static class WindowsToolCatalog
{
    private static string SystemFile(string name) => Path.Combine(Environment.SystemDirectory, name);
    private static string WindowsFile(string name)
        => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), name);
    private static string TerminalPath => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "Microsoft", "WindowsApps", "wt.exe");

    public static IReadOnlyList<WindowsToolDefinition> All { get; } =
    [
        new("terminal", "Terminal", TerminalPath, [], TerminalPath),
        new("powershell", "Windows PowerShell", SystemFile(@"WindowsPowerShell\v1.0\powershell.exe"),
            [], SystemFile(@"WindowsPowerShell\v1.0\powershell.exe")),
        new("command-prompt", "Command Prompt", SystemFile("cmd.exe"), [], SystemFile("cmd.exe")),
        new("power-options", "Power Options", SystemFile("control.exe"),
            ["/name", "Microsoft.PowerOptions"], SystemFile("powercfg.cpl")),
        new("control-panel", "Control Panel", SystemFile("control.exe"), [], SystemFile("control.exe")),
        new("task-manager", "Task Manager", SystemFile("Taskmgr.exe"), [], SystemFile("Taskmgr.exe")),
        new("settings", "Windows Settings", "ms-settings:", [], WindowsFile(@"ImmersiveControlPanel\SystemSettings.exe")),
        new("file-explorer", "File Explorer", WindowsFile("explorer.exe"), [], WindowsFile("explorer.exe")),
        new("device-manager", "Device Manager", SystemFile("mmc.exe"),
            [SystemFile("devmgmt.msc")], SystemFile("devmgr.dll")),
        new("disk-management", "Disk Management", SystemFile("mmc.exe"),
            [SystemFile("diskmgmt.msc")], SystemFile("diskmgmt.msc")),
        new("services", "Services", SystemFile("mmc.exe"),
            [SystemFile("services.msc")], SystemFile("services.msc")),
        new("event-viewer", "Event Viewer", SystemFile("mmc.exe"),
            [SystemFile("eventvwr.msc")], SystemFile("eventvwr.exe")),
        new("resource-monitor", "Resource Monitor", SystemFile("resmon.exe"), [], SystemFile("resmon.exe")),
        new("system-information", "System Information", SystemFile("msinfo32.exe"), [], SystemFile("msinfo32.exe")),
    ];

    public static WindowsToolDefinition Find(string key)
        => All.FirstOrDefault(tool => tool.Key == key)
            ?? throw new InvalidOperationException("This Windows tool is not supported.");

    public static ProcessStartInfo CreateStartInfo(string key)
    {
        var tool = Find(key);
        if (key == "terminal" && !File.Exists(tool.FileName))
            throw new InvalidOperationException(
                "Windows Terminal is not installed or its app execution alias is disabled. " +
                "Install it from Microsoft Store, enable its alias, or use Windows PowerShell.");
        if (tool.FileName != "ms-settings:" && !File.Exists(tool.FileName))
            throw new InvalidOperationException($"{tool.Name} is not available on this PC.");

        var start = new ProcessStartInfo
        {
            FileName = tool.FileName,
            UseShellExecute = true,
            WorkingDirectory = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),
        };
        foreach (var argument in tool.Arguments) start.ArgumentList.Add(argument);
        return start;
    }
}
