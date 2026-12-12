using System.Drawing.Drawing2D;

namespace WinDeck.Agent;

internal sealed class DeckPageViewport : Panel
{
    public DeckPageViewport()
    {
        AutoScroll = true;
        Dock = DockStyle.Fill;
        Margin = Padding.Empty;
        DoubleBuffered = true;
        ResizeRedraw = true;
    }

    protected override CreateParams CreateParams
    {
        get
        {
            var parameters = base.CreateParams;
            // Buffer the whole page, including native child windows (TextBox,
            // ListBox and labels). Form.DoubleBuffered doesn't cover children.
            parameters.ExStyle |= 0x02000000; // WS_EX_COMPOSITED
            return parameters;
        }
    }
}

internal sealed class DeckActionButton : Button
{
    private readonly DeckButtonInput _input;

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
    [System.ComponentModel.DefaultValue(null)]
    public string? Glyph { get; set; }

    public DeckChoiceButton()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint, true);
        DoubleBuffered = true;
        ResizeRedraw = true;
        _input = new DeckButtonInput(this);
    }

    protected override void OnPaintBackground(PaintEventArgs e) { }
    protected override void OnPaint(PaintEventArgs e) => DeckPaint.Button(e.Graphics, this, _input, ShowFocusCues);
}

internal sealed class DeckButtonInput
{
    public bool Hovered { get; private set; }
    public bool Pressed { get; private set; }
    public bool FocusedByMouse { get; private set; }

