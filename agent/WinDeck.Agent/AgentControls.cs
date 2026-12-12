using System.Drawing.Drawing2D;

namespace WinDeck.Agent;

internal sealed class DeckActionButton : Button
{
    private readonly DeckButtonInput _input;
    [System.ComponentModel.DefaultValue(DeckGlyph.None)]
    public DeckGlyph Glyph { get; set; }
    [System.ComponentModel.DefaultValue(DeckGlyph.None)]
    public DeckGlyph TrailingGlyph { get; set; }

    public DeckActionButton()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint, true);
        DoubleBuffered = true;
        ResizeRedraw = true;
        _input = new DeckButtonInput(this);
    }

    protected override void OnPaintBackground(PaintEventArgs e) { }
    protected override void OnPaint(PaintEventArgs e) => DeckPaint.Button(e.Graphics, this, _input, ShowFocusCues);
}

internal sealed class DeckChoiceButton : RadioButton
{
    private readonly DeckButtonInput _input;
    [System.ComponentModel.DefaultValue(DeckGlyph.None)]
    public DeckGlyph Glyph { get; set; }
    [System.ComponentModel.DefaultValue(false)]
    public bool LibraryTab { get; set; }

    internal Rectangle LibraryIconBounds => new(
        (Width - LogicalToDeviceUnits(20)) / 2, LogicalToDeviceUnits(8),
        LogicalToDeviceUnits(20), LogicalToDeviceUnits(20));
    internal Rectangle LibraryTextBounds => Rectangle.FromLTRB(
        LogicalToDeviceUnits(6), LogicalToDeviceUnits(32),
        Width - LogicalToDeviceUnits(6), Height - LogicalToDeviceUnits(6));

    public DeckChoiceButton()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint, true);
        DoubleBuffered = true;
        ResizeRedraw = true;
        _input = new DeckButtonInput(this);
    }

    protected override void OnPaintBackground(PaintEventArgs e) { }
    protected override void OnPaint(PaintEventArgs e)
    {
        if (LibraryTab) DeckPaint.LibraryTab(e.Graphics, this, _input, ShowFocusCues);
        else DeckPaint.Button(e.Graphics, this, _input, ShowFocusCues);
    }
}

internal sealed class DeckButtonInput
{
    public bool Hovered { get; private set; }
    public bool Pressed { get; private set; }
    public bool FocusedByMouse { get; private set; }
    internal DeckAnimation Hover { get; }
    internal DeckAnimation Press { get; }
    internal DeckAnimation Selection { get; }

    public DeckButtonInput(ButtonBase button)
    {
        Hover = new DeckAnimation(button, _ => button.Invalidate());
        Press = new DeckAnimation(button, _ => button.Invalidate());
        Selection = new DeckAnimation(button, _ => button.Invalidate());
        if (button is RadioButton radio)
        {
            Selection.To(radio.Checked ? 1 : 0, animate: false);
            radio.CheckedChanged += (_, _) => Selection.To(radio.Checked ? 1 : 0);
        }
        button.MouseEnter += (_, _) =>
        {
            Hovered = true;
            Hover.To(button.Enabled ? 1 : 0, 120);
            button.Invalidate();
        };
        button.MouseLeave += (_, _) =>
        {
            Hovered = false;
            Hover.To(0, 180);
            button.Invalidate();
        };
        button.MouseDown += (_, e) =>
        {
            if (e.Button != MouseButtons.Left) return;
            Pressed = true;
            Press.To(1, 65);
            FocusedByMouse = true;
            button.Invalidate();
        };
        button.MouseUp += (_, _) => ClearPress();
        button.MouseCaptureChanged += (_, _) => ClearPress();
        button.GotFocus += (_, _) => button.Invalidate();
        button.ChangeUICues += (_, _) => button.Invalidate();
        button.LostFocus += (_, _) => ResetFocus();
        button.KeyDown += (_, _) => ResetFocus();
        button.EnabledChanged += (_, _) =>
        {
            if (!button.Enabled) ResetInteraction();
        };
        button.VisibleChanged += (_, _) =>
        {
            if (!button.Visible) ResetInteraction();
            if (button is RadioButton choice)
                Selection.To(choice.Checked ? 1 : 0, animate: false);
        };

        void ClearPress()
        {
            Pressed = false;
            Press.To(0, 120);
            button.Invalidate();
        }

        void ResetInteraction()
        {
            Hovered = Pressed = FocusedByMouse = false;
            Hover.To(0, animate: false);
            Press.To(0, animate: false);
        }

        void ResetFocus()
        {
            FocusedByMouse = false;
            button.Invalidate();
        }
    }
}

internal sealed class DeckSurface : Panel
{
    internal Color? SurfaceColor;
    public DeckSurface()
    {
        DoubleBuffered = true;
        ResizeRedraw = true;
        BackColor = Color.Transparent;
    }

    protected override void OnPaintBackground(PaintEventArgs e)
    {
        base.OnPaintBackground(e);
        if (Width < 2 || Height < 2) return;
        e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
        using Brush fill = SurfaceColor is { } color ? new SolidBrush(color)
            : new LinearGradientBrush(ClientRectangle, Color.FromArgb(27, 39, 50), AgentTheme.SurfaceRaised, 55f);
        DeckPaint.PaintShape(e.Graphics, ClientRectangle, fill, LogicalToDeviceUnits(14), AgentTheme.Divider);
    }
}

