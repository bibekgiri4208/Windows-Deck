using System.Globalization;

namespace WinDeck.Agent;

internal static class AgentTheme
{
    public static readonly Color Background = Color.FromArgb(18, 20, 25);
    public static readonly Color Surface = Color.FromArgb(24, 27, 34);
    public static readonly Color SurfaceRaised = Color.FromArgb(32, 37, 47);
    public static readonly Color SurfaceHover = Color.FromArgb(44, 51, 65);
    public static readonly Color Divider = Color.FromArgb(47, 53, 65);
    public static readonly Color TextPrimary = Color.FromArgb(244, 246, 250);
    public static readonly Color TextSecondary = Color.FromArgb(171, 181, 196);
    public static readonly Color TextMuted = Color.FromArgb(144, 155, 173);
    public static readonly Color Accent = Color.FromArgb(46, 104, 229);
    public static readonly Color AccentHover = Color.FromArgb(53, 115, 243);
    public static readonly Color AccentPressed = Color.FromArgb(40, 88, 198);
    public static readonly Color AccentSurface = Color.FromArgb(39, 59, 96);
    public static readonly Color AccentSoft = Color.FromArgb(161, 197, 255);
    public static readonly Color Green = Color.FromArgb(112, 220, 165);
    public static readonly Color Amber = Color.FromArgb(255, 193, 107);
    public static readonly Color Red = Color.FromArgb(255, 139, 139);

    public static readonly Font Display = new("Segoe UI Semibold", 22f);
    public static readonly Font Title = new("Segoe UI Semibold", 13f);
    public static readonly Font Body = new("Segoe UI", 10f);
    public static readonly Font BodyStrong = new("Segoe UI Semibold", 10f);
    public static readonly Font Small = new("Segoe UI", 9f);
    public static readonly Font SmallStrong = new("Segoe UI Semibold", 9f);
    public static readonly Font Pin = new("Consolas", 28f, FontStyle.Bold);
    public static readonly Font Mono = new("Consolas", 11f);

    public static (string Symbol, Color Color) ShortcutIcon(DeckShortcut shortcut) => shortcut.Icon switch
    {
        "youtube" => ("▶", Color.LightCoral),
        "gmail" => ("✉", Color.LightCoral),
        "gemini" => ("✦", AccentSoft),
        "chrome" => ("●", Green),
        "explorer" => ("▰", Amber),
        _ => (StringInfo.GetNextTextElement(shortcut.Name).ToUpperInvariant(), AccentSoft),
    };
}
