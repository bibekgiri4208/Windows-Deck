using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using WinDeck.Agent.Native;

namespace WinDeck.Agent;

internal sealed record MemoryInfo(ulong TotalBytes, ulong UsedBytes, double UsedPercent);

internal sealed record DriveInfoSnapshot(
    string Name,
    string Label,
    string Type,
    ulong TotalBytes,
    ulong FreeBytes);

internal sealed record BatteryInfo(bool Present, int? Percent, bool Charging);

internal sealed record NetworkInfo(
    string Name,
    string Type,
    string? Ipv4,
    string? Ipv6);

/// <summary>
/// Collects a snapshot of machine telemetry. CPU usage is computed from the
/// delta between successive <c>GetSystemTimes</c> calls, so repeated snapshots
/// are cheap.
/// </summary>
internal sealed class TelemetryProvider
{
    private readonly object _cpuGate = new();
    private readonly GpuProvider _gpu = new();
    private readonly ShortcutActivity _shortcutActivity = new();
    private ulong _previousIdle;
    private ulong _previousKernel;
    private ulong _previousUser;
    private bool _hasCpuSample;
    public ChromeTabActivity ChromeTabs { get; } = new();

    public object Snapshot(DeckState? deck = null, string[]? shortcutIconIds = null)
    {
        var memory = ReadMemory();
        var cpuPercent = ReadCpuPercent();
        var gpus = _gpu.Snapshot();
        var drives = ReadDrives();
        var battery = ReadBattery();
        var networks = ReadNetworks();

        return new
        {
            machine = Environment.MachineName,
            user = Environment.UserName,
            os = RuntimeInformation.OSDescription,
            osVersion = Environment.OSVersion.VersionString,
            processor = Environment.GetEnvironmentVariable("PROCESSOR_IDENTIFIER") ?? "Unknown",
            cpuName = ReadCpuName(),
            uptimeSeconds = Environment.TickCount64 / 1000,
            cpuPercent = Math.Round(cpuPercent, 1),
            gpus,
            memory,
            drives,
            battery,
            networks,
            audio = WindowsAudio.Read(),
            appGrid = deck?.Active.Layout,
            shortcuts = deck?.Active.Shortcuts is { } shortcuts
                ? DeckSlots.Normalize(shortcuts).Select(item => new ShortcutTile(item.Id, item.Name, item.Icon, item.Slot!.Value)).ToArray()
                : null,
            shortcutIconIds,
            openShortcutIds = deck is null ? null : _shortcutActivity.OpenShortcutIds(deck)
                .Concat(ChromeTabs.OpenShortcutIds).Distinct().ToArray(),
            activeProfileId = deck?.Active.Id,
            profiles = deck?.Profiles.Select(profile => new DeckProfileSummary(profile.Id, profile.Name)).ToArray(),
        };
    }

    private static string ReadCpuName()
    {
        try
        {
            using var key = Microsoft.Win32.Registry.LocalMachine.OpenSubKey(
                @"HARDWARE\DESCRIPTION\System\CentralProcessor\0");
            var name = key?.GetValue("ProcessorNameString") as string;
            if (!string.IsNullOrWhiteSpace(name))
            {
                return name.Trim();
            }
        }
        catch (Exception)
        {
            // Registry access is unavailable; fall back to the environment.
        }

        return Environment.GetEnvironmentVariable("PROCESSOR_IDENTIFIER") ?? "Unknown CPU";
    }

    private static MemoryInfo ReadMemory()
    {
        var status = new NativeMethods.MemoryStatusEx
        {
            Length = (uint)Marshal.SizeOf<NativeMethods.MemoryStatusEx>(),
        };

        if (!NativeMethods.GlobalMemoryStatusEx(ref status) || status.TotalPhys == 0)
        {
            return new MemoryInfo(0, 0, 0);
        }

        var used = status.TotalPhys - status.AvailPhys;
        var percent = used * 100.0 / status.TotalPhys;
        return new MemoryInfo(status.TotalPhys, used, Math.Round(percent, 1));
    }

