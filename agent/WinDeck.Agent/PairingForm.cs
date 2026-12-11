using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;
using WinDeck.Agent.Native;

namespace WinDeck.Agent;

/// <summary>
/// The agent's main window. It follows the Win Deck visual language: graphite
/// surfaces, blue accents, rounded cards and a live pairing code.
/// </summary>
internal sealed class PairingForm : Form
{
    private const int WmNcLButtonDown = 0xA1;
    private const int HtCaption = 0x2;

    private readonly AgentConfig _config;
    private readonly Label _pinLabel;
    private readonly Label _addressLabel;
    private readonly Label _pairedLabel;
    private readonly StatusPill _statusPill;
    private readonly System.Windows.Forms.Timer _refreshTimer = new()
    {
        Interval = 2500,
    };

    public PairingForm(AgentConfig config, string pin, Action openConfigFolder)
    {
        _config = config;

        SuspendLayout();
        Text = AgentInfo.Name;
        Icon = AgentIcons.App;
        StartPosition = FormStartPosition.CenterScreen;
        FormBorderStyle = FormBorderStyle.None;
        MaximizeBox = false;
        MinimizeBox = false;
        ShowInTaskbar = true;
        TopMost = true;
        KeyPreview = true;
        AutoScaleDimensions = new SizeF(96f, 96f);
        AutoScaleMode = AutoScaleMode.Dpi;
        DoubleBuffered = true;
        ClientSize = new Size(580, 490);
        BackColor = AgentTheme.Background;
        ForeColor = AgentTheme.TextPrimary;
        Font = AgentTheme.Body;
        Padding = new Padding(1);

        var logo = new DeckLogo
        {
            Bounds = new Rectangle(32, 26, 44, 44),
        };

        var brand = new Label
        {
            Text = AgentInfo.Name,
            Font = AgentTheme.Title,
            ForeColor = AgentTheme.TextPrimary,
            BackColor = Color.Transparent,
            AutoSize = false,
            Bounds = new Rectangle(88, 24, 250, 24),
        };

        var subtitle = new Label
        {
            Text = "Local PC control",
            Font = AgentTheme.Small,
            ForeColor = AgentTheme.TextMuted,
            BackColor = Color.Transparent,
            AutoSize = false,
            Bounds = new Rectangle(88, 49, 250, 18),
        };

        _statusPill = new StatusPill
        {
            Bounds = new Rectangle(404, 31, 112, 28),
        };

        var closeButton = new DeckIconButton
        {
            AccessibleName = "Close pairing window",
            Bounds = new Rectangle(528, 29, 32, 32),
        };
        closeButton.Click += (_, _) => Close();

        var title = new Label
        {
            Text = "Pair your phone",
            Font = AgentTheme.Display,
            ForeColor = AgentTheme.TextPrimary,
            BackColor = Color.Transparent,
            AutoSize = false,
            Bounds = new Rectangle(32, 78, 516, 42),
        };

        var hint = new Label
        {
            Text = "Open Win Deck on your phone, connect to this PC, and enter the "
                + "code below. Both devices need to be on the same Wi-Fi network.",
            Font = AgentTheme.Body,
            ForeColor = AgentTheme.TextSecondary,
            BackColor = Color.Transparent,
            AutoSize = false,
            Bounds = new Rectangle(32, 121, 500, 38),
        };

        var pinCard = new DeckCard
        {
            Bounds = new Rectangle(32, 164, 516, 112),
        };

        var pinCaption = new Label
        {
            Text = "PAIRING CODE",
            Font = AgentTheme.SmallStrong,
            ForeColor = AgentTheme.TextMuted,
            BackColor = Color.Transparent,
            AutoSize = false,
            Bounds = new Rectangle(24, 13, 200, 18),
        };

        _pinLabel = new Label
        {
            Text = FormatPin(pin),
            Font = AgentTheme.Pin,
            ForeColor = AgentTheme.AccentSoft,
            BackColor = Color.Transparent,
            TextAlign = ContentAlignment.MiddleLeft,
            AutoSize = false,
            Bounds = new Rectangle(22, 30, 472, 64),
        };

        pinCard.Controls.AddRange([pinCaption, _pinLabel]);

        var addressCaption = new Label
        {
            Text = $"AGENT ADDRESS  ·  {_config.DisplayName}",
            Font = AgentTheme.SmallStrong,
            ForeColor = AgentTheme.TextMuted,
            BackColor = Color.Transparent,
            AutoSize = false,
            AutoEllipsis = true,
            Bounds = new Rectangle(32, 289, 516, 18),
        };

        _addressLabel = new Label
        {
            Text = AgentNetwork.BuildWebSocketAddresses(_config.Port),
            Font = AgentTheme.Mono,
            ForeColor = AgentTheme.TextSecondary,
            BackColor = Color.Transparent,
            TextAlign = ContentAlignment.TopLeft,
            AutoEllipsis = true,
            AutoSize = false,
            Bounds = new Rectangle(32, 309, 384, 54),
        };

        var copyButton = new DeckButton
        {
            Text = "Copy address",
            TabIndex = 0,
            Bounds = new Rectangle(420, 309, 128, 38),
        };
        copyButton.Click += (_, _) => CopyAddress();

        var newCodeButton = new DeckButton
        {
            Text = "Generate new code",
            Primary = true,
            TabIndex = 1,
            Bounds = new Rectangle(32, 372, 200, 42),
        };
        newCodeButton.Click += (_, _) => RefreshPin(_config.CreatePairingPin());

        var closeTextButton = new DeckButton
        {
            Text = "Close",
            TabIndex = 3,
            Bounds = new Rectangle(428, 372, 120, 42),
        };
        closeTextButton.Click += (_, _) => Close();

        var configButton = new DeckButton
        {
            Text = "Config folder",
            TabIndex = 2,
            Bounds = new Rectangle(244, 372, 140, 42),
        };
        configButton.Click += (_, _) => openConfigFolder();

        _pairedLabel = new Label
        {
            Text = PairedText(),
            Font = AgentTheme.Body,
            ForeColor = AgentTheme.TextMuted,
            BackColor = Color.Transparent,
            AutoEllipsis = true,
            AutoSize = false,
            Bounds = new Rectangle(32, 422, 516, 20),
        };

        var divider = new Panel
        {
            BackColor = AgentTheme.Border,
            Bounds = new Rectangle(32, 450, 516, 1),
        };

        var footer = new Label
        {
            Text = "If your phone can’t find this PC, allow Win Deck through Windows Firewall.",
            Font = AgentTheme.Small,
            ForeColor = AgentTheme.TextMuted,
            BackColor = Color.Transparent,
            AutoSize = false,
            Bounds = new Rectangle(32, 459, 516, 28),
        };

        Controls.AddRange(
        [
            logo,
            brand,
            subtitle,
            _statusPill,
            closeButton,
            title,
            hint,
            pinCard,
            addressCaption,
            _addressLabel,
            copyButton,
            newCodeButton,
            closeTextButton,
            configButton,
            _pairedLabel,
            divider,
            footer,
        ]);

        foreach (var dragSurface in new Control[] { this, logo, brand, subtitle, title })
        {
            dragSurface.MouseDown += BeginWindowDrag;
        }

        _refreshTimer.Tick += (_, _) => RefreshAddresses();
        _refreshTimer.Start();
        ResumeLayout();
    }