internal static class DeckPaint
{
    internal static Color Mix(Color from, Color to, double progress)
    {
        var t = Math.Clamp(progress, 0, 1);
        return Color.FromArgb(
            (int)Math.Round(from.A + (to.A - from.A) * t),
            (int)Math.Round(from.R + (to.R - from.R) * t),
            (int)Math.Round(from.G + (to.G - from.G) * t),
            (int)Math.Round(from.B + (to.B - from.B) * t));
    }

    public static void LibraryTab(Graphics graphics, DeckChoiceButton button, DeckButtonInput input, bool showFocusCues)
    {
        if (button.Width < 2 || button.Height < 2) return;
        graphics.Clear(AgentTheme.Background);
        graphics.SmoothingMode = SmoothingMode.AntiAlias;
        var selection = input.Selection.Value;
        var hover = button.Enabled ? input.Hover.Value : 0;
        var press = button.Enabled ? input.Press.Value : 0;
        var active = Math.Max(selection, hover);
        var bounds = button.ClientRectangle;
        var radius = button.LogicalToDeviceUnits(10);
        if (active > 0.001)
        {
            var color = Mix(AgentTheme.SurfaceHover, AgentTheme.AccentSurface, selection);
            color = Mix(AgentTheme.Background, color, active);
            color = Mix(color, AgentTheme.AccentPressed, press);
            using var fill = new LinearGradientBrush(bounds, ControlPaint.Light(color, 0.06f), color, 90f);
            PaintShape(graphics, bounds, fill, radius,
                Mix(AgentTheme.Background, Mix(AgentTheme.Divider, AgentTheme.AccentHover, selection), active));
        }
        var tint = !button.Enabled ? AgentTheme.TextMuted
            : Mix(Mix(AgentTheme.TextSecondary, AgentTheme.TextPrimary, hover), AgentTheme.AccentSoft, selection);
        DeckGlyphPainter.Draw(graphics, button.Glyph, button.LibraryIconBounds, tint);
        TextRenderer.DrawText(graphics, button.Text, button.Font, button.LibraryTextBounds,
            !button.Enabled ? AgentTheme.TextMuted : Mix(tint, AgentTheme.TextPrimary, selection),
            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter |
            TextFormatFlags.WordBreak | TextFormatFlags.NoPadding |
            TextFormatFlags.NoPrefix | TextFormatFlags.PreserveGraphicsClipping);
        if (selection > 0.001)
        {
            // A persistent marker distinguishes selection without relying on
            // a large solid-blue fill or color alone.
            var markerWidth = button.LogicalToDeviceUnits(22);
            Fill(graphics, new Rectangle((button.Width - markerWidth) / 2,
                button.Height - button.LogicalToDeviceUnits(4), markerWidth,
                button.LogicalToDeviceUnits(2)), Color.FromArgb((int)(255 * selection), tint), button.LogicalToDeviceUnits(1));
        }
        if (button.Enabled && button.Focused && showFocusCues && !input.FocusedByMouse)
            FocusRing(graphics, button, radius);
    }

    public static void Fill(Graphics graphics, Rectangle bounds, Color color, int radius)
    {
        if (bounds.Width <= 0 || bounds.Height <= 0) return;
        using var brush = new SolidBrush(color);
        Fill(graphics, bounds, brush, radius);
    }

    public static void Fill(Graphics graphics, Rectangle bounds, Brush brush, int radius)
    {
        if (bounds.Width <= 0 || bounds.Height <= 0) return;
        using var path = Rounded(bounds, radius);
        graphics.FillPath(brush, path);
    }

    private static GraphicsPath Rounded(RectangleF bounds, float radius)
    {
        var path = new GraphicsPath();
        var corner = Math.Min(radius, Math.Min(bounds.Width, bounds.Height) / 2);
        path.AddRoundedRectangle(bounds, new SizeF(corner, corner));
        return path;
    }

    private static void FocusRing(Graphics graphics, ButtonBase button, int radius)
    {
        // A dotted one-pixel GDI+ stroke looks like jagged hover pixels. Keep a
        // continuous, DPI-scaled keyboard cue without repainting the fill.
        var stroke = 1.5f * button.DeviceDpi / 96f;
        var inset = button.LogicalToDeviceUnits(3) + stroke / 2;
        var bounds = RectangleF.Inflate(button.ClientRectangle, -inset, -inset);
        if (bounds.Width <= 0 || bounds.Height <= 0) return;
        var state = graphics.Save();
        graphics.SmoothingMode = SmoothingMode.AntiAlias;
        using var pen = new Pen(AgentTheme.AccentSoft, stroke) { LineJoin = LineJoin.Round };
        using var path = Rounded(bounds, Math.Max(1, radius - inset));
        graphics.DrawPath(pen, path);
        graphics.Restore(state);
    }

