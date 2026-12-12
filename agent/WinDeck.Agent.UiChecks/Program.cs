using System.Drawing.Imaging;
using System.Reflection;
using WinDeck.Agent;

internal static class Program
{
    [STAThread]
    private static int Main(string[] args)
    {
        if (args.Length != 1)
        {
            Console.Error.WriteLine("Usage: WinDeck.Agent.UiChecks <output-directory>");
            return 1;
        }

        Application.SetHighDpiMode(HighDpiMode.PerMonitorV2);
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        var output = Path.GetFullPath(args[0]);
        Directory.CreateDirectory(output);
        // Each run has its own config. Never load or change the real agent settings.
        var config = AgentConfig.Load(Path.Combine(output, $"config-{Guid.NewGuid():N}.json"));
        config.DisplayName = "DESKTOP-STUDIO";
        using var form = new AgentForm(config, () => { });
        form.Show();
        Application.DoEvents();
        form.SetServerStatus(AgentServerStatus.Listening);
        Check(Find<Label>(form, "PairingCode").Text.Replace(" ", "").Length == 6,
            "Pairing code is visible on first launch");
        Check(Find<Button>(form, "SaveProfile").Enabled == false,
            "An unchanged active profile doesn't need saving");
        config.PairingPin = null;
        form.RefreshPairing();
        Check(!Find<Button>(form, "CopyPairingCode").Enabled, "Copy code is disabled without an active code");
        Find<Button>(form, "GeneratePairingCode").PerformClick();
        Check(Find<Button>(form, "CopyPairingCode").Enabled, "Generating a code enables copying");
        form.SetServerStatus(AgentServerStatus.Failed);
        Check(Find<Label>(form, "ConnectionStatus").Text.Contains("unavailable"),
            "Server failures have a clear visible state");
        form.SetServerStatus(AgentServerStatus.Listening);
        Capture(form, Path.Combine(output, "connection.png"));

        Find<RadioButton>(form, "EditorNavigation").Checked = true;
        var web = Descendants(form).OfType<RadioButton>().Single(item => item.Text == "Web links");
        web.Checked = true;
        Application.DoEvents();
        var library = Find<ListBox>(form, "ShortcutLibrary");
        Check(library.Items.Count > 0, "Web shortcuts are available");
        var search = Find<TextBox>(form, "ShortcutSearch");
        Check(Command(form, Keys.Control | Keys.F) && search.Focused, "Ctrl+F focuses the shortcut search");
        search.Text = "no-shortcut-will-ever-match-this-query";
        Check(library.Items.Count == 0 && Find<Label>(form, "LibraryEmptyState").Visible,
            "Search has a useful empty state");
        Descendants(form).OfType<Button>().Single(item => item.AccessibleName == "Clear search").PerformClick();
        Check(search.Text.Length == 0 && library.Items.Count > 0, "Clear search restores the library");

        library.SelectedIndex = 0;
        Descendants(form).OfType<Button>().Single(item => item.Text == "Add to grid").PerformClick();
        var save = Find<Button>(form, "SaveProfile");
        Check(save.Enabled && Find<Button>(form, "DiscardChanges").Enabled,
            "Editing enables save and discard");
        Capture(form, Path.Combine(output, "editor-unsaved.png"));
        Check(Command(form, Keys.Control | Keys.S), "Ctrl+S saves the profile");
        Check(!save.Enabled && !Find<Button>(form, "DiscardChanges").Enabled,
            "Saving clears the dirty state");
        Check(config.GetDeck().Active.Shortcuts?.Length == 1, "Saving persists the chosen shortcut");

        var firstShortcut = config.GetDeck().Active.Shortcuts![0].Name;
        library.SelectedIndex = 0;
        var secondShortcut = ((DeckShortcut)library.SelectedItem!).Name;
        Descendants(form).OfType<Button>().Single(item => item.Text == "Add to grid").PerformClick();
        var preview = Find<GridPreview>(form, "PhonePreview");
        var onKeyDown = typeof(GridPreview).GetMethod("OnKeyDown", BindingFlags.Instance | BindingFlags.NonPublic)!;
        onKeyDown.Invoke(preview, [new KeyEventArgs(Keys.Left)]);
        Check(preview.AccessibleName!.Contains(firstShortcut), "Arrow keys select a preview tile");
        onKeyDown.Invoke(preview, [new KeyEventArgs(Keys.Delete)]);
        save.PerformClick();
        Check(config.GetDeck().Active.Shortcuts is [{ Name: var remaining }] && remaining == secondShortcut,
            "Delete removes the selected tile and the remaining grid saves correctly");

        // Exercise layouts in logical pixels at the current monitor's DPI.
        foreach (var clientSize in new[] { new Size(1108, 752), new Size(948, 540), new Size(1360, 900) })
        {
            form.ClientSize = new Size(form.LogicalToDeviceUnits(clientSize.Width),
                form.LogicalToDeviceUnits(clientSize.Height));
            Application.DoEvents();
            CheckLayout(form);
            CheckPageSwitching(form);
            Capture(form, Path.Combine(output, $"editor-{clientSize.Width}x{clientSize.Height}.png"));
            Find<RadioButton>(form, "ConnectionNavigation").Checked = true;
            Application.DoEvents();
            CheckLayout(form);
            Find<RadioButton>(form, "EditorNavigation").Checked = true;
        }

        form.Close();
        Console.WriteLine($"All agent UI checks passed. Screenshots: {output}");
        return 0;
    }

