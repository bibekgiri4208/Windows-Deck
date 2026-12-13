using System.Text.Json;
using WinDeck.Agent;
using WinDeck.Agent.Native;

internal static partial class Program
{
    private static void CheckAudio(AgentConfig config)
    {
        // Read-only: the checks never change this PC's real volume or mute.
        var snapshot = WindowsAudio.Read();
        Check(double.IsFinite(snapshot.Volume) && snapshot.Volume is >= 0 and <= 100 &&
            double.IsFinite(snapshot.Peak) && snapshot.Peak is >= 0 and <= 1,
            $"Windows audio snapshot is bounded (endpoint available: {snapshot.Available})");
        Check(!snapshot.Muted || snapshot.Peak == 0, "Muted endpoints do not animate the visualizer");
        var telemetry = new TelemetryProvider();
        var json = JsonSerializer.SerializeToElement(telemetry.Snapshot(), ProtocolJson.Options);
        Check(json.TryGetProperty("audio", out var audio) &&
            audio.TryGetProperty("available", out _) && audio.TryGetProperty("volume", out _) &&
            audio.TryGetProperty("muted", out _) && audio.TryGetProperty("peak", out _),
            "Audio readback is included in the existing telemetry frame");
        foreach (var payload in new[] { "{}", """{"level":-1}""", """{"level":101}""",
            """{"level":"50"}""", """{"muted":"true"}""", """{"muted":null}""" })
        {
            try
            {
                ActionDispatcher.Invoke("action.volume", JsonSerializer.Deserialize<JsonElement>(payload), telemetry, config);
                throw new InvalidOperationException("Invalid audio payload was accepted.");
            }
            catch (ArgumentException) { }
        }
        try
        {
            WindowsAudio.Set(double.NaN, null);
            throw new InvalidOperationException("Non-finite volume was accepted.");
        }
        catch (ArgumentException) { }
        Console.WriteLine("PASS Invalid volume/mute commands are rejected before touching the endpoint");
    }
}