    public static void PaintShape(Graphics graphics, Rectangle bounds, Brush fill, int radius, Color border)
    {
        if (bounds.Width < 2 || bounds.Height < 2) return;
        var inside = RectangleF.Inflate(bounds, -0.5f, -0.5f);
        using var path = Rounded(inside, radius);
        using var pen = new Pen(border);
        graphics.FillPath(fill, path);
        graphics.DrawPath(pen, path);
    }

    public static void Button(Graphics graphics, ButtonBase button, DeckButtonInput input, bool showFocusCues)
    {
        if (button.Width < 2 || button.Height < 2) return;
        ButtonBackground(graphics, button);
        graphics.SmoothingMode = SmoothingMode.AntiAlias;
        var selected = button is RadioButton { Checked: true };
        var navigation = button is DeckChoiceButton && button.TextAlign == ContentAlignment.MiddleLeft;
        var primary = button.BackColor == AgentTheme.Accent || selected && !navigation;
        var selection = input.Selection.Value;
        var color = Mix(button.BackColor,
            navigation ? button.FlatAppearance.CheckedBackColor : AgentTheme.Accent, selection);
        var hoverColor = Mix(button.FlatAppearance.MouseOverBackColor, color, selection);
        color = Mix(color, hoverColor, button.Enabled ? input.Hover.Value : 0);
        color = Mix(color, button.FlatAppearance.MouseDownBackColor, button.Enabled ? input.Press.Value : 0);

        var bounds = button.ClientRectangle;
        var radius = button.LogicalToDeviceUnits(9);
        var top = primary ? AgentTheme.AccentHover : ControlPaint.Light(color, 0.06f);
        using var fill = new LinearGradientBrush(bounds, top, color, 90f);
        if (navigation && selection < 0.001 && input.Hover.Value < 0.001)
            Fill(graphics, bounds, fill, radius);
        else
            PaintShape(graphics, bounds, fill, radius,
                primary ? AgentTheme.AccentHover : navigation
                    ? Mix(AgentTheme.Background, AgentTheme.AccentSurface, Math.Max(selection, input.Hover.Value))
                    : AgentTheme.Divider);
        if (!button.Enabled)
        {
            using var muted = new SolidBrush(Color.FromArgb(65, AgentTheme.Background));
            Fill(graphics, bounds, muted, radius);
        }
        if (selection > 0.001 && navigation)
        {
            Fill(graphics, new Rectangle(button.LogicalToDeviceUnits(3), button.LogicalToDeviceUnits(12),
                button.LogicalToDeviceUnits(3), bounds.Height - button.LogicalToDeviceUnits(24)),
                Color.FromArgb((int)(255 * selection), AgentTheme.AccentSoft), button.LogicalToDeviceUnits(2));
        }
        if (button.Enabled && button.Focused && showFocusCues && !input.FocusedByMouse)
            FocusRing(graphics, button, radius);
        var textBounds = Rectangle.FromLTRB(
            bounds.Left + button.Padding.Left + 3,
            bounds.Top,
            bounds.Right - button.Padding.Right - 3,
            bounds.Bottom);
        var glyph = button switch
        {
            DeckChoiceButton choice => choice.Glyph,
            DeckActionButton action => action.Glyph,
            _ => DeckGlyph.None,
        };
        var trailing = button is DeckActionButton actionButton ? actionButton.TrailingGlyph : DeckGlyph.None;
        var tint = !button.Enabled ? AgentTheme.TextMuted : primary ? Color.White : button.ForeColor;
        var iconSide = button.LogicalToDeviceUnits(18);
        var iconGap = button.LogicalToDeviceUnits(9);
        if (trailing != DeckGlyph.None)
        {
            var icon = new Rectangle(bounds.Right - button.LogicalToDeviceUnits(14) - iconSide,
                (bounds.Height - iconSide) / 2, iconSide, iconSide);
            DeckGlyphPainter.Draw(graphics, trailing, icon, tint);
            textBounds.Width = Math.Max(0, icon.Left - iconGap - textBounds.Left);
        }
        if (glyph != DeckGlyph.None)
        {
            var left = button.LogicalToDeviceUnits(navigation ? 18 : 14);
            if (button.TextAlign != ContentAlignment.MiddleLeft && trailing == DeckGlyph.None)
            {
                var textWidth = string.IsNullOrEmpty(button.Text) ? 0 : TextRenderer.MeasureText(graphics,
                    button.Text, button.Font, Size.Empty, TextFormatFlags.NoPadding | TextFormatFlags.SingleLine).Width;
                left = Math.Max(button.LogicalToDeviceUnits(8), (bounds.Width - textWidth - iconSide - iconGap) / 2);
            }
            DeckGlyphPainter.Draw(graphics, glyph,
                new Rectangle(left, (bounds.Height - iconSide) / 2, iconSide, iconSide), tint);
            textBounds.X = left + iconSide + iconGap;
            textBounds.Width = Math.Max(0, (trailing == DeckGlyph.None ? bounds.Right - button.LogicalToDeviceUnits(8)
                : bounds.Right - button.LogicalToDeviceUnits(14) - iconSide - iconGap) - textBounds.X);
        }
        var alignment = button.TextAlign == ContentAlignment.MiddleLeft || glyph != DeckGlyph.None && trailing == DeckGlyph.None
            ? TextFormatFlags.Left
            : TextFormatFlags.HorizontalCenter;
        var flags = alignment | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine |
            TextFormatFlags.EndEllipsis | TextFormatFlags.NoPadding;
        flags |= TextFormatFlags.PreserveGraphicsClipping;
        if (!button.UseMnemonic) flags |= TextFormatFlags.NoPrefix;
        TextRenderer.DrawText(graphics, button.Text, button.Font, textBounds,
            tint, flags);
    }