    private static T Find<T>(Control root, string name) where T : Control
        => Descendants(root).OfType<T>().Single(item => item.Name == name);

    private static bool Command(Form form, Keys keys)
    {
        // Exercise the form's key routing without sending input to other desktop apps.
        var method = typeof(AgentForm).GetMethod("ProcessCmdKey", BindingFlags.Instance | BindingFlags.NonPublic)!;
        return (bool)method.Invoke(form, [Message.Create(form.Handle, 0, 0, 0), keys])!;
    }

    private static IEnumerable<Control> Descendants(Control root)
    {
        foreach (Control child in root.Controls)
        {
            yield return child;
            foreach (var descendant in Descendants(child)) yield return descendant;
        }
    }

    private static void CheckLayout(Control root)
    {
        foreach (var parent in Descendants(root).Where(item => item.Visible && item is DeckSurface))
        {
            var children = parent.Controls.Cast<Control>().Where(item => item.Visible).ToArray();
            foreach (var child in children)
            {
                Require(parent.ClientRectangle.Contains(child.Bounds),
                    $"Control '{child.Text}' stays inside its card at {root.Size}");
                foreach (var sibling in children.Where(item => item != child))
                    Require(!child.Bounds.IntersectsWith(sibling.Bounds),
                        $"Controls '{child.Text}' and '{sibling.Text}' don't overlap");
            }
        }
        Console.WriteLine($"PASS Layout containment and overlap checks at {root.Size}");
    }

    private static void CheckPageSwitching(Form form)
    {
        var workspace = Find<Panel>(form, "AgentWorkspace");
        var editorViewport = Find<Panel>(form, "EditorViewport");
        var connectionViewport = Find<Panel>(form, "ConnectionViewport");
        editorViewport.AutoScrollPosition = new Point(0, int.MaxValue);
        var editorScroll = editorViewport.AutoScrollPosition;
        var unstableLayouts = 0;
        LayoutEventHandler onLayout = (_, _) =>
        {
            if (workspace.Controls.Cast<Control>().Count(item => item.Visible) != 1)
                unstableLayouts++;
        };
        workspace.Layout += onLayout;
        try
        {
            for (var iteration = 0; iteration < 8; iteration++)
            {
                Find<RadioButton>(form, "ConnectionNavigation").Checked = true;
                Application.DoEvents();
                Require(!editorViewport.Visible && connectionViewport.Visible,
                    "Only Connection is visible after switching");
                Require(connectionViewport.AutoScrollPosition == Point.Empty,
                    "Connection starts at its own scroll position, not the editor's");
                Find<RadioButton>(form, "EditorNavigation").Checked = true;
                Application.DoEvents();
                Require(editorViewport.Visible && !connectionViewport.Visible,
                    "Only Deck editor is visible after switching");
                Require(editorViewport.AutoScrollPosition == editorScroll,
                    "Deck editor retains its scroll position");
            }
        }
        finally
        {
            workspace.Layout -= onLayout;
            editorViewport.AutoScrollPosition = Point.Empty;
        }
        Check(unstableLayouts == 0, "Tab switches never lay out a blank workspace or stacked pages");
        Console.WriteLine("PASS Tab switches preserve independent page scroll positions");
    }

    private static void Check(bool condition, string message)
    {
        Require(condition, message);
        Console.WriteLine($"PASS {message}");
    }

    private static void Require(bool condition, string message)
    {
        if (!condition) throw new InvalidOperationException(message);
    }

    private static void Capture(Form form, string path)
    {
        using var image = new Bitmap(form.Width, form.Height);
        form.DrawToBitmap(image, new Rectangle(Point.Empty, form.Size));
        image.Save(path, ImageFormat.Png);
    }
}
