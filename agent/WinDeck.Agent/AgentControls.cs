using System.ComponentModel;
using System.Drawing.Drawing2D;

namespace WinDeck.Agent;

/// <summary>Rounded action button with keyboard focus and hover states.</summary>
internal sealed class DeckButton : Button
{
    private bool _hovered;
    private bool _pressed;

    public DeckButton()
    {
        SetStyle(
            ControlStyles.UserPaint
                | ControlStyles.AllPaintingInWmPaint
                | ControlStyles.OptimizedDoubleBuffer
                | ControlStyles.ResizeRedraw
                | ControlStyles.SupportsTransparentBackColor,
            true);

        FlatStyle = FlatStyle.Flat;
        FlatAppearance.BorderSize = 0;
        BackColor = Color.Transparent;
        ForeColor = AgentTheme.TextPrimary;
        Font = AgentTheme.BodyStrong;
        Cursor = Cursors.Hand;
        TabStop = true;
    }

    [Browsable(false)]
    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    public bool Primary { get; init; }

    protected override void OnMouseEnter(EventArgs e)
    {
        _hovered = true;
        Invalidate();
        base.OnMouseEnter(e);
    }

    protected override void OnMouseLeave(EventArgs e)
    {
        _hovered = false;
        _pressed = false;
        Invalidate();
        base.OnMouseLeave(e);
    }

    protected override void OnMouseDown(MouseEventArgs e)
    {
        _pressed = e.Button == MouseButtons.Left;
        Invalidate();
        base.OnMouseDown(e);
    }

    protected override void OnMouseUp(MouseEventArgs e)
    {
        _pressed = false;
        Invalidate();
        base.OnMouseUp(e);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var graphics = e.Graphics;
        graphics.SmoothingMode = SmoothingMode.AntiAlias;

        var bounds = new Rectangle(0, 0, Width - 1, Height - 1);
        if (bounds.Width <= 0 || bounds.Height <= 0)
        {
            return;
        }

        using var path = AgentTheme.Rounded(bounds, LogicalToDeviceUnits(11));
        var top = Primary ? AgentTheme.PrimaryButtonTop : AgentTheme.SurfaceRaised;
        var bottom = Primary ? AgentTheme.AccentDeep : AgentTheme.Surface;
        var border = Primary ? AgentTheme.AccentSoft : AgentTheme.BorderStrong;

        if (_hovered)
        {
            top = AgentTheme.Blend(top, Color.White, 0.1f);
            bottom = AgentTheme.Blend(bottom, Color.White, 0.06f);
        }

        if (_pressed)
        {
            top = AgentTheme.Blend(top, Color.Black, 0.18f);
            bottom = AgentTheme.Blend(bottom, Color.Black, 0.18f);
        }

        using (var fill = new LinearGradientBrush(bounds, top, bottom, 90f))
        {
            graphics.FillPath(fill, path);
        }

        using var pen = Focused && ShowFocusCues
            ? new Pen(AgentTheme.TextPrimary, LogicalToDeviceUnits(2))
            : new Pen(border);
        graphics.DrawPath(pen, path);

        TextRenderer.DrawText(
            graphics,
            Text,
            Font,
            ClientRectangle,
            ForeColor,
            TextFormatFlags.HorizontalCenter
                | TextFormatFlags.VerticalCenter
                | TextFormatFlags.EndEllipsis
                | TextFormatFlags.NoPadding);
    }
}

/// <summary>Blue-accented surface for the pairing code.</summary>
internal sealed class DeckCard : Panel
{
    public DeckCard()
    {
        SetStyle(
            ControlStyles.UserPaint
                | ControlStyles.AllPaintingInWmPaint
                | ControlStyles.OptimizedDoubleBuffer
                | ControlStyles.ResizeRedraw
                | ControlStyles.SupportsTransparentBackColor,
            true);

        BackColor = Color.Transparent;
    }

    protected override void OnPaintBackground(PaintEventArgs e)
    {
        base.OnPaintBackground(e);
        var graphics = e.Graphics;
        graphics.SmoothingMode = SmoothingMode.AntiAlias;

        var bounds = new Rectangle(0, 0, Width - 1, Height - 1);
        if (bounds.Width <= 0 || bounds.Height <= 0)
        {
            return;
        }

        using var path = AgentTheme.Rounded(bounds, LogicalToDeviceUnits(20));
        using (var fill = new LinearGradientBrush(
            bounds, Color.FromArgb(27, 40, 60), Color.FromArgb(17, 22, 30), 45f))
        {
            graphics.FillPath(fill, path);
        }

        using var pen = new Pen(Color.FromArgb(72, 120, 214));
        graphics.DrawPath(pen, path);
    }
}

