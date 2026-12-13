using System.Diagnostics;
using System.Runtime.InteropServices;

namespace WinDeck.Agent.Native;

internal sealed record SpectrumFrame(bool Available, byte[] Bands);

/// <summary>WASAPI render-loopback. Samples stay in a small in-memory FFT window.</summary>
internal sealed class WindowsLoopbackSpectrum
{
    private static readonly SpectrumFrame Unavailable = new(false, new byte[AudioSpectrum.BandCount]);
    private static readonly SpectrumFrame Silence = new(true, new byte[AudioSpectrum.BandCount]);
    private SpectrumFrame _latest = Unavailable;
    private long _lastData;

    public SpectrumFrame Current
    {
        get
        {
            var frame = Volatile.Read(ref _latest);
            return frame.Available && Stopwatch.GetElapsedTime(Interlocked.Read(ref _lastData)).TotalMilliseconds > 150
                ? Silence : frame;
        }
    }

    public void Run(CancellationToken token)
    {
        while (!token.IsCancellationRequested)
        {
            try { WindowsAudio.WithEndpoint(endpoint => { Capture(endpoint, token); return true; }); }
            catch (Exception error) when (error is COMException or InvalidCastException or NotSupportedException
                or InvalidOperationException or ArgumentException or OverflowException)
            {
                Volatile.Write(ref _latest, Unavailable);
            }
            if (!token.IsCancellationRequested) token.WaitHandle.WaitOne(1000);
        }
        Volatile.Write(ref _latest, Unavailable);
    }

    private void Capture(WindowsAudio.IMMDevice endpoint, CancellationToken token)
    {
        var clientId = new Guid("1CB9AD4C-DBFA-4C32-B178-C2F568A703B2");
        endpoint.Activate(ref clientId, 23, 0, out var clientInstance);
        object? captureInstance = null;
        nint formatPointer = 0;
        var started = false;
        try
        {
            var client = (IAudioClient)clientInstance;
            client.GetMixFormat(out formatPointer);
            var tag = (ushort)Marshal.ReadInt16(formatPointer);
            var floating = tag == 3;
            if (tag == 0xFFFE)
            {
                if ((ushort)Marshal.ReadInt16(formatPointer, 16) < 22)
                    throw new NotSupportedException("Invalid extensible audio format.");
                var subtype = Marshal.PtrToStructure<Guid>(formatPointer + 24);
                floating = subtype == new Guid("00000003-0000-0010-8000-00AA00389B71");
                if (!floating && subtype != new Guid("00000001-0000-0010-8000-00AA00389B71"))
                    throw new NotSupportedException("Unsupported audio subformat.");
            }
            else if (tag is not (1 or 3)) throw new NotSupportedException("Unsupported audio format.");
            var format = new AudioPcmFormat(Marshal.ReadInt32(formatPointer, 4),
                (ushort)Marshal.ReadInt16(formatPointer, 2), (ushort)Marshal.ReadInt16(formatPointer, 14),
                (ushort)Marshal.ReadInt16(formatPointer, 12), floating);
            format.Validate();
            var analyzer = new AudioSpectrum(format.SampleRate);
            client.Initialize(0, 0x00020000, 1_000_000, 0, formatPointer, 0); // shared loopback, 100 ms
            var captureId = new Guid("C8ADBD64-E71E-48A0-A4DE-185C395CD317");
            client.GetService(ref captureId, out captureInstance);
            var capture = (IAudioCaptureClient)captureInstance;
            endpoint.GetId(out var endpointId);
            var deviceCheck = Stopwatch.StartNew();
            byte[] buffer = [];
            client.Start();
            started = true;
            Volatile.Write(ref _latest, Silence);
            while (!token.IsCancellationRequested)
            {
                capture.GetNextPacketSize(out var packetSize);
                while (packetSize > 0 && !token.IsCancellationRequested)
                {
                    capture.GetBuffer(out var data, out var frames, out var flags, out _, out _);
                    try
                    {
                        if ((flags & 1) != 0) analyzer.Reset(); // discontinuity
                        var byteCount = checked((int)frames * format.BlockAlign);
                        if (byteCount > 2 * 1024 * 1024) throw new NotSupportedException("Audio packet too large.");
                        if (buffer.Length < byteCount) buffer = new byte[byteCount];
                        var silent = (flags & 2) != 0;
                        if (!silent) Marshal.Copy(data, buffer, 0, byteCount);
                        byte[]? bands = null;
                        for (var frame = 0; frame < frames; frame++)
                        {
                            var sample = silent ? 0 : format.ReadMono(buffer.AsSpan(frame * format.BlockAlign, format.BlockAlign));
                            bands = analyzer.Push(sample) ?? bands;
                        }
                        Interlocked.Exchange(ref _lastData, Stopwatch.GetTimestamp());
                        if (bands is not null) Volatile.Write(ref _latest, new SpectrumFrame(true, bands));
                    }
                    finally { capture.ReleaseBuffer(frames); }
                    capture.GetNextPacketSize(out packetSize);
                }
                if (deviceCheck.ElapsedMilliseconds >= 1000)
                {
                    var sameDevice = WindowsAudio.WithEndpoint(current =>
                    {
                        current.GetId(out var id);
                        return id == endpointId;
                    });
                    if (!sameDevice) throw new InvalidOperationException("Default playback device changed.");
                    deviceCheck.Restart();
                }
                token.WaitHandle.WaitOne(10);
            }
        }
        finally
        {
            if (started)
            {
                try { ((IAudioClient)clientInstance).Stop(); }
                catch (COMException) { }
            }
            if (captureInstance is not null) Marshal.ReleaseComObject(captureInstance);
            if (formatPointer != 0) Marshal.FreeCoTaskMem(formatPointer);
            Marshal.ReleaseComObject(clientInstance);
        }
    }

    [ComImport, Guid("1CB9AD4C-DBFA-4C32-B178-C2F568A703B2"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IAudioClient
    {
        void Initialize(int mode, uint flags, long duration, long periodicity, nint format, nint session);
        void GetBufferSize(out uint frames);
        void GetStreamLatency(out long latency);
        void GetCurrentPadding(out uint frames);
        [PreserveSig] int IsFormatSupported(int mode, nint format, out nint closest);
        void GetMixFormat(out nint format);
        void GetDevicePeriod(out long defaultPeriod, out long minimumPeriod);
        void Start();
        void Stop();
        void Reset();
        void SetEventHandle(nint handle);
        void GetService(ref Guid id, [MarshalAs(UnmanagedType.IUnknown)] out object instance);
    }

    [ComImport, Guid("C8ADBD64-E71E-48A0-A4DE-185C395CD317"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IAudioCaptureClient
    {
        void GetBuffer(out nint data, out uint frames, out uint flags, out ulong position, out ulong qpc);
        void ReleaseBuffer(uint frames);
        void GetNextPacketSize(out uint frames);
    }
}
