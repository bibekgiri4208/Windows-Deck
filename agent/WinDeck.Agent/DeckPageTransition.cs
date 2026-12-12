using System.Diagnostics;
using System.Drawing.Imaging;

namespace WinDeck.Agent;

/// <summary>A short, click-through crossfade; native controls/layout never move.</summary>
internal sealed class DeckPageTransition : Control
{
    private readonly DeckAnimation _fade;
    private Bitmap? _before;
    private Bitmap? _after;
    internal bool IsTransitioning => _before is not null;

    public DeckPageTransition()
    {
        Name = "PageTransition";
        Visible = false;
        Enabled = false;
        TabStop = false;
        AccessibleRole = AccessibleRole.None;
        Dock = DockStyle.Fill;
        DoubleBuffered = true;
        SetStyle(ControlStyles.Selectable, false);
        _fade = new DeckAnimation(this, value =>
        {
            if (value >= 1) Cancel();
            else Invalidate();
        });
    }

    internal static Bitmap? Snapshot(Control viewport)
    {
        // Avoid large allocations on high-DPI/4K desktops and skip expensive
        // snapshots. Transitions never sit on the command/network path.
        if (!DeckMotion.Enabled || !viewport.Visible || !viewport.IsHandleCreated ||
            (long)viewport.Width * viewport.Height > 1_600_000 ||
            viewport.Width <= 0 || viewport.Height <= 0) return null;
        var elapsed = Stopwatch.StartNew();
        var image = new Bitmap(viewport.Width, viewport.Height);
        try
        {
            viewport.DrawToBitmap(image, viewport.ClientRectangle);
            if (elapsed.ElapsedMilliseconds <= 35) return image;
        }
        catch (Exception error) when (error is ArgumentException or System.Runtime.InteropServices.ExternalException)
        {
            // Native controls may be recreating their handles while resizing.
        }
        image.Dispose();
        return null;
    }

    internal void Begin(Bitmap previous, Control next)
    {
        Cancel();
        var current = Snapshot(next);
        if (current is null) { previous.Dispose(); return; }
        _before = previous;
        _after = current;
        Show();
        BringToFront();
        _fade.To(0, animate: false);
        _fade.To(1, 140);
    }

    internal void Cancel()
    {
        _fade.Stop();
        var before = _before;
        var after = _after;
        _before = _after = null;
        Hide();
        before?.Dispose();
        after?.Dispose();
    }

    protected override void OnPaintBackground(PaintEventArgs e) { }
    protected override void OnPaint(PaintEventArgs e)
    {
        if (_before is null || _after is null) return;
        e.Graphics.DrawImageUnscaled(_after, Point.Empty);
        using var attributes = new ImageAttributes();
        attributes.SetColorMatrix(new ColorMatrix { Matrix33 = (float)(1 - _fade.Value) });
        e.Graphics.DrawImage(_before, ClientRectangle, 0, 0, _before.Width, _before.Height,
            GraphicsUnit.Pixel, attributes);
    }

    protected override void OnVisibleChanged(EventArgs e)
    {
        base.OnVisibleChanged(e);
        if (!Visible && _before is not null) Cancel();
    }

    protected override void OnSizeChanged(EventArgs e)
    {
        if (_fade is not null) Cancel();
        base.OnSizeChanged(e);
    }

    protected override void WndProc(ref Message m)
    {
        if (m.Msg == 0x0084) { m.Result = -1; return; } // HTTRANSPARENT
        base.WndProc(ref m);
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing) { Cancel(); _fade.Dispose(); }
        base.Dispose(disposing);
    }
}
