using System.Diagnostics;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Microsoft.Win32;

namespace WinDeck.Agent;

internal sealed record DeckShortcut(string Id, string Name, string Kind, string Target, string Icon)
{
    public int? Slot { get; init; }
    public override string ToString() => Kind is "chrome" or "chrome-link" ? $"{Name}  ·  Chrome" : Name;
}

internal sealed record ShortcutTile(string Id, string Name, string Icon, int Slot);

internal static class ShortcutCatalog
{
    public static IReadOnlyList<DeckShortcut> ChromePresets { get; } =
    [
        Create("ChatGPT", "chrome", "https://chatgpt.com/", "chatgpt"),
        Create("YouTube", "chrome", "https://www.youtube.com/", "youtube"),
        Create("Gmail", "chrome", "https://mail.google.com/", "gmail"),
        Create("Gemini", "chrome", "https://gemini.google.com/", "gemini"),
        Create("GitHub", "chrome", "https://github.com/", "github"),
        Create("Claude", "chrome", "https://claude.ai/", "claude"),
        Create("Facebook", "chrome", "https://www.facebook.com/", "facebook"),
    ];

    public static IReadOnlyList<DeckShortcut> WindowsTools { get; } = WindowsToolCatalog.All
        .Select(tool => Create(tool.Name, "tool", tool.Key, $"tool-{tool.Key}")).ToArray();

    public static DeckShortcut CreateChromeLink(string name, string url)
    {
        name = name.Trim();
        if (name.Length is < 1 or > 64)
        {
            throw new ArgumentException("Enter a shortcut name from 1 to 64 characters.");
        }

        var address = WebsiteAddress(url.Trim());
        return new DeckShortcut(Guid.NewGuid().ToString("N"), name, "chrome-link", address.AbsoluteUri, WebsiteIcon(address));
    }

    internal static string WebsiteIcon(Uri address)
        => IsWebsiteHost(address, "youtu.be") ? "youtube" :
            ChromePresets.FirstOrDefault(item => IsWebsiteHost(address, new Uri(item.Target).IdnHost))?.Icon ?? "website";

    private static bool IsWebsiteHost(Uri address, string host)
    {
        var domain = host.StartsWith("www.", StringComparison.OrdinalIgnoreCase) ? host[4..] : host;
        return address.IdnHost.Equals(domain, StringComparison.OrdinalIgnoreCase)
            || address.IdnHost.EndsWith("." + domain, StringComparison.OrdinalIgnoreCase);
    }

    private static Uri WebsiteAddress(string url)
    {
        if (!Uri.TryCreate(url, UriKind.Absolute, out var address) ||
            address.Scheme is not ("http" or "https") ||
            string.IsNullOrEmpty(address.Host) ||
            !string.IsNullOrEmpty(address.UserInfo))
        {
            throw new ArgumentException("Enter a full website address starting with https:// or http://.");
        }
        return address;
    }

    public static async Task<IReadOnlyList<DeckShortcut>> FindInstalledAppsAsync()
    {
        var apps = new Dictionary<string, DeckShortcut>(StringComparer.OrdinalIgnoreCase);
        var start = new ProcessStartInfo
        {
            FileName = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"),
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardOutput = true,
            StandardOutputEncoding = Encoding.UTF8,
        };
        foreach (var argument in new[] { "-NoLogo", "-NoProfile", "-NonInteractive", "-Command" })
        {
            start.ArgumentList.Add(argument);
        }
        start.ArgumentList.Add("""
            [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
            $shell = New-Object -ComObject WScript.Shell
            $appLinks = @{}
            $toolFolders = @('Administrative Tools', 'Windows Tools', 'Accessories',
                'Accessibility', 'System Tools', 'Windows PowerShell')
            foreach ($location in @('Programs', 'CommonPrograms')) {
                $root = [Environment]::GetFolderPath($location)
                if (-not $root) { continue }
                foreach ($link in (Get-ChildItem -LiteralPath $root -Filter '*.lnk' -File -Recurse -ErrorAction SilentlyContinue)) {
                    $relative = $link.FullName.Substring($root.Length).TrimStart('\')
                    if ($relative.Contains('\') -and ($toolFolders -contains ($relative.Split('\')[0]))) { continue }
                    if ($link.BaseName -match '^(Uninstall\b|Install Additional Tools\b|Report a Problem\b)') { continue }
                    try { $target = $shell.CreateShortcut($link.FullName).TargetPath } catch { continue }
                    # An empty target can be a Windows Shell entry such as File Explorer.
                    if (-not $target -or ($target -match '\.exe$' -and $target -notmatch '\\unins(?:tall)?\d*\.exe$')) {
                        $appLinks[$link.BaseName.Trim()] = $true
                    }
                }
            }
            $apps = @(Get-StartApps | Where-Object {
                # Microsoft Store and Windows apps need no .lnk file.
                $_.AppID -match '^[\w.-]+_[a-z0-9]{13}![^!]+$' -or $appLinks.ContainsKey($_.Name)
            } | Select-Object Name, AppID)
            ConvertTo-Json -InputObject $apps -Compress
            """);

        try
        {
            using var process = Process.Start(start)
                ?? throw new InvalidOperationException("Could not start Windows app discovery.");
            using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(12));
            try
            {
                var output = await process.StandardOutput.ReadToEndAsync(timeout.Token).ConfigureAwait(false);
                await process.WaitForExitAsync(timeout.Token).ConfigureAwait(false);
                if (process.ExitCode == 0)
                {
                    var entries = JsonSerializer.Deserialize<StartApp[]>(output) ?? [];
                    foreach (var entry in entries)
                    {
                        if (!string.IsNullOrWhiteSpace(entry.Name) && !string.IsNullOrWhiteSpace(entry.AppID))
                        {
                            var app = Create(entry.Name, "windows", entry.AppID, AppIcon(entry.Name));
                            apps.TryAdd(app.Name, app);
                        }
                    }
                }
            }
            catch (OperationCanceledException)
            {
                if (!process.HasExited) process.Kill();
            }
        }
        catch (Exception error) when (error is System.ComponentModel.Win32Exception or JsonException or InvalidOperationException)
        {
            // A failed Start scan shouldn't expose unfiltered shortcuts.
        }

