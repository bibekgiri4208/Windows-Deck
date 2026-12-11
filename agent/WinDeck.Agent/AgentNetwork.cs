using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;

namespace WinDeck.Agent;

/// <summary>Network helpers shared by the pairing window and tray menu.</summary>
internal static class AgentNetwork
{
    public static List<string> GetIpv4Addresses()
    {
        try
        {
            var addresses = NetworkInterface.GetAllNetworkInterfaces()
                .Where(network =>
                    network.OperationalStatus == OperationalStatus.Up
                    && network.NetworkInterfaceType != NetworkInterfaceType.Loopback)
                .Select(network => network.GetIPProperties())
                .OrderByDescending(properties => properties.GatewayAddresses.Any(
                    gateway => gateway.Address.AddressFamily == AddressFamily.InterNetwork
                        && !gateway.Address.Equals(IPAddress.Any)))
                .SelectMany(properties => properties.UnicastAddresses)
                .Where(address => address.Address.AddressFamily == AddressFamily.InterNetwork)
                .Select(address => address.Address.ToString())
                .Distinct()
                .ToList();

            if (addresses.Count == 0)
            {
                addresses.Add(IPAddress.Loopback.ToString());
            }

            return addresses;
        }
        catch (NetworkInformationException)
        {
            return [IPAddress.Loopback.ToString()];
        }
    }

    public static string BuildWebSocketAddresses(int port)
        => string.Join(
            Environment.NewLine,
            GetIpv4Addresses().Select(address => $"ws://{address}:{port}/ws"));

    public static string BuildPrimaryAddress(int port)
    {
        var host = GetIpv4Addresses()[0];
        return $"{host}:{port}";
    }
}
