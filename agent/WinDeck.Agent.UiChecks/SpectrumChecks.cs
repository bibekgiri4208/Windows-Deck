using System.Collections.Concurrent;
using System.Net.WebSockets;
using System.Reflection;
using System.Text.Json;
using WinDeck.Agent;

internal static partial class Program
{
    private static async Task CheckSpectrumAsync(AgentConfig config)
    {
        var peaks = new List<int>();
        foreach (var frequency in new[] { 100d, 1000d, 8000d })
        {
            var analyzer = new AudioSpectrum(48000);
            byte[]? bands = null;
            for (var sample = 0; sample < AudioSpectrum.WindowSize * 8; sample++)
                bands = analyzer.Push(0.5 * Math.Sin(2 * Math.PI * frequency * sample / 48000)) ?? bands;
            Check(bands is { Length: AudioSpectrum.BandCount }, $"{frequency} Hz produces exactly 32 spectrum bands");
            var peak = Array.IndexOf(bands!, bands!.Max());
            peaks.Add(peak);
            Check(Math.Abs(Math.Log2(analyzer.CenterFrequency(peak) / frequency)) < 0.5,
                $"{frequency} Hz lights the correct logarithmic frequency band");
            Check(bands![peak] > 100, $"{frequency} Hz responds to real signal energy");
            for (var sample = 0; sample < AudioSpectrum.WindowSize * 20; sample++)
                bands = analyzer.Push(0) ?? bands;
            Check(bands!.Max() <= 2, "Spectrum decays to silence instead of keeping stale peaks");
        }
        Check(peaks[0] < peaks[1] && peaks[1] < peaks[2], "Bass, midrange and treble occupy distinct ordered bands");
        foreach (var sample in new[] { 0d, 0.5, double.NaN, double.PositiveInfinity })
        {
            var analyzer = new AudioSpectrum(44100);
            byte[]? bands = null;
            for (var i = 0; i < AudioSpectrum.WindowSize * 2; i++) bands = analyzer.Push(sample) ?? bands;
            Check(bands!.All(value => value == 0), "Silence, DC and invalid samples do not create fake spectrum energy");
        }

        Check(Math.Abs(new AudioPcmFormat(48000, 2, 16, 4, false).ReadMono([0, 64, 0, 64]) - 0.5) < 0.0001,
            "Stereo PCM16 downmix is decoded correctly");
        Check(new AudioPcmFormat(48000, 1, 24, 3, false).ReadMono([0, 0, 128]) == -1,
            "Signed PCM24 is decoded correctly");
        Check(new AudioPcmFormat(48000, 1, 32, 4, false).ReadMono([0, 0, 0, 128]) == -1,
            "Signed PCM32 is decoded correctly");
        var floats = BitConverter.GetBytes(0.5f).Concat(BitConverter.GetBytes(0.25f)).ToArray();
        Check(new AudioPcmFormat(48000, 2, 32, 8, true).ReadMono(floats) == 0.375,
            "Windows float mix samples are decoded correctly");
        Check(new AudioPcmFormat(48000, 1, 32, 4, true).ReadMono(BitConverter.GetBytes(float.NaN)) == 0,
            "Non-finite float samples are sanitized");
        try
        {
            new AudioPcmFormat(48000, 2, 32, 2, true).Validate();
            throw new InvalidOperationException("Invalid block alignment was accepted.");
        }
        catch (NotSupportedException) { }

        // Real session routing, isolated settings and an in-memory socket.
        // The authorized subscription reads local loopback briefly; no playback,
        // microphone access, audio files or volume changes are made by the check.
        using var socket = new SpectrumTestSocket();
        await using var session = new ClientSession(socket, config, new TelemetryProvider(), null);
        var handle = typeof(ClientSession).GetMethod("HandleMessageAsync", BindingFlags.Instance | BindingFlags.NonPublic)!;
        Task Send(object message) => (Task)handle.Invoke(session,
            [JsonSerializer.Serialize(message, ProtocolJson.Options), CancellationToken.None])!;
        await Send(new { id = "denied", type = "subscribe", @event = "audioSpectrum" }).ConfigureAwait(false);
        Check(socket.Messages.Any(message => message.TryGetProperty("id", out var id) && id.GetString() == "denied" &&
            message.GetProperty("type").GetString() == "error"), "Spectrum capture requires authentication");
        typeof(ClientSession).GetField("_authenticated", BindingFlags.Instance | BindingFlags.NonPublic)!.SetValue(session, true);
        await Send(new { id = "watch", type = "subscribe", @event = "audioSpectrum", intervalMs = 1 }).ConfigureAwait(false);
        var subscribed = socket.Messages.Single(message =>
            message.GetProperty("type").GetString() == "subscribed" && message.GetProperty("event").GetString() == "audioSpectrum");
        Check(subscribed.GetProperty("intervalMs").GetInt32() == 50, "Spectrum frame rate is capped at 20 updates per second");
        var frame = await socket.WaitForAsync(IsSpectrumFrame).ConfigureAwait(false);
        Check(Convert.FromBase64String(frame.GetProperty("payload").GetProperty("bands").GetString()!).Length == 32,
            "The stream contains compact frequency levels, not audio samples");
        var gate = (SemaphoreSlim)typeof(ClientSession).GetField("_sendLock", BindingFlags.Instance | BindingFlags.NonPublic)!.GetValue(session)!;
        await gate.WaitAsync().ConfigureAwait(false);
        try
        {
            var before = socket.Messages.Count(IsSpectrumFrame);
            await Task.Delay(160).ConfigureAwait(false);
            Check(socket.Messages.Count(IsSpectrumFrame) == before,
                "Spectrum frames are dropped, not queued, while the connection is busy");
        }
        finally { gate.Release(); }
        try
        {
            await socket.WaitForAsync(message => IsSpectrumFrame(message) &&
                message.GetProperty("payload").GetProperty("available").GetBoolean()).ConfigureAwait(false);
            Console.WriteLine("PASS Windows render-loopback opens successfully on this PC (read-only capture)");
        }
        catch (TimeoutException)
        {
            Console.WriteLine("INFO Render-loopback is unavailable/busy on this PC; the stream safely reports unavailable");
        }
        await Send(new { id = "command", type = "ping" }).ConfigureAwait(false);
        Check(socket.Messages.Any(message => message.GetProperty("type").GetString() == "pong"),
            "Commands remain responsive while the spectrum subscription is running");
        await Send(new { id = "stats", type = "subscribe", @event = "telemetry", intervalMs = 1000 }).ConfigureAwait(false);
        var telemetryCts = (CancellationTokenSource)typeof(ClientSession)
            .GetField("_telemetryCts", BindingFlags.Instance | BindingFlags.NonPublic)!.GetValue(session)!;
        await Send(new { id = "stop", type = "unsubscribe", @event = "audioSpectrum" }).ConfigureAwait(false);
        Check(!telemetryCts.IsCancellationRequested, "Stopping the visualizer does not stop normal PC telemetry");
        var count = socket.Messages.Count(IsSpectrumFrame);
        await Task.Delay(100).ConfigureAwait(false);
        Check(socket.Messages.Count(IsSpectrumFrame) == count &&
            typeof(ClientSession).GetField("_spectrumTask", BindingFlags.Instance | BindingFlags.NonPublic)!.GetValue(session) is null,
            "Unsubscribing stops the spectrum worker and releases loopback capture");
    }

