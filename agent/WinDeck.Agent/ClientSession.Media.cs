using System.Net.WebSockets;
using WinDeck.Agent.Native;

namespace WinDeck.Agent;

internal sealed partial class ClientSession
{
    private readonly WindowsMediaSession _media = new();
    private Task? _mediaTask;
    private CancellationTokenSource? _mediaCts;

    private async Task SubscribeMediaAsync(ClientMessage message, CancellationToken token)
    {
        await StopMediaAsync();
        var interval = Math.Clamp(message.IntervalMs ?? 250, 250, 1000);
        await SendAsync(new { id = message.Id, type = "subscribed", @event = "mediaSession", intervalMs = interval }, token);
        _mediaCts = CancellationTokenSource.CreateLinkedTokenSource(_sessionCts.Token);
        _mediaTask = PushMediaAsync(interval, _mediaCts.Token);
    }

    private async Task PushMediaAsync(int interval, CancellationToken token)
    {
        try
        {
            while (!token.IsCancellationRequested && _socket.State == WebSocketState.Open)
            {
                var state = await _media.ReadAsync(token).ConfigureAwait(false);
                await SendAsync(new { type = "event", @event = "mediaSession", payload = state }, token);
                await Task.Delay(interval, token);
            }
        }
        catch (Exception error) when (error is OperationCanceledException or WebSocketException or ObjectDisposedException) { }
    }

    private async Task StopMediaAsync()
    {
        var cts = _mediaCts;
        var task = _mediaTask;
        _mediaCts = null;
        _mediaTask = null;
        if (cts is null) return;
        cts.Cancel();
        try { if (task is not null) await task; }
        finally { cts.Dispose(); }
    }

    private async Task<object> ControlMediaAsync(System.Text.Json.JsonElement payload, CancellationToken token)
    {
        if (!payload.TryGetProperty("command", out var value) || value.ValueKind != System.Text.Json.JsonValueKind.String)
            throw new ArgumentException("Missing media command.");
        var command = value.GetString()!.Trim().ToLowerInvariant();
        var source = payload.TryGetProperty("source", out var app) && app.ValueKind == System.Text.Json.JsonValueKind.String
            ? app.GetString() : null;
        if (!await _media.TryControlAsync(command, source, token).ConfigureAwait(false))
            InputActions.SendMedia(command);
        return new { sent = true, mediaSession = await _media.ReadAsync(token).ConfigureAwait(false) };
    }
}
