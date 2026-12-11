using System.Globalization;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;

namespace WinDeck.Agent;

internal sealed record GpuSnapshot(
    string Name,
    string Kind,
    double UsagePercent,
    ulong DedicatedVideoMemory);

/// <summary>
/// Reads installed GPUs through DXGI and their utilisation through the PDH
/// "GPU Engine" performance counters. Everything here is in-box Windows API,
/// so the agent keeps its no-NuGet-package footprint.
/// </summary>
internal sealed class GpuProvider
{
    private const uint PdhFmtDouble = 0x00000200;
    private const uint PdhMoreData = 0x800007D2;
    private const uint PdhValidData = 0x00000000;
    private const uint PdhNewData = 0x00000001;

    private static readonly Guid IidIdxgiFactory1 =
        new("770aae78-f26f-4dba-a829-253c83d1b387");

    // iGPUs report little or no dedicated VRAM; real add-in cards report at
    // least a few hundred MB. The threshold keeps low-end cards out of the
    // integrated bucket.
    private const ulong DedicatedMemoryThreshold = 256UL * 1024 * 1024;

    private static readonly Regex LuidPattern = new(
        @"luid_(0x[0-9A-Fa-f]+)_(0x[0-9A-Fa-f]+)",
        RegexOptions.Compiled | RegexOptions.CultureInvariant);

    private readonly object _gate = new();
    private readonly List<AdapterInfo> _adapters = new();

    private bool _adaptersLoaded;
    private bool _pdhReady;
    private IntPtr _query;
    private IntPtr _counter;
    private Dictionary<string, double> _usageByLuid = new(StringComparer.OrdinalIgnoreCase);

    public List<GpuSnapshot> Snapshot()
    {
        lock (_gate)
        {
            EnsureAdapters();
            if (_adapters.Count == 0)
            {
                return [];
            }

            EnsurePdh();
            var usage = ReadUsage();

            var result = new List<GpuSnapshot>(_adapters.Count);
            foreach (var adapter in _adapters)
            {
                usage.TryGetValue(adapter.LuidKey, out var percent);
                result.Add(new GpuSnapshot(
                    adapter.Name,
                    adapter.Dedicated
                        ? "dedicated"
                        : "integrated",
                    Math.Round(Math.Clamp(percent, 0, 100), 1),
                    adapter.DedicatedVideoMemory));
            }

            // Prefer real GPUs, then the biggest dedicated card, so the phone
            // can simply take the first entry as the primary GPU.
            result.Sort((a, b) =>
            {
                var byKind = KindRank(b.Kind).CompareTo(KindRank(a.Kind));
                if (byKind != 0)
                {
                    return byKind;
                }

                return b.DedicatedVideoMemory.CompareTo(a.DedicatedVideoMemory);
            });

            return result;
        }
    }

    private static int KindRank(string kind) => kind == "dedicated" ? 1 : 0;

    private void EnsureAdapters()
    {
        if (_adaptersLoaded)
        {
            return;
        }

        var iid = IidIdxgiFactory1;
        var hr = CreateDXGIFactory1(ref iid, out var factory);
        if (hr < 0 || factory == IntPtr.Zero)
        {
            // Leave _adaptersLoaded false so the next telemetry tick retries.
            // GPU drivers can still be initialising when the agent starts.
            return;
        }

        try
        {
            var enumAdapters = GetDelegate<EnumAdapters1Delegate>(factory, 12);
            var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

            for (uint index = 0; ; index++)
            {
                var enumHr = enumAdapters(factory, index, out var adapter);
                if (enumHr < 0 || adapter == IntPtr.Zero)
                {
                    break;
                }

                try
                {
                    var getDesc = GetDelegate<GetDesc1Delegate>(adapter, 10);
                    if (getDesc(adapter, out var desc) < 0)
                    {
                        continue;
                    }

                    var isSoftware = (desc.Flags & 2) != 0;
                    var name = (desc.Description ?? string.Empty).Trim();
                    if (isSoftware
                        || name.Length == 0
                        || name.Contains("Microsoft Basic Render", StringComparison.OrdinalIgnoreCase))
                    {
                        continue;
                    }

                    if (!seen.Add(name))
                    {
                        continue;
                    }

                    var dedicatedMemory = desc.DedicatedVideoMemory.ToUInt64();
                    _adapters.Add(new AdapterInfo(
                        name,
                        LuidKey(desc.AdapterLuid),
                        dedicatedMemory >= DedicatedMemoryThreshold,
                        dedicatedMemory));
                }
                finally
                {
                    Release(adapter);
                }
            }
        }
        finally
        {
            Release(factory);
        }

        // Only cache a successful, non-empty enumeration. An empty result may
        // mean the driver is not ready yet, so retry on the next snapshot.
        if (_adapters.Count > 0)
        {
            _adaptersLoaded = true;
        }
    }

    private void EnsurePdh()
    {
        if (_pdhReady || _query != IntPtr.Zero)
        {
            return;
        }

        _pdhReady = true;

        if (PdhOpenQuery(null, UIntPtr.Zero, out _query) != 0)
        {
            _query = IntPtr.Zero;
            return;
        }

        if (PdhAddEnglishCounter(
                _query,
                @"\GPU Engine(*)\Utilization Percentage",
                UIntPtr.Zero,
                out _counter) != 0)
        {
            PdhCloseQuery(_query);
            _query = IntPtr.Zero;
            _counter = IntPtr.Zero;
        }
    }

