using System.Diagnostics;

namespace WinDeck.Agent;

/// <summary>
/// Tray-only application context. There is no main window; the pairing window
/// is shown on demand and when the agent has not been paired yet.
/// </summary>
internal sealed class AgentContext : ApplicationContext
{
    private readonly AgentConfig _config;
    private readonly AgentServer _server;
    private readonly NotifyIcon _tray;
    private readonly ContextMenuStrip _menu;
    private readonly SynchronizationContext _ui;

    private PairingForm? _pairingForm;
    private bool _cleaned;

    public AgentContext(AgentConfig config)
    {
        _config = config;
        _ui = SynchronizationContext.Current ?? new WindowsFormsSynchronizationContext();

        _server = new AgentServer(config) { OnPaired = OnPaired };

        _menu = BuildMenu();
        _tray = new NotifyIcon
        {
            Icon = SystemIcons.Application,
            Text = $"{AgentInfo.Name} - port {config.Port}",
            Visible = true,
            ContextMenuStrip = _menu,
        };
        _tray.DoubleClick += (_, _) => ShowPairing();

        _ = StartServerAsync();

        if (!config.IsPaired)
        {
            RunOnUi(ShowPairing);
        }
    }

    private ContextMenuStrip BuildMenu()
    {
        var menu = new ContextMenuStrip();
        menu.Items.Add(new ToolStripMenuItem($"{AgentInfo.Name} v{AgentInfo.Version}")
        {
            Enabled = false,
        });
        menu.Items.Add(new ToolStripMenuItem($"Listening on port {_config.Port}")
        {
            Enabled = false,
        });
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add(new ToolStripMenuItem("Show pairing code…", null, (_, _) => ShowPairing()));
        menu.Items.Add(new ToolStripMenuItem("Open config folder", null, (_, _) => OpenConfigFolder()));
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add(new ToolStripMenuItem("Exit", null, (_, _) => ExitThread()));
        return menu;
    }

    private async Task StartServerAsync()
    {
        try
        {
            await _server.StartAsync();
        }
        catch (Exception exception)
        {
            RunOnUi(() => _tray.ShowBalloonTip(
                5000,
                "WinDeck Agent failed to start",
                exception.Message,
                ToolTipIcon.Error));
        }
    }

    private void ShowPairing()
    {
        var pin = _config.CreatePairingPin();

        if (_pairingForm is { IsDisposed: false })
        {
            _pairingForm.RefreshPin(pin);
            _pairingForm.Activate();
            return;
        }

        _pairingForm = new PairingForm(_config, pin);
        _pairingForm.FormClosed += (_, _) => _pairingForm = null;
        _pairingForm.Show();
    }

    private void OnPaired(string device)
    {
        RunOnUi(() =>
        {
            _pairingForm?.Close();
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
            _ui.Post(_ => action(), null);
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

        _pairingForm?.Close();
        _tray.Visible = false;
        _tray.Dispose();
        _menu.Dispose();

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
