using System.Drawing.Drawing2D;

namespace WinDeck.Agent;

/// <summary>
/// Shared colours, fonts and drawing helpers for the agent windows. These
/// mirror the Flutter app so the PC companion feels like part of Win Deck.
/// </summary>
internal static class AgentTheme
{
    public static readonly Color Background = Color.FromArgb(9, 11, 14);
    public static readonly Color BackgroundTop = Color.FromArgb(20, 23, 28);
    public static readonly Color Surface = Color.FromArgb(22, 25, 30);
    public static readonly Color SurfaceRaised = Color.FromArgb(29, 33, 39);
    public static readonly Color Border = Color.FromArgb(42, 47, 55);
    public static readonly Color BorderStrong = Color.FromArgb(58, 64, 74);
    public static readonly Color TextPrimary = Color.FromArgb(244, 246, 248);
    public static readonly Color TextSecondary = Color.FromArgb(190, 197, 206);
    public static readonly Color TextMuted = Color.FromArgb(126, 135, 148);
    public static readonly Color Accent = Color.FromArgb(47, 134, 255);
    public static readonly Color AccentDeep = Color.FromArgb(18, 93, 244);
    public static readonly Color PrimaryButtonTop = Color.FromArgb(35, 103, 222);
    public static readonly Color AccentSoft = Color.FromArgb(158, 197, 255);
    public static readonly Color Green = Color.FromArgb(67, 221, 130);
    public static readonly Color Amber = Color.FromArgb(255, 180, 84);
    public static readonly Color Red = Color.FromArgb(255, 107, 107);

    public static readonly Font Display = new("Segoe UI Semibold", 22f, FontStyle.Regular, GraphicsUnit.Point);
    public static readonly Font Title = new("Segoe UI Semibold", 15f, FontStyle.Regular, GraphicsUnit.Point);
    public static readonly Font Body = new("Segoe UI", 10f, FontStyle.Regular, GraphicsUnit.Point);
    public static readonly Font BodyStrong = new("Segoe UI Semibold", 10f, FontStyle.Regular, GraphicsUnit.Point);
    public static readonly Font Small = new("Segoe UI", 8.5f, FontStyle.Regular, GraphicsUnit.Point);
    public static readonly Font SmallStrong = new("Segoe UI Semibold", 8.5f, FontStyle.Regular, GraphicsUnit.Point);
    public static readonly Font Pin = new("Consolas", 36f, FontStyle.Bold, GraphicsUnit.Point);
    public static readonly Font Mono = new("Consolas", 9f, FontStyle.Regular, GraphicsUnit.Point);

    public static GraphicsPath Rounded(Rectangle bounds, int radius)
    {
        var path = new GraphicsPath();
        var diameter = Math.Min(radius * 2, Math.Min(bounds.Width, bounds.Height));
        if (diameter <= 0)
        {
            path.AddRectangle(bounds);
            return path;
        }

        var arc = new Rectangle(bounds.Location, new Size(diameter, diameter));
        path.AddArc(arc, 180, 90);

        arc.X = bounds.Right - diameter;
        path.AddArc(arc, 270, 90);

        arc.Y = bounds.Bottom - diameter;
        path.AddArc(arc, 0, 90);

        arc.X = bounds.Left;
        path.AddArc(arc, 90, 90);
        path.CloseFigure();
        return path;
    }

    public static Color Blend(Color color, Color target, float amount)
    {
        amount = Math.Clamp(amount, 0f, 1f);
        return Color.FromArgb(
            color.A,
            (int)(color.R + (target.R - color.R) * amount),
            (int)(color.G + (target.G - color.G) * amount),
            (int)(color.B + (target.B - color.B) * amount));
    }

    public static void DrawGlow(Graphics graphics, Rectangle bounds, Color color, float alpha)
    {
        if (bounds.Width <= 0 || bounds.Height <= 0)
        {
            return;
        }

        using var path = new GraphicsPath();
        path.AddEllipse(bounds);
        using var brush = new PathGradientBrush(path)
        {
            CenterColor = Color.FromArgb((int)(255 * Math.Clamp(alpha, 0f, 1f)), color),
            SurroundColors = [Color.FromArgb(0, color)],
        };
        graphics.FillEllipse(brush, bounds);
    }
}