    private static void ButtonBackground(Graphics graphics, ButtonBase button)
    {
        var color = AgentTheme.Surface;
        for (var parent = button.Parent; parent is not null; parent = parent.Parent)
        {
            if (parent is DeckSurface surface)
            {
                color = surface.SurfaceColor ?? AgentTheme.SurfaceRaised;
                break;
            }
            if (parent.BackColor.A == 255)
            {
                color = parent.BackColor;
                break;
            }
        }
        using var background = new SolidBrush(color);
        graphics.FillRectangle(background, button.ClientRectangle);
    }
}

internal sealed class ShortcutIconPainter
{
    private readonly Control _owner;
    // Moving a tile changes its Slot, not its artwork. Avoid allocating a new
    // bitmap for every position it visits while the editor is open.
    private readonly Dictionary<(string Id, string Target, string Icon, string Name), Bitmap?> _images = new();

    public ShortcutIconPainter(Control owner)
    {
        _owner = owner;
        owner.Disposed += (_, _) =>
        {
            foreach (var image in _images.Values) image?.Dispose();
            _images.Clear();
        };
    }

    public void Draw(Graphics graphics, DeckShortcut shortcut, Rectangle bounds, Font font)
    {
        var key = (shortcut.Id, shortcut.Target, shortcut.Icon, shortcut.Name);
        if (!_images.TryGetValue(key, out var image))
        {
            _images.Add(key, null);
            _ = LoadAsync(shortcut, key);
            image = _images[key];
        }

        if (image is not null)
        {
            var state = graphics.Save();
            graphics.InterpolationMode = InterpolationMode.HighQualityBicubic;
            graphics.DrawImage(image, bounds);
            graphics.Restore(state);
            return;
        }

        var (glyph, color) = AgentTheme.ShortcutIcon(shortcut);
        TextRenderer.DrawText(graphics, glyph, font, bounds, color,
            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter |
            TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);
    }

    private async Task LoadAsync(DeckShortcut shortcut, (string Id, string Target, string Icon, string Name) key)
    {
        var png = await ShortcutIcons.GetAsync(shortcut);
        if (_owner.IsDisposed || png is null) return;
        using var stream = new MemoryStream(png);
        using var source = Image.FromStream(stream);
        _images[key] = new Bitmap(source);
        _owner.Invalidate();
    }
}

internal sealed class ShortcutLibraryList : ListBox
{
    private readonly ShortcutIconPainter _icons;
    private bool _selectingByMouse;

    public ShortcutLibraryList()
    {
        _icons = new ShortcutIconPainter(this);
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
        ItemHeight = LogicalToDeviceUnits(29);
        FitContent();
    }

    protected override void OnDpiChangedAfterParent(EventArgs e)
    {
        base.OnDpiChangedAfterParent(e);
        ItemHeight = LogicalToDeviceUnits(29);
        FitContent();
    }

    internal void FitContent()
    {
        // Keep the native accessible/keyboard/drag behavior, but let a buffered
        // viewport move the list by pixels instead of ListBox's whole-row jumps.
        Height = Math.Max(1, Items.Count * ItemHeight);
    }

    protected override void OnSelectedIndexChanged(EventArgs e)
    {
        base.OnSelectedIndexChanged(e);
        if (!_selectingByMouse && SelectedIndex >= 0 && Parent is DeckPageViewport viewport)
            viewport.Reveal(SelectedIndex * ItemHeight, (SelectedIndex + 1) * ItemHeight);
    }

    protected override void OnMouseWheel(MouseEventArgs e)
    {
        if (Parent is DeckPageViewport viewport && viewport.Wheel(e.Delta, (ModifierKeys & Keys.Shift) != 0))
        {
            if (e is HandledMouseEventArgs handled) handled.Handled = true;
            return;
        }
        base.OnMouseWheel(e);
    }

    protected override void OnMouseDown(MouseEventArgs e)
    {
        // Freeze the visible row under the pointer before selection/dragging.
        if (Parent is DeckPageViewport viewport) viewport.StopScrolling();
        _selectingByMouse = true;
        try { base.OnMouseDown(e); }
        finally { _selectingByMouse = false; }
    }

