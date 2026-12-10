using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Runtime.InteropServices;

namespace WinDeck.Agent;

/// <summary>
/// Small dark pairing window showing the PIN and the address the phone should
/// connect to.
/// </summary>
internal sealed class PairingForm : Form
{
    private readonly AgentConfig _config;
    private readonly Label _pinLabel;
    private readonly Label _addressLabel;
    private readonly Label _pairedLabel;

    public PairingForm(AgentConfig config, string pin)
    {
        _config = config;

        Text = "WinDeck Agent - Pair a device";
        Icon = SystemIcons.Application;
        StartPosition = FormStartPosition.CenterScreen;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = false;
        ShowInTaskbar = true;
        TopMost = true;
        ClientSize = new Size(480, 400);
        BackColor = Color.FromArgb(22, 24, 28);
        ForeColor = Color.White;
        Font = new Font("Segoe UI", 10f);

        var title = new Label
        {
            Text = "Pair your phone",
            Font = new Font("Segoe UI Semibold", 20f),
            ForeColor = Color.FromArgb(245, 246, 248),
            AutoSize = true,
            Location = new Point(30, 22),
        };

        var hint = new Label
        {
            Text = "Open WinDeck on your phone, connect to this PC, and enter this code:",
            ForeColor = Color.FromArgb(190, 195, 204),
            AutoSize = false,
            Size = new Size(420, 24),
            Location = new Point(32, 64),
        };

        _pinLabel = new Label
        {
            Text = FormatPin(pin),
            Font = new Font("Consolas", 34f, FontStyle.Bold),
            ForeColor = Color.FromArgb(88, 166, 255),
            BackColor = Color.FromArgb(30, 33, 39),
            TextAlign = ContentAlignment.MiddleCenter,
            AutoSize = false,
            Size = new Size(420, 70),
            Location = new Point(30, 100),
        };

        var addressTitle = new Label
        {
            Text = "Agent address",
            ForeColor = Color.FromArgb(190, 195, 204),
            AutoSize = true,
            Location = new Point(32, 194),
        };

        _addressLabel = new Label
        {
            Text = BuildAddresses(),
            ForeColor = Color.FromArgb(235, 237, 240),
            Font = new Font("Consolas", 9f),
            AutoSize = false,
            Size = new Size(310, 58),
            Location = new Point(32, 218),
        };

        var copyButton = new Button
        {
            Text = "Copy",
            Size = new Size(96, 32),
            Location = new Point(354, 220),
            FlatStyle = FlatStyle.Flat,
            BackColor = Color.FromArgb(38, 41, 48),
            ForeColor = Color.White,
        };
        copyButton.FlatAppearance.BorderColor = Color.FromArgb(70, 75, 84);
        copyButton.Click += (_, _) => CopyAddresses();

        var newCodeButton = new Button
        {
            Text = "New code",
            Size = new Size(120, 36),
            Location = new Point(30, 296),
            FlatStyle = FlatStyle.Flat,
            BackColor = Color.FromArgb(37, 99, 235),
            ForeColor = Color.White,
        };
        newCodeButton.FlatAppearance.BorderColor = Color.FromArgb(60, 130, 255);
        newCodeButton.Click += (_, _) => RefreshPin(_config.CreatePairingPin());

        var closeButton = new Button
        {
            Text = "Close",
            Size = new Size(120, 36),
            Location = new Point(330, 296),
            FlatStyle = FlatStyle.Flat,
            BackColor = Color.FromArgb(38, 41, 48),
            ForeColor = Color.White,
        };
        closeButton.FlatAppearance.BorderColor = Color.FromArgb(70, 75, 84);
        closeButton.Click += (_, _) => Close();

        _pairedLabel = new Label
        {
            Text = PairedText(),
            ForeColor = Color.FromArgb(140, 145, 155),
            AutoSize = false,
            Size = new Size(420, 20),
            Location = new Point(32, 340),
        };

        var footer = new Label
        {
            Text = "Phone and PC must be on the same Wi-Fi. Allow WinDeck through Windows Firewall.",
            ForeColor = Color.FromArgb(120, 125, 134),
            AutoSize = false,
            Size = new Size(420, 34),
            Location = new Point(32, 362),
        };

        Controls.AddRange(
        [
            title,
            hint,
            _pinLabel,
            addressTitle,
            _addressLabel,
            copyButton,
            newCodeButton,
            closeButton,
            _pairedLabel,
            footer,
        ]);
    }

    public void RefreshPin(string pin)
    {
        if (IsDisposed)
        {
            return;
        }

        _pinLabel.Text = FormatPin(pin);
        _pairedLabel.Text = PairedText();
    }

    private string PairedText()
        => _config.PairedDevices.Count == 0
            ? "Waiting for a device…"
            : $"Paired devices: {string.Join(", ", _config.PairedDevices)}";

    private void CopyAddresses()
    {
        try
        {
            Clipboard.SetText(BuildAddresses());
        }
        catch (ExternalException)
        {
            // Clipboard was locked by another app; nothing to do.
        }
    }

    private string BuildAddresses()
    {
        var addresses = NetworkInterface.GetAllNetworkInterfaces()
            .Where(network =>
                network.OperationalStatus == OperationalStatus.Up
                && network.NetworkInterfaceType != NetworkInterfaceType.Loopback)
            .SelectMany(network => network.GetIPProperties().UnicastAddresses)
            .Where(address => address.Address.AddressFamily == AddressFamily.InterNetwork)
            .Select(address => address.Address.ToString())
            .Distinct()
            .ToList();

        if (addresses.Count == 0)
        {
            addresses.Add("127.0.0.1");
        }

        return string.Join(
            Environment.NewLine,
            addresses.Select(address => $"ws://{address}:{_config.Port}/ws"));
    }

    private static string FormatPin(string pin) => string.Join(" ", pin.ToCharArray());
}
