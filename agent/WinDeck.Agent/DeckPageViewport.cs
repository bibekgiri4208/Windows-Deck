namespace WinDeck.Agent;

internal sealed class DeckPageViewport : Panel
{
    private readonly DeckAnimation _scroll;
    private bool _applyingScroll;
    private bool _horizontal;
    internal double ScrollTarget => _scroll.Target;
    internal bool IsScrolling => _scroll.Running;
    internal void AdvanceScroll(double elapsedMilliseconds) => _scroll.Advance(elapsedMilliseconds);
    internal void StopScrolling() => _scroll.Stop();

    public DeckPageViewport()
    {
        AutoScroll = true;
        Dock = DockStyle.Fill;
        Margin = Padding.Empty;
        DoubleBuffered = true;
        ResizeRedraw = true;
        _scroll = new DeckAnimation(this, ApplyScroll);
    }

    protected override CreateParams CreateParams
    {
        get
        {
            var parameters = base.CreateParams;
            // Include native text boxes, list rows and labels in each frame.
            parameters.ExStyle |= 0x02000000; // WS_EX_COMPOSITED
            return parameters;
        }
    }

    internal bool Wheel(int delta, bool horizontal = false)
    {
        horizontal = horizontal || !VerticalScroll.Visible && HorizontalScroll.Visible;
        ScrollProperties bar = horizontal ? HorizontalScroll : VerticalScroll;
        if (!bar.Visible || delta == 0 || SystemInformation.MouseWheelScrollLines == 0) return false;
        if (_horizontal != horizontal) _scroll.Stop();
        _horizontal = horizontal;
        var position = horizontal ? -AutoScrollPosition.X : -AutoScrollPosition.Y;
        if (!_scroll.Running) _scroll.To(position, animate: false);
        var step = SystemInformation.MouseWheelScrollLines < 0 ? bar.LargeChange
            : LogicalToDeviceUnits(29) * SystemInformation.MouseWheelScrollLines;
        // Preserve sub-notch precision from high-resolution mice/touchpads.
        var target = Math.Clamp(_scroll.Target - delta / 120d * step, 0, Maximum(bar));
        if (Math.Abs(target - position) < 0.1 && !_scroll.Running) return false;
        _scroll.To(target, 180);
        return true;
    }

    internal void JumpTo(Point position)
    {
        _scroll.Stop();
        AutoScrollPosition = position;
    }

    internal void Reveal(int top, int bottom)
    {
        var current = -AutoScrollPosition.Y;
        if (top >= current && bottom <= current + ClientSize.Height) return;
        _horizontal = false;
        _scroll.Stop();
        _scroll.To(current, animate: false);
        _scroll.To(Math.Clamp(top < current ? top : bottom - ClientSize.Height,
            0, Maximum(VerticalScroll)), 140);
    }

    private static int Maximum(ScrollProperties bar) => Math.Max(0, bar.Maximum - bar.LargeChange + 1);

    private void ApplyScroll(double value)
    {
        if (IsDisposed) return;
        _applyingScroll = true;
        try
        {
            var position = AutoScrollPosition;
            AutoScrollPosition = _horizontal
                ? new Point((int)Math.Round(value), -position.Y)
                : new Point(-position.X, (int)Math.Round(value));
        }
        finally { _applyingScroll = false; }
    }

    protected override void OnMouseWheel(MouseEventArgs e)
    {
        if (Wheel(e.Delta, (ModifierKeys & Keys.Shift) != 0))
        {
            if (e is HandledMouseEventArgs handled) handled.Handled = true;
            return;
        }
        base.OnMouseWheel(e);
    }

    protected override void OnScroll(ScrollEventArgs se)
    {
        // Scrollbar dragging and keyboard/native scrolling always take over.
        if (!_applyingScroll) _scroll.Stop();
        base.OnScroll(se);
    }

    protected override void OnSizeChanged(EventArgs e)
    {
        _scroll?.Stop();
        base.OnSizeChanged(e);
    }

    protected override Point ScrollToControl(Control activeControl)
    {
        _scroll?.Stop();
        // The full-height native list cannot reveal a single selected row.
        // Its selection handler does that explicitly instead.
        return activeControl is ShortcutLibraryList ? AutoScrollPosition : base.ScrollToControl(activeControl);
    }

    protected override void WndProc(ref Message m)
    {
        const int horizontalWheel = 0x020E;
        if (m.Msg == horizontalWheel &&
            Wheel(-unchecked((short)((m.WParam.ToInt64() >> 16) & 0xffff)), horizontal: true))
        {
            m.Result = 0;
            return;
        }
        base.WndProc(ref m);
    }
}
