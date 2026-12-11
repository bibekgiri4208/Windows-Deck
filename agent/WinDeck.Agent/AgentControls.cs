using System.Drawing.Drawing2D;

namespace WinDeck.Agent;

internal sealed class DeckActionButton : Button
{
    protected override void OnPaint(PaintEventArgs e)
    {
        if (Enabled)
        {
            base.OnPaint(e);
            return;
        }

        e.Graphics.Clear(BackColor);
        TextRenderer.DrawText(e.Graphics, Text, Font, ClientRectangle, AgentTheme.TextMuted,
            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter |
            TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis);
    }
}

internal sealed class ShortcutLibraryList : ListBox
{
    public ShortcutLibraryList()
    {
        AccessibleName = "Available shortcuts";
        BorderStyle = BorderStyle.None;
        BackColor = AgentTheme.SurfaceRaised;
        ForeColor = AgentTheme.TextPrimary;
        IntegralHeight = false;
        DrawMode = DrawMode.OwnerDrawFixed;
    }

    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        ItemHeight = LogicalToDeviceUnits(32);
    }

    protected override void OnDpiChangedAfterParent(EventArgs e)
    {
        base.OnDpiChangedAfterParent(e);
        ItemHeight = LogicalToDeviceUnits(32);
    }

    protected override void OnDrawItem(DrawItemEventArgs e)
    {
        if (e.Index < 0 || e.Index >= Items.Count || Items[e.Index] is not DeckShortcut shortcut) return;
        var selected = (e.State & DrawItemState.Selected) != 0;
        using var background = new SolidBrush(selected ? AgentTheme.AccentSurface : BackColor);
        e.Graphics.FillRectangle(background, e.Bounds);
        var (glyph, color) = AgentTheme.ShortcutIcon(shortcut);
        var glyphBounds = new Rectangle(e.Bounds.Left + LogicalToDeviceUnits(5), e.Bounds.Top,
            LogicalToDeviceUnits(27), e.Bounds.Height);
        var nameBounds = new Rectangle(glyphBounds.Right + LogicalToDeviceUnits(4), e.Bounds.Top,
            Math.Max(0, e.Bounds.Right - glyphBounds.Right - LogicalToDeviceUnits(10)), e.Bounds.Height);
        const TextFormatFlags flags = TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine |
            TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding;
        TextRenderer.DrawText(e.Graphics, glyph, AgentTheme.BodyStrong, glyphBounds, color, flags | TextFormatFlags.HorizontalCenter);
        TextRenderer.DrawText(e.Graphics, shortcut.Name, Font, nameBounds, ForeColor, flags);
        e.DrawFocusRectangle();
    }
}

internal sealed class GridPreview : Control
{
    internal const string ShortcutDragFormat = "WinDeck.Shortcut";
    private static readonly Color PhoneBackground = Color.FromArgb(11, 13, 18);
    private static readonly Color EmptyTile = Color.FromArgb(19, 22, 28);
    private int _rows = 2;
    private int _columns = 4;
    private int _page;
    private int _selection;
    private IReadOnlyList<DeckShortcut> _shortcuts = [];

    public event Action<int>? SlotSelected;
    public event Action<int>? SlotActivated;
    public event Action<int, string>? ShortcutDropped;

    public GridPreview()
    {
        SetStyle(ControlStyles.Selectable, true);
        DoubleBuffered = true;
        ResizeRedraw = true;
        BackColor = AgentTheme.SurfaceRaised;
        AllowDrop = true;
        TabStop = true;
        AccessibleRole = AccessibleRole.Graphic;
    }

    public void UpdateLayout(int rows, int columns, IReadOnlyList<DeckShortcut> shortcuts, int page, int selection)
    {
        _rows = rows;
        _columns = columns;
        _shortcuts = shortcuts;
        _page = page;
        _selection = selection;
        var selectedName = selection >= 0 && selection < shortcuts.Count ? shortcuts[selection].Name : "Empty slot";
        AccessibleName = $"Phone preview: {rows} rows and {columns} columns. {selectedName}. Use arrow keys to select a tile.";
        Invalidate();
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var graphics = e.Graphics;
        graphics.SmoothingMode = SmoothingMode.AntiAlias;
        var phone = PhoneBounds();
        if (phone.Width <= 0 || phone.Height <= 0) return;
        Fill(graphics, phone, PhoneBackground, 14);
        var bar = new Rectangle(phone.Left + phone.Width / 4, phone.Top + LogicalToDeviceUnits(11),
            phone.Width / 2, LogicalToDeviceUnits(22));
        Fill(graphics, bar, AgentTheme.SurfaceRaised, 8);
        DrawText(graphics, "Productivity", AgentTheme.SmallStrong, bar, AgentTheme.AccentSoft);

        for (var slot = 0; slot < _rows * _columns; slot++)
        {
            var index = _page * _rows * _columns + slot;
            var bounds = SlotBounds(phone, slot);
            if (bounds.Width <= 0 || bounds.Height <= 0) continue;
            var shortcut = index < _shortcuts.Count ? _shortcuts[index] : null;
            var selected = index == _selection;
            Fill(graphics, bounds, selected ? AgentTheme.AccentSurface
                : shortcut is null ? EmptyTile : AgentTheme.SurfaceRaised, 8);
            if (shortcut is null)
            {
                DrawText(graphics, "+", AgentTheme.Title, bounds, AgentTheme.TextMuted);
                continue;
            }

            var labelHeight = LogicalToDeviceUnits(16);
            var label = new Rectangle(bounds.Left + 3, bounds.Bottom - labelHeight - LogicalToDeviceUnits(4),
                bounds.Width - 6, labelHeight);
            var icon = new Rectangle(bounds.Left, bounds.Top + LogicalToDeviceUnits(2), bounds.Width,
                Math.Max(1, label.Top - bounds.Top - LogicalToDeviceUnits(2)));
            var (symbol, color) = AgentTheme.ShortcutIcon(shortcut);
            DrawText(graphics, symbol, AgentTheme.Title, icon, color);
            DrawText(graphics, shortcut.Name, AgentTheme.Small, label, AgentTheme.TextPrimary);
        }
    }