    public void SetServerStatus(AgentServerStatus status)
    {
        (_statusPill.Text, _statusPill.DotColor) = status switch
        {
            AgentServerStatus.Listening => ("LISTENING", AgentTheme.Green),
            AgentServerStatus.Failed => ("OFFLINE", AgentTheme.Red),
            _ => ("STARTING", AgentTheme.Amber),
        };
        _statusPill.Invalidate();
    }

    private void RefreshPin(string pin)
    {
        _pinLabel.Text = FormatPin(pin);
        _pairedLabel.Text = PairedText();
    }

    protected override void OnShown(EventArgs e)
    {
        base.OnShown(e);
        var workArea = Screen.FromControl(this).WorkingArea;
        var width = Math.Min(Width, workArea.Width);
        var height = Math.Min(Height, workArea.Height);
        if (width != Width || height != Height)
        {
            AutoScroll = true;
            Bounds = new Rectangle(
                workArea.Left + (workArea.Width - width) / 2,
                workArea.Top + (workArea.Height - height) / 2,
                width,
                height);
        }

        RefreshAddresses();
    }

    protected override void OnKeyDown(KeyEventArgs e)
    {
        if (e.KeyCode == Keys.Escape)
        {
            e.Handled = true;
            Close();
            return;
        }

        base.OnKeyDown(e);
    }