    protected override void OnDrawItem(DrawItemEventArgs e)
    {
        if (e.Index < 0 || e.Index >= Items.Count || Items[e.Index] is not DeckShortcut shortcut) return;
        var selected = (e.State & DrawItemState.Selected) != 0;
        using var background = new SolidBrush(selected ? AgentTheme.AccentSurface : BackColor);
        e.Graphics.FillRectangle(background, e.Bounds);
        var iconSize = LogicalToDeviceUnits(22);
        var iconBounds = new Rectangle(e.Bounds.Left + LogicalToDeviceUnits(7),
            e.Bounds.Top + (e.Bounds.Height - iconSize) / 2, iconSize, iconSize);
        var nameLeft = iconBounds.Right + LogicalToDeviceUnits(7);
        var nameBounds = new Rectangle(nameLeft, e.Bounds.Top,
            Math.Max(0, e.Bounds.Right - nameLeft - LogicalToDeviceUnits(6)), e.Bounds.Height);
        const TextFormatFlags flags = TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine |
            TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding;
        _icons.Draw(e.Graphics, shortcut, iconBounds, AgentTheme.BodyStrong);
        TextRenderer.DrawText(e.Graphics, shortcut.Name, Font, nameBounds, ForeColor, flags);
        e.DrawFocusRectangle();
    }
}

internal sealed class GridPreview : Control
{
    internal const string ShortcutDragFormat = "WinDeck.Shortcut";
    internal const string TileDragFormat = "WinDeck.GridTile";
    private sealed record TileDrag(Guid Owner, string Id, int Slot);
    private readonly Guid _dragOwner = Guid.NewGuid();
    private Point? _dragStart;
    private int _pressedSlot = -1;
    private int _dragSource = -1;
    private bool _dragging;
    internal bool CanReorder;
    internal Func<string, bool>? AcceptShortcut;
    private static readonly Color PhoneBackground = Color.Black;
    private static readonly Color TileBorder = Color.FromArgb(38, 49, 61);
    private static readonly Color TileTop = Color.FromArgb(29, 40, 51);
    private static readonly Color TileBottom = Color.FromArgb(15, 23, 31);
    private static readonly Color SelectedBorder = Color.FromArgb(47, 139, 255);
    private int _rows = 2;
    private int _columns = 4;
    private int _page;
    private int _selection;
    private int _hoverSlot = -1;
    private int _dropSlot = -1;
    private IReadOnlyList<DeckShortcut> _shortcuts = [];
    private readonly ShortcutIconPainter _icons;
    private readonly Dictionary<int, DeckAnimation> _highlights = [];

    public event Action<int>? SlotSelected;
    public event Action<int>? SlotActivated;
    public event Action<int, string>? ShortcutDropped;
    public event Action<string, int>? ShortcutMoved;

    public GridPreview()
    {
        _icons = new ShortcutIconPainter(this);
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
        if (_rows != rows || _columns != columns || _page != page)
        {
            foreach (var animation in _highlights.Values) animation.Dispose();
            _highlights.Clear();
        }
        _rows = rows;
        _columns = columns;
        _shortcuts = shortcuts;
        _page = page;
        _selection = selection;
        _hoverSlot = -1;
        _dropSlot = -1;
        var selectedName = DeckSlots.At(shortcuts, selection)?.Name ?? "Empty slot";
        AccessibleName = $"Phone preview: {rows} rows and {columns} columns. {selectedName}. Drag tiles to move them, or use arrow keys to select a tile.";
        UpdateHighlights();
        Invalidate();
    }

    private void UpdateHighlights()
    {
        for (var slot = 0; slot < _rows * _columns; slot++)
        {
            var index = _page * _rows * _columns + slot;
            var target = index == _selection || index == _dropSlot ? 1d : index == _hoverSlot ? 0.4 : 0;
            if (!_highlights.TryGetValue(index, out var animation))
            {
                if (target == 0) continue;
                _highlights[index] = animation = new DeckAnimation(this, _ => Invalidate());
            }
            animation.To(target, 140);
        }
    }

