using System.Diagnostics;
using System.Runtime.InteropServices;

namespace WinDeck.Agent;

internal enum AgentServerStatus
{
    Starting,
    Listening,
    Failed,
}

/// <summary>
/// Keeps the agent running in the tray independently of its dashboard window.
/// </summary>
internal sealed class AgentContext : ApplicationContext
{
    private readonly AgentConfig _config;
    private readonly AgentServer _server;
    private readonly NotifyIcon _tray;
    private readonly ContextMenuStrip _menu;
    private readonly SynchronizationContext _ui;

    private AgentForm? _window;
    private ToolStripMenuItem? _statusItem;
    private ToolStripMenuItem? _pairedItem;
    private AgentServerStatus _serverStatus;
    private bool _cleaned;

    public AgentContext(AgentConfig config)
    {
        _config = config;
        _ui = SynchronizationContext.Current ?? new WindowsFormsSynchronizationContext();

        _server = new AgentServer(config) { OnPaired = OnPaired };

        _menu = BuildMenu();
        _tray = new NotifyIcon
        {
            Icon = AgentIcons.App,
            Text = $"{AgentInfo.Name} · port {config.Port}",
            Visible = true,
            ContextMenuStrip = _menu,
        };
        _tray.DoubleClick += (_, _) => OpenWindow();

        _ = StartServerAsync();

        if (!config.IsPaired)
        {
            RunOnUi(OpenWindow);
        }
    }

    private ContextMenuStrip BuildMenu()
    {
        var menu = new ContextMenuStrip
        {
            BackColor = AgentTheme.Surface,
            ForeColor = AgentTheme.TextPrimary,
            Font = AgentTheme.Body,
            Renderer = new DeckMenuRenderer(),
            ShowImageMargin = false,
            DropShadowEnabled = true,
            Padding = new Padding(4, 6, 4, 6),
        };

        var header = new ToolStripMenuItem($"WIN DECK AGENT  ·  v{AgentInfo.Version}")
        {
            Enabled = false,
            Font = AgentTheme.SmallStrong,
            ForeColor = AgentTheme.AccentSoft,
            Padding = new Padding(8, 4, 8, 2),
        };

        _statusItem = new ToolStripMenuItem("Starting server…")
        {
            Enabled = false,
            ForeColor = AgentTheme.TextMuted,
        };

        _pairedItem = new ToolStripMenuItem("No paired devices yet")
        {
            Enabled = false,
            ForeColor = AgentTheme.TextMuted,
        };

        var showItem = new ToolStripMenuItem(
            "Open Win Deck Agent",
            null,
            (_, _) => OpenWindow())
        {
            Font = AgentTheme.BodyStrong,
            Padding = new Padding(8, 6, 8, 6),
        };

        var pairItem = new ToolStripMenuItem(
            "Show pairing code…",
            null,
            (_, _) => ShowPairing());

        var copyItem = new ToolStripMenuItem(
            "Copy agent address",
            null,
            (_, _) => CopyAddress());

        var configItem = new ToolStripMenuItem(
            "Open config folder",
            null,
            (_, _) => OpenConfigFolder());

        var chromeItem = new ToolStripMenuItem("Chrome tab setup…", null, (_, _) => OpenChromeSetup());

        var exitItem = new ToolStripMenuItem(
            "Quit Win Deck Agent",
            null,
            (_, _) => ExitThread());

        menu.Items.AddRange(
        [
            header,
            _statusItem,
            _pairedItem,
            new ToolStripSeparator(),
            showItem,
            pairItem,
            copyItem,
            configItem,
            chromeItem,
            new ToolStripSeparator(),
            exitItem,
        ]);

        menu.Opening += (_, _) => RefreshMenu();
        return menu;
    }

