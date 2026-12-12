using System.Runtime.InteropServices;
using Microsoft.CSharp.RuntimeBinder;

namespace WinDeck.Agent.Native;

internal static class StartMenuIcon
{
    private sealed record LinkArtwork(string Target, string IconPath, int IconIndex)
    {
        public Bitmap? ExtractIcon(int size) => ShellIcon.ExtractResource(IconPath, IconIndex, size);
    }

    public static Bitmap? ExtractApp(string name, string appId, int size)
    {
        // Packaged apps don't have Start-menu .lnk files. Ask the shell to
        // resolve their package artwork instead.
        if (!appId.Contains('!'))
        {
            var appPath = Path.IsPathFullyQualified(appId) ? appId : null;
            var executable = appPath;
            // Prefer the shortcut's explicit artwork (launchers can be shared
            // by multiple games), then the executable's embedded icon.
            foreach (var path in FindLinks(name))
            {
                if (ReadLink(path) is not { } link ||
                    (appPath is not null && !string.Equals(link.Target, appPath, StringComparison.OrdinalIgnoreCase)))
                    continue;

                if (link.ExtractIcon(size) is { } icon) return icon;
                if (executable is null && File.Exists(link.Target)) executable = link.Target;
            }

            if (executable is not null && ShellIcon.ExtractResource(executable, 0, size) is { } embedded)
                return embedded;
        }

        return ShellIcon.Extract($@"shell:AppsFolder\{appId}", size);
    }

    public static Bitmap? ExtractLink(string path, int size)
    {
        if (ReadLink(path) is { } link)
        {
            var image = link.ExtractIcon(size) ?? ShellIcon.ExtractResource(link.Target, 0, size);
            if (image is not null) return image;
        }
        return ShellIcon.Extract(path, size);
    }

    public static string? FindExecutable(DeckShortcut shortcut)
    {
        var target = shortcut.Target;
        if (shortcut.Kind == "link")
            return ReadLink(target)?.Target ?? (Path.IsPathFullyQualified(target) ? target : null);
        if (target.Equals("Microsoft.Windows.Explorer", StringComparison.OrdinalIgnoreCase))
            return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "explorer.exe");
        if (Path.IsPathFullyQualified(target)) return target;

        // Some Start app IDs are paths relative to a Windows known folder.
        var end = target.IndexOf('}');
        if (end >= 0 && Guid.TryParse(target.AsSpan(0, end + 1), out var folder) &&
            SHGetKnownFolderPath(in folder, 0, 0, out var location) >= 0)
        {
            try
            {
                if (Marshal.PtrToStringUni(location) is { } path)
                    return Path.Combine(path, target[(end + 1)..].TrimStart('\\', '/'));
            }
            finally
            {
                Marshal.FreeCoTaskMem(location);
            }
        }

        foreach (var link in FindLinks(shortcut.Name))
        {
            if (ReadLink(link) is { Target: var path } && File.Exists(path)) return path;
        }
        return null;
    }

    [DllImport("shell32.dll")]
    private static extern int SHGetKnownFolderPath(in Guid folder, uint flags, nint token, out nint path);

    private static IEnumerable<string> FindLinks(string name)
    {
        var fileName = name + ".lnk";
        if (fileName.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0) yield break;

        var options = new EnumerationOptions { RecurseSubdirectories = true, IgnoreInaccessible = true };
        foreach (var location in new[] { Environment.SpecialFolder.Programs, Environment.SpecialFolder.CommonPrograms })
        {
            var folder = Environment.GetFolderPath(location);
            if (!Directory.Exists(folder)) continue;
            foreach (var path in Directory.EnumerateFiles(folder, fileName, options))
                yield return path;
        }
    }

    private static LinkArtwork? ReadLink(string path)
    {
        if (!File.Exists(path)) return null;

        object? shell = null;
        object? shortcut = null;
        try
        {
            if (Type.GetTypeFromProgID("WScript.Shell") is not { } type ||
                Activator.CreateInstance(type) is not { } instance)
                return null;

            shell = instance;
            shortcut = ((dynamic)shell).CreateShortcut(path);
            var target = Environment.ExpandEnvironmentVariables((string)((dynamic)shortcut).TargetPath);
            var location = (string)((dynamic)shortcut).IconLocation;
            var comma = location.LastIndexOf(',');
            if (comma > 0 && int.TryParse(location.AsSpan(comma + 1), out var index))
            {
                var file = Environment.ExpandEnvironmentVariables(location[..comma].Trim().Trim('"'));
                return new LinkArtwork(target, file, index);
            }
            return new LinkArtwork(target, "", 0);
        }
        catch (Exception error) when (error is COMException or RuntimeBinderException)
        {
            return null;
        }
        finally
        {
            if (shortcut is not null) Marshal.ReleaseComObject(shortcut);
            if (shell is not null) Marshal.ReleaseComObject(shell);
        }
    }
}
