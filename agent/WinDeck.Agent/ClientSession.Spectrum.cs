using System.Net.WebSockets;
using System.Text.Json;
using WinDeck.Agent.Native;

namespace WinDeck.Agent;

internal sealed partial class ClientSession
{
    private Task? _spectrumTask;
    private CancellationTokenSource? _spectrumCts;

    private async Task SubscribeSpectrumAsync(ClientMessage message, CancellationToken token)
    {
        await StopSpectrumAsync();
        var interval = Math.Clamp(message.IntervalMs ?? 50, 50, 250);
        await SendAsync(new { id = message.Id, type = "subscribed", @event = "audioSpectrum", intervalMs = interval }, token);
        _spectrumCts = CancellationTokenSource.CreateLinkedTokenSource(_sessionCts.Token);
        _spectrumTask = PushSpectrumAsync(interval, _spectrumCts.Token);
    }

    private async Task PushSpectrumAsync(int interval, CancellationToken token)
    {
        using var captureCts = CancellationTokenSource.CreateLinkedTokenSource(token);
        var capture = new WindowsLoopbackSpectrum();
        // A dedicated worker avoids blocking the command-processing thread pool.
        var worker = Task.Factory.StartNew(() =>
        {
            Thread.CurrentThread.Priority = ThreadPriority.BelowNormal;
            capture.Run(captureCts.Token);
        },
            CancellationToken.None, TaskCreationOptions.LongRunning, TaskScheduler.Default);
        try
        {
            while (!token.IsCancellationRequested && _socket.State == WebSocketState.Open && !worker.IsCompleted)
            {
                var frame = capture.Current;
                var bytes = JsonSerializer.SerializeToUtf8Bytes(new
                {
                    type = "event",
                    @event = "audioSpectrum",
                    payload = new { available = frame.Available, bands = Convert.ToBase64String(frame.Bands) },
                }, ProtocolJson.Options);
                // Never queue visualizer frames behind commands/artwork.
                if (await _sendLock.WaitAsync(0, token))
                {
                    try
                    {
                        if (_socket.State == WebSocketState.Open)
                            await _socket.SendAsync(bytes, WebSocketMessageType.Text, true, token);
                    }
                    finally { _sendLock.Release(); }
                }
                await Task.Delay(interval, token);
            }
        }
        catch (Exception error) when (error is OperationCanceledException or WebSocketException or ObjectDisposedException)
        {
            // Unsubscribe, backgrounding and disconnect all stop capture.
        }
        finally
        {
            captureCts.Cancel();
            await worker;
        }
    }

    private async Task StopSpectrumAsync()
    {
        var cts = _spectrumCts;
        var task = _spectrumTask;
        _spectrumCts = null;
        _spectrumTask = null;
        if (cts is null) return;
        cts.Cancel();
        try
        {
            if (task is not null) await task;
        }
        finally { cts.Dispose(); }
    }
}
