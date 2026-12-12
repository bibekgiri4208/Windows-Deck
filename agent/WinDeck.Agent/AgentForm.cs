using System.Runtime.InteropServices;
using WinDeck.Agent.Native;

namespace WinDeck.Agent;

internal sealed partial class AgentForm : Form
{
    private const int SidebarWidth = 208;
    private const int PageWidth = 900;
    private const int PageHeight = 700;
    private const int PagePadding = 28;
    private const int ContentWidth = PageWidth - 2 * PagePadding;
    private const int MinimumPageWidth = 760;
    private const int WindowHeight = 752;

    private readonly AgentConfig _config;
    private readonly Panel _workspace = new()
    {
        Name = "AgentWorkspace", Size = new Size(PageWidth, WindowHeight),
        Dock = DockStyle.Fill, Margin = Padding.Empty,
    };
    private readonly DeckPageViewport _editorViewport = new()
    {
        Name = "EditorViewport", Size = new Size(PageWidth, WindowHeight), Visible = false,
    };
    private readonly DeckPageViewport _connectionViewport = new()
    {
        Name = "ConnectionViewport", Size = new Size(PageWidth, WindowHeight), Visible = false,
    };
    private DeckPageViewport? _activeViewport;
    private readonly Panel _connectionPage = new() { Size = new Size(PageWidth, PageHeight), Dock = DockStyle.Top };
    private readonly Panel _editorPage = new() { Size = new Size(PageWidth, WindowHeight), Dock = DockStyle.Top };
    private readonly RadioButton _connectionNav = Choice("Connection");
    private readonly Label _serverStatus = Caption("", new Rectangle(20, WindowHeight - 142, 176, 26), AgentTheme.SmallStrong);
    private readonly Label _connectionStatus = Caption("Starting agent", new Rectangle(PageWidth - 228, 36, 200, 26), AgentTheme.SmallStrong);
    private readonly Label _pairedDevices = Caption("", new Rectangle(20, 43, ContentWidth - 40, 30));
    private readonly Label _pin = Caption("", new Rectangle(22, 53, 246, 52));
    private readonly Label _pairHint = Caption("", new Rectangle(22, 119, ContentWidth - 44, 30), AgentTheme.Small);
    private readonly Button _pairButton = ActionButton("", primary: true);
    private readonly Button _copyPin = ActionButton("Copy code");
    private readonly Label _address = Caption("", new Rectangle(20, 44, ContentWidth - 200, 38), AgentTheme.Mono);
    private readonly Button _copyAddress = ActionButton("Copy address");
    private readonly System.Windows.Forms.Timer _addressTimer = new() { Interval = 2500 };
    private readonly ToolTip _tooltips = new();
    private readonly Bitmap _logo = AgentIcons.App.ToBitmap();

