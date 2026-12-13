using System.Runtime.InteropServices;

namespace WinDeck.Agent.Native;

internal sealed record AudioSnapshot(bool Available, double Volume, bool Muted, double Peak);

/// <summary>Default Windows playback endpoint volume and level readback.</summary>
internal static class WindowsAudio
{
    private const uint Context = 23; // CLSCTX_ALL
    private static readonly Guid VolumeId = new("5CDF2C82-841E-4546-9722-0CF74078229A");
    private static readonly Guid MeterId = new("C02216F6-8C67-4B5B-9D00-D008E73E0064");

    public static AudioSnapshot Read()
    {
        try { return WithEndpoint(ReadEndpoint); }
        catch (Exception error) when (error is COMException or InvalidCastException)
        {
            return new AudioSnapshot(false, 0, false, 0);
        }
    }

    public static AudioSnapshot Set(double? level, bool? muted)
    {
        if (level is null && muted is null) throw new ArgumentException("Supply a volume level or mute state.");
        if (level is { } value && (!double.IsFinite(value) || value < 0 || value > 100))
            throw new ArgumentException("Volume level must be between 0 and 100.");
        return WithEndpoint(endpoint =>
        {
            var id = VolumeId;
            endpoint.Activate(ref id, Context, 0, out var instance);
            try
            {
                var volume = (IAudioEndpointVolume)instance;
                var context = Guid.Empty;
                if (level is { } percent)
                    volume.SetMasterVolumeLevelScalar((float)(percent / 100), ref context);
                if (muted is { } silence) volume.SetMute(silence, ref context);
            }
            finally { Marshal.ReleaseComObject(instance); }
            return ReadEndpoint(endpoint);
        });
    }

    private static AudioSnapshot ReadEndpoint(IMMDevice endpoint)
    {
        var id = VolumeId;
        endpoint.Activate(ref id, Context, 0, out var instance);
        try
        {
            var volume = (IAudioEndpointVolume)instance;
            volume.GetMasterVolumeLevelScalar(out var level);
            volume.GetMute(out var muted);
            var peak = 0f;
            object? meterInstance = null;
            try
            {
                var meterId = MeterId;
                endpoint.Activate(ref meterId, Context, 0, out meterInstance);
                ((IAudioMeterInformation)meterInstance).GetPeakValue(out peak);
            }
            catch (COMException) { /* Volume still works on endpoints without a meter. */ }
            finally { if (meterInstance is not null) Marshal.ReleaseComObject(meterInstance); }
            return new AudioSnapshot(true, Math.Round(Math.Clamp(level, 0, 1) * 100, 1),
                muted, muted ? 0 : Math.Clamp(peak, 0, 1));
        }
        finally { Marshal.ReleaseComObject(instance); }
    }

    internal static T WithEndpoint<T>(Func<IMMDevice, T> action)
    {
        var enumerator = (IMMDeviceEnumerator)new MMDeviceEnumerator();
        IMMDevice? endpoint = null;
        try
        {
            enumerator.GetDefaultAudioEndpoint(0, 1, out endpoint); // eRender, eMultimedia
            return action(endpoint);
        }
        finally
        {
            if (endpoint is not null) Marshal.ReleaseComObject(endpoint);
            Marshal.ReleaseComObject(enumerator);
        }
    }

    [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]
    private class MMDeviceEnumerator { }

    [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IMMDeviceEnumerator
    {
        void EnumAudioEndpoints(int flow, uint stateMask, out nint devices);
        void GetDefaultAudioEndpoint(int flow, int role, out IMMDevice device);
    }

    [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IMMDevice
    {
        void Activate(ref Guid id, uint context, nint parameters, [MarshalAs(UnmanagedType.IUnknown)] out object instance);
        void OpenPropertyStore(uint access, out nint properties);
        void GetId([MarshalAs(UnmanagedType.LPWStr)] out string id);
        void GetState(out uint state);
    }

    // Vtable order must include the methods preceding scalar volume and mute.
    [ComImport, Guid("5CDF2C82-841E-4546-9722-0CF74078229A"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IAudioEndpointVolume
    {
        void RegisterControlChangeNotify(nint callback);
        void UnregisterControlChangeNotify(nint callback);
        void GetChannelCount(out uint channels);
        void SetMasterVolumeLevel(float level, ref Guid context);
        void SetMasterVolumeLevelScalar(float level, ref Guid context);
        void GetMasterVolumeLevel(out float level);
        void GetMasterVolumeLevelScalar(out float level);
        void SetChannelVolumeLevel(uint channel, float level, ref Guid context);
        void SetChannelVolumeLevelScalar(uint channel, float level, ref Guid context);
        void GetChannelVolumeLevel(uint channel, out float level);
        void GetChannelVolumeLevelScalar(uint channel, out float level);
        void SetMute([MarshalAs(UnmanagedType.Bool)] bool muted, ref Guid context);
        void GetMute([MarshalAs(UnmanagedType.Bool)] out bool muted);
    }

    [ComImport, Guid("C02216F6-8C67-4B5B-9D00-D008E73E0064"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IAudioMeterInformation
    {
        void GetPeakValue(out float peak);
    }
}
