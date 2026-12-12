using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace WinDeck.Agent;

internal sealed record AppGridLayout(int Rows, int Columns, Guid Revision)
{
    public static IReadOnlyList<(int Rows, int Columns)> Presets { get; } =
        [(2, 4), (2, 5), (3, 4), (3, 5)];
}

internal sealed record DeckProfile(string Id, string Name, AppGridLayout? Layout, DeckShortcut[]? Shortcuts)
{
    public override string ToString() => Name;
}

internal sealed record DeckState(DeckProfile Active, IReadOnlyList<DeckProfile> Profiles);
internal sealed record DeckProfileSummary(string Id, string Name);

/// <summary>
/// Persistent agent settings. Lives in %APPDATA%\WinDeck\agent.json.
/// </summary>
internal sealed class AgentConfig
{
    internal const int MaxShortcuts = 15;
    internal const int MaxProfiles = 4;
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
    private string _storagePath = FilePath;

    public int Port { get; set; } = 47800;

    public int DiscoveryPort { get; set; } = 47801;

    public string DisplayName { get; set; } = Environment.MachineName;

    public string? AuthToken { get; set; }

    public string? PairingPin { get; set; }

    public List<string> PairedDevices { get; set; } = [];

    [JsonInclude]
    public AppGridLayout? AppGrid { get; private set; }

    [JsonInclude]
    public DeckShortcut[]? Shortcuts { get; private set; }

    [JsonInclude]
    public DeckProfile[]? Profiles { get; private set; }

    [JsonInclude]
    public string? ActiveProfileId { get; private set; }

    [JsonInclude]
    public DeckShortcut[]? ChromeLinks { get; private set; }

    public bool IsPaired => !string.IsNullOrWhiteSpace(AuthToken);

    public IReadOnlyList<DeckShortcut> GetChromeLinks()
    {
        lock (_gate)
        {
            return ChromeLinks ?? [];
        }
    }

    public DeckShortcut AddChromeLink(string name, string url)
    {
        var shortcut = ShortcutCatalog.CreateChromeLink(name, url);
        lock (_gate)
        {
            var previous = ChromeLinks;
            ChromeLinks = [.. previous ?? [], shortcut];
            try
            {
                SaveLocked();
            }
            catch
            {
                ChromeLinks = previous;
                throw;
            }
            return shortcut;
        }
    }

    public DeckState GetDeck()
    {
        lock (_gate)
        {
            return GetDeckLocked();
        }
    }

    private DeckState GetDeckLocked()
    {
        DeckProfile[] profiles = Profiles is { Length: > 0 }
            ? Profiles
            : [new DeckProfile("default", "Default", AppGrid, Shortcuts)];
        return new DeckState(profiles.FirstOrDefault(profile => profile.Id == ActiveProfileId) ?? profiles[0], profiles);
    }

    public DeckProfile SaveProfile(DeckProfile profile, bool activate)
    {
        if (string.IsNullOrWhiteSpace(profile.Name) || profile.Name.Length > 32)
        {
            throw new ArgumentException("Enter a profile name of 1–32 characters.");
        }
        if (profile.Shortcuts is { Length: > MaxShortcuts } ||
            profile.Layout is { } layout && !AppGridLayout.Presets.Contains((layout.Rows, layout.Columns)))
        {
            throw new ArgumentException("This profile has an unsupported grid or shortcut count.");
        }
        if (profile.Shortcuts is { } shortcuts)
            profile = profile with { Shortcuts = DeckSlots.Normalize(shortcuts) };

        lock (_gate)
        {
            var deck = GetDeckLocked();
            var profiles = deck.Profiles.ToList();
            if (profiles.Any(item => item.Id != profile.Id &&
                item.Name.Equals(profile.Name, StringComparison.CurrentCultureIgnoreCase)))
            {
                throw new ArgumentException("A profile with that name already exists.");
            }
            var index = profiles.FindIndex(item => item.Id == profile.Id);
            if (index < 0)
            {
                if (profiles.Count >= MaxProfiles)
                {
                    throw new ArgumentException($"You can save up to {MaxProfiles} profiles.");
                }
                profiles.Add(profile);
            }
            else
            {
                profiles[index] = profile;
            }
            SaveProfilesLocked(profiles.ToArray(), activate ? profile.Id : deck.Active.Id);
            return profile;
        }
    }

    public void ActivateProfile(string id)
    {
        lock (_gate)
        {
            var deck = GetDeckLocked();
            var profile = deck.Profiles.FirstOrDefault(item => item.Id == id)
                ?? throw new InvalidOperationException("This grid profile no longer exists.");
            if (profile.Id == deck.Active.Id) return;

            // An untouched migrated profile did not have a PC-saved layout.
            // Give it a concrete default when it is activated from another profile.
            var profiles = deck.Profiles.Select(item => item.Id == id && item.Layout is null
                ? item with { Layout = new AppGridLayout(2, 4, Guid.NewGuid()) }
                : item).ToArray();
            SaveProfilesLocked(profiles, id);
        }
    }

    public void DeleteProfile(string id)
    {
        lock (_gate)
        {
            var deck = GetDeckLocked();
            var profiles = deck.Profiles.Where(item => item.Id != id).ToArray();
            if (profiles.Length == 0)
            {
                throw new InvalidOperationException("Keep at least one grid profile.");
            }
            var active = deck.Active.Id == id ? profiles[0] : deck.Active;
            if (active.Id != deck.Active.Id && active.Layout is null)
            {
                profiles[0] = active with { Layout = new AppGridLayout(2, 4, Guid.NewGuid()) };
            }
            SaveProfilesLocked(profiles, active.Id);
        }
    }

    private void SaveProfilesLocked(DeckProfile[] profiles, string activeId)
    {
        var previous = (Profiles, ActiveProfileId);
        Profiles = profiles;
        ActiveProfileId = activeId;
        try
        {
            SaveLocked();
        }
        catch
        {
            (Profiles, ActiveProfileId) = previous;
            throw;
        }
    }

    public (string? Pin, string[] Devices) GetPairingStatus()
    {
        lock (_gate)
        {
            return (string.IsNullOrWhiteSpace(PairingPin) ? null : PairingPin, PairedDevices.ToArray());
        }
    }

    public static AgentConfig Load(string? storagePath = null)
    {
        var path = Path.GetFullPath(storagePath ?? FilePath);
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        AgentConfig config;
        if (File.Exists(path))
        {
            try
            {
                config = JsonSerializer.Deserialize<AgentConfig>(
                    File.ReadAllText(path),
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
        config._storagePath = path;

        if (string.IsNullOrWhiteSpace(config.DisplayName))
        {
            config.DisplayName = Environment.MachineName;
        }

        if (config.AppGrid is { } grid &&
            (grid.Revision == Guid.Empty || !AppGridLayout.Presets.Contains((grid.Rows, grid.Columns))))
        {
            config.AppGrid = null;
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
            var previous = PairingPin;
            PairingPin = CreatePin();
            try
            {
                SaveLocked();
            }
            catch
            {
                PairingPin = previous;
                throw;
            }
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
        Directory.CreateDirectory(Path.GetDirectoryName(_storagePath)!);
        var tempPath = _storagePath + ".tmp";
        File.WriteAllText(tempPath, JsonSerializer.Serialize(this, JsonOptions));
        File.Move(tempPath, _storagePath, overwrite: true);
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
