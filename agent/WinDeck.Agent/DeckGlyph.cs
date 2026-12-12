using System.Drawing.Drawing2D;

namespace WinDeck.Agent;

internal enum DeckGlyph
{
    None, Grid, Layers, Phone, Pc, Link, Plus, Pencil, Trash, Search,
    Refresh, Folder, Check, Down, Left, Right, Gamepad, Connection, Close, Minimize, Maximize, Restore, Tools,
}

internal static class DeckGlyphPainter
{
    public static void Draw(Graphics graphics, DeckGlyph icon, Rectangle bounds, Color color)
    {
        if (icon == DeckGlyph.None || bounds.Width < 1 || bounds.Height < 1) return;
        var state = graphics.Save();
        graphics.TranslateTransform(bounds.Left, bounds.Top);
        graphics.ScaleTransform(bounds.Width / 24f, bounds.Height / 24f);
        graphics.SmoothingMode = SmoothingMode.AntiAlias;
        using var pen = new Pen(color, 1.6f) { StartCap = LineCap.Round, EndCap = LineCap.Round, LineJoin = LineJoin.Round };
        void Line(float x1, float y1, float x2, float y2) => graphics.DrawLine(pen, x1, y1, x2, y2);
        void Lines(params PointF[] points) => graphics.DrawLines(pen, points);
        void Rect(float x, float y, float width, float height) => graphics.DrawRectangle(pen, x, y, width, height);
        switch (icon)
        {
            case DeckGlyph.Grid:
                foreach (var x in new[] { 3, 14 })
                foreach (var y in new[] { 3, 14 }) Rect(x, y, 7, 7);
                break;
            case DeckGlyph.Layers:
                Lines(new(2, 7), new(12, 2), new(22, 7), new(12, 12), new(2, 7));
                Lines(new(2, 12), new(12, 17), new(22, 12));
                Lines(new(2, 17), new(12, 22), new(22, 17));
                break;
            case DeckGlyph.Phone:
                graphics.DrawRoundedRectangle(pen, new RectangleF(5, 2, 14, 20), new SizeF(2, 2));
                Line(10, 5, 14, 5); Line(11, 19, 13, 19);
                break;
            case DeckGlyph.Pc:
                graphics.DrawRoundedRectangle(pen, new RectangleF(3, 3, 18, 14), new SizeF(2, 2));
                Line(3, 13, 21, 13); Line(12, 17, 12, 21); Line(7, 21, 17, 21);
                break;
            case DeckGlyph.Link:
                graphics.DrawArc(pen, 2, 10, 13, 10, 35, 285);
                graphics.DrawArc(pen, 9, 3, 13, 10, 215, 285);
                Line(8, 16, 16, 8);
                break;
            case DeckGlyph.Tools:
                Line(5, 3, 5, 7); Line(5, 13, 5, 21); Rect(2, 7, 6, 6);
                Line(12, 3, 12, 13); Line(12, 19, 12, 21); Rect(9, 13, 6, 6);
                Line(19, 3, 19, 5); Line(19, 11, 19, 21); Rect(16, 5, 6, 6);
                break;
            case DeckGlyph.Plus:
                Line(12, 4, 12, 20); Line(4, 12, 20, 12);
                break;
            case DeckGlyph.Pencil:
                Lines(new(4, 15), new(16, 3), new(21, 8), new(9, 20), new(3, 21), new(4, 15));
                Line(13, 6, 18, 11);
                break;
            case DeckGlyph.Trash:
                Line(3, 6, 21, 6); Lines(new(5, 6), new(6, 21), new(18, 21), new(19, 6));
                Lines(new(9, 6), new(9, 2), new(15, 2), new(15, 6));
                Line(10, 10, 10, 17); Line(14, 10, 14, 17);
                break;
            case DeckGlyph.Search:
                graphics.DrawEllipse(pen, 3, 3, 13, 13); Line(14, 14, 21, 21);
                break;
            case DeckGlyph.Refresh:
                graphics.DrawArc(pen, 4, 4, 16, 16, 200, 295);
                Lines(new(3, 4), new(3, 10), new(9, 10));
                break;
            case DeckGlyph.Folder:
                Lines(new(3, 7), new(3, 21), new(21, 21), new(21, 6), new(11, 6), new(9, 3), new(3, 3), new(3, 7));
                break;
            case DeckGlyph.Check: Lines(new(4, 12), new(9, 18), new(21, 5)); break;
            case DeckGlyph.Down: Lines(new(5, 9), new(12, 16), new(19, 9)); break;
            case DeckGlyph.Left: Lines(new(10, 5), new(3, 12), new(10, 19)); Line(3, 12, 21, 12); break;
            case DeckGlyph.Right: Lines(new(14, 5), new(21, 12), new(14, 19)); Line(3, 12, 21, 12); break;
            case DeckGlyph.Connection:
                Lines(new(7, 6), new(2, 11), new(7, 16)); Line(2, 11, 21, 11);
                Lines(new(17, 6), new(22, 11), new(17, 16));
                break;
            case DeckGlyph.Gamepad:
                Lines(new(3, 7), new(5, 3), new(19, 3), new(21, 7), new(23, 20), new(18, 20),
                    new(15, 16), new(9, 16), new(6, 20), new(1, 20), new(3, 7));
                Line(5, 9, 11, 9); Line(8, 6, 8, 12);
                graphics.DrawEllipse(pen, 16, 7, 2, 2); graphics.DrawEllipse(pen, 18, 10, 2, 2);
                break;
            case DeckGlyph.Close: Line(6, 6, 18, 18); Line(6, 18, 18, 6); break;
            case DeckGlyph.Minimize: Line(6, 12, 18, 12); break;
            case DeckGlyph.Maximize: Rect(6, 6, 12, 12); break;
            case DeckGlyph.Restore: Rect(5, 8, 11, 11); Lines(new(8, 8), new(8, 4), new(20, 4), new(20, 16), new(16, 16)); break;
        }
        graphics.Restore(state);
    }
}

