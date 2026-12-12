using WinDeck.Agent.Native;

namespace WinDeck.Agent;

internal sealed class ShortcutActivity
{
    private readonly object _gate = new();
    private Dictionary<DeckShortcut, string?> _executables = [];

    public string[] OpenShortcutIds(DeckState deck)
    {
        var apps = deck.Profiles.SelectMany(profile => profile.Shortcuts ?? [])
            .Where(shortcut => shortcut.Kind is "windows" or "link")
            .Distinct()
            .ToArray();
        if (apps.Length == 0) return [];

        Dictionary<DeckShortcut, string?> executables;
        lock (_gate)
        {
            if (_executables.Count != apps.Length || apps.Any(app => !_executables.ContainsKey(app)))
                _executables = apps.ToDictionary(app => app, app => _executables.TryGetValue(app, out var path)
                    ? path : ResolveExecutable(app));
            executables = _executables;
        }

        var sharedPaths = executables.Values.OfType<string>().GroupBy(path => path, StringComparer.OrdinalIgnoreCase)
            .Where(group => group.Count() > 1).Select(group => group.Key).ToHashSet(StringComparer.OrdinalIgnoreCase);
        var windows = OpenAppWindows.Read();
        return apps.Where(app =>
            {
                var path = executables[app];
                return windows.Any(window => Matches(app, path, path is not null && sharedPaths.Contains(path), window));
            })
            .Select(app => app.Id).Distinct().ToArray();
    }

    private static string? ResolveExecutable(DeckShortcut app)
    {
        if (app.Kind == "windows" && app.Target.Contains('!') && !Path.IsPathFullyQualified(app.Target)) return null;
        try
        {
            return StartMenuIcon.FindExecutable(app);
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or ArgumentException)
        {
            return null;
        }
    }

    private static bool Matches(DeckShortcut app, string? executable, bool sharedPath, OpenAppWindow window)
    {
        const StringComparison comparison = StringComparison.OrdinalIgnoreCase;
        if (app.Kind == "windows" && string.Equals(window.AppId, app.Target, comparison)) return true;
        if (window.Path is null || executable is null) return false;

        var process = Path.GetFileName(window.Path);
        var target = Path.GetFileName(executable);
        // Game shortcuts can point to a common launcher that keeps running
        // after the game closes. Match the actual game in these cases.
        if (target.Equals("RiotClientServices.exe", comparison) && app.Name.Equals("VALORANT", comparison))
            return process.Equals("VALORANT-Win64-Shipping.exe", comparison);
        if (app.Name.Equals("Genshin Impact", comparison) && target.Equals("launcher.exe", comparison))
            return process.Equals("GenshinImpact.exe", comparison) || process.Equals("YuanShen.exe", comparison);

        if (sharedPath && !window.Title.Contains(app.Name, comparison)) return false;
        if (string.Equals(window.Path, executable, comparison)) return true;

        // Desktop launchers such as Discord delegate to a versioned .exe
        // under their install directory.
        return process.Equals(target, comparison) &&
            Path.GetDirectoryName(executable) is { } directory &&
            window.Path.StartsWith(Path.TrimEndingDirectorySeparator(directory) + Path.DirectorySeparatorChar, comparison);
    }
}
