using System.Runtime.InteropServices;
using WinDeck.Agent.Native;

namespace WinDeck.Agent;

internal sealed class AgentForm : Form
{
    private const int SidebarWidth = 188;
    private const int PageWidth = 602;
    private const int PageHeight = 452;
    private const int PagePadding = 34;
    private const int ContentWidth = PageWidth - 2 * PagePadding;
    private const int MinimumPageWidth = 460;

    private readonly AgentConfig _config;
    private readonly Panel _workspace = new() { AutoScroll = true, Dock = DockStyle.Fill, Margin = Padding.Empty };
    private readonly Panel _layoutPage = new() { Size = new Size(PageWidth, PageHeight), Dock = DockStyle.Top };
    private readonly Panel _connectionPage = new() { Size = new Size(PageWidth, PageHeight), Dock = DockStyle.Top };
    private readonly RadioButton _connectionNav = Choice("Connection");
    private readonly GridPreview _preview = new();
    private readonly Label _previewDetails = Caption("", new Rectangle(208, 167, 360, 24), AgentTheme.Small);
    private readonly Label _layoutStatus = Caption("", new Rectangle(192, 390, 376, 40), AgentTheme.Small);
    private readonly Label _serverStatus = Caption("", new Rectangle(14, 368, 160, 26), AgentTheme.Small);
    private readonly Label _pairedDevices = Caption("", new Rectangle(34, 140, ContentWidth, 34));
    private readonly Label _pin = Caption("", new Rectangle(18, 50, 190, 52));
    private readonly Label _pairHint = Caption("", new Rectangle(18, 104, ContentWidth - 36, 30), AgentTheme.Small);
    private readonly Button _pairButton = ActionButton("");
    private readonly Label _address = Caption("", new Rectangle(34, 378, ContentWidth - 158, 40), AgentTheme.Mono);
    private readonly Button _copyAddress = ActionButton("Copy address");
    private readonly System.Windows.Forms.Timer _addressTimer = new() { Interval = 2500 };
    private readonly ToolTip _tooltips = new();
    private readonly Bitmap _logo = AgentIcons.App.ToBitmap();
    private (int Rows, int Columns) _selectedLayout;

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
        ClientSize = new Size(SidebarWidth + PageWidth, 456);
        MinimumSize = new Size(700, 350);
        BackColor = AgentTheme.Surface;
        ForeColor = AgentTheme.TextPrimary;

