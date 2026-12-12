using WinDeck.Agent.Native;

namespace WinDeck.Agent;

internal sealed partial class AgentForm
{
    private DeckCaptionButton? _maximizeButton;

    private void BuildWindowChrome()
    {
        var caption = new Panel
        {
            Name = "WindowCaption", Dock = DockStyle.Top, Height = 28,
            BackColor = AgentTheme.Surface, Margin = Padding.Empty,
        };
        caption.Paint += (_, e) =>
        {
            using var sidebar = new SolidBrush(AgentTheme.Background);
            e.Graphics.FillRectangle(sidebar, 0, 0, LogicalToDeviceUnits(SidebarWidth), caption.Height);
        };
        caption.MouseDown += (_, e) =>
        {
            if (e.Button != MouseButtons.Left) return;
            if (e.Clicks == 2) { ToggleMaximize(); return; }
            NativeMethods.ReleaseCapture();
            NativeMethods.SendMessage(Handle, 0x00A1, 2, 0); // WM_NCLBUTTONDOWN, HTCAPTION
        };
        var minimize = new DeckCaptionButton(DeckGlyph.Minimize)
        {
            AccessibleName = "Minimize", Dock = DockStyle.Right, Width = 44,
        };
        _maximizeButton = new DeckCaptionButton(DeckGlyph.Maximize)
        {
            AccessibleName = "Maximize", Dock = DockStyle.Right, Width = 44,
        };
        var close = new DeckCaptionButton(DeckGlyph.Close)
        {
            AccessibleName = "Close window", Dock = DockStyle.Right, Width = 44,
        };
        minimize.Click += (_, _) => WindowState = FormWindowState.Minimized;
        _maximizeButton.Click += (_, _) => ToggleMaximize();
        close.Click += (_, _) => Close();
        caption.Controls.AddRange([minimize, _maximizeButton, close]);
        Controls.Add(caption);
    }

    private void ToggleMaximize()
    {
        MaximizedBounds = Screen.FromControl(this).WorkingArea;
        WindowState = WindowState == FormWindowState.Maximized ? FormWindowState.Normal : FormWindowState.Maximized;
    }

    protected override void OnResize(EventArgs e)
    {
        base.OnResize(e);
        if (_maximizeButton is null) return;
        _maximizeButton.Glyph = WindowState == FormWindowState.Maximized ? DeckGlyph.Restore : DeckGlyph.Maximize;
        _maximizeButton.AccessibleName = WindowState == FormWindowState.Maximized ? "Restore window" : "Maximize";
        _maximizeButton.Invalidate();
    }

    protected override void WndProc(ref Message m)
    {
        const int hitTest = 0x0084;
        if (m.Msg == hitTest && WindowState == FormWindowState.Normal)
        {
            var packed = m.LParam.ToInt64();
            var point = PointToClient(new Point(unchecked((short)(packed & 0xffff)), unchecked((short)((packed >> 16) & 0xffff))));
            var edge = LogicalToDeviceUnits(6);
            var left = point.X < edge;
            var right = point.X >= ClientSize.Width - edge;
            var top = point.Y < edge;
            var bottom = point.Y >= ClientSize.Height - edge;
            var result = (left, right, top, bottom) switch
            {
                (true, _, true, _) => 13, (_, true, true, _) => 14,
                (true, _, _, true) => 16, (_, true, _, true) => 17,
                (true, _, _, _) => 10, (_, true, _, _) => 11,
                (_, _, true, _) => 12, (_, _, _, true) => 15,
                _ => 0,
            };
            if (result != 0) { m.Result = result; return; }
        }
        base.WndProc(ref m);
    }
}

internal sealed class DeckCaptionButton : Button
{
    internal DeckGlyph Glyph;
    private bool _hovered;
    public DeckCaptionButton(DeckGlyph glyph)
    {
        Glyph = glyph;
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint, true);
        DoubleBuffered = true;
        FlatStyle = FlatStyle.Flat;
        FlatAppearance.BorderSize = 0;
        Cursor = Cursors.Hand;
    }

    protected override void OnMouseEnter(EventArgs e) { base.OnMouseEnter(e); _hovered = true; Invalidate(); }
    protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); _hovered = false; Invalidate(); }
    protected override void OnPaint(PaintEventArgs e)
    {
        e.Graphics.Clear(_hovered ? Glyph == DeckGlyph.Close ? Color.FromArgb(190, 45, 58) : AgentTheme.SurfaceHover : AgentTheme.Surface);
        var side = LogicalToDeviceUnits(16);
        DeckGlyphPainter.Draw(e.Graphics, Glyph,
            new Rectangle((Width - side) / 2, (Height - side) / 2, side, side), AgentTheme.TextPrimary);
        if (Focused && ShowFocusCues) ControlPaint.DrawFocusRectangle(e.Graphics, Rectangle.Inflate(ClientRectangle, -3, -3));
    }
}