    protected override void OnVisibleChanged(EventArgs e)
    {
        base.OnVisibleChanged(e);
        if (Visible) return;
        _hoverSlot = _dropSlot = -1;
        foreach (var (slot, animation) in _highlights)
            animation.To(slot == _selection ? 1 : 0, animate: false);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var graphics = e.Graphics;
        graphics.SmoothingMode = SmoothingMode.AntiAlias;
        var phone = PhoneBounds();
        if (phone.Width < 120 || phone.Height < 50) return;
        var screen = Rectangle.Inflate(phone, -Scale(phone, 6), -Scale(phone, 6));
        var shadow = phone;
        shadow.Offset(0, Scale(phone, 7));
        DeckPaint.Fill(graphics, shadow, Color.FromArgb(44, Color.Black), Scale(phone, 23));
        using var frame = new LinearGradientBrush(phone, Color.FromArgb(32, 44, 57), Color.FromArgb(17, 25, 34), 90f);
        DeckPaint.PaintShape(graphics, phone, frame, Scale(phone, 23), Color.FromArgb(67, 82, 99));
        DeckPaint.Fill(graphics, screen, PhoneBackground, Scale(phone, 17));
        if (Focused && ShowFocusCues)
            ControlPaint.DrawFocusRectangle(graphics, Rectangle.Inflate(phone, 2, 2),
                AgentTheme.AccentSoft, BackColor);
        DrawToolbar(graphics, phone, screen);

        using var labelFont = new Font("Segoe UI", Scale(phone, 10), FontStyle.Regular, GraphicsUnit.Pixel);
        using var iconFont = new Font("Segoe UI Semibold", Scale(phone, 16), FontStyle.Regular, GraphicsUnit.Pixel);
        var pageSize = _rows * _columns;
        if (DeckSlots.Extent(_shortcuts) > pageSize)
        {
            var pager = new Rectangle(screen.Left, phone.Bottom - Scale(phone, 18), screen.Width, Scale(phone, 11));
            var pageCount = (DeckSlots.Extent(_shortcuts) + pageSize - 1) / pageSize;
            DrawText(graphics, $"‹   {_page + 1} / {pageCount}   ›", labelFont, pager, AgentTheme.TextSecondary);
        }
        for (var slot = 0; slot < _rows * _columns; slot++)
        {
            var index = _page * _rows * _columns + slot;
            var bounds = SlotBounds(phone, slot);
            if (bounds.Width <= 0 || bounds.Height <= 0) continue;
            var shortcut = DeckSlots.At(_shortcuts, index);
            var highlight = _highlights.GetValueOrDefault(index)?.Value ?? 0;
            var radius = Scale(phone, 12);
            var border = DeckPaint.Mix(TileBorder, SelectedBorder, highlight);
            var face = Rectangle.Inflate(bounds, -1, -1);
            if (shortcut is null)
            {
                using var empty = new SolidBrush(DeckPaint.Mix(Color.FromArgb(16, 18, 21), AgentTheme.AccentSurface, highlight));
                DeckPaint.PaintShape(graphics, bounds, empty, radius, border);
                DrawText(graphics, "+", iconFont, face, DeckPaint.Mix(Color.FromArgb(95, 105, 119), AgentTheme.AccentSoft, highlight));
                continue;
            }

            using var fill = new LinearGradientBrush(bounds, DeckPaint.Mix(TileTop, Color.FromArgb(24, 41, 68), highlight),
                DeckPaint.Mix(TileBottom, Color.FromArgb(16, 22, 30), highlight), 75f);
            DeckPaint.PaintShape(graphics, bounds, fill, radius, border);
            var inset = Math.Max(1, face.Height / 20);
            var gap = Math.Max(1, face.Height / 40);
            var labelHeight = Scale(phone, 13);
            var dotSize = Math.Max(1, (int)Math.Round(face.Height * 0.06));
            var bottomInset = Math.Max(1, face.Height / 44);
            var dotTop = face.Bottom - bottomInset - dotSize;
            var label = new Rectangle(face.Left + inset, dotTop - gap - labelHeight,
                Math.Max(1, face.Width - 2 * inset), labelHeight);
            var iconAreaHeight = label.Top - gap - (face.Top + inset);
            var iconSize = (int)Math.Round(Math.Min(iconAreaHeight, face.Width - 2 * inset) * 0.85);
            if (iconSize >= 5)
            {
                var icon = new Rectangle(face.Left + (face.Width - iconSize) / 2,
                    face.Top + inset + (iconAreaHeight - iconSize) / 2, iconSize, iconSize);
                _icons.Draw(graphics, shortcut, icon, iconFont);
            }
            DrawText(graphics, shortcut.Name, labelFont, label, AgentTheme.TextPrimary);
            using var dot = new SolidBrush(DeckPaint.Mix(Color.FromArgb(116, 120, 129), SelectedBorder, highlight));
            graphics.FillEllipse(dot, face.Left + (face.Width - dotSize) / 2, dotTop, dotSize, dotSize);
            if (index == _dragSource)
                DeckPaint.Fill(graphics, bounds, Color.FromArgb(130, PhoneBackground), radius);
            if (index == _dropSlot)
            {
                using var outline = new Pen(AgentTheme.AccentHover, Math.Max(2, Scale(phone, 2)));
                graphics.DrawRoundedRectangle(outline, Rectangle.Inflate(bounds, -1, -1), new Size(radius, radius));
            }
        }
    }

    private static void DrawToolbar(Graphics graphics, Rectangle phone, Rectangle screen)
    {
        var width = screen.Width * 44 / 100;
        var bar = new Rectangle(screen.Left + (screen.Width - width) / 2, screen.Top + Scale(phone, 9),
            width, Scale(phone, 26));
        var clock = new Rectangle(screen.Left + Scale(phone, 27), bar.Top, Scale(phone, 62), bar.Height);
        using var clockFont = new Font("Segoe UI", Scale(phone, 18), FontStyle.Regular, GraphicsUnit.Pixel);
        using var smallFont = new Font("Segoe UI Semibold", Scale(phone, 9), FontStyle.Regular, GraphicsUnit.Pixel);
        DrawText(graphics, "9:41", clockFont, clock, AgentTheme.TextPrimary);
        Gradient(graphics, bar, Color.FromArgb(30, 32, 36), Color.FromArgb(21, 23, 26), Scale(phone, 12));
        var unit = bar.Width / 10f;
        Rectangle Part(float x, float length) => new(bar.Left + (int)(x * unit),
            bar.Top + Scale(phone, 4), Math.Max(1, (int)(length * unit)), bar.Height - Scale(phone, 8));

        for (var profile = 0; profile < 3; profile++)
        {
            var button = Part(0.25f + profile * 1.5f, 1.4f);
            if (profile == 0)
            {
                Gradient(graphics, button, Color.FromArgb(58, 135, 255), Color.FromArgb(18, 93, 244), Scale(phone, 7));
            }
            var glyph = Rectangle.Inflate(button, -Scale(phone, 5), -Scale(phone, 5));
            DrawProfileGlyph(graphics, glyph, profile, AgentTheme.TextPrimary);
        }

        var connect = Part(5.0f, 3.4f);
        DeckPaint.Fill(graphics, connect, Color.FromArgb(34, 37, 43), Scale(phone, 8));
        var dot = Scale(phone, 4);
        using var status = new SolidBrush(Color.FromArgb(148, 156, 168));
        graphics.FillEllipse(status, connect.Left + Scale(phone, 5), connect.Top + (connect.Height - dot) / 2, dot, dot);
        DrawText(graphics, "Connect", smallFont,
            Rectangle.FromLTRB(connect.Left + Scale(phone, 11), connect.Top, connect.Right, connect.Bottom), AgentTheme.TextSecondary);
        DrawProfileGlyph(graphics, Rectangle.Inflate(Part(8.8f, 0.9f), -Scale(phone, 2), -Scale(phone, 4)),
            3, AgentTheme.TextSecondary);
    }