    private static bool IsSpectrumFrame(JsonElement message) =>
        message.GetProperty("type").GetString() == "event" &&
        message.TryGetProperty("event", out var name) && name.GetString() == "audioSpectrum";

    private sealed class SpectrumTestSocket : WebSocket
    {
        private WebSocketState _state = WebSocketState.Open;
        private readonly object _gate = new();
        private readonly List<(Func<JsonElement, bool> Match, TaskCompletionSource<JsonElement> Completion)> _waiters = [];
        public ConcurrentQueue<JsonElement> Messages { get; } = new();
        public override WebSocketState State => _state;
        public override WebSocketCloseStatus? CloseStatus => null;
        public override string? CloseStatusDescription => null;
        public override string? SubProtocol => null;
        public override void Abort() => _state = WebSocketState.Aborted;
        public override void Dispose() => _state = WebSocketState.Closed;
        public override Task CloseAsync(WebSocketCloseStatus closeStatus, string? description, CancellationToken token)
        { _state = WebSocketState.Closed; return Task.CompletedTask; }
        public override Task CloseOutputAsync(WebSocketCloseStatus closeStatus, string? description, CancellationToken token)
            => CloseAsync(closeStatus, description, token);
        public override Task<WebSocketReceiveResult> ReceiveAsync(ArraySegment<byte> buffer, CancellationToken token)
            => throw new NotSupportedException();
        public override Task SendAsync(ArraySegment<byte> buffer, WebSocketMessageType type, bool end, CancellationToken token)
        {
            token.ThrowIfCancellationRequested();
            var message = JsonSerializer.Deserialize<JsonElement>(buffer.AsSpan());
            lock (_gate)
            {
                Messages.Enqueue(message);
                foreach (var waiter in _waiters.Where(waiter => waiter.Match(message)).ToArray())
                {
                    waiter.Completion.TrySetResult(message);
                    _waiters.Remove(waiter);
                }
            }
            return Task.CompletedTask;
        }
        public Task<JsonElement> WaitForAsync(Func<JsonElement, bool> match)
        {
            lock (_gate)
            {
                foreach (var message in Messages)
                    if (match(message)) return Task.FromResult(message);
                var completion = new TaskCompletionSource<JsonElement>(TaskCreationOptions.RunContinuationsAsynchronously);
                _waiters.Add((match, completion));
                return completion.Task.WaitAsync(TimeSpan.FromSeconds(3));
            }
        }
    }
}
