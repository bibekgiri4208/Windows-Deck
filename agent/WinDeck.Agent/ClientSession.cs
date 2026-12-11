using System.Net.WebSockets;
using System.Text;
using System.Text.Json;

namespace WinDeck.Agent;

/// <summary>
/// One phone connection. Handles authentication, action requests, and the
/// optional telemetry subscription.
/// </summary>
internal sealed class ClientSession : IAsyncDisposable
{
    private readonly WebSocket _socket;
    private readonly AgentConfig _config;
    private readonly TelemetryProvider _telemetry;
    private readonly Action<string>? _onPaired;
    private readonly SemaphoreSlim _sendLock = new(1, 1);
    private readonly CancellationTokenSource _sessionCts = new();
    private readonly byte[] _receiveBuffer = new byte[8192];

    private bool _authenticated;
    private Task? _telemetryTask;
    private CancellationTokenSource? _telemetryCts;

    public ClientSession(
        WebSocket socket,
        AgentConfig config,
        TelemetryProvider telemetry,
        Action<string>? onPaired)
    {
        _socket = socket;
        _config = config;
        _telemetry = telemetry;
        _onPaired = onPaired;
    }

    public async Task RunAsync(CancellationToken cancellationToken)
    {
        using var linked = CancellationTokenSource.CreateLinkedTokenSource(
            cancellationToken,
            _sessionCts.Token);
        var token = linked.Token;

        try
        {
            await SendAsync(
                new
                {
                    type = "hello",
                    protocol = AgentInfo.Protocol,
                    version = AgentInfo.Version,
                    name = _config.DisplayName,
                    paired = _config.IsPaired,
                },
                token);

            while (!token.IsCancellationRequested && _socket.State == WebSocketState.Open)
            {
                using var message = new MemoryStream();
                WebSocketReceiveResult result;

                do
                {
                    result = await _socket.ReceiveAsync(_receiveBuffer, token);

                    if (result.MessageType == WebSocketMessageType.Close)
                    {
                        await _socket.CloseAsync(
                            WebSocketCloseStatus.NormalClosure,
                            "Closing",
                            token);
                        return;
                    }

                    message.Write(_receiveBuffer, 0, result.Count);
                }
                while (!result.EndOfMessage);

                if (result.MessageType == WebSocketMessageType.Text)
                {
                    var json = Encoding.UTF8.GetString(
                        message.GetBuffer(),
                        0,
                        (int)message.Length);
                    await HandleMessageAsync(json, token);
                }
            }
        }
        catch (OperationCanceledException)
        {
            // Normal shutdown.
        }
        catch (WebSocketException)
        {
            // Phone dropped the connection.
        }
    }

    private async Task HandleMessageAsync(string json, CancellationToken token)
    {
        ClientMessage? message;
        try
        {
            message = JsonSerializer.Deserialize<ClientMessage>(
                json,
                ProtocolJson.Options);
        }
        catch (JsonException)
        {
            await SendErrorAsync(null, "Invalid JSON.", token);
            return;
        }

        if (message?.Type is null)
        {
            await SendErrorAsync(message?.Id, "Missing message type.", token);
            return;
        }

        switch (message.Type)
        {
            case "auth":
                await HandleAuthAsync(message, token);
                break;

            case "pair":
                await HandlePairAsync(message, token);
                break;

            case "invoke":
                await HandleInvokeAsync(message, token);
                break;

            case "subscribe":
                await HandleSubscribeAsync(message, token);
                break;

            case "unsubscribe":
                await HandleUnsubscribeAsync(message, token);
                break;

            case "ping":
                await SendAsync(new { id = message.Id, type = "pong" }, token);
                break;

            default:
                await SendErrorAsync(
                    message.Id,
                    $"Unknown message type '{message.Type}'.",
                    token);
                break;
        }
    }

    private async Task HandleAuthAsync(ClientMessage message, CancellationToken token)
    {
        if (!_config.ValidateToken(message.Token))
        {
            await SendAsync(
                new { type = "authResult", ok = false, error = "Invalid token." },
                token);
            return;
        }

        _authenticated = true;
        await SendAsync(
            new { type = "authResult", ok = true, name = _config.DisplayName },
            token);
    }

    private async Task HandlePairAsync(ClientMessage message, CancellationToken token)
    {
        var newToken = _config.Pair(message.Pin, message.Device);
        if (newToken is null)
        {
            await SendAsync(
                new
                {
                    type = "authResult",
                    ok = false,
                    error = "Invalid or expired pairing code.",
                },
                token);
            return;
        }

        _authenticated = true;
        _onPaired?.Invoke(message.Device ?? "Unknown device");

        await SendAsync(
            new
            {
                type = "authResult",
                ok = true,
                token = newToken,
                name = _config.DisplayName,
            },
            token);
    }