    private static void DrawProfileGlyph(Graphics graphics, Rectangle bounds, int profile, Color color)
    {
        var side = Math.Min(bounds.Width, bounds.Height);
        if (side < 3) return;
        var x = bounds.Left + (bounds.Width - side) / 2;
        var y = bounds.Top + (bounds.Height - side) / 2;
        using var pen = new Pen(color, Math.Max(1, side * 0.09f));
        using var brush = new SolidBrush(color);
        switch (profile)
        {
            case 0:
                DeckGlyphPainter.Draw(graphics, DeckGlyph.Grid, new Rectangle(x, y, side, side), color);
                break;
            case 1:
                graphics.DrawEllipse(pen, x, y, side, side);
                graphics.FillPolygon(brush, new PointF[]
                {
                    new(x + side * 0.4f, y + side * 0.27f),
                    new(x + side * 0.72f, y + side * 0.5f),
                    new(x + side * 0.4f, y + side * 0.73f),
                });
                break;
            case 2:
                graphics.DrawLines(pen, new PointF[]
                {
                    new(x, y + side * 0.56f), new(x + side * 0.25f, y + side * 0.56f),
                    new(x + side * 0.4f, y + side * 0.22f), new(x + side * 0.6f, y + side * 0.8f),
                    new(x + side * 0.76f, y + side * 0.56f), new(x + side, y + side * 0.56f),
                });
                break;
            default:
                var cell = Math.Max(1, (side - 2) / 2);
                for (var row = 0; row < 2; row++)
                for (var col = 0; col < 2; col++)
                {
                    graphics.DrawRectangle(pen, x + col * (cell + 2), y + row * (cell + 2), cell, cell);
                }
                break;
        }
    }

    private static int Scale(Rectangle phone, int pixels)
        => Math.Max(1, (int)Math.Round(phone.Width * pixels / 500d));

    private static void Gradient(Graphics graphics, Rectangle bounds, Color first, Color last, int radius)
    {
        if (bounds.Width <= 0 || bounds.Height <= 0) return;
        using var brush = new LinearGradientBrush(bounds, first, last, 75f);
        DeckPaint.Fill(graphics, bounds, brush, radius);
    }

    private static void DrawText(Graphics graphics, string text, Font font, Rectangle bounds, Color color)
        => TextRenderer.DrawText(graphics, text, font, bounds, color,
            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis |
            TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding);

    private Rectangle PhoneBounds()
    {
        var margin = LogicalToDeviceUnits(12);
        var width = Math.Min(Width - 2 * margin, (Height - 2 * margin) * 21 / 10);
        var height = width * 10 / 21;
        return new Rectangle((Width - width) / 2, (Height - height) / 2, width, height);
    }

    private Rectangle SlotBounds(Rectangle phone, int slot)
    {
        var padding = Scale(phone, 36);
        var gap = Scale(phone, 10);
        var top = phone.Top + Scale(phone, 51);
        var width = (phone.Width - 2 * padding - (_columns - 1) * gap) / _columns;
        var available = phone.Bottom - Scale(phone, 18) - top;
        var height = Math.Min((int)(width * 0.8), (int)((available - (_rows - 1) * gap) / _rows * 0.94));
        top += (available - _rows * height - (_rows - 1) * gap) / 2;
        return new Rectangle(phone.Left + padding + slot % _columns * (width + gap),
            top + slot / _columns * (height + gap), width, height);
    }