    private void Fill(Graphics graphics, Rectangle bounds, Color color, int radius)
    {
        using var path = new GraphicsPath();
        var pixels = Math.Max(1, Math.Min(LogicalToDeviceUnits(radius), Math.Min(bounds.Width, bounds.Height) / 2));
        path.AddRoundedRectangle(bounds, new Size(pixels, pixels));
        using var brush = new SolidBrush(color);
        graphics.FillPath(brush, path);
    }

    private static void DrawText(Graphics graphics, string text, Font font, Rectangle bounds, Color color)
        => TextRenderer.DrawText(graphics, text, font, bounds, color,
            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis |
            TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);

    private Rectangle PhoneBounds()
    {
        var margin = LogicalToDeviceUnits(12);
        var height = Height - 2 * margin;
        var width = Math.Min(Width - 2 * margin, height * 23 / 10);
        return new Rectangle((Width - width) / 2, margin, width, height);
    }

    private Rectangle SlotBounds(Rectangle phone, int slot)
    {
        var padding = LogicalToDeviceUnits(13);
        var gap = LogicalToDeviceUnits(5);
        var top = phone.Top + LogicalToDeviceUnits(40);
        var width = (phone.Width - 2 * padding - (_columns - 1) * gap) / _columns;
        var height = (phone.Bottom - padding - top - (_rows - 1) * gap) / _rows;
        return new Rectangle(phone.Left + padding + slot % _columns * (width + gap),
            top + slot / _columns * (height + gap), width, height);
    }

    private int FindSlot(Point point)
    {
        var phone = PhoneBounds();
        for (var slot = 0; slot < _rows * _columns; slot++)
        {
            if (SlotBounds(phone, slot).Contains(point)) return _page * _rows * _columns + slot;
        }
        return -1;
    }

    protected override void OnMouseDown(MouseEventArgs e)
    {
        base.OnMouseDown(e);
        if (e.Button != MouseButtons.Left) return;
        var index = FindSlot(e.Location);
        if (index < 0) return;
        Focus();
        SlotActivated?.Invoke(index);
    }

    protected override bool IsInputKey(Keys keyData)
        => keyData is Keys.Left or Keys.Right or Keys.Up or Keys.Down or Keys.Enter || base.IsInputKey(keyData);

    protected override void OnKeyDown(KeyEventArgs e)
    {
        var first = _page * _rows * _columns;
        var last = first + _rows * _columns - 1;
        var selection = Math.Clamp(_selection, first, last);
        if (e.KeyCode == Keys.Enter)
        {
            SlotActivated?.Invoke(selection);
            e.Handled = true;
            return;
        }
        var offset = e.KeyCode switch
        {
            Keys.Left => -1,
            Keys.Right => 1,
            Keys.Up => -_columns,
            Keys.Down => _columns,
            _ => 0,
        };
        if (offset != 0)
        {
            SlotSelected?.Invoke(Math.Clamp(selection + offset, first, last));
            e.Handled = true;
            return;
        }
        base.OnKeyDown(e);
    }

    protected override void OnDragEnter(DragEventArgs e) => OnDragOver(e);

    protected override void OnDragOver(DragEventArgs e)
        => e.Effect = e.Data?.GetDataPresent(ShortcutDragFormat) == true &&
            FindSlot(PointToClient(new Point(e.X, e.Y))) >= 0 ? DragDropEffects.Copy : DragDropEffects.None;

    protected override void OnDragDrop(DragEventArgs e)
    {
        var index = FindSlot(PointToClient(new Point(e.X, e.Y)));
        if (index >= 0 && e.Data?.GetData(ShortcutDragFormat) is string id) ShortcutDropped?.Invoke(index, id);
    }
}

internal sealed class DeckMenuRenderer : ToolStripProfessionalRenderer
{
    public DeckMenuRenderer()
        : base(new DeckMenuColorTable())
    {
        RoundedEdges = false;
    }

    protected override void OnRenderMenuItemBackground(ToolStripItemRenderEventArgs e)
    {
        if (!e.Item.Selected || !e.Item.Enabled) return;

        using var fill = new SolidBrush(AgentTheme.AccentSurface);
        e.Graphics.FillRectangle(fill, 3, 0, e.Item.Width - 6, e.Item.Height);
    }

    protected override void OnRenderItemText(ToolStripItemTextRenderEventArgs e)
    {
        e.TextColor = e.Item.ForeColor;
        base.OnRenderItemText(e);
    }

    protected override void OnRenderSeparator(ToolStripSeparatorRenderEventArgs e)
    {
        var y = e.Item.Height / 2;
        using var pen = new Pen(AgentTheme.Divider);
        e.Graphics.DrawLine(pen, 8, y, e.Item.Width - 8, y);
    }
}

internal sealed class DeckMenuColorTable : ProfessionalColorTable
{
    public DeckMenuColorTable()
    {
        UseSystemColors = false;
    }

    public override Color ToolStripDropDownBackground => AgentTheme.Surface;
    public override Color MenuBorder => AgentTheme.Divider;
}