    private void RefreshMenu()
    {
        if (_statusItem is not null)
        {
            _statusItem.Text = _serverStatus switch
            {
                AgentServerStatus.Listening => $"Listening on port {_config.Port}",
                AgentServerStatus.Failed => "Server failed to start",
                _ => "Starting server…",
            };
        }

        if (_pairedItem is not null)
        {
            var (_, devices) = _config.GetPairingStatus();
            _pairedItem.Text = devices.Length == 0
                ? "No paired devices yet"
                : $"{devices.Length} paired {(devices.Length == 1 ? "device" : "devices")}";
        }
    }

    private void CopyAddress()
    {
        try
        {
            Clipboard.SetText(AgentNetwork.BuildPrimaryAddress(_config.Port));
        }
        catch (ExternalException)
        {
            // Clipboard was locked by another app.
        }
    }

    private void OpenChromeSetup()
    {
        var folder = Path.Combine(AppContext.BaseDirectory, "ChromeExtension");
        if (!Directory.Exists(folder))
        {
            MessageBox.Show("The ChromeExtension folder is missing from the agent installation.", AgentInfo.Name);
            return;
        }

        MessageBox.Show(
            "In Chrome, open chrome://extensions, turn on Developer mode, and choose Load unpacked. " +
            "Select the ChromeExtension folder that opens next. " +
            "If you use a custom agent port, set it in the extension’s options.",
            "Win Deck Chrome tab status", MessageBoxButtons.OK, MessageBoxIcon.Information);
        Process.Start(new ProcessStartInfo(folder) { UseShellExecute = true });
    }

    private async Task StartServerAsync()
    {
        try
        {
            await _server.StartAsync();
            RunOnUi(() => SetServerStatus(AgentServerStatus.Listening));
        }
        catch (Exception exception)
        {
            RunOnUi(() =>
            {
                SetServerStatus(AgentServerStatus.Failed);
                _tray.ShowBalloonTip(
                    5000,
                    "Win Deck Agent failed to start",
                    exception.Message,
                    ToolTipIcon.Error);
            });
        }
    }

    private void SetServerStatus(AgentServerStatus status)
    {
        _serverStatus = status;
        RefreshMenu();
        _window?.SetServerStatus(status);
    }

    private void OpenWindow()
    {
        if (_window is { IsDisposed: false })
        {
            if (_window.WindowState == FormWindowState.Minimized)
            {
                _window.WindowState = FormWindowState.Normal;
            }

            _window.Activate();
            return;
        }

        _window = new AgentForm(_config, OpenConfigFolder);
        _window.SetServerStatus(_serverStatus);
        _window.FormClosed += (_, _) => _window = null;
        _window.Show();
    }

    private void ShowPairing()
    {
        OpenWindow();
        _window?.OpenPairing();
    }

    private void OnPaired(string device)
    {
        RunOnUi(() =>
        {
            _window?.RefreshPairing();
            _tray.ShowBalloonTip(
                4000,
                "Device paired",
                $"{device} can now control this PC.",
                ToolTipIcon.Info);
        });
    }

    private void OpenConfigFolder()
    {
        var folder = Path.GetDirectoryName(AgentConfig.FilePath)!;
        Directory.CreateDirectory(folder);
        Process.Start(new ProcessStartInfo
        {
            FileName = folder,
            UseShellExecute = true,
        });
    }

    private void RunOnUi(Action action)
    {
        if (SynchronizationContext.Current == _ui)
        {
            action();
        }
        else
        {
            _ui.Post(_ =>
            {
                if (!_cleaned) action();
            }, null);
        }
    }

    protected override void ExitThreadCore()
    {
        Cleanup();
        base.ExitThreadCore();
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            Cleanup();
        }

        base.Dispose(disposing);
    }

    private void Cleanup()
    {
        if (_cleaned)
        {
            return;
        }

        _cleaned = true;

        _window?.Close();
        _tray.Visible = false;
        _tray.Dispose();
        _menu.Dispose();
        AgentIcons.Dispose();

        try
        {
            _server.DisposeAsync().AsTask().Wait(TimeSpan.FromSeconds(2));
        }
        catch (AggregateException)
        {
            // Server already stopped.
        }
    }
}