/// <summary>Win Deck logo mark: a blue rounded tile holding four deck keys.</summary>
internal sealed class DeckLogo : Control
{
    public DeckLogo()
    {
        SetStyle(
            ControlStyles.UserPaint
                | ControlStyles.AllPaintingInWmPaint
                | ControlStyles.OptimizedDoubleBuffer
                | ControlStyles.ResizeRedraw
                | ControlStyles.SupportsTransparentBackColor,
            true);

        BackColor = Color.Transparent;
        Size = new Size(44, 44);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var graphics = e.Graphics;
        graphics.SmoothingMode = SmoothingMode.AntiAlias;

        var bounds = new Rectangle(0, 1, Width - 1, Height - 3);
        using var path = AgentTheme.Rounded(bounds, LogicalToDeviceUnits(12));
        using (var fill = new LinearGradientBrush(
            bounds,
            AgentTheme.Blend(AgentTheme.Accent, Color.White, 0.12f),
            AgentTheme.AccentDeep,
            45f))
        {
            graphics.FillPath(fill, path);
        }

        using (var border = new Pen(Color.FromArgb(120, 170, 255)))
        {
            graphics.DrawPath(border, path);
        }

        var inset = Width * 0.26f;
        var gap = Width * 0.1f;
        var tile = (Width - inset * 2 - gap) / 2f;
        var left = inset;
        var top = (Height - (tile * 2 + gap)) / 2f;

        using var keyBrush = new SolidBrush(Color.FromArgb(238, 245, 255));
        for (var row = 0; row < 2; row++)
        {
            for (var column = 0; column < 2; column++)
            {
                var rect = new RectangleF(
                    left + column * (tile + gap),
                    top + row * (tile + gap),
                    tile,
                    tile);
                using var keyPath = AgentTheme.Rounded(
                    Rectangle.Round(rect),
                    Math.Max(2, (int)(tile * 0.28f)));
                graphics.FillPath(keyBrush, keyPath);
            }
        }
    }
}

/// <summary>Pill with a status dot, used for the agent listening state.</summary>
internal sealed class StatusPill : Control
{
    public StatusPill()
    {
        SetStyle(
            ControlStyles.UserPaint
                | ControlStyles.AllPaintingInWmPaint
                | ControlStyles.OptimizedDoubleBuffer
                | ControlStyles.ResizeRedraw
                | ControlStyles.SupportsTransparentBackColor,
            true);

        BackColor = Color.Transparent;
        ForeColor = AgentTheme.TextSecondary;
        Font = AgentTheme.SmallStrong;
        Size = new Size(126, 28);
    }

    [Browsable(false)]
    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    public Color DotColor { get; set; } = AgentTheme.Green;

    protected override void OnPaint(PaintEventArgs e)
    {
        var graphics = e.Graphics;
        graphics.SmoothingMode = SmoothingMode.AntiAlias;

        var bounds = new Rectangle(0, 0, Width - 1, Height - 1);
        using var path = AgentTheme.Rounded(bounds, Height / 2);

        using (var fill = new SolidBrush(Color.FromArgb(30, DotColor)))
        {
            graphics.FillPath(fill, path);
        }

        using (var border = new Pen(Color.FromArgb(80, DotColor)))
        {
            graphics.DrawPath(border, path);
        }

        var dot = LogicalToDeviceUnits(7);
        var left = LogicalToDeviceUnits(12);
        var dotRect = new RectangleF(
            left,
            (Height - dot) / 2f,
            dot,
            dot);
        using (var dotBrush = new SolidBrush(DotColor))
        {
            graphics.FillEllipse(dotBrush, dotRect);
        }

        var textStart = LogicalToDeviceUnits(24);
        var textRect = new Rectangle(textStart, 0, Width - textStart, Height);
        TextRenderer.DrawText(
            graphics,
            Text,
            Font,
            textRect,
            AgentTheme.Blend(DotColor, Color.White, 0.35f),
            TextFormatFlags.Left
                | TextFormatFlags.VerticalCenter
                | TextFormatFlags.EndEllipsis
                | TextFormatFlags.NoPadding);
    }
}