internal sealed class DeckGlyphView(DeckGlyph glyph) : Control
{
    protected override void OnPaintBackground(PaintEventArgs e)
    {
        // Glyphs sit on the same gradient as their parent card.
        if (Parent is null) { base.OnPaintBackground(e); return; }
        var state = e.Graphics.Save();
        e.Graphics.TranslateTransform(-Left, -Top);
        using Brush fill = Parent is DeckSurface { SurfaceColor: { } color } ? new SolidBrush(color)
            : new LinearGradientBrush(Parent.ClientRectangle,
                Color.FromArgb(27, 39, 50), AgentTheme.SurfaceRaised, 55f);
        e.Graphics.FillRectangle(fill, Bounds);
        e.Graphics.Restore(state);
    }
    protected override void OnPaint(PaintEventArgs e)
        => DeckGlyphPainter.Draw(e.Graphics, glyph, ClientRectangle, ForeColor);
}

internal sealed class DeckBrandMark : Control
{
    public DeckBrandMark() { DoubleBuffered = true; }
    protected override void OnPaint(PaintEventArgs e)
    {
        if (Width < 2 || Height < 2) return;
        e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
        var side = Math.Min(Width, Height);
        var gap = Math.Max(2, side / 12);
        var cell = (side - gap) / 2;
        for (var row = 0; row < 2; row++)
        for (var column = 0; column < 2; column++)
        {
            var bounds = new Rectangle(column * (cell + gap), row * (cell + gap), cell, cell);
            using var fill = new LinearGradientBrush(bounds, Color.FromArgb(21, 190, 250), AgentTheme.Accent, 70f);
            DeckPaint.PaintShape(e.Graphics, bounds, fill, Math.Max(2, side / 10), AgentTheme.AccentHover);
        }
    }
}
