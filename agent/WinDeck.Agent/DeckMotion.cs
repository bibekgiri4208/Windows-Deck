using System.Diagnostics;
using System.Runtime.InteropServices;
using Microsoft.Win32;

namespace WinDeck.Agent;

/// <summary>One UI-thread clock, running only while something is moving.</summary>
internal static class DeckMotion
{
    private static readonly HashSet<DeckAnimation> Active = [];
    private static readonly System.Windows.Forms.Timer Clock = new() { Interval = 15 };
    private static volatile bool _animationsEnabled = ReadPreference();

    static DeckMotion()
    {
        SystemEvents.UserPreferenceChanged += (_, _) => _animationsEnabled = ReadPreference();
        Clock.Tick += (_, _) =>
        {
            var now = Stopwatch.GetTimestamp();
            foreach (var animation in Active.ToArray()) animation.Tick(now);
        };
    }

    public static bool Enabled => _animationsEnabled && !SystemInformation.HighContrast;
    internal static int ActiveCount => Active.Count;

    internal static void Start(DeckAnimation animation)
    {
        Active.Add(animation);
        Clock.Start();
    }

    internal static void Stop(DeckAnimation animation)
    {
        Active.Remove(animation);
        if (Active.Count == 0) Clock.Stop();
    }

    // Also useful before taking an offscreen snapshot of the final UI state.
    internal static void CompletePending()
    {
        foreach (var animation in Active.ToArray()) animation.Finish();
    }

    private static bool ReadPreference() =>
        SystemParametersInfo(0x1042, 0, out var enabled, 0) && enabled; // SPI_GETCLIENTAREAANIMATION

    [DllImport("user32.dll", EntryPoint = "SystemParametersInfoW")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool SystemParametersInfo(uint action, uint parameter,
        [MarshalAs(UnmanagedType.Bool)] out bool value, uint flags);
}

internal sealed class DeckAnimation : IDisposable
{
    private readonly Control _owner;
    private readonly Action<double> _update;
    private readonly Func<bool> _enabled;
    private long _started;
    private double _from;
    private double _duration;
    private bool _disposed;

    public double Value { get; private set; }
    public double Target { get; private set; }
    public bool Running { get; private set; }

    public DeckAnimation(Control owner, Action<double> update, Func<bool>? enabled = null)
    {
        _owner = owner;
        _update = update;
        _enabled = enabled ?? (() => DeckMotion.Enabled);
        owner.Disposed += OnDisposed;
        owner.VisibleChanged += OnVisibilityChanged;
    }

    public void To(double target, int milliseconds = 160, bool animate = true)
    {
        if (_disposed) return;
        if (!animate || !_enabled() || !_owner.Visible || !_owner.IsHandleCreated)
        {
            Target = target;
            Finish();
            return;
        }
        if (Running && target == Target) return;
        _from = Value;
        Target = target;
        _duration = milliseconds;
        _started = Stopwatch.GetTimestamp();
        if (Math.Abs(Target - Value) < 0.001 || milliseconds <= 0) { Finish(); return; }
        Running = true;
        DeckMotion.Start(this);
    }

    internal void Tick(long now)
    {
        if (!_enabled()) { Finish(); return; }
        Advance(Stopwatch.GetElapsedTime(_started, now).TotalMilliseconds);
    }

    internal void Advance(double elapsedMilliseconds)
    {
        if (_disposed || !Running) return;
        var progress = Math.Clamp(elapsedMilliseconds / _duration, 0, 1);
        Value = _from + (Target - _from) * (1 - Math.Pow(1 - progress, 3));
        if (progress >= 1) { Finish(); return; }
        _update(Value);
    }

    public void Finish()
    {
        if (_disposed) return;
        Value = Target;
        Running = false;
        DeckMotion.Stop(this);
        _update(Value);
    }

    public void Stop()
    {
        Target = Value;
        Running = false;
        DeckMotion.Stop(this);
    }

    private void OnVisibilityChanged(object? sender, EventArgs e)
    {
        if (!_owner.Visible) Stop();
    }

    private void OnDisposed(object? sender, EventArgs e) => Dispose();

    public void Dispose()
    {
        if (_disposed) return;
        _disposed = true;
        DeckMotion.Stop(this);
        _owner.Disposed -= OnDisposed;
        _owner.VisibleChanged -= OnVisibilityChanged;
    }
}
