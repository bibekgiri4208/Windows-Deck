using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.Logging;

namespace WinDeck.Agent;

/// <summary>
/// Hosts the WebSocket endpoint and the UDP discovery responder.
/// </summary>
internal sealed class AgentServer : IAsyncDisposable
{
    private readonly AgentConfig _config;
    private readonly TelemetryProvider _telemetry = new();
    private readonly DiscoveryResponder _discovery;
    private readonly CancellationTokenSource _cts = new();

    private WebApplication? _app;

    public AgentServer(AgentConfig config)
    {
        _config = config;
        _discovery = new DiscoveryResponder(config);
    }

    public Action<string>? OnPaired { get; set; }

    public async Task StartAsync()
    {
        var builder = WebApplication.CreateSlimBuilder();
        builder.Logging.ClearProviders();
        builder.WebHost.ConfigureKestrel(options => options.ListenAnyIP(_config.Port));

        var app = builder.Build();
        app.UseWebSockets();

        app.MapGet("/", () => Results.Json(new
        {
            service = "windeck",
            name = _config.DisplayName,
            version = AgentInfo.Version,
            protocol = AgentInfo.Protocol,
            port = _config.Port,
            paired = _config.IsPaired,
            features = new[] { "audioSpectrum", "mediaSession" },
        }));

        app.Map("/ws", HandleWebSocketAsync);
        app.Map("/chrome-tabs", context => _telemetry.ChromeTabs.ConnectAsync(context, _config, _cts.Token));

        _app = app;
        await app.StartAsync(_cts.Token);
        _discovery.Start(_cts.Token);
    }

    private async Task HandleWebSocketAsync(HttpContext context)
    {
        if (!context.WebSockets.IsWebSocketRequest)
        {
            context.Response.StatusCode = StatusCodes.Status400BadRequest;
            await context.Response.WriteAsync("Expected a WebSocket request.");
            return;
        }

        using var socket = await context.WebSockets.AcceptWebSocketAsync();
        await using var session = new ClientSession(
            socket,
            _config,
            _telemetry,
            device => OnPaired?.Invoke(device));

        await session.RunAsync(context.RequestAborted);
    }

    public async ValueTask DisposeAsync()
    {
        _cts.Cancel();
        _discovery.Dispose();

        if (_app is not null)
        {
            try
            {
                using var stopCts = new CancellationTokenSource(TimeSpan.FromSeconds(2));
                await _app.StopAsync(stopCts.Token);
            }
            catch (OperationCanceledException)
            {
                // Shutting down.
            }

            await _app.DisposeAsync();
        }

        _cts.Dispose();
    }
}