        return apps.Values.OrderBy(app => app.Name, StringComparer.CurrentCultureIgnoreCase).ToArray();
    }

    private sealed record StartApp(string? Name, string? AppID);

    public static void Launch(DeckShortcut shortcut)
    {
        using var process = Process.Start(CreateStartInfo(shortcut));
    }

    internal static ProcessStartInfo CreateStartInfo(DeckShortcut shortcut)
    {
        var start = new ProcessStartInfo { UseShellExecute = true };
        switch (shortcut.Kind)
        {
            case "chrome":
                var preset = ChromePresets.FirstOrDefault(candidate => candidate.Id == shortcut.Id)
                    ?? throw new InvalidOperationException("This Chrome shortcut is no longer available.");
                start = ChromeStartInfo(preset.Target);
                break;
            case "chrome-link":
                start = ChromeStartInfo(shortcut.Target);
                break;
            case "tool":
                var tool = WindowsTools.FirstOrDefault(candidate => candidate.Id == shortcut.Id)
                    ?? throw new InvalidOperationException("This Windows tool is no longer available.");
                start = WindowsToolCatalog.CreateStartInfo(tool.Target);
                break;
            case "windows":
                start.FileName = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "explorer.exe");
                start.UseShellExecute = false;
                start.ArgumentList.Add($@"shell:AppsFolder\{shortcut.Target}");
                break;
            case "link":
                if (!File.Exists(shortcut.Target))
                {
                    throw new InvalidOperationException("Windows could not find this Start menu shortcut.");
                }
                start.FileName = shortcut.Target;
                break;
            default:
                throw new InvalidOperationException("This shortcut type is not supported.");
        }

        return start;
    }

    private static ProcessStartInfo ChromeStartInfo(string url)
    {
        var address = WebsiteAddress(url);
        var chrome = FindChrome() ?? throw new InvalidOperationException("Google Chrome is not installed on the PC.");
        var start = new ProcessStartInfo(chrome) { UseShellExecute = false };
        start.ArgumentList.Add(address.AbsoluteUri);
        return start;
    }

    private static string? FindChrome()
    {
        const string registryPath = @"SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\chrome.exe";
        foreach (var hive in new[] { RegistryHive.CurrentUser, RegistryHive.LocalMachine })
        {
            foreach (var view in new[] { RegistryView.Registry64, RegistryView.Registry32 })
            {
                using var root = RegistryKey.OpenBaseKey(hive, view);
                using var key = root.OpenSubKey(registryPath);
                if (key?.GetValue(null) is string path && File.Exists(path.Trim('"'))) return path.Trim('"');
            }
        }

        return new[] { Environment.SpecialFolder.LocalApplicationData, Environment.SpecialFolder.ProgramFiles, Environment.SpecialFolder.ProgramFilesX86 }
            .Select(location => Path.Combine(Environment.GetFolderPath(location), "Google", "Chrome", "Application", "chrome.exe"))
            .FirstOrDefault(File.Exists);
    }

    private static DeckShortcut Create(string name, string kind, string target, string icon)
    {
        var id = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes($"{kind}:{target.ToUpperInvariant()}")));
        return new DeckShortcut(id[..32], name, kind, target, icon);
    }

    private static string AppIcon(string name) => name.ToUpperInvariant() switch
    {
        "GOOGLE CHROME" => "chrome",
        "MICROSOFT EDGE" => "edge",
        "VISUAL STUDIO CODE" => "vscode",
        "FILE EXPLORER" => "explorer",
        "UNITY HUB" => "unity",
        "SPOTIFY" => "spotify",
        _ => "app",
    };
}
