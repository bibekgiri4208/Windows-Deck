using System.Reflection;
using WinDeck.Agent;

internal static partial class Program
{
    private static void CheckMotion()
    {
        DeckMotion.CompletePending();
        using var host = new Form { ClientSize = new Size(400, 240), ShowInTaskbar = false };
        using var viewport = new DeckPageViewport();
        var content = new Panel { Height = 1800, Dock = DockStyle.Top };
        viewport.Controls.Add(content);
        host.Controls.Add(viewport);
        host.Show();
        Application.DoEvents();
        var enabled = true;
        using var animation = new DeckAnimation(host, _ => { }, () => enabled);
        animation.To(1, 200);
        Check(animation.Running && animation.Value == 0, "Animation starts without jumping to its target");
        animation.Advance(100);
        Check(animation.Value > 0 && animation.Value < 1, "Animation produces eased intermediate frames");
        var halfway = animation.Value;
        animation.To(0, 200);
        Check(animation.Value == halfway, "Rapid retargeting continues from the current visual state");
        animation.Advance(100);
        Check(animation.Value > 0 && animation.Value < halfway, "Reversing an animation is smooth");
        animation.Finish();
        Check(!animation.Running && animation.Value == 0, "Animation lands exactly and stops");
        enabled = false;
        animation.To(1);
        Check(animation.Value == 1 && !animation.Running, "Reduced motion applies the final state immediately");
        enabled = true;
        animation.To(0);
        enabled = false;
        animation.Tick(System.Diagnostics.Stopwatch.GetTimestamp());
        Check(animation.Value == 0 && !animation.Running,
            "Turning reduced motion on during an animation completes it immediately");
        enabled = true;
        animation.To(1);
        host.Hide();
        Check(!animation.Running, "Hiding a window stops its animations");
        host.Show();

        if (SystemInformation.MouseWheelScrollLines != 0)
        {
            Check(viewport.Wheel(-12), "High-resolution wheel deltas are handled");
            var smallTarget = viewport.ScrollTarget;
            Check(smallTarget > 0, "A fractional wheel notch retains its precision");
            if (DeckMotion.Enabled)
            {
                Check(viewport.AutoScrollPosition.Y == 0 && viewport.IsScrolling,
                    "Wheel input does not instantly jump the page");
                viewport.AdvanceScroll(70);
                Check(-viewport.AutoScrollPosition.Y > 0 && -viewport.AutoScrollPosition.Y < smallTarget,
                    "Page scrolling moves through intermediate pixel offsets");
            }
            viewport.Wheel(-120);
            var first = viewport.ScrollTarget;
            viewport.Wheel(-120);
            Check(viewport.ScrollTarget > first, "Repeated wheel input accumulates without losing distance");
            var second = viewport.ScrollTarget;
            viewport.Wheel(60);
            Check(viewport.ScrollTarget < second, "Opposite wheel input reverses the pending scroll");
            DeckMotion.CompletePending();
            Check(!viewport.IsScrolling, "Scrolling stops when it reaches its target");
            viewport.Wheel(-120000);
            DeckMotion.CompletePending();
            var maximum = viewport.VerticalScroll.Maximum - viewport.VerticalScroll.LargeChange + 1;
            Check(-viewport.AutoScrollPosition.Y == maximum, "Smooth scrolling clamps to the bottom edge");
            viewport.Wheel(120000);
            DeckMotion.CompletePending();
            Check(viewport.AutoScrollPosition.Y == 0, "Smooth scrolling clamps to the top edge");
            viewport.Wheel(-120);
            viewport.JumpTo(new Point(0, 50));
            viewport.AdvanceScroll(180);
            Check(-viewport.AutoScrollPosition.Y == 50 && !viewport.IsScrolling,
                "Direct scrolling cancels pending motion instead of fighting it");
            viewport.Wheel(-120);
            viewport.Hide();
            Check(!viewport.IsScrolling, "Hidden pages do not keep scrolling in the background");
            viewport.Show();
        }

        content.Dispose();
        var list = new ShortcutLibraryList { Dock = DockStyle.Top };
        viewport.Controls.Add(list);
        list.Items.AddRange(Enumerable.Range(0, 40)
            .Select(index => (object)new DeckShortcut($"test-{index}", $"App {index}", "", "", "app")).ToArray());
        list.FitContent();
        viewport.JumpTo(Point.Empty);
        Check(list.Height == list.Items.Count * list.ItemHeight && list.TopIndex == 0,
            "The native library uses a pixel-scrolling host, not internal row jumps");
        list.SelectedIndex = 20;
        DeckMotion.CompletePending();
        var offset = -viewport.AutoScrollPosition.Y;
        Check(20 * list.ItemHeight >= offset && 21 * list.ItemHeight <= offset + viewport.ClientSize.Height,
            "Keyboard/library selection reveals its row in the smooth viewport");
        Check(list.SelectedIndex == 20 && list.TopIndex == 0 &&
            list.IndexFromPoint(new Point(10, 20 * list.ItemHeight + 1)) == 20,
            "Native list selection and drag hit testing remain accurate after scrolling");
        if (SystemInformation.MouseWheelScrollLines != 0)
        {
            var wheel = new HandledMouseEventArgs(MouseButtons.None, 0, 10, 10, -12);
            typeof(ShortcutLibraryList).GetMethod("OnMouseWheel", BindingFlags.Instance | BindingFlags.NonPublic)!
                .Invoke(list, [wheel]);
            Check(wheel.Handled, "Wheel input over native library rows uses the smooth scroll host");
        }
        DeckMotion.CompletePending();
        Check(DeckMotion.ActiveCount == 0, "The shared animation clock is idle when nothing is moving");
        using (var disposable = new DeckAnimation(host, _ => { }, () => true))
        {
            disposable.To(1);
        }
        Check(DeckMotion.ActiveCount == 0, "Disposal removes pending animations from the shared clock");
        using var next = new Panel { Dock = DockStyle.Fill, BackColor = AgentTheme.Surface };
        host.Controls.Add(next);
        next.BringToFront();
        using var transition = new DeckPageTransition();
        host.Controls.Add(transition);
        transition.Bounds = host.ClientRectangle;
        if (DeckMotion.Enabled)
        {
            transition.Begin(new Bitmap(host.Width, host.Height), next);
            if (transition.IsTransitioning)
            {
                Check(transition.Visible && !transition.Enabled && !transition.TabStop && next.Visible,
                    "Page crossfades leave the actual destination page visible and interactive");
                var hitTest = new object[] { Message.Create(transition.Handle, 0x0084, 0, 0) };
                typeof(DeckPageTransition).GetMethod("WndProc", BindingFlags.Instance | BindingFlags.NonPublic)!
                    .Invoke(transition, hitTest);
                Check(((Message)hitTest[0]).Result == -1, "The page transition overlay passes pointer hits through");
                DeckMotion.CompletePending();
                Check(!transition.IsTransitioning && !transition.Visible,
                    "Completed page fades release their snapshots and overlay");
                transition.Begin(new Bitmap(host.Width, host.Height), next);
                host.ClientSize = new Size(420, 260);
                Check(!transition.IsTransitioning, "Resizing cancels stale page snapshots");
            }
        }
        DeckMotion.CompletePending();
        Check(DeckMotion.ActiveCount == 0, "Page transitions leave no idle animation work");
        host.Close();
    }
}