    private double ReadCpuPercent()
    {
        if (!NativeMethods.GetSystemTimes(out var idleTime, out var kernelTime, out var userTime))
        {
            return 0;
        }

        var idle = idleTime.ToUInt64();
        var kernel = kernelTime.ToUInt64();
        var user = userTime.ToUInt64();

        lock (_cpuGate)
        {
            if (!_hasCpuSample)
            {
                _previousIdle = idle;
                _previousKernel = kernel;
                _previousUser = user;
                _hasCpuSample = true;
                return 0;
            }

            var deltaIdle = idle - _previousIdle;
            var deltaKernel = kernel - _previousKernel;
            var deltaUser = user - _previousUser;

            _previousIdle = idle;
            _previousKernel = kernel;
            _previousUser = user;

            // Kernel time already includes idle time.
            var total = deltaKernel + deltaUser;
            if (total == 0)
            {
                return 0;
            }

            var busy = total - deltaIdle;
            return Math.Clamp(busy * 100.0 / total, 0, 100);
        }
    }

    private static List<DriveInfoSnapshot> ReadDrives()
    {
        var drives = new List<DriveInfoSnapshot>();

        try
        {
            foreach (var drive in DriveInfo.GetDrives())
            {
                if (!drive.IsReady)
                {
                    continue;
                }

                if (drive.DriveType is not (DriveType.Fixed or DriveType.Removable or DriveType.Network))
                {
                    continue;
                }

                string label;
                try
                {
                    label = drive.VolumeLabel.Trim();
                }
                catch (IOException)
                {
                    label = string.Empty;
                }

                // Unlabelled volumes (a fresh Windows install leaves C: blank)
                // would otherwise render as a bare drive letter. Mirror what
                // Explorer shows for them.
                if (label.Length == 0)
                {
                    label = drive.DriveType switch
                    {
                        DriveType.Fixed => "Local Disk",
                        DriveType.Removable => "Removable Disk",
                        DriveType.Network => "Network Drive",
                        _ => "Drive",
                    };
                }

                drives.Add(new DriveInfoSnapshot(
                    drive.Name.TrimEnd('\\'),
                    label,
                    drive.DriveType.ToString(),
                    (ulong)drive.TotalSize,
                    (ulong)drive.AvailableFreeSpace));
            }
        }
        catch (IOException)
        {
            // A drive disappeared while we were enumerating it.
        }

        return drives;
    }

    private static BatteryInfo ReadBattery()
    {
        try
        {
            var status = SystemInformation.PowerStatus;
            var percent = status.BatteryLifePercent;
            var hasPercent = percent is >= 0 and <= 1;
            var present = status.BatteryChargeStatus != BatteryChargeStatus.NoSystemBattery;

            return new BatteryInfo(
                present,
                hasPercent ? (int)Math.Round(percent * 100) : null,
                status.PowerLineStatus == PowerLineStatus.Online);
        }
        catch (Exception)
        {
            return new BatteryInfo(false, null, false);
        }
    }

    private static List<NetworkInfo> ReadNetworks()
    {
        var result = new List<NetworkInfo>();

        foreach (var network in NetworkInterface.GetAllNetworkInterfaces())
        {
            if (network.OperationalStatus != OperationalStatus.Up
                || network.NetworkInterfaceType == NetworkInterfaceType.Loopback)
            {
                continue;
            }

            try
            {
                var addresses = network.GetIPProperties().UnicastAddresses;
                var ipv4 = addresses
                    .FirstOrDefault(a => a.Address.AddressFamily == AddressFamily.InterNetwork)
                    ?.Address.ToString();
                var ipv6 = addresses
                    .FirstOrDefault(a => a.Address.AddressFamily == AddressFamily.InterNetworkV6)
                    ?.Address.ToString();

                result.Add(new NetworkInfo(
                    network.Name,
                    network.NetworkInterfaceType.ToString(),
                    ipv4,
                    ipv6));
            }
            catch (NetworkInformationException)
            {
                // Interface went away between enumeration and query.
            }
        }

        return result;
    }
}