    public AgentForm(AgentConfig config, Action openConfigFolder)
    {
        _config = config;

        SuspendLayout();
        Text = AgentInfo.Name;
        Icon = AgentIcons.App;
        Font = AgentTheme.Body;
        StartPosition = FormStartPosition.CenterScreen;
        AutoScaleDimensions = new SizeF(96f, 96f);
        AutoScaleMode = AutoScaleMode.Dpi;
        ClientSize = new Size(SidebarWidth + PageWidth, WindowHeight);
        MinimumSize = new Size(948, 540);
        DoubleBuffered = true;
        BackColor = AgentTheme.Surface;
        ForeColor = AgentTheme.TextPrimary;

        var frame = new TableLayoutPanel
        {
            Size = ClientSize,
            Dock = DockStyle.Fill,
            ColumnCount = 2,
            RowCount = 1,
            Margin = Padding.Empty,
        };
        frame.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, SidebarWidth));
        frame.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        frame.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        BuildConnectionPage();
        BuildDeckEditor();

        // Keep docking and scroll extents independent: two top-docked pages in
        // one scroll host can briefly stack (or leave it empty) during a switch.
        _editorViewport.Controls.Add(_editorPage);
        _connectionViewport.Controls.Add(_connectionPage);
        _workspace.Controls.AddRange([_editorViewport, _connectionViewport]);
        _editorViewport.ClientSizeChanged += (_, _) =>
            _editorPage.Height = Math.Max(LogicalToDeviceUnits(WindowHeight), _editorViewport.ClientSize.Height);
        var sidebar = BuildSidebar(openConfigFolder);
        frame.Controls.Add(sidebar, 0, 0);
        frame.Controls.Add(_workspace, 1, 0);
        Controls.Add(frame);
        RefreshPairing();
        RefreshAddresses();
        _addressTimer.Tick += (_, _) =>
        {
            RefreshAddresses();
            RefreshActiveProfile();
        };
        _addressTimer.Start();
        ResumeLayout();
    }

    private Panel BuildSidebar(Action openConfigFolder)
    {
        var sidebar = new Panel
        {
            Dock = DockStyle.Fill,
            Margin = Padding.Empty,
            Size = new Size(SidebarWidth, WindowHeight),
            BackColor = AgentTheme.Background,
        };
        var logo = new PictureBox
        {
            Image = _logo,
            SizeMode = PictureBoxSizeMode.Zoom,
            Bounds = new Rectangle(20, 28, 34, 34),
            TabStop = false,
        };
        var name = Caption("Win Deck", new Rectangle(64, 24, 130, 26), AgentTheme.Title, AgentTheme.TextPrimary);
        var computer = Caption(_config.DisplayName, new Rectangle(64, 51, 128, 21), AgentTheme.Small);
        _tooltips.SetToolTip(computer, _config.DisplayName);

        var section = Caption("YOUR WORKSPACE", new Rectangle(22, 106, 170, 24), AgentTheme.SmallStrong);
        var nav = new Panel { Bounds = new Rectangle(12, 138, 184, 104) };
        var editorNav = Choice("Deck editor");
        editorNav.Name = "EditorNavigation";
        _connectionNav.Name = "ConnectionNavigation";
        ((DeckChoiceButton)editorNav).Glyph = "▦";
        ((DeckChoiceButton)_connectionNav).Glyph = "↔";
        editorNav.Bounds = new Rectangle(0, 0, 184, 46);
        _connectionNav.Bounds = new Rectangle(0, 54, 184, 46);
        foreach (var item in new[] { editorNav, _connectionNav })
        {
            item.TextAlign = ContentAlignment.MiddleLeft;
            item.Padding = new Padding(12, 0, 0, 0);
            item.BackColor = AgentTheme.Background;
            nav.Controls.Add(item);
        }
        editorNav.TabIndex = 0;
        _connectionNav.TabIndex = 1;
        _connectionNav.CheckedChanged += (_, _) =>
        {
            if (_connectionNav.Checked) ShowPage(_connectionPage);
        };
        editorNav.CheckedChanged += async (_, _) =>
        {
            if (!editorNav.Checked) return;
            ShowPage(_editorPage);
            if (_installedApps is null) await RefreshInstalledApps();
        };
        if (_config.IsPaired) editorNav.Checked = true;
        else _connectionNav.Checked = true;

        var configFolder = ActionButton("Open config folder");
        configFolder.Bounds = new Rectangle(12, WindowHeight - 54, 184, 38);
        configFolder.TextAlign = ContentAlignment.MiddleLeft;
        configFolder.Padding = new Padding(12, 0, 0, 0);
        configFolder.BackColor = AgentTheme.Background;
        configFolder.Anchor = AnchorStyles.Bottom | AnchorStyles.Left;
        configFolder.Click += (_, _) => openConfigFolder();
        _serverStatus.Anchor = AnchorStyles.Bottom | AnchorStyles.Left;
        _serverStatus.TextAlign = ContentAlignment.MiddleLeft;
        var trayHint = Caption("Keeps running in the tray\nwhen you close this window.",
            new Rectangle(20, WindowHeight - 111, 174, 48), AgentTheme.Small);
        trayHint.Anchor = AnchorStyles.Bottom | AnchorStyles.Left;
        sidebar.Controls.AddRange([logo, name, computer, section, nav, _serverStatus, trayHint, configFolder]);
        return sidebar;
    }

    private void BuildConnectionPage()
    {
        var steps = new DeckSurface
        {
            Bounds = new Rectangle(PagePadding, 112, ContentWidth, 92),
            Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right,
        };
        var stepLayout = new TableLayoutPanel
        {
            Dock = DockStyle.Fill, Padding = new Padding(16, 14, 16, 10),
            ColumnCount = 3, RowCount = 1, BackColor = Color.Transparent,
        };
        foreach (var (title, hint) in new[]
        {
            ("1   Same Wi-Fi", "Connect both devices to your LAN."),
            ("2   Find this PC", "On your phone, tap Connect."),
            ("3   Enter the code", "Pair once. Reconnect any time."),
        })
        {
            stepLayout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100f / 3));
            var step = new Panel { Dock = DockStyle.Fill, Size = new Size(260, 66), Margin = Padding.Empty };
            step.Controls.AddRange([
                Caption(title, new Rectangle(0, 0, 244, 25), AgentTheme.BodyStrong, AgentTheme.TextPrimary),
                Caption(hint, new Rectangle(0, 31, 244, 30), AgentTheme.Small),
            ]);
            stepLayout.Controls.Add(step);
        }
        steps.Controls.Add(stepLayout);
        var pairing = new DeckSurface
        {
            Bounds = new Rectangle(PagePadding, 220, ContentWidth, 170),
            Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right,
        };
        pairing.Controls.AddRange(
        [
            Caption("Pair your phone", new Rectangle(22, 17, ContentWidth - 44, 28),
                AgentTheme.Title, AgentTheme.TextPrimary),
            _pin, _pairHint, _pairButton, _copyPin,
        ]);
        _pin.ForeColor = AgentTheme.TextPrimary;
        _pin.Anchor = AnchorStyles.Top | AnchorStyles.Left;
        _pin.Name = "PairingCode";
        _pairButton.Name = "GeneratePairingCode";
        _copyPin.Name = "CopyPairingCode";
        _connectionStatus.Name = "ConnectionStatus";
        _pairButton.Bounds = new Rectangle(ContentWidth - 206, 59, 184, 40);
        _pairButton.Anchor = AnchorStyles.Top | AnchorStyles.Right;
        _pairButton.Click += (_, _) => ShowPairingCode();
        _copyPin.Bounds = new Rectangle(282, 59, 112, 40);
        _copyPin.Click += (_, _) =>
        {
            var (pin, _) = _config.GetPairingStatus();
            if (pin is not null) CopyText(pin, _copyPin, "Code copied");
        };
        _copyAddress.Bounds = new Rectangle(ContentWidth - 166, 44, 146, 38);
        _copyAddress.Anchor = AnchorStyles.Top | AnchorStyles.Right;
        _copyAddress.Click += (_, _) => CopyAddress();
        _address.TextAlign = ContentAlignment.MiddleLeft;
        _address.ForeColor = AgentTheme.TextPrimary;
        var devices = new DeckSurface
        {
            Bounds = new Rectangle(PagePadding, 406, ContentWidth, 92),
            Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right,
        };
        devices.Controls.AddRange([
            Caption("Paired devices", new Rectangle(20, 14, ContentWidth - 40, 25), AgentTheme.BodyStrong, AgentTheme.TextPrimary),
            _pairedDevices,
        ]);
        var network = new DeckSurface
        {
            Bounds = new Rectangle(PagePadding, 514, ContentWidth, 108),
            Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right,
        };
        network.Controls.AddRange([
            Caption("Manual connection address", new Rectangle(20, 14, ContentWidth - 40, 25), AgentTheme.BodyStrong, AgentTheme.TextPrimary),
            _address, _copyAddress,
        ]);
        var help = ActionButton("Can't find your PC?");
        help.Bounds = new Rectangle(PagePadding, 638, 190, 36);
        help.Click += (_, _) => MessageBox.Show(this,
            $"1. Connect your phone and PC to the same Wi-Fi or LAN.\n\n" +
            $"2. Allow Win Deck Agent through Windows Firewall on private networks (port {_config.Port}).\n\n" +
            "3. Turn off a VPN or guest-network isolation, or enter the manual connection address on your phone.\n\n" +
            "Use Win Deck only on a trusted local network. Do not forward its port to the internet.",
            "Connection help", MessageBoxButtons.OK, MessageBoxIcon.Information);
        _connectionStatus.TextAlign = ContentAlignment.MiddleRight;
        _connectionPage.Controls.AddRange(
        [
            Caption("Connection", new Rectangle(PagePadding, 24, ContentWidth - 220, 46), AgentTheme.Display, AgentTheme.TextPrimary),
            Caption("A quick setup. A wireless control center.", new Rectangle(PagePadding, 76, ContentWidth, 26)),
            _connectionStatus, steps, pairing, devices, network, help,
        ]);
    }

    public void OpenPairing()
    {
        _connectionNav.Checked = true;
        var (pin, _) = _config.GetPairingStatus();
        if (pin is null) ShowPairingCode();
    }

    public void RefreshPairing()
    {
        var (pin, devices) = _config.GetPairingStatus();
        _pin.Font = pin is null ? AgentTheme.Title : AgentTheme.Pin;
        _pin.Text = pin is { Length: 6 } ? $"{pin[..3]} {pin[3..]}" : pin ?? "No active code";
        _pairButton.Text = pin is null ? "Show pairing code" : "Generate new code";
        _copyPin.Enabled = pin is not null;
        _copyPin.Text = "Copy code";
        _pairHint.Text = pin is null
            ? "Open Win Deck on your phone to start pairing."
            : "In Win Deck, tap Connect and enter this code.";
        _pairedDevices.Text = devices.Length == 0
            ? "No devices yet. Pair your first phone using the code above."
            : string.Join("  ·  ", devices);
        _tooltips.SetToolTip(_pairedDevices, _pairedDevices.Text);
    }

    public void SetServerStatus(AgentServerStatus status)
    {
        (_serverStatus.Text, _serverStatus.ForeColor) = status switch
        {
            AgentServerStatus.Listening => ("●  Listening on LAN", AgentTheme.Green),
            AgentServerStatus.Failed => ("●  Agent offline", AgentTheme.Red),
            _ => ("●  Starting agent", AgentTheme.Amber),
        };
        (_connectionStatus.Text, _connectionStatus.ForeColor) = status switch
        {
            AgentServerStatus.Listening => ("●  Ready on your network", AgentTheme.Green),
            AgentServerStatus.Failed => ("●  Server unavailable", AgentTheme.Red),
            _ => ("●  Starting agent", AgentTheme.Amber),
        };
        _tooltips.SetToolTip(_serverStatus, status == AgentServerStatus.Failed
            ? "The server could not start. Check the port and restart the agent."
            : $"Local network server · port {_config.Port}. Paired does not mean currently connected.");
    }

    private void ShowPairingCode()
    {
        try
        {
            _config.CreatePairingPin();
            RefreshPairing();
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException)
        {
            MessageBox.Show(this, $"Could not save a pairing code.\n\n{error.Message}", Text,
                MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
    }

    private void ShowPage(Panel page)
    {
        var viewport = page == _editorPage ? _editorViewport : _connectionViewport;
        if (_activeViewport == viewport) return;

        // Commit visibility as one layout update. Each viewport also retains
        // its own scroll position, so navigation cannot move the other page.
        _workspace.SuspendLayout();
        _editorViewport.SuspendLayout();
        _connectionViewport.SuspendLayout();
        try
        {
            _activeViewport?.Hide();
            viewport.Show();
            viewport.BringToFront();
            _activeViewport = viewport;
        }
        finally
        {
            _editorViewport.ResumeLayout(true);
            _connectionViewport.ResumeLayout(true);
            _workspace.ResumeLayout(true);
        }
    }

    private void RefreshAddresses()
    {
        var addresses = AgentNetwork.GetAddresses(_config.Port);
        if (_address.Text != addresses[0])
        {
            _address.Text = addresses[0];
            _copyAddress.Text = "Copy address";
        }

        _tooltips.SetToolTip(_address, string.Join(Environment.NewLine, addresses));
    }

    private void CopyAddress()
        => CopyText(_address.Text, _copyAddress, "Address copied");

    private static void CopyText(string text, Button button, string success)
    {
        try
        {
            Clipboard.SetText(text);
            button.Text = success;
        }
        catch (ExternalException)
        {
            button.Text = "Try copying again";
        }
    }

    private static Button ActionButton(string text, bool primary = false)
    {
        var button = new DeckActionButton
        {
            Text = text,
            UseMnemonic = false,
            Font = AgentTheme.BodyStrong,
            BackColor = primary ? AgentTheme.Accent : AgentTheme.Surface,
            ForeColor = primary ? Color.White : AgentTheme.TextPrimary,
        };
        StyleButton(button,
            primary ? AgentTheme.AccentHover : AgentTheme.SurfaceHover,
            primary ? AgentTheme.AccentPressed : AgentTheme.AccentSurface);
        return button;
    }

    private static RadioButton Choice(string text)
    {
        var button = new DeckChoiceButton
        {
            Text = text,
            Appearance = Appearance.Button,
            TextAlign = ContentAlignment.MiddleCenter,
            Font = AgentTheme.BodyStrong,
            BackColor = AgentTheme.Surface,
            ForeColor = AgentTheme.TextPrimary,
        };
        StyleButton(button, AgentTheme.SurfaceHover, AgentTheme.AccentSurface);
        button.FlatAppearance.CheckedBackColor = AgentTheme.AccentSurface;
        button.CheckedChanged += (_, _) =>
            button.ForeColor = button.Checked ? AgentTheme.AccentSoft : AgentTheme.TextPrimary;
        return button;
    }

    private static void StyleButton(ButtonBase button, Color hover, Color pressed)
    {
        button.FlatStyle = FlatStyle.Flat;
        button.UseVisualStyleBackColor = false;
        button.FlatAppearance.BorderSize = 0;
        button.FlatAppearance.MouseOverBackColor = hover;
        button.FlatAppearance.MouseDownBackColor = pressed;
        button.Cursor = Cursors.Hand;
    }

    private static Label Caption(string text, Rectangle bounds, Font? font = null, Color? color = null)
        => new()
        {
            Text = text,
            Bounds = bounds,
            Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right,
            Font = font ?? AgentTheme.Body,
            ForeColor = color ?? AgentTheme.TextSecondary,
            BackColor = Color.Transparent,
            AutoEllipsis = true,
            UseMnemonic = false,
        };

    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        NativeMethods.UseDarkTitleBar(Handle);
        UpdateViewportMinimumSize();
    }

    protected override void OnDpiChanged(DpiChangedEventArgs e)
    {
        base.OnDpiChanged(e);
        UpdateViewportMinimumSize();
    }

    private void UpdateViewportMinimumSize()
    {
        var minimum = new Size(LogicalToDeviceUnits(MinimumPageWidth), 0);
        _editorViewport.AutoScrollMinSize = minimum;
        _connectionViewport.AutoScrollMinSize = minimum;
    }

    protected override void OnShown(EventArgs e)
    {
        base.OnShown(e);
        var area = Screen.FromControl(this).WorkingArea;
        MinimumSize = new Size(Math.Min(MinimumSize.Width, area.Width), Math.Min(MinimumSize.Height, area.Height));
        var width = Math.Min(Width, area.Width);
        var height = Math.Min(Height, area.Height);
        if (width != Width || height != Height)
        {
            Bounds = new Rectangle(area.Left + (area.Width - width) / 2,
                area.Top + (area.Height - height) / 2, width, height);
        }
    }

    protected override bool ProcessDialogKey(Keys keyData)
    {
        if (keyData != Keys.Escape) return base.ProcessDialogKey(keyData);
        Close();
        return true;
    }

    protected override bool ProcessCmdKey(ref Message msg, Keys keyData)
    {
        if (_editorPage.Visible && keyData == (Keys.Control | Keys.S))
        {
            ApplyProfile();
            return true;
        }
        if (_editorPage.Visible && keyData == (Keys.Control | Keys.F))
        {
            _search.Focus();
            _search.SelectAll();
            return true;
        }
        return base.ProcessCmdKey(ref msg, keyData);
    }

    protected override void OnFormClosing(FormClosingEventArgs e)
    {
        if (e.CloseReason == CloseReason.UserClosing && !DiscardDraft()) e.Cancel = true;
        base.OnFormClosing(e);
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            _addressTimer.Dispose();
            _tooltips.Dispose();
        }

        base.Dispose(disposing);
        if (disposing) _logo.Dispose();
    }
}