/// <summary>Close button for the pairing window header.</summary>
internal sealed class DeckIconButton : Button
{
    private bool _hovered;

    public DeckIconButton()
    {
        SetStyle(
            ControlStyles.UserPaint
                | ControlStyles.AllPaintingInWmPaint
                | ControlStyles.OptimizedDoubleBuffer
                | ControlStyles.ResizeRedraw
                | ControlStyles.SupportsTransparentBackColor,
            true);

        FlatStyle = FlatStyle.Flat;
        FlatAppearance.BorderSize = 0;
        BackColor = Color.Transparent;
        Cursor = Cursors.Hand;
        TabStop = false;
        Size = new Size(32, 32);
    }

    protected override void OnMouseEnter(EventArgs e)
    {
        _hovered = true;
        Invalidate();
        base.OnMouseEnter(e);
    }

    protected override void OnMouseLeave(EventArgs e)
    {
        _hovered = false;
        Invalidate();
        base.OnMouseLeave(e);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var graphics = e.Graphics;
        graphics.SmoothingMode = SmoothingMode.AntiAlias;

        var bounds = new Rectangle(0, 0, Width - 1, Height - 1);
        if (_hovered)
        {
            using var path = AgentTheme.Rounded(bounds, LogicalToDeviceUnits(9));
            using var fill = new SolidBrush(Color.FromArgb(52, AgentTheme.Red));
            graphics.FillPath(fill, path);
        }

        var color = _hovered
            ? Color.FromArgb(255, 190, 190)
            : AgentTheme.TextMuted;
        using var pen = new Pen(color, 1.6f);

        var inset = Width * 0.33f;
        graphics.DrawLine(
            pen,
            inset,
            inset,
            Width - inset,
            Height - inset);
        graphics.DrawLine(
            pen,
            Width - inset,
            inset,
            inset,
            Height - inset);
    }
}

/// <summary>Dark renderer so the tray context menu matches the app theme.</summary>
internal sealed class DeckMenuRenderer : ToolStripProfessionalRenderer
{
    public DeckMenuRenderer()
        : base(new DeckMenuColorTable())
    {
        RoundedEdges = false;
    }

    protected override void OnRenderToolStripBackground(ToolStripRenderEventArgs e)
    {
        using var brush = new SolidBrush(AgentTheme.Surface);
        e.Graphics.FillRectangle(brush, e.AffectedBounds);
    }

    protected override void OnRenderMenuItemBackground(ToolStripItemRenderEventArgs e)
    {
        if (!e.Item.Selected || !e.Item.Enabled)
        {
            return;
        }

        var graphics = e.Graphics;
        graphics.SmoothingMode = SmoothingMode.AntiAlias;

        var bounds = new Rectangle(4, 2, e.Item.Width - 8, e.Item.Height - 4);
        using var path = AgentTheme.Rounded(bounds, 8);
        using var fill = new SolidBrush(Color.FromArgb(36, 66, 116));
        graphics.FillPath(fill, path);
    }

    protected override void OnRenderItemText(ToolStripItemTextRenderEventArgs e)
    {
        e.TextColor = e.Item.ForeColor;
        base.OnRenderItemText(e);
    }

    protected override void OnRenderSeparator(ToolStripSeparatorRenderEventArgs e)
    {
        var y = e.Item.Height / 2;
        using var pen = new Pen(AgentTheme.Border);
        e.Graphics.DrawLine(pen, 10, y, e.Item.Width - 10, y);
    }
}

internal sealed class DeckMenuColorTable : ProfessionalColorTable
{
    public override Color ToolStripDropDownBackground => AgentTheme.Surface;

    public override Color ImageMarginGradientBegin => AgentTheme.Surface;

    public override Color ImageMarginGradientMiddle => AgentTheme.Surface;

    public override Color ImageMarginGradientEnd => AgentTheme.Surface;

    public override Color MenuBorder => AgentTheme.BorderStrong;

    public override Color MenuItemBorder => AgentTheme.Accent;

    public override Color MenuItemSelected => Color.FromArgb(36, 66, 116);

    public override Color MenuItemSelectedGradientBegin => Color.FromArgb(36, 66, 116);

    public override Color MenuItemSelectedGradientEnd => Color.FromArgb(36, 66, 116);

    public override Color SeparatorDark => AgentTheme.Border;

    public override Color SeparatorLight => AgentTheme.Border;
}