    private Dictionary<string, double> ReadUsage()
    {
        if (_query == IntPtr.Zero || _counter == IntPtr.Zero)
        {
            return _usageByLuid;
        }

        if (PdhCollectQueryData(_query) != 0)
        {
            return _usageByLuid;
        }

        uint bufferSize = 0;
        var status = PdhGetFormattedCounterArray(
            _counter,
            PdhFmtDouble,
            ref bufferSize,
            out var itemCount,
            IntPtr.Zero);

        if (status != PdhMoreData || bufferSize == 0 || itemCount == 0)
        {
            return _usageByLuid;
        }

        var buffer = Marshal.AllocHGlobal((int)bufferSize);
        try
        {
            status = PdhGetFormattedCounterArray(
                _counter,
                PdhFmtDouble,
                ref bufferSize,
                out itemCount,
                buffer);

            if (status != 0)
            {
                return _usageByLuid;
            }

            var itemSize = Marshal.SizeOf<PdhFmtCounterValueItem>();
            var usage = new Dictionary<string, double>(StringComparer.OrdinalIgnoreCase);

            for (var index = 0; index < itemCount; index++)
            {
                var item = Marshal.PtrToStructure<PdhFmtCounterValueItem>(
                    IntPtr.Add(buffer, index * itemSize));

                if (item.FmtValue.CStatus is not (PdhValidData or PdhNewData))
                {
                    continue;
                }

                var instanceName = Marshal.PtrToStringUni(item.Name);
                if (string.IsNullOrEmpty(instanceName))
                {
                    continue;
                }

                var match = LuidPattern.Match(instanceName);
                if (!match.Success)
                {
                    continue;
                }

                if (!TryParseHex(match.Groups[1].Value, out var high)
                    || !TryParseHex(match.Groups[2].Value, out var low))
                {
                    continue;
                }

                var key = LuidKey(unchecked((int)high), low);
                usage.TryGetValue(key, out var current);
                usage[key] = current + Math.Max(0, item.FmtValue.DoubleValue);
            }

            _usageByLuid = usage;
        }
        finally
        {
            Marshal.FreeHGlobal(buffer);
        }

        return _usageByLuid;
    }

    private static bool TryParseHex(string value, out uint result)
    {
        var text = value.StartsWith("0x", StringComparison.OrdinalIgnoreCase)
            ? value[2..]
            : value;

        return uint.TryParse(
            text,
            NumberStyles.HexNumber,
            CultureInfo.InvariantCulture,
            out result);
    }

    private static string LuidKey(Luid luid) =>
        LuidKey(luid.HighPart, luid.LowPart);

    private static string LuidKey(int high, uint low) =>
        $"{unchecked((uint)high):X8}:{low:X8}";

    private static T GetDelegate<T>(IntPtr comObject, int vtableIndex)
        where T : Delegate
    {
        var vtable = Marshal.ReadIntPtr(comObject);
        var function = Marshal.ReadIntPtr(vtable, vtableIndex * IntPtr.Size);
        return Marshal.GetDelegateForFunctionPointer<T>(function);
    }

    private static void Release(IntPtr comObject)
    {
        if (comObject == IntPtr.Zero)
        {
            return;
        }

        var release = GetDelegate<ReleaseDelegate>(comObject, 2);
        release(comObject);
    }

    private sealed record AdapterInfo(
        string Name,
        string LuidKey,
        bool Dedicated,
        ulong DedicatedVideoMemory);

    [StructLayout(LayoutKind.Sequential)]
    private struct Luid
    {
        public uint LowPart;
        public int HighPart;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct AdapterDesc1
    {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)]
        public string Description;

        public uint VendorId;
        public uint DeviceId;
        public uint SubSysId;
        public uint Revision;
        public UIntPtr DedicatedVideoMemory;
        public UIntPtr DedicatedSystemMemory;
        public UIntPtr SharedSystemMemory;
        public Luid AdapterLuid;
        public uint Flags;
    }

    [StructLayout(LayoutKind.Explicit)]
    private struct PdhFmtCounterValue
    {
        [FieldOffset(0)]
        public uint CStatus;

        [FieldOffset(8)]
        public double DoubleValue;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct PdhFmtCounterValueItem
    {
        public IntPtr Name;
        public PdhFmtCounterValue FmtValue;
    }

    [UnmanagedFunctionPointer(CallingConvention.StdCall)]
    private delegate int EnumAdapters1Delegate(
        IntPtr thisPtr,
        uint index,
        out IntPtr adapter);

    [UnmanagedFunctionPointer(CallingConvention.StdCall)]
    private delegate int GetDesc1Delegate(
        IntPtr thisPtr,
        out AdapterDesc1 description);

    [UnmanagedFunctionPointer(CallingConvention.StdCall)]
    private delegate int ReleaseDelegate(IntPtr thisPtr);

    [DllImport("dxgi.dll", ExactSpelling = true)]
    private static extern int CreateDXGIFactory1(
        ref Guid riid,
        out IntPtr factory);

    [DllImport("pdh.dll", EntryPoint = "PdhOpenQueryW", CharSet = CharSet.Unicode)]
    private static extern uint PdhOpenQuery(
        string? dataSource,
        UIntPtr userData,
        out IntPtr query);

    [DllImport("pdh.dll", EntryPoint = "PdhAddEnglishCounterW", CharSet = CharSet.Unicode)]
    private static extern uint PdhAddEnglishCounter(
        IntPtr query,
        string fullCounterPath,
        UIntPtr userData,
        out IntPtr counter);

    [DllImport("pdh.dll")]
    private static extern uint PdhCollectQueryData(IntPtr query);

    [DllImport("pdh.dll", EntryPoint = "PdhGetFormattedCounterArrayW", CharSet = CharSet.Unicode)]
    private static extern uint PdhGetFormattedCounterArray(
        IntPtr counter,
        uint format,
        ref uint bufferSize,
        out uint itemCount,
        IntPtr itemBuffer);

    [DllImport("pdh.dll")]
    private static extern uint PdhCloseQuery(IntPtr query);
}
