using System.Drawing.Imaging;
using System.Reflection;
using WinDeck.Agent;

internal static partial class Program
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
        var configPath = Path.Combine(output, $"config-{Guid.NewGuid():N}.json");
        var config = AgentConfig.Load(configPath);
        CheckAudio(config);
        CheckSpectrumAsync(config).GetAwaiter().GetResult();
        CheckMediaSessionAsync(config).GetAwaiter().GetResult();
        config.DisplayName = "DESKTOP-STUDIO";
        using var form = new AgentForm(config, () => { });
        form.Show();
        Application.DoEvents();
        form.SetServerStatus(AgentServerStatus.Listening);
        Check(Find<Label>(form, "PairingCode").Text.Replace(" ", "").Length == 6,
            "Pairing code is visible on first launch");
        Check(Find<Button>(form, "SaveProfile").Enabled == false,
            "An unchanged active profile doesn't need saving");
        Check(!Descendants(form).Any(control => control.Text.Contains("address", StringComparison.OrdinalIgnoreCase)),
            "Connection uses Wi-Fi discovery and a pairing code, with no address controls");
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
        var caption = Find<Panel>(form, "WindowCaption");
        Check(caption.Top == 0 && caption.Width == form.ClientSize.Width,
            "Custom window controls stay in the caption bar");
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
        CheckDragAndDrop(form, config, configPath);
        CheckWindowsTools(form, config, configPath);
        CheckLibraryTabs(form, output);
        CheckButtonOutlines(form, output);
        CheckMotion();

        // Exercise layouts in logical pixels at the current monitor's DPI.
        foreach (var clientSize in new[] { new Size(1440, 828), new Size(948, 540), new Size(1713, 918) })
        {
            form.ClientSize = new Size(form.LogicalToDeviceUnits(clientSize.Width),
                form.LogicalToDeviceUnits(clientSize.Height));
            Application.DoEvents();
            CheckLayout(form);
            CheckLibraryTabs(form);
            CheckPageSwitching(form);
            Capture(form, Path.Combine(output, $"editor-{clientSize.Width}x{clientSize.Height}.png"));
            Find<RadioButton>(form, "ConnectionNavigation").Checked = true;
            Application.DoEvents();
            CheckLayout(form);
            Find<RadioButton>(form, "EditorNavigation").Checked = true;
        }

        form.Close();
        Check(DeckMotion.ActiveCount == 0, "Closing the agent window leaves no animation timers running");
        Console.WriteLine($"All agent UI checks passed. Screenshots: {output}");
        return 0;
    }

    private static T Find<T>(Control root, string name) where T : Control
        => Descendants(root).OfType<T>().Single(item => item.Name == name);

    private static void CheckButtonOutlines(Form form, string output)
    {
        var tab = Find<DeckChoiceButton>(form, "WindowsToolsSource");
        var action = Descendants(form).OfType<DeckActionButton>().Single(button => button.Text == "New");
        foreach (ButtonBase button in new ButtonBase[] { tab, action })
        {
            var input = new DeckButtonInput(button);
            Check(button.Focus() && button.Focused, $"{button.Text} can receive keyboard focus");
            using var focused = Render();
            Check(ContinuousRing(focused), $"{button.Text} has a continuous, non-dotted keyboard focus outline");
            focused.Save(Path.Combine(output, $"button-focus-{button.GetType().Name}.png"), ImageFormat.Png);

            // Raise events only on the test form; never send desktop input.
            typeof(Control).GetMethod("OnMouseEnter", BindingFlags.Instance | BindingFlags.NonPublic)!
                .Invoke(button, [EventArgs.Empty]);
            typeof(Control).GetMethod("OnMouseDown", BindingFlags.Instance | BindingFlags.NonPublic)!
                .Invoke(button, [new MouseEventArgs(MouseButtons.Left, 1, 10, 10, 0)]);
            typeof(Control).GetMethod("OnMouseUp", BindingFlags.Instance | BindingFlags.NonPublic)!
                .Invoke(button, [new MouseEventArgs(MouseButtons.Left, 1, 10, 10, 0)]);
            using var hovered = Render();
            Check(input.Hovered && input.FocusedByMouse && !ContinuousRing(hovered),
                $"{button.Text} mouse hover/click does not add a keyboard-focus outline " +
                $"(hover={input.Hovered}, mouseFocus={input.FocusedByMouse}, ring={ContinuousRing(hovered)})");
            hovered.Save(Path.Combine(output, $"button-hover-{button.GetType().Name}.png"), ImageFormat.Png);
            typeof(Control).GetMethod("OnMouseLeave", BindingFlags.Instance | BindingFlags.NonPublic)!
                .Invoke(button, [EventArgs.Empty]);

            Bitmap Render()
            {
                var image = new Bitmap(button.Width, button.Height);
                using var graphics = Graphics.FromImage(image);
                if (button is DeckChoiceButton choice)
                    DeckPaint.LibraryTab(graphics, choice, input, showFocusCues: true);
                else
                    DeckPaint.Button(graphics, button, input, showFocusCues: true);
                return image;
            }

            bool ContinuousRing(Bitmap image)
            {
                for (var x = button.LogicalToDeviceUnits(16); x < image.Width - button.LogicalToDeviceUnits(16); x++)
                {
                    var ringPixel = false;
                    for (var y = button.LogicalToDeviceUnits(2); y <= button.LogicalToDeviceUnits(7); y++)
                    {
                        var pixel = image.GetPixel(x, y);
                        if (Math.Abs(pixel.R - AgentTheme.AccentSoft.R) < 65 &&
                            Math.Abs(pixel.G - AgentTheme.AccentSoft.G) < 65 &&
                            Math.Abs(pixel.B - AgentTheme.AccentSoft.B) < 65) ringPixel = true;
                    }
                    if (!ringPixel) return false;
                }
                return true;
            }
        }
        Find<RadioButton>(form, "EditorNavigation").Focus();
    }

    private static void CheckLibraryTabs(Form form, string? output = null)
    {
        var tabs = new[] { "PcAppsSource", "WebLinksSource", "WindowsToolsSource" }
            .Select(name => Find<DeckChoiceButton>(form, name)).ToArray();
        var original = tabs.Single(tab => tab.Checked);
        var rail = Find<Panel>(form, "ShortcutLibraryTabs");
        Check(tabs.All(tab => tab.LibraryTab && tab.Glyph != DeckGlyph.None &&
            tab.Height >= tab.LogicalToDeviceUnits(64) && tab.AccessibleName == tab.Text),
            "Library tabs keep their icons, full accessible labels and comfortable hit areas");
        Check(tabs.Max(tab => tab.Width) - tabs.Min(tab => tab.Width) <= 2,
            $"All three library tabs have equal widths ({string.Join(", ", tabs.Select(tab => tab.Width))})");
        foreach (var tab in tabs)
        {
            tab.PerformClick();
            Application.DoEvents();
            Check(tab.Checked && tabs.Count(item => item.Checked) == 1,
                $"Clicking {tab.Text} selects only that library");
            Check(tab.Focus() && tab.Focused && tab.TabStop,
                $"{tab.Text} supports native radio-button keyboard focus");
            var query = Find<TextBox>(form, "ShortcutSearch");
            if (!query.Focused && query.Text.Length == 0)
                Check(Find<Label>(form, "ShortcutSearchHint").Text.Contains(tab.Text, StringComparison.OrdinalIgnoreCase),
                    $"{tab.Text} updates the search prompt");
            if (output is not null)
            {
                using var image = new Bitmap(rail.Width, rail.Height);
                rail.DrawToBitmap(image, new Rectangle(Point.Empty, rail.Size));
                image.Save(Path.Combine(output, $"library-tabs-{tab.Name}.png"), ImageFormat.Png);
            }
        }
        original.PerformClick();
        // Don't leave focus inside a scrollable page for the independent
        // page-position checks; WinForms intentionally reveals focused inputs.
        Find<RadioButton>(form, "EditorNavigation").Focus();
    }

    private static void CheckWindowsTools(Form form, AgentConfig config, string configPath)
    {
        var tools = Find<RadioButton>(form, "WindowsToolsSource");
        var web = Find<RadioButton>(form, "WebLinksSource");
        var apps = Find<RadioButton>(form, "PcAppsSource");
        var search = Find<TextBox>(form, "ShortcutSearch");
        var library = Find<ListBox>(form, "ShortcutLibrary");
        var save = Find<Button>(form, "SaveProfile");
        search.Clear();
        tools.Checked = true;
        Application.DoEvents();
        var expected = new[] { "Terminal", "Windows PowerShell", "Power Options", "Control Panel", "Task Manager" };
        Check(expected.All(name => library.Items.Cast<DeckShortcut>().Any(item => item.Name == name)),
            "Windows tools has all the requested built-in shortcuts");
        Check(library.Items.Cast<DeckShortcut>().All(item => item.Kind == "tool"),
            "Windows tools is separate from PC apps and web links");
        Check(!Descendants(form).OfType<Button>().Any(button =>
            button.Visible && button.Text is "Refresh" or "Scanning" or "Add link"),
            "Windows tools does not show app scanning or web-link actions");
        Check(ShortcutCatalog.WindowsTools.Select(item => item.Id).Distinct().Count() == ShortcutCatalog.WindowsTools.Count,
            "Windows tools have unique stable shortcut IDs");
        search.Text = "power";
        Check(library.Items.Cast<DeckShortcut>().Select(item => item.Name).ToHashSet()
            .SetEquals(["Windows PowerShell", "Power Options"]), "Windows tools can be searched");
        search.Text = "no-such-windows-tool";
        Check(library.Items.Count == 0 && Find<Label>(form, "LibraryEmptyState").Visible,
            "Windows tools search has an empty state");
        search.Clear();
        var taskManager = library.Items.Cast<DeckShortcut>().Single(item => item.Name == "Task Manager");
        library.SelectedItem = taskManager;
        Descendants(form).OfType<Button>().Single(item => item.Text == "Add to grid").PerformClick();
        save.PerformClick();
        Check(!library.Items.Cast<DeckShortcut>().Any(item => item.Id == taskManager.Id),
            "Tools already on the grid are excluded from the library");
        var power = library.Items.Cast<DeckShortcut>().Single(item => item.Name == "Power Options");
        var data = new DataObject();
        data.SetData(GridPreview.ShortcutDragFormat, false, power.Id);
        Check(Drop(Find<GridPreview>(form, "PhonePreview"), data, 7, DragDropEffects.Copy) == DragDropEffects.Copy,
            "Windows tools can be dragged from the library onto a preview cell");
        save.PerformClick();
        var reloaded = AgentConfig.Load(configPath).GetDeck().Active.Shortcuts!;
        Check(reloaded.Any(item => item.Id == taskManager.Id && item.Kind == "tool") &&
            DeckSlots.At(reloaded, 7)?.Id == power.Id, "Windows tools and positions survive saving and restarting");

        var start = ShortcutCatalog.CreateStartInfo(power with { Target = "cmd.exe /c unwanted-command" });
        Check(start.FileName.Equals(Path.Combine(Environment.SystemDirectory, "control.exe"), StringComparison.OrdinalIgnoreCase) &&
            start.ArgumentList.SequenceEqual(["/name", "Microsoft.PowerOptions"]),
            "Power Options uses its fixed Control Panel entry point, ignoring altered saved commands");
        try
        {
            ShortcutCatalog.CreateStartInfo(power with { Id = "unknown-tool" });
            throw new InvalidOperationException("An unknown Windows tool was accepted.");
        }
        catch (InvalidOperationException error) when (error.Message.Contains("no longer available")) { }
        foreach (var tool in ShortcutCatalog.WindowsTools)
        {
            var definition = WindowsToolCatalog.Find(tool.Target);
            try
            {
                var command = ShortcutCatalog.CreateStartInfo(tool);
                Check(command.FileName == definition.FileName &&
                    command.ArgumentList.SequenceEqual(definition.Arguments) &&
                    command.UseShellExecute && command.Verb != "runas",
                    $"{tool.Name} has a fixed launch descriptor (no tool is launched by this check)");
            }
            catch (InvalidOperationException error) when (tool.Target == "terminal" &&
                !File.Exists(definition.FileName) && error.Message.Contains("Windows Terminal"))
            {
                Console.WriteLine("PASS Missing Terminal has an actionable installation/alias message");
            }
            var png = ShortcutIcons.GetAsync(tool).GetAwaiter().GetResult();
            Check(png is { Length: > 24 }, $"{tool.Name} has artwork for the agent and phone");
        }
        web.Checked = true;
        Check(library.Items.Cast<DeckShortcut>().All(item => item.Kind is "chrome" or "chrome-link"),
            "Switching from Windows tools back to Web links restores its own library");
        apps.Checked = true;
        Check(!library.Items.Cast<DeckShortcut>().Any(item => item.Kind == "tool"),
            "Switching from Windows tools to PC apps restores its own library");
        tools.Checked = true;
    }

    private static void CheckDragAndDrop(Form form, AgentConfig config, string configPath)
    {
        var preview = Find<GridPreview>(form, "PhonePreview");
        var library = Find<ListBox>(form, "ShortcutLibrary");
        var save = Find<Button>(form, "SaveProfile");
        var added = (DeckShortcut)library.Items[0];
        var data = new DataObject();
        data.SetData(GridPreview.ShortcutDragFormat, false, added.Id);
        Check(Drop(preview, data, 7, DragDropEffects.Copy) == DragDropEffects.Copy,
            "A library app can be dragged onto a specific preview cell");
        save.PerformClick();
        Check(DeckSlots.At(config.GetDeck().Active.Shortcuts!, 7)?.Id == added.Id,
            "A library drop keeps its exact cell instead of collapsing gaps");

        var dragged = preview.CreateTileDragData(7)!;
        Check(Drop(preview, dragged, 0, DragDropEffects.Move) == DragDropEffects.Move,
            "A grid tile can be dragged to an empty cell");
        save.PerformClick();
        Check(DeckSlots.At(config.GetDeck().Active.Shortcuts!, 0)?.Id == added.Id &&
            DeckSlots.At(config.GetDeck().Active.Shortcuts!, 7) is null, "Moving leaves the original cell empty");
        Check(Drop(preview, dragged, 2, DragDropEffects.Move) == DragDropEffects.None,
            "Stale grid drag data is rejected");
        dragged = preview.CreateTileDragData(0)!;
        Check(Drop(preview, dragged, 0, DragDropEffects.Move) == DragDropEffects.None,
            "Dropping a tile onto itself does not edit the grid");
        Check(Drop(preview, dragged, 1, DragDropEffects.Copy) == DragDropEffects.None,
            "A move cannot accidentally copy a grid tile");
        Check(Drop(preview, dragged, 1, DragDropEffects.Move) == DragDropEffects.Move,
            "Dropping onto an occupied cell swaps the two apps");
        save.PerformClick();
        Check(DeckSlots.At(config.GetDeck().Active.Shortcuts!, 1)?.Id == added.Id &&
            config.GetDeck().Active.Shortcuts!.Length == 2, "Swapping preserves both apps without duplicates");
        Check(Drop(preview, preview.CreateTileDragData(1)!, 5, DragDropEffects.Move) == DragDropEffects.Move,
            "Grid tiles can be moved to a nonadjacent cell");
        save.PerformClick();
        var reloaded = AgentConfig.Load(configPath).GetDeck().Active.Shortcuts!;
        Check(DeckSlots.At(reloaded, 5)?.Id == added.Id && DeckSlots.At(reloaded, 1) is null,
            "Exact positions and empty cells survive saving and restarting");

        var unknown = new DataObject();
        unknown.SetData(GridPreview.ShortcutDragFormat, false, "not-in-the-library");
        Check(Drop(preview, unknown, 3, DragDropEffects.Copy) == DragDropEffects.None && !save.Enabled,
            "Unknown library drops are rejected without changing the saved state");
        using var other = new GridPreview { CanReorder = true };
        other.UpdateLayout(2, 4, reloaded, 0, -1);
        Check(Drop(preview, other.CreateTileDragData(5)!, 3, DragDropEffects.Move) == DragDropEffects.None,
            "Drag data from a different preview cannot move this grid");
        var bounds = preview.GetSlotBounds(3);
        var screenPoint = preview.PointToScreen(new Point(bounds.Left + 3, bounds.Top + 3));
        var hovering = new DragEventArgs(preview.CreateTileDragData(5), 1, screenPoint.X, screenPoint.Y,
            DragDropEffects.Move, DragDropEffects.None);
        typeof(GridPreview).GetMethod("OnDragOver", BindingFlags.Instance | BindingFlags.NonPublic)!.Invoke(preview, [hovering]);
        typeof(GridPreview).GetMethod("OnDragLeave", BindingFlags.Instance | BindingFlags.NonPublic)!.Invoke(preview, [EventArgs.Empty]);
        Check(!save.Enabled && DeckSlots.At(config.GetDeck().Active.Shortcuts!, 5)?.Id == added.Id,
            "Canceling a drag leaves the grid unchanged");
        var third = (DeckShortcut)library.Items[0];
        var thirdData = new DataObject();
        thirdData.SetData(GridPreview.ShortcutDragFormat, false, third.Id);
        Check(Drop(preview, thirdData, 5, DragDropEffects.Copy) == DragDropEffects.Copy,
            "A library app can be placed on an occupied cell without losing its occupant");
        save.PerformClick();
        Check(config.GetDeck().Active.Shortcuts!.Length == 3 &&
            DeckSlots.At(config.GetDeck().Active.Shortcuts!, 5)?.Id == third.Id &&
            config.GetDeck().Active.Shortcuts!.Any(item => item.Id == added.Id),
            "Placing onto an occupied cell preserves all shortcuts");

        var full = Enumerable.Range(0, AgentConfig.MaxShortcuts)
            .Select(index => new DeckShortcut(index.ToString(), $"App {index}", "windows", "", "app") { Slot = index }).ToList();
        Check(!DeckSlots.Place(full, added, 20) && full.Count == AgentConfig.MaxShortcuts,
            "Dropping cannot exceed the shortcut limit");
        var old = DeckSlots.Normalize([new("a", "A", "", "", ""), new("b", "B", "", "", "")]);
        Check(old[0].Slot == 0 && old[1].Slot == 1, "Existing sequential profiles keep their original order");
    }

    private static DragDropEffects Drop(GridPreview preview, IDataObject data, int slot, DragDropEffects allowed)
    {
        var bounds = preview.GetSlotBounds(slot);
        var point = preview.PointToScreen(new Point(bounds.Left + bounds.Width / 2, bounds.Top + bounds.Height / 2));
        var args = new DragEventArgs(data, 1, point.X, point.Y, allowed, DragDropEffects.None);
        var flags = BindingFlags.Instance | BindingFlags.NonPublic;
        typeof(GridPreview).GetMethod("OnDragEnter", flags)!.Invoke(preview, [args]);
        typeof(GridPreview).GetMethod("OnDragOver", flags)!.Invoke(preview, [args]);
        typeof(GridPreview).GetMethod("OnDragDrop", flags)!.Invoke(preview, [args]);
        return args.Effect;
    }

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
                {
                    // The cue label intentionally overlays the empty native
                    // text box so it also renders in offscreen snapshots.
                    if (child.Name == "ShortcutSearch" && sibling.Name == "ShortcutSearchHint" ||
                        child.Name == "ShortcutSearchHint" && sibling.Name == "ShortcutSearch") continue;
                    Require(!child.Bounds.IntersectsWith(sibling.Bounds),
                        $"Controls '{child.Text}' and '{sibling.Text}' don't overlap");
                }
            }
        }
        foreach (var tab in Descendants(root).OfType<DeckChoiceButton>().Where(item =>
            item.Visible && item.Name is "PcAppsSource" or "WebLinksSource" or "WindowsToolsSource"))
        {
            var text = tab.LibraryTextBounds;
            var measured = TextRenderer.MeasureText(tab.Text, tab.Font, text.Size,
                TextFormatFlags.NoPadding | TextFormatFlags.WordBreak);
            Require(measured.Width <= text.Width && measured.Height <= text.Height,
                $"Library tab '{tab.Text}' remains fully readable at {root.Size}");
            Require(tab.ClientRectangle.Contains(tab.LibraryIconBounds) &&
                tab.ClientRectangle.Contains(text) && !text.IntersectsWith(tab.LibraryIconBounds),
                $"Library tab '{tab.Text}' has separate contained icon and label areas");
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
            if (workspace.Controls.OfType<DeckPageViewport>().Count(item => item.Visible) != 1)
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
        DeckMotion.CompletePending();
        using var image = new Bitmap(form.Width, form.Height);
        form.DrawToBitmap(image, new Rectangle(Point.Empty, form.Size));
        image.Save(path, ImageFormat.Png);
    }
}