        var frame = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            ColumnCount = 2,
            RowCount = 1,
            Margin = Padding.Empty,
        };
        frame.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, SidebarWidth));
        frame.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        frame.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        BuildLayoutPage(config.GetAppGrid());
        BuildConnectionPage();
        var sidebar = BuildSidebar(openConfigFolder);

        _workspace.Controls.AddRange([_layoutPage, _connectionPage]);
        frame.Controls.Add(sidebar, 0, 0);
        frame.Controls.Add(_workspace, 1, 0);
        Controls.Add(frame);
        RefreshPairing();
        RefreshAddresses();
        _addressTimer.Tick += (_, _) => RefreshAddresses();
        _addressTimer.Start();
        ResumeLayout();
    }

    private Panel BuildSidebar(Action openConfigFolder)
    {
        var sidebar = new Panel
        {
            Dock = DockStyle.Fill,
            Margin = Padding.Empty,
            Size = new Size(SidebarWidth, 456),
            BackColor = AgentTheme.Background,
        };
        var logo = new PictureBox
        {
            Image = _logo,
            SizeMode = PictureBoxSizeMode.Zoom,
            Bounds = new Rectangle(16, 23, 32, 32),
            TabStop = false,
        };
        var name = Caption("Win Deck", new Rectangle(55, 20, 118, 26), AgentTheme.Title, AgentTheme.TextPrimary);
        var computer = Caption(_config.DisplayName, new Rectangle(55, 46, 118, 21), AgentTheme.Small);
        _tooltips.SetToolTip(computer, _config.DisplayName);

        var nav = new Panel { Bounds = new Rectangle(10, 93, 168, 90) };
        var layoutNav = Choice("App grid");
        layoutNav.Bounds = new Rectangle(0, 0, 168, 40);
        _connectionNav.Bounds = new Rectangle(0, 46, 168, 40);
        foreach (var item in new[] { layoutNav, _connectionNav })
        {
            item.TextAlign = ContentAlignment.MiddleLeft;
            item.Padding = new Padding(12, 0, 0, 0);
            item.BackColor = AgentTheme.Background;
            nav.Controls.Add(item);
        }
        layoutNav.TabIndex = 0;
        _connectionNav.TabIndex = 1;
        layoutNav.CheckedChanged += (_, _) =>
        {
            if (layoutNav.Checked) ShowPage(_layoutPage);
        };
        _connectionNav.CheckedChanged += (_, _) =>
        {
            if (_connectionNav.Checked) ShowPage(_connectionPage);
        };
        if (_config.IsPaired) layoutNav.Checked = true;
        else _connectionNav.Checked = true;

        var configFolder = ActionButton("Open config folder");
        configFolder.Bounds = new Rectangle(10, 405, 168, 36);
        configFolder.TextAlign = ContentAlignment.MiddleLeft;
        configFolder.Padding = new Padding(12, 0, 0, 0);
        configFolder.BackColor = AgentTheme.Background;
        configFolder.Anchor = AnchorStyles.Bottom | AnchorStyles.Left;
        configFolder.Click += (_, _) => openConfigFolder();
        _serverStatus.Anchor = AnchorStyles.Bottom | AnchorStyles.Left;
        _serverStatus.TextAlign = ContentAlignment.MiddleLeft;
        sidebar.Controls.AddRange([logo, name, computer, nav, _serverStatus, configFolder]);
        return sidebar;
    }

    private void BuildLayoutPage(AppGridLayout? saved)
    {
        _layoutPage.Controls.AddRange(
        [
            Caption("App grid", new Rectangle(34, 26, ContentWidth, 44), AgentTheme.Display, AgentTheme.TextPrimary),
            Caption("Set the layout of the Productivity profile on your phone.", new Rectangle(34, 74, ContentWidth, 28)),
        ]);

        var presets = new TableLayoutPanel
        {
            Bounds = new Rectangle(PagePadding, 113, ContentWidth, 42),
            Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right,
            ColumnCount = AppGridLayout.Presets.Count,
            RowCount = 1,
        };
        var selected = (saved?.Rows ?? 2, saved?.Columns ?? 4);
        foreach (var (rows, columns) in AppGridLayout.Presets)
        {
            var option = Choice($"{rows} × {columns}");
            option.AccessibleName = $"{rows} rows, {columns} columns";
            option.Dock = DockStyle.Fill;
            option.Margin = new Padding(0, 0, presets.Controls.Count == AppGridLayout.Presets.Count - 1 ? 0 : 8, 0);
            option.CheckedChanged += (_, _) =>
            {
                if (option.Checked) PreviewLayout(rows, columns);
            };
            presets.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 1));
            presets.Controls.Add(option);
            option.Checked = selected == (rows, columns);
        }

        var apply = ActionButton("&Apply to phone", primary: true);
        apply.Bounds = new Rectangle(PagePadding, 390, 144, 40);
        apply.Click += (_, _) => ApplyLayout();
        _layoutStatus.Text = saved is null ? "Updates the phone when it connects." : SavedLayout(saved.Rows, saved.Columns);
        _layoutStatus.TextAlign = ContentAlignment.MiddleLeft;
        _previewDetails.TextAlign = ContentAlignment.MiddleRight;
        _preview.Bounds = new Rectangle(PagePadding, 199, ContentWidth, 168);
        _preview.Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right;
        var previewTitle = Caption("Layout preview", new Rectangle(34, 167, 170, 24),
            AgentTheme.BodyStrong, AgentTheme.TextPrimary);
        previewTitle.Anchor = AnchorStyles.Top | AnchorStyles.Left;
        _layoutPage.Controls.AddRange(
        [
            presets, previewTitle, _previewDetails, _preview, apply, _layoutStatus,
        ]);
    }

    private void BuildConnectionPage()
    {
        var pairing = new Panel
        {
            Bounds = new Rectangle(PagePadding, 187, ContentWidth, 139),
            Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right,
            BackColor = AgentTheme.SurfaceRaised,
        };
        pairing.Controls.AddRange(
        [
            Caption("Pairing code", new Rectangle(18, 16, ContentWidth - 36, 30),
                AgentTheme.Title, AgentTheme.TextPrimary),
            _pin, _pairHint, _pairButton,
        ]);
        _pin.ForeColor = AgentTheme.TextPrimary;
        _pin.Anchor = AnchorStyles.Top | AnchorStyles.Left;
        _pairButton.Bounds = new Rectangle(ContentWidth - 178, 50, 160, 40);
        _pairButton.Anchor = AnchorStyles.Top | AnchorStyles.Right;
        _pairButton.BackColor = AgentTheme.SurfaceHover;
        _pairButton.Click += (_, _) => ShowPairingCode();
        _copyAddress.Bounds = new Rectangle(ContentWidth + PagePadding - 142, 378, 142, 40);
        _copyAddress.Anchor = AnchorStyles.Top | AnchorStyles.Right;
        _copyAddress.Click += (_, _) => CopyAddress();
        _address.TextAlign = ContentAlignment.MiddleLeft;
        _address.ForeColor = AgentTheme.TextPrimary;
        _connectionPage.Controls.AddRange(
        [
            Caption("Connection", new Rectangle(34, 26, ContentWidth, 44), AgentTheme.Display, AgentTheme.TextPrimary),
            Caption("Connect your phone and this PC to the same Wi-Fi network.", new Rectangle(34, 74, ContentWidth, 28)),
            Caption("Paired devices", new Rectangle(34, 113, ContentWidth, 25), AgentTheme.BodyStrong, AgentTheme.TextPrimary),
            _pairedDevices, pairing,
            Caption("PC address", new Rectangle(34, 344, ContentWidth, 26), AgentTheme.BodyStrong, AgentTheme.TextPrimary),
            _address, _copyAddress,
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
        _pairHint.Text = pin is null
            ? "Open Win Deck on your phone to start pairing."
            : "In Win Deck, tap Connect and enter this code.";
        _pairedDevices.Text = devices.Length == 0 ? "No phone paired yet" : string.Join(", ", devices);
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
        _layoutPage.Visible = page == _layoutPage;
        _connectionPage.Visible = page == _connectionPage;
        _workspace.AutoScrollPosition = Point.Empty;
    }

    private void PreviewLayout(int rows, int columns)
    {
        _selectedLayout = (rows, columns);
        _preview.UpdateLayout(rows, columns);
        _previewDetails.Text = $"{rows} rows · {columns} columns · {rows * columns} slots";
    }

    private void ApplyLayout()
    {
        var (rows, columns) = _selectedLayout;
        try
        {
            _config.SetAppGrid(rows, columns);
            _layoutStatus.ForeColor = AgentTheme.AccentSoft;
            _layoutStatus.Text = SavedLayout(rows, columns);
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException)
        {
            _layoutStatus.ForeColor = AgentTheme.Red;
            _layoutStatus.Text = "Could not save the layout. Try again.";
        }
    }

    private static string SavedLayout(int rows, int columns)
        => $"Saved {rows} × {columns} · syncs when connected";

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
    {
        try
        {
            Clipboard.SetText(_address.Text);
            _copyAddress.Text = "Address copied";
        }
        catch (ExternalException)
        {
            _copyAddress.Text = "Copy failed";
        }
    }

    private static Button ActionButton(string text, bool primary = false)
    {
        var button = new Button
        {
            Text = text,
            Font = AgentTheme.BodyStrong,
            BackColor = primary ? AgentTheme.Accent : AgentTheme.SurfaceRaised,
            ForeColor = primary ? Color.White : AgentTheme.TextPrimary,
        };
        StyleButton(button,
            primary ? AgentTheme.AccentHover : AgentTheme.SurfaceHover,
            primary ? AgentTheme.AccentPressed : AgentTheme.AccentSurface);
        return button;
    }

    private static RadioButton Choice(string text)
    {
        var button = new RadioButton
        {
            Text = text,
            Appearance = Appearance.Button,
            TextAlign = ContentAlignment.MiddleCenter,
            Font = AgentTheme.BodyStrong,
            BackColor = AgentTheme.SurfaceRaised,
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
        _workspace.AutoScrollMinSize = new Size(LogicalToDeviceUnits(MinimumPageWidth), 0);
    }

    protected override void OnDpiChanged(DpiChangedEventArgs e)
    {
        base.OnDpiChanged(e);
        _workspace.AutoScrollMinSize = new Size(LogicalToDeviceUnits(MinimumPageWidth), 0);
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