    public DeckButtonInput(ButtonBase button)
    {
        button.MouseEnter += (_, _) =>
        {
            Hovered = true;
            button.Invalidate();
        };
        button.MouseLeave += (_, _) =>
        {
            Hovered = false;
            button.Invalidate();
        };
        button.MouseDown += (_, e) =>
        {
            if (e.Button != MouseButtons.Left) return;
            Pressed = true;
            FocusedByMouse = true;
            button.Invalidate();
        };
        button.MouseUp += (_, _) => ClearPress();
        button.MouseCaptureChanged += (_, _) => ClearPress();
        button.GotFocus += (_, _) => button.Invalidate();
        button.ChangeUICues += (_, _) => button.Invalidate();
        button.LostFocus += (_, _) => ResetFocus();
        button.KeyDown += (_, _) => ResetFocus();

        void ClearPress()
        {
            Pressed = false;
            button.Invalidate();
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
    public DeckSurface()
    {
        DoubleBuffered = true;
        ResizeRedraw = true;
        BackColor = Color.Transparent;
    }

    protected override void OnPaintBackground(PaintEventArgs e)
    {
        base.OnPaintBackground(e);
        e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
        using var fill = new SolidBrush(AgentTheme.SurfaceRaised);
        DeckPaint.PaintShape(e.Graphics, ClientRectangle, fill, LogicalToDeviceUnits(14), AgentTheme.Divider);
    }
}

internal static class DeckPaint
{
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
        ButtonBackground(graphics, button);
        graphics.SmoothingMode = SmoothingMode.AntiAlias;
        var selected = button is RadioButton { Checked: true };
        var color = selected ? button.FlatAppearance.CheckedBackColor : button.BackColor;
        if (button.Enabled && input.Hovered)
        {
            color = input.Pressed
                ? button.FlatAppearance.MouseDownBackColor
                : selected ? color : button.FlatAppearance.MouseOverBackColor;
        }

        var bounds = button.ClientRectangle;
        var radius = button.LogicalToDeviceUnits(8);
        using var fill = new SolidBrush(color);
        Fill(graphics, bounds, fill, radius);
        if (!button.Enabled)
        {
            using var muted = new SolidBrush(Color.FromArgb(65, AgentTheme.Background));
            Fill(graphics, bounds, muted, radius);
        }
        if (selected && button is DeckChoiceButton { Glyph: not null })
        {
            Fill(graphics, new Rectangle(button.LogicalToDeviceUnits(3), button.LogicalToDeviceUnits(12),
                button.LogicalToDeviceUnits(3), bounds.Height - button.LogicalToDeviceUnits(24)),
                AgentTheme.AccentSoft, button.LogicalToDeviceUnits(2));
        }
        if (button.Enabled && button.Focused && showFocusCues && !input.FocusedByMouse)
        {
            var inset = button.LogicalToDeviceUnits(2);
            PaintShape(graphics, Rectangle.Inflate(bounds, -inset, -inset), fill, radius - inset, AgentTheme.AccentSoft);
        }
        var textBounds = Rectangle.FromLTRB(
            bounds.Left + button.Padding.Left + 3,
            bounds.Top,
            bounds.Right - button.Padding.Right - 3,
            bounds.Bottom);
        if (button is DeckChoiceButton { Glyph: { } glyph })
        {
            var glyphBounds = new Rectangle(button.LogicalToDeviceUnits(15), 0, button.LogicalToDeviceUnits(24), bounds.Height);
            TextRenderer.DrawText(graphics, glyph, button.Font, glyphBounds, button.ForeColor,
                TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix);
            textBounds.X += button.LogicalToDeviceUnits(32);
            textBounds.Width = Math.Max(0, textBounds.Width - button.LogicalToDeviceUnits(32));
        }
        var alignment = button.TextAlign == ContentAlignment.MiddleLeft
            ? TextFormatFlags.Left
            : TextFormatFlags.HorizontalCenter;
        var flags = alignment | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis;
        flags |= TextFormatFlags.PreserveGraphicsClipping;
        if (!button.UseMnemonic) flags |= TextFormatFlags.NoPrefix;
        TextRenderer.DrawText(graphics, button.Text, button.Font, textBounds,
            button.Enabled ? button.ForeColor : AgentTheme.TextMuted, flags);
    }

    private static void ButtonBackground(Graphics graphics, ButtonBase button)
    {
        var color = AgentTheme.Surface;
        for (var parent = button.Parent; parent is not null; parent = parent.Parent)
        {
            if (parent is DeckSurface)
            {
                color = AgentTheme.SurfaceRaised;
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
    private readonly Dictionary<DeckShortcut, Bitmap?> _images = new();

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
        if (!_images.TryGetValue(shortcut, out var image))
        {
            _images.Add(shortcut, null);
            _ = LoadAsync(shortcut);
            image = _images[shortcut];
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

    private async Task LoadAsync(DeckShortcut shortcut)
    {
        var png = await ShortcutIcons.GetAsync(shortcut);
        if (_owner.IsDisposed || png is null) return;
        using var stream = new MemoryStream(png);
        using var source = Image.FromStream(stream);
        _images[shortcut] = new Bitmap(source);
        _owner.Invalidate();
    }
}

internal sealed class ShortcutLibraryList : ListBox
{
    private readonly ShortcutIconPainter _icons;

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
        ItemHeight = LogicalToDeviceUnits(40);
    }

    protected override void OnDpiChangedAfterParent(EventArgs e)
    {
        base.OnDpiChangedAfterParent(e);
        ItemHeight = LogicalToDeviceUnits(40);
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
    private static readonly Color PhoneBackground = Color.Black;
    private static readonly Color TileBorder = Color.FromArgb(42, 45, 50);
    private static readonly Color TileTop = Color.FromArgb(31, 34, 38);
    private static readonly Color TileBottom = Color.FromArgb(21, 23, 26);
    private static readonly Color SelectedBorder = Color.FromArgb(47, 139, 255);
    private int _rows = 2;
    private int _columns = 4;
    private int _page;
    private int _selection;
    private int _hoverSlot = -1;
    private int _dropSlot = -1;
    private IReadOnlyList<DeckShortcut> _shortcuts = [];
    private readonly ShortcutIconPainter _icons;

    public event Action<int>? SlotSelected;
    public event Action<int>? SlotActivated;
    public event Action<int, string>? ShortcutDropped;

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
        _rows = rows;
        _columns = columns;
        _shortcuts = shortcuts;
        _page = page;
        _selection = selection;
        _hoverSlot = -1;
        _dropSlot = -1;
        var selectedName = selection >= 0 && selection < shortcuts.Count ? shortcuts[selection].Name : "Empty slot";
        AccessibleName = $"Phone preview: {rows} rows and {columns} columns. {selectedName}. Use arrow keys to select a tile.";
        Invalidate();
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
        using var frame = new SolidBrush(Color.FromArgb(10, 13, 18));
        DeckPaint.PaintShape(graphics, phone, frame, Scale(phone, 23), Color.FromArgb(59, 71, 91));
        DeckPaint.Fill(graphics, screen, PhoneBackground, Scale(phone, 17));
        if (Focused && ShowFocusCues)
            ControlPaint.DrawFocusRectangle(graphics, Rectangle.Inflate(phone, 2, 2),
                AgentTheme.AccentSoft, BackColor);
        DrawToolbar(graphics, phone, screen);

        using var labelFont = new Font("Segoe UI", Scale(phone, 10), FontStyle.Regular, GraphicsUnit.Pixel);
        using var iconFont = new Font("Segoe UI Semibold", Scale(phone, 16), FontStyle.Regular, GraphicsUnit.Pixel);
        var pageSize = _rows * _columns;
        if (_shortcuts.Count > pageSize)
        {
            var pager = new Rectangle(screen.Left, phone.Bottom - Scale(phone, 18), screen.Width, Scale(phone, 11));
            var pageCount = (_shortcuts.Count + pageSize - 1) / pageSize;
            DrawText(graphics, $"‹   {_page + 1} / {pageCount}   ›", labelFont, pager, AgentTheme.TextSecondary);
        }
        for (var slot = 0; slot < _rows * _columns; slot++)
        {
            var index = _page * _rows * _columns + slot;
            var bounds = SlotBounds(phone, slot);
            if (bounds.Width <= 0 || bounds.Height <= 0) continue;
            var shortcut = index < _shortcuts.Count ? _shortcuts[index] : null;
            var selected = index == _selection || index == _dropSlot;
            var radius = Scale(phone, 12);
            var border = selected ? SelectedBorder : index == _hoverSlot ? AgentTheme.SurfaceHover : TileBorder;
            var face = Rectangle.Inflate(bounds, -1, -1);
            if (shortcut is null)
            {
                using var empty = new SolidBrush(selected ? AgentTheme.AccentSurface : Color.FromArgb(16, 18, 21));
                DeckPaint.PaintShape(graphics, bounds, empty, radius, border);
                DrawText(graphics, "+", iconFont, face, selected ? AgentTheme.AccentSoft : Color.FromArgb(95, 105, 119));
                continue;
            }

            using var fill = new LinearGradientBrush(bounds, selected ? Color.FromArgb(24, 41, 68) : TileTop,
                selected ? Color.FromArgb(16, 22, 30) : TileBottom, 75f);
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
            using var dot = new SolidBrush(selected ? SelectedBorder : Color.FromArgb(116, 120, 129));
            graphics.FillEllipse(dot, face.Left + (face.Width - dotSize) / 2, dotTop, dotSize, dotSize);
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
                graphics.DrawRectangle(pen, x, y + side / 3, side, side * 2 / 3);
                graphics.DrawRectangle(pen, x + side / 3, y, side / 3, side / 3);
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
        var padding = Scale(phone, 50);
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

    protected override void OnMouseMove(MouseEventArgs e)
    {
        base.OnMouseMove(e);
        var slot = FindSlot(e.Location);
        if (_hoverSlot == slot) return;
        _hoverSlot = slot;
        Cursor = slot >= 0 ? Cursors.Hand : Cursors.Default;
        Invalidate();
    }

    protected override void OnMouseLeave(EventArgs e)
    {
        base.OnMouseLeave(e);
        _hoverSlot = -1;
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
        var slot = e.Data?.GetDataPresent(ShortcutDragFormat) == true
            ? FindSlot(PointToClient(new Point(e.X, e.Y)))
            : -1;
        e.Effect = slot >= 0 ? DragDropEffects.Copy : DragDropEffects.None;
        if (_dropSlot == slot) return;
        _dropSlot = slot;
        Invalidate();
    }

    protected override void OnDragLeave(EventArgs e)
    {
        base.OnDragLeave(e);
        _dropSlot = -1;
        Invalidate();
    }

    protected override void OnDragDrop(DragEventArgs e)
    {
        var index = FindSlot(PointToClient(new Point(e.X, e.Y)));
        _dropSlot = -1;
        Invalidate();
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
