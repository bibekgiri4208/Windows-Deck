using System.Reflection;
using System.Text.Json;
using WinDeck.Agent;
using WinDeck.Agent.Native;

internal static partial class Program
{
    private static async Task CheckMediaSessionAsync(AgentConfig config)
    {
        // Only read media state. Never pause/skip/change the user's real music.
        var reader = new WindowsMediaSession();
        using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(5));
        var state = await Task.Run(() => reader.ReadAsync(timeout.Token)).ConfigureAwait(false);
        Check(state.PositionMs >= 0 && state.PositionMs <= state.DurationMs,
            "Windows media-session timeline stays within the track duration");
        Check(state.Title.Length <= 256 && state.Artist.Length <= 256,
            "Media metadata is bounded before sending it to the phone");
        Console.WriteLine($"INFO Windows media API available={state.Available}, session={state.HasSession}, " +
            $"titlePresent={state.Title.Length > 0}, status={state.PlaybackStatus}");
        using var socket = new SpectrumTestSocket();
        await using var session = new ClientSession(socket, config, new TelemetryProvider(), null);
        var handle = typeof(ClientSession).GetMethod("HandleMessageAsync", BindingFlags.Instance | BindingFlags.NonPublic)!;
        Task Send(object message) => Task.Run(() => (Task)handle.Invoke(session,
            [JsonSerializer.Serialize(message, ProtocolJson.Options), CancellationToken.None])!);
        await Send(new { id = "denied-media", type = "subscribe", @event = "mediaSession" }).ConfigureAwait(false);
        Check(socket.Messages.Any(message => message.GetProperty("type").GetString() == "error"),
            "Now-playing metadata requires authentication");
        typeof(ClientSession).GetField("_authenticated", BindingFlags.Instance | BindingFlags.NonPublic)!.SetValue(session, true);
        await Send(new { id = "media", type = "subscribe", @event = "mediaSession", intervalMs = 1 }).ConfigureAwait(false);
        var frame = await socket.WaitForAsync(message =>
            message.GetProperty("type").GetString() == "event" &&
            message.GetProperty("event").GetString() == "mediaSession").ConfigureAwait(false);
        var payload = frame.GetProperty("payload");
        Check(payload.TryGetProperty("title", out _) && payload.TryGetProperty("artist", out _) &&
            payload.TryGetProperty("playbackStatus", out _) && payload.TryGetProperty("positionMs", out _),
            "The player receives real track metadata, playback state and timeline");
        var subscribed = socket.Messages.First(message => message.GetProperty("type").GetString() == "subscribed");
        Check(subscribed.GetProperty("intervalMs").GetInt32() == 250,
            "Media-session polling has a bounded update rate");
        await Send(new { id = "stop-media", type = "unsubscribe", @event = "mediaSession" }).ConfigureAwait(false);
        Check(typeof(ClientSession).GetField("_mediaTask", BindingFlags.Instance | BindingFlags.NonPublic)!.GetValue(session) is null,
            "Leaving the player stops media-session polling");
    }
}
