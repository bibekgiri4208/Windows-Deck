using System.Collections.Concurrent;
using System.Net;
using System.Net.WebSockets;
using System.Text.Json;
using Microsoft.AspNetCore.Http;

namespace WinDeck.Agent;

internal sealed class ChromeTabActivity
{
    private const string ExtensionOrigin = "chrome-extension://pkojplmbpohhmfdknclmbbnghjpechbp";
    private readonly ConcurrentDictionary<Guid, string[]> _reports = new();

    public IEnumerable<string> OpenShortcutIds => _reports.Values.SelectMany(ids => ids);

    public async Task ConnectAsync(HttpContext context, AgentConfig config, CancellationToken stopping)
    {
        var remote = context.Connection.RemoteIpAddress;
        if (remote?.IsIPv4MappedToIPv6 == true) remote = remote.MapToIPv4();
        if (remote is null || !IPAddress.IsLoopback(remote) ||
            context.Request.Headers.Origin != ExtensionOrigin)
        {
            context.Response.StatusCode = StatusCodes.Status403Forbidden;
            return;
        }
        if (!context.WebSockets.IsWebSocketRequest)
        {
            context.Response.StatusCode = StatusCodes.Status400BadRequest;
            return;
        }

        using var socket = await context.WebSockets.AcceptWebSocketAsync();
        using var linked = CancellationTokenSource.CreateLinkedTokenSource(context.RequestAborted, stopping);
        var connection = Guid.NewGuid();
        var send = SendRulesAsync(socket, config, linked.Token);
        var receive = ReadReportsAsync(socket, connection, config, linked.Token);
        await Task.WhenAny(send, receive);
        linked.Cancel();
        socket.Abort();
        try
        {
            await Task.WhenAll(send, receive);
        }
        catch (Exception error) when (error is OperationCanceledException or WebSocketException or JsonException)
        {
            // A restarted browser, closed Chrome profile, or invalid report
            // should immediately stop contributing open tabs.
        }
        finally
        {
            _reports.TryRemove(connection, out _);
        }
    }

    private sealed record TabRule(string Id, string Url, bool MatchSite);

    private static TabRule[] GetRules(AgentConfig config) => config.GetDeck().Profiles
        .SelectMany(profile => profile.Shortcuts ?? [])
        .Where(shortcut => shortcut.Kind is "chrome" or "chrome-link")
        .DistinctBy(shortcut => shortcut.Id)
        .Take(256)
        .Select(shortcut => new TabRule(shortcut.Id, shortcut.Target, shortcut.Kind == "chrome"))
        .ToArray();

    private static async Task SendRulesAsync(WebSocket socket, AgentConfig config, CancellationToken token)
    {
        TabRule[]? sent = null;
        using var timer = new PeriodicTimer(TimeSpan.FromSeconds(1));
        do
        {
            var rules = GetRules(config);
            if (sent is not null && sent.SequenceEqual(rules)) continue;
            var message = JsonSerializer.SerializeToUtf8Bytes(rules, ProtocolJson.Options);
            await socket.SendAsync(message, WebSocketMessageType.Text, true, token);
            sent = rules;
        } while (await timer.WaitForNextTickAsync(token));
    }

    private async Task ReadReportsAsync(WebSocket socket, Guid connection, AgentConfig config, CancellationToken token)
    {
        var buffer = new byte[24576];
        while (!token.IsCancellationRequested)
        {
            var length = 0;
            ValueWebSocketReceiveResult frame;
            using var heartbeat = CancellationTokenSource.CreateLinkedTokenSource(token);
            heartbeat.CancelAfter(TimeSpan.FromSeconds(40));
            do
            {
                if (length == buffer.Length) return;
                frame = await socket.ReceiveAsync(buffer.AsMemory(length), heartbeat.Token);
                if (frame.MessageType != WebSocketMessageType.Text) return;
                length += frame.Count;
            } while (!frame.EndOfMessage);

            var allowed = GetRules(config).Select(rule => rule.Id).ToHashSet(StringComparer.Ordinal);
            var ids = JsonSerializer.Deserialize<string[]>(buffer.AsSpan(0, length)) ?? [];
            _reports[connection] = ids.Where(allowed.Contains).Distinct().ToArray();
        }
    }
}
