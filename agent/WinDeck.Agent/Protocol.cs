using System.Text.Json;

namespace WinDeck.Agent;

/// <summary>
/// Incoming message envelope. Every field is optional so the same class can
/// parse auth, pair, invoke, subscribe and ping messages.
/// </summary>
internal sealed class ClientMessage
{
    public string? Id { get; set; }

    public string? Type { get; set; }

    public string? Action { get; set; }

    public string? Event { get; set; }

    public int? IntervalMs { get; set; }

    public bool ShortcutIcons { get; set; }

    public bool PrefetchShortcutIcons { get; set; }

    public int? ShortcutIconSize { get; set; }

    public string? Token { get; set; }

    public string? Pin { get; set; }

    public string? Device { get; set; }

    public JsonElement? Payload { get; set; }
}

internal static class ProtocolJson
{
    public static readonly JsonSerializerOptions Options = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        PropertyNameCaseInsensitive = true,
    };
}
