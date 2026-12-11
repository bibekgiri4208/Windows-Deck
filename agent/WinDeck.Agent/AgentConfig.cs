using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace WinDeck.Agent;

/// <summary>
/// Persistent agent settings. Lives in %APPDATA%\WinDeck\agent.json.
/// </summary>
internal sealed class AgentConfig
{
    private static readonly string Folder = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
        "WinDeck");

    internal static readonly string FilePath = Path.Combine(Folder, "agent.json");

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        WriteIndented = true,
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        PropertyNameCaseInsensitive = true,
    };

    private readonly object _gate = new();

    public int Port { get; set; } = 47800;

    public int DiscoveryPort { get; set; } = 47801;

    public string DisplayName { get; set; } = Environment.MachineName;

    public string? AuthToken { get; set; }

    public string? PairingPin { get; set; }

    public List<string> PairedDevices { get; set; } = [];

    public bool IsPaired => !string.IsNullOrWhiteSpace(AuthToken);

    public string[] GetPairedDevices()
    {
        lock (_gate)
        {
            return PairedDevices.ToArray();
        }
    }

    public static AgentConfig Load()
    {
        Directory.CreateDirectory(Folder);

        AgentConfig config;
        if (File.Exists(FilePath))
        {
            try
            {
                config = JsonSerializer.Deserialize<AgentConfig>(
                    File.ReadAllText(FilePath),
                    JsonOptions) ?? new AgentConfig();
            }
            catch (JsonException)
            {
                config = new AgentConfig();
            }
        }
        else
        {
            config = new AgentConfig();
        }

        if (string.IsNullOrWhiteSpace(config.DisplayName))
        {
            config.DisplayName = Environment.MachineName;
        }

        if (!config.IsPaired)
        {
            config.EnsurePairingPin();
        }

        return config;
    }

    public void Save()
    {
        lock (_gate)
        {
            SaveLocked();
        }
    }

    public string EnsurePairingPin()
    {
        lock (_gate)
        {
            if (string.IsNullOrWhiteSpace(PairingPin))
            {
                PairingPin = CreatePin();
                SaveLocked();
            }

            return PairingPin;
        }
    }

    public string CreatePairingPin()
    {
        lock (_gate)
        {
            PairingPin = CreatePin();
            SaveLocked();
            return PairingPin;
        }
    }

    /// <summary>
    /// Exchanges a pairing PIN for a long-lived token. Returns null when the
    /// PIN is wrong or no pairing is currently open.
    /// </summary>
    public string? Pair(string? pin, string? device)
    {
        lock (_gate)
        {
            if (string.IsNullOrWhiteSpace(PairingPin) || string.IsNullOrWhiteSpace(pin))
            {
                return null;
            }

            if (!FixedTimeEquals(PairingPin, pin.Trim()))
            {
                return null;
            }

            var token = Convert.ToHexString(RandomNumberGenerator.GetBytes(32));
            AuthToken = token;
            PairingPin = null;

            var name = string.IsNullOrWhiteSpace(device) ? "Unknown device" : device.Trim();
            if (!PairedDevices.Contains(name, StringComparer.OrdinalIgnoreCase))
            {
                PairedDevices.Add(name);
            }

            SaveLocked();
            return token;
        }
    }

    public bool ValidateToken(string? token)
    {
        lock (_gate)
        {
            return !string.IsNullOrWhiteSpace(AuthToken)
                && !string.IsNullOrWhiteSpace(token)
                && FixedTimeEquals(AuthToken, token);
        }
    }

    private void SaveLocked()
    {
        Directory.CreateDirectory(Folder);
        File.WriteAllText(FilePath, JsonSerializer.Serialize(this, JsonOptions));
    }

    private static string CreatePin()
        => RandomNumberGenerator.GetInt32(0, 1_000_000).ToString("D6");

    private static bool FixedTimeEquals(string left, string right)
    {
        var a = Encoding.UTF8.GetBytes(left);
        var b = Encoding.UTF8.GetBytes(right);
        return a.Length == b.Length && CryptographicOperations.FixedTimeEquals(a, b);
    }
}
