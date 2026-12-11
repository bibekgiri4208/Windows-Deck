namespace WinDeck.Agent;

/// <summary>Loads the Win Deck icon embedded in the agent executable.</summary>
internal static class AgentIcons
{
    private static Icon? _app;

    public static Icon App => _app ??= Load();

    private static Icon Load()
    {
        try
        {
            var icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            if (icon is not null)
            {
                return icon;
            }
        }
        catch (ArgumentException)
        {
            // Executable path unavailable in some hosted scenarios.
        }

        return (Icon)SystemIcons.Application.Clone();
    }

    public static void Dispose()
    {
        _app?.Dispose();
        _app = null;
    }
}