    private int FindSlot(Point point)
    {
        var phone = PhoneBounds();
        for (var slot = 0; slot < _rows * _columns; slot++)
        {
            var index = _page * _rows * _columns + slot;
            if (index < DeckSlots.Capacity && SlotBounds(phone, slot).Contains(point)) return index;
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
        SlotSelected?.Invoke(index);
        _pressedSlot = index;
        _dragStart = e.Location;
        Capture = true;
    }

    protected override void OnMouseMove(MouseEventArgs e)
    {
        base.OnMouseMove(e);
        if (e.Button == MouseButtons.Left && _dragStart is Point start &&
            !new Rectangle(start.X - SystemInformation.DragSize.Width / 2,
                start.Y - SystemInformation.DragSize.Height / 2,
                SystemInformation.DragSize.Width, SystemInformation.DragSize.Height).Contains(e.Location) &&
            CreateTileDragData(_pressedSlot) is { } data)
        {
            _dragStart = null;
            _dragSource = _pressedSlot;
            _dragging = true;
            Invalidate();
            try { DoDragDrop(data, DragDropEffects.Move); }
            finally
            {
                _dragging = false;
                _pressedSlot = _dragSource = _dropSlot = -1;
                Capture = false;
                Invalidate();
            }
            return;
        }
        var slot = FindSlot(e.Location);
        if (_hoverSlot == slot) return;
        _hoverSlot = slot;
        UpdateHighlights();
        Cursor = slot >= 0 ? Cursors.Hand : Cursors.Default;
        Invalidate();
    }

    protected override void OnMouseUp(MouseEventArgs e)
    {
        base.OnMouseUp(e);
        var slot = _pressedSlot;
        _dragStart = null;
        _pressedSlot = -1;
        Capture = false;
        if (!_dragging && e.Button == MouseButtons.Left && slot >= 0 && FindSlot(e.Location) == slot &&
            DeckSlots.At(_shortcuts, slot) is null)
            SlotActivated?.Invoke(slot);
    }

    protected override void OnMouseCaptureChanged(EventArgs e)
    {
        base.OnMouseCaptureChanged(e);
        if (Capture || _dragging) return;
        _dragStart = null;
        _pressedSlot = -1;
    }

    internal Rectangle GetSlotBounds(int index)
        => index / (_rows * _columns) == _page
            ? SlotBounds(PhoneBounds(), index % (_rows * _columns))
            : Rectangle.Empty;

    internal DataObject? CreateTileDragData(int slot)
    {
        if (!CanReorder || DeckSlots.At(_shortcuts, slot) is not { } shortcut || shortcut.Id.Length == 0)
            return null;
        var data = new DataObject();
        data.SetData(TileDragFormat, false, $"{_dragOwner:N}\n{slot}\n{shortcut.Id}");
        return data;
    }

    private TileDrag? ReadTileDrag(IDataObject? data)
    {
        if (!CanReorder || data?.GetData(TileDragFormat) is not string value) return null;
        var parts = value.Split('\n', 3);
        if (parts.Length != 3 || !Guid.TryParseExact(parts[0], "N", out var owner) || owner != _dragOwner ||
            !int.TryParse(parts[1], out var slot) || DeckSlots.At(_shortcuts, slot)?.Id != parts[2]) return null;
        return new TileDrag(owner, parts[2], slot);
    }

    private DragDropEffects DropEffect(IDataObject? data, int slot, DragDropEffects allowed)
    {
        if (slot is < 0 or >= DeckSlots.Capacity) return DragDropEffects.None;
        if (ReadTileDrag(data) is { } drag)
            return drag.Slot != slot ? allowed & DragDropEffects.Move : DragDropEffects.None;
        if (data?.GetData(ShortcutDragFormat) is string id && AcceptShortcut?.Invoke(id) == true)
            return allowed & DragDropEffects.Copy;
        return DragDropEffects.None;
    }

    protected override void OnMouseLeave(EventArgs e)
    {
        base.OnMouseLeave(e);
        _hoverSlot = -1;
        UpdateHighlights();
        Invalidate();
    }

    protected override void OnGotFocus(EventArgs e)
    {
        base.OnGotFocus(e);
        Invalidate();
    }

    protected override void OnLostFocus(EventArgs e)
    {
        base.OnLostFocus(e);
        Invalidate();
    }

    protected override bool IsInputKey(Keys keyData)
        => keyData is Keys.Left or Keys.Right or Keys.Up or Keys.Down or Keys.Enter or Keys.Delete || base.IsInputKey(keyData);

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
    {
        var slot = FindSlot(PointToClient(new Point(e.X, e.Y)));
        e.Effect = DropEffect(e.Data, slot, e.AllowedEffect);
        if (e.Effect == DragDropEffects.None) slot = -1;
        if (_dropSlot == slot) return;
        _dropSlot = slot;
        UpdateHighlights();
        Invalidate();
    }

    protected override void OnDragLeave(EventArgs e)
    {
        base.OnDragLeave(e);
        _dropSlot = -1;
        UpdateHighlights();
        Invalidate();
    }

    protected override void OnDragDrop(DragEventArgs e)
    {
        var index = FindSlot(PointToClient(new Point(e.X, e.Y)));
        e.Effect = DropEffect(e.Data, index, e.AllowedEffect);
        _dropSlot = -1;
        UpdateHighlights();
        Invalidate();
        if (e.Effect == DragDropEffects.Move && ReadTileDrag(e.Data) is { } drag)
            ShortcutMoved?.Invoke(drag.Id, index);
        else if (e.Effect == DragDropEffects.Copy && e.Data?.GetData(ShortcutDragFormat) is string id)
            ShortcutDropped?.Invoke(index, id);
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
