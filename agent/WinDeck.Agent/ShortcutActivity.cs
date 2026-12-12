using WinDeck.Agent.Native;

namespace WinDeck.Agent;

internal sealed class ShortcutActivity
{
    private static readonly HashSet<string> Browsers = new(StringComparer.OrdinalIgnoreCase)
    {
        "chrome", "msedge", "firefox", "brave", "opera", "vivaldi",
    };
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

        var sharedPaths = executables.Where(entry => entry.Value is not null)
            .GroupBy(entry => entry.Value!, StringComparer.OrdinalIgnoreCase)
            .Where(group => group.Select(entry => entry.Key.Name).Distinct(StringComparer.OrdinalIgnoreCase).Skip(1).Any())
            .Select(group => group.Key).ToHashSet(StringComparer.OrdinalIgnoreCase);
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
        if (window.ProcessName is not { } process) return false;

        var target = Path.GetFileNameWithoutExtension(executable);
        // Game shortcuts can point to a common launcher that keeps running
        // after the game closes. Match the actual game in these cases.
        if (app.Name.Equals("VALORANT", comparison))
            return process.Equals("VALORANT-Win64-Shipping", comparison);
        if (app.Name.Equals("Genshin Impact", comparison))
            return process.Equals("GenshinImpact", comparison) || process.Equals("YuanShen", comparison);

        if (process.Equals("explorer", comparison) && (window.ClassName is not ("CabinetWClass" or "ExploreWClass")))
            return false;

        var title = window.Title.Trim();
        if (sharedPath && !title.Contains(app.Name, comparison)) return false;
        if (window.Path is not null && string.Equals(window.Path, executable, comparison)) return true;

        // A launcher may delegate to a game binary or a different GUI
        // process. Prefer the installation path when Windows can report it.
        var sameInstall = window.Path is not null &&
            Path.GetDirectoryName(executable) is { } directory &&
            window.Path.StartsWith(Path.TrimEndingDirectorySeparator(directory) + Path.DirectorySeparatorChar, comparison);
        if (sameInstall && (process.Equals(target, comparison) ||
            (target!.Contains("launcher", comparison) && process.EndsWith("-Shipping", comparison))))
            return true;

        // Elevated/protected games sometimes deny access to their image
        // path. A matching executable name or exact app caption can identify
        // the window without treating a browser tab as a desktop app.
        if (window.Path is null && process.Equals(target, comparison) &&
            (!process.Equals("launcher", comparison) || title.Equals(app.Name, comparison)))
            return true;
        if (Browsers.Contains(process)) return false;
        return title.Equals(app.Name, comparison) &&
            (sameInstall || window.ClassName is "UnrealWindow" or "UnityWndClass" or "SDL_app" ||
                NormalizeName(process).StartsWith(NormalizeName(app.Name), comparison));
    }

    private static string NormalizeName(string name) => string.Concat(name.Where(char.IsLetterOrDigit));
}