    private async Task HandleInvokeAsync(ClientMessage message, CancellationToken token)
    {
        if (!_authenticated)
        {
            await SendErrorAsync(message.Id, "Not authenticated.", token);
            return;
        }

        try
        {
            var payload = ActionDispatcher.Invoke(
                message.Action,
                message.Payload,
                _telemetry,
                _config);

            await SendAsync(
                new
                {
                    id = message.Id,
                    type = "result",
                    ok = true,
                    payload,
                },
                token);
        }
        catch (Exception exception)
        {
            await SendAsync(
                new
                {
                    id = message.Id,
                    type = "result",
                    ok = false,
                    error = exception.Message,
                },
                token);
        }
    }

    private async Task HandleSubscribeAsync(ClientMessage message, CancellationToken token)
    {
        if (!_authenticated)
        {
            await SendErrorAsync(message.Id, "Not authenticated.", token);
            return;
        }

        if (!string.Equals(message.Event, "telemetry", StringComparison.OrdinalIgnoreCase))
        {
            await SendErrorAsync(
                message.Id,
                $"Unknown event '{message.Event}'.",
                token);
            return;
        }

        var intervalMs = Math.Clamp(message.IntervalMs ?? 1000, 250, 60_000);
        await StopTelemetryAsync();

        _telemetryCts = new CancellationTokenSource();
        var telemetryToken = _telemetryCts.Token;
        Func<DeckShortcut, Task<byte[]?>>? loadIcon = message.ShortcutIcons
            ? message.ShortcutIconSize >= ShortcutIcons.IconSize ? ShortcutIcons.GetAsync : ShortcutIcons.GetLegacyAsync
            : null;
        _telemetryTask = Task.Run(
            () => PushTelemetryAsync(intervalMs, loadIcon, telemetryToken));

        await SendAsync(
            new
            {
                id = message.Id,
                type = "subscribed",
                @event = "telemetry",
                intervalMs,
            },
            token);
    }

    private async Task HandleUnsubscribeAsync(ClientMessage message, CancellationToken token)
    {
        await StopTelemetryAsync();
        await SendAsync(
            new
            {
                id = message.Id,
                type = "unsubscribed",
                @event = "telemetry",
            },
            token);
    }

    private async Task PushTelemetryAsync(int intervalMs, Func<DeckShortcut, Task<byte[]?>>? loadIcon, CancellationToken token)
    {
        using var timer = new PeriodicTimer(TimeSpan.FromMilliseconds(intervalMs));
        var sentIcons = new HashSet<DeckShortcut>();

        try
        {
            while (await timer.WaitForNextTickAsync(token))
            {
                var deck = _config.GetDeck();
                await SendAsync(
                    new
                    {
                        type = "event",
                        @event = "telemetry",
                        payload = _telemetry.Snapshot(deck),
                    },
                    token);
                if (loadIcon is not null) await SendShortcutIconsAsync(deck.Active.Shortcuts ?? [], sentIcons, loadIcon, token);
            }
        }
        catch (OperationCanceledException)
        {
            // Unsubscribed or session closed.
        }
        catch (WebSocketException)
        {
            // Phone disconnected.
        }
        catch (ObjectDisposedException)
        {
            // Session shut down while a send was in flight.
        }
    }

    private async Task SendShortcutIconsAsync(DeckShortcut[] shortcuts, HashSet<DeckShortcut> sent,
        Func<DeckShortcut, Task<byte[]?>> loadIcon, CancellationToken token)
    {
        sent.IntersectWith(shortcuts);
        var icons = new Dictionary<string, byte[]>();
        foreach (var shortcut in shortcuts)
        {
            if (sent.Contains(shortcut)) continue;
            var pending = loadIcon(shortcut);
            if (!pending.IsCompletedSuccessfully) continue;
            sent.Add(shortcut);
            if (pending.Result is { } png) icons[shortcut.Id] = png;
        }

        // Keep artwork out of the regular telemetry stream; each active tile
        // sends its PNG only when it first becomes available on this connection.
        if (icons.Count > 0)
        {
            await SendAsync(new { type = "event", @event = "shortcutIcons", payload = icons }, token);
        }
    }

    private async Task StopTelemetryAsync()
    {
        var cts = _telemetryCts;
        _telemetryCts = null;
        if (cts is not null)
        {
            cts.Cancel();
            cts.Dispose();
        }

        var task = _telemetryTask;
        _telemetryTask = null;
        if (task is not null)
        {
            try
            {
                await task;
            }
            catch (OperationCanceledException)
            {
                // Expected.
            }
        }
    }

    private Task SendErrorAsync(string? id, string error, CancellationToken token)
        => SendAsync(new { id, type = "error", error }, token);

    private async Task SendAsync(object message, CancellationToken token)
    {
        var bytes = JsonSerializer.SerializeToUtf8Bytes(message, ProtocolJson.Options);

        await _sendLock.WaitAsync(token);
        try
        {
            if (_socket.State == WebSocketState.Open)
            {
                await _socket.SendAsync(
                    bytes,
                    WebSocketMessageType.Text,
                    endOfMessage: true,
                    token);
            }
        }
        finally
        {
            _sendLock.Release();
        }
    }

    public async ValueTask DisposeAsync()
    {
        _sessionCts.Cancel();
        await StopTelemetryAsync();
        _sessionCts.Dispose();
        _sendLock.Dispose();
    }
}