    protected override void OnResize(EventArgs e)
    {
        base.OnResize(e);
        if (Width < 2 || Height < 2)
        {
            return;
        }

        using var path = AgentTheme.Rounded(
            new Rectangle(0, 0, Width, Height),
            LogicalToDeviceUnits(26));
        var previous = Region;
        Region = new Region(path);
        previous?.Dispose();
    }

    protected override void OnPaintBackground(PaintEventArgs e)
    {
        var graphics = e.Graphics;
        graphics.SmoothingMode = SmoothingMode.AntiAlias;

        using (var fill = new LinearGradientBrush(
            ClientRectangle,
            AgentTheme.BackgroundTop,
            AgentTheme.Background,
            90f))
        {
            graphics.FillRectangle(fill, ClientRectangle);
        }

        AgentTheme.DrawGlow(
            graphics,
            new Rectangle(-220, -260, 620, 620),
            AgentTheme.Accent,
            0.16f);

        AgentTheme.DrawGlow(
            graphics,
            new Rectangle(300, 300, 520, 520),
            AgentTheme.AccentDeep,
            0.1f);

        var bounds = new Rectangle(0, 0, Width - 1, Height - 1);
        using var path = AgentTheme.Rounded(bounds, LogicalToDeviceUnits(26));
        using var pen = new Pen(AgentTheme.BorderStrong);
        graphics.DrawPath(pen, path);
    }

    protected override CreateParams CreateParams
    {
        get
        {
            var parameters = base.CreateParams;
            parameters.ClassStyle |= 0x00020000; // CS_DROPSHADOW
            return parameters;
        }
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            _refreshTimer.Stop();
            _refreshTimer.Dispose();
        }

        base.Dispose(disposing);
    }

    private void BeginWindowDrag(object? sender, MouseEventArgs e)
    {
        if (e.Button != MouseButtons.Left)
        {
            return;
        }

        // Let Windows perform the drag so it stays correct under DPI scaling
        // and across monitors, exactly like a normal title bar.
        NativeMethods.ReleaseCapture();
        NativeMethods.SendMessage(
            Handle,
            WmNcLButtonDown,
            (IntPtr)HtCaption,
            IntPtr.Zero);
    }

    private void RefreshAddresses()
    {
        var address = AgentNetwork.BuildWebSocketAddresses(_config.Port);
        if (_addressLabel.Text != address)
        {
            _addressLabel.Text = address;
        }
    }

    private string PairedText()
    {
        var devices = _config.GetPairedDevices();
        return devices.Length == 0
            ? "No devices paired yet. Waiting for your phone…"
            : $"Paired: {string.Join(", ", devices)}";
    }

    private void CopyAddress()
    {
        try
        {
            Clipboard.SetText(AgentNetwork.BuildPrimaryAddress(_config.Port));
        }
        catch (ExternalException)
        {
            // Clipboard was locked by another app; nothing to do.
        }
    }

    private static string FormatPin(string pin) => string.Join(" ", pin.ToCharArray());
}
