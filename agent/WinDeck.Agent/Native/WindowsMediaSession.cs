using System.Runtime.InteropServices;
using Windows.Media.Control;

namespace WinDeck.Agent.Native;

internal sealed record MediaSessionSnapshot(
    bool Available, bool HasSession, string Title, string Artist, string Album,
    string Source, string PlaybackStatus, long PositionMs, long DurationMs)
{
    public static MediaSessionSnapshot Empty(bool available = true) =>
        new(available, false, "", "", "", "", "stopped", 0, 0);
}

/// <summary>Reads Windows' actual media session; never guesses state from a tap.</summary>
internal sealed class WindowsMediaSession
{
    private readonly object _gate = new();
    private readonly SemaphoreSlim _readGate = new(1, 1);
    private Task<GlobalSystemMediaTransportControlsSessionManager>? _manager;
    private string _metadataSource = "";
    private string _title = "";
    private string _artist = "";
    private string _album = "";
    private DateTimeOffset _metadataTime;

    private Task<GlobalSystemMediaTransportControlsSessionManager> Manager()
    {
        lock (_gate)
        {
            if (_manager is null || _manager.IsFaulted || _manager.IsCanceled)
                _manager = GlobalSystemMediaTransportControlsSessionManager.RequestAsync().AsTask();
            return _manager;
        }
    }

    private async Task<GlobalSystemMediaTransportControlsSession?> Session(string? source, CancellationToken token)
    {
        var manager = await Manager().WaitAsync(token).ConfigureAwait(false);
        var sessions = manager.GetSessions();
        if (!string.IsNullOrEmpty(source))
            return sessions.FirstOrDefault(session => session.SourceAppUserModelId == source);
        var current = manager.GetCurrentSession();
        if (current?.GetPlaybackInfo().PlaybackStatus == GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing)
            return current;
        return sessions.FirstOrDefault(session =>
            session.GetPlaybackInfo().PlaybackStatus == GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing)
            ?? current ?? sessions.FirstOrDefault();
    }

    public async Task<MediaSessionSnapshot> ReadAsync(CancellationToken token)
    {
        await _readGate.WaitAsync(token).ConfigureAwait(false);
        try { return await ReadCoreAsync(token).ConfigureAwait(false); }
        finally { _readGate.Release(); }
    }

    private async Task<MediaSessionSnapshot> ReadCoreAsync(CancellationToken token)
    {
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(token);
        timeout.CancelAfter(800);
        try
        {
            var session = await Session(null, timeout.Token).ConfigureAwait(false);
            if (session is null) return MediaSessionSnapshot.Empty();
            var source = session.SourceAppUserModelId;
            var playback = session.GetPlaybackInfo();
            var timeline = session.GetTimelineProperties();
            var now = DateTimeOffset.UtcNow;
            if (_metadataSource != source || now - _metadataTime >= TimeSpan.FromMilliseconds(750))
            {
                var properties = await session.TryGetMediaPropertiesAsync().AsTask(timeout.Token).ConfigureAwait(false);
                _metadataSource = source;
                _title = Clean(properties.Title);
                _artist = Clean(properties.Artist);
                _album = Clean(properties.AlbumTitle);
                _metadataTime = now;
            }
            var playing = playback.PlaybackStatus == GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing;
            var duration = Math.Clamp((timeline.EndTime - timeline.StartTime).TotalMilliseconds, 0, 7 * 86400000d);
            var position = (timeline.Position - timeline.StartTime).TotalMilliseconds;
            if (playing && timeline.LastUpdatedTime > now.AddDays(-1) && timeline.LastUpdatedTime <= now)
                position += (now - timeline.LastUpdatedTime).TotalMilliseconds;
            return new MediaSessionSnapshot(true, true, _title, _artist, _album, Clean(source),
                playback.PlaybackStatus.ToString().ToLowerInvariant(),
                (long)Math.Clamp(position, 0, duration), (long)duration);
        }
        catch (Exception error) when (error is COMException or InvalidOperationException or UnauthorizedAccessException
            or OperationCanceledException)
        {
            token.ThrowIfCancellationRequested();
            return MediaSessionSnapshot.Empty(available: false);
        }
    }

    public async Task<bool> TryControlAsync(string command, string? source, CancellationToken token)
    {
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(token);
        timeout.CancelAfter(1200);
        var attempted = false;
        try
        {
            var session = await Session(source, timeout.Token).ConfigureAwait(false);
            if (session is null) return false;
            attempted = true;
            return command.Trim().ToLowerInvariant() switch
            {
                "playpause" => await session.TryTogglePlayPauseAsync().AsTask(timeout.Token).ConfigureAwait(false),
                "play" => await session.TryPlayAsync().AsTask(timeout.Token).ConfigureAwait(false),
                "pause" => await session.TryPauseAsync().AsTask(timeout.Token).ConfigureAwait(false),
                "next" or "nexttrack" => await session.TrySkipNextAsync().AsTask(timeout.Token).ConfigureAwait(false),
                "prev" or "previoustrack" => await session.TrySkipPreviousAsync().AsTask(timeout.Token).ConfigureAwait(false),
                "stop" => await session.TryStopAsync().AsTask(timeout.Token).ConfigureAwait(false),
                _ => false,
            };
        }
        catch (Exception error) when (error is COMException or InvalidOperationException or UnauthorizedAccessException
            or OperationCanceledException)
        {
            token.ThrowIfCancellationRequested();
            // Don't send a second toggle after an unconfirmed/slow first one.
            if (attempted) throw new InvalidOperationException("Windows did not confirm the media command.", error);
            return false;
        }
    }

    private static string Clean(string? value) =>
        value is null ? "" : value.Trim()[..Math.Min(value.Trim().Length, 256)];
}
