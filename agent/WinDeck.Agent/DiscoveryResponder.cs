using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;

namespace WinDeck.Agent;

/// <summary>
/// Answers UDP discovery broadcasts so the phone can find the PC without
/// knowing its IP address.
/// </summary>
internal sealed class DiscoveryResponder : IDisposable
{
    public const string ProbeMessage = "WINDECK_DISCOVER";

    private readonly AgentConfig _config;
    private UdpClient? _udp;
    private Task? _loop;

    public DiscoveryResponder(AgentConfig config)
    {
        _config = config;
    }

    public void Start(CancellationToken token)
    {
        try
        {
            _udp = new UdpClient(
                new IPEndPoint(IPAddress.Any, _config.DiscoveryPort))
            {
                EnableBroadcast = true,
            };

            _loop = Task.Run(() => LoopAsync(token));
        }
        catch (SocketException)
        {
            // Another instance owns the discovery port. The WebSocket server
            // can still be reached by entering the address manually.
        }
    }

    private async Task LoopAsync(CancellationToken token)
    {
        var udp = _udp;
        if (udp is null)
        {
            return;
        }

        while (!token.IsCancellationRequested)
        {
            try
            {
                var result = await udp.ReceiveAsync(token);
                var probe = Encoding.UTF8.GetString(result.Buffer).Trim();

                if (!probe.Equals(ProbeMessage, StringComparison.OrdinalIgnoreCase))
                {
                    continue;
                }

                var response = JsonSerializer.SerializeToUtf8Bytes(
                    new
                    {
                        service = "windeck",
                        name = _config.DisplayName,
                        port = _config.Port,
                        protocol = AgentInfo.Protocol,
                        paired = _config.IsPaired,
                    },
                    ProtocolJson.Options);

                await udp.SendAsync(response, result.RemoteEndPoint, token);
            }
            catch (OperationCanceledException)
            {
                break;
            }
            catch (ObjectDisposedException)
            {
                break;
            }
            catch (SocketException)
            {
                // Transient network hiccup; keep listening.
            }
        }
    }

    public void Dispose()
    {
        _udp?.Dispose();
        try
        {
            _loop?.Wait(TimeSpan.FromSeconds(1));
        }
        catch (AggregateException)
        {
            // Loop already ended.
        }
    }
}
