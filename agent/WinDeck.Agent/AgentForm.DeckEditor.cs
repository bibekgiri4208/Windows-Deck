using WinDeck.Agent.Native;

namespace WinDeck.Agent;

internal sealed partial class AgentForm
{
    private static readonly DeckShortcut[] BuiltInPreview =
        new[] { ("Chrome", "chrome"), ("GitHub", "github"), ("VS Code", "vscode"), ("ChatGPT", "chatgpt"),
                ("Gemini", "gemini"), ("Unity Hub", "unity"), ("File Explorer", "explorer"), ("Claude", "claude") }
            .Select(item => new DeckShortcut("", item.Item1, "", "", item.Item2))
            .ToArray();

    private readonly Button _profilePicker = ActionButton("");
    private readonly Button _layoutPicker = ActionButton("");
    private readonly Button _newProfile = ActionButton("New");
    private readonly Button _deleteProfile = ActionButton("Delete");
    private readonly RadioButton _startSource = Choice("Start apps");
    private readonly ShortcutLibraryList _available = new();
    private readonly TextBox _search = new()
    {
        AccessibleName = "Search shortcuts",
        BackColor = AgentTheme.SurfaceRaised,
        ForeColor = AgentTheme.TextPrimary,
        BorderStyle = BorderStyle.None,
    };
    private readonly Button _refreshApps = ActionButton("Refresh");
    private readonly Button _addChromeLink = ActionButton("Add link");
    private readonly Button _add = ActionButton("Add to grid");
    private readonly Button _remove = ActionButton("Remove");
    private readonly Button _earlier = ActionButton("Earlier");
    private readonly Button _later = ActionButton("Later");
    private readonly Button _previousPage = ActionButton("‹");
    private readonly Button _nextPage = ActionButton("›");
    private readonly Label _pageNumber = Caption("", new Rectangle(0, 0, 42, 28), AgentTheme.Small);
    private readonly Label _previewStatus = Caption("", new Rectangle(0, 0, 480, 28), AgentTheme.Small);
    private readonly Label _editorStatus = Caption("", new Rectangle(16, 8, ContentWidth - 200, 40), AgentTheme.Small);
    private readonly GridPreview _preview = new();

    private IReadOnlyList<DeckShortcut>? _installedApps;
    private readonly List<DeckShortcut> _draft = [];
    private DeckProfile? _editingProfile;
    private bool _customTiles;
    private bool _draftChanged;
    private (int Rows, int Columns) _gridSize = (2, 4);
    private string? _lastActiveProfileName;
    private int _page;
    private int _selectedSlot = -1;
    private Point? _dragStart;

    private void BuildDeckEditor()
    {
        _editorPage.Controls.AddRange(
        [
            Caption("Deck editor", new Rectangle(PagePadding, 22, ContentWidth, 48), AgentTheme.Display, AgentTheme.TextPrimary),
            Caption("Build a profile for your phone. Drag shortcuts into the preview to place them.", new Rectangle(PagePadding, 70, ContentWidth, 28)),
        ]);

        var toolbar = new DeckSurface
        {
            Bounds = new Rectangle(PagePadding, 108, ContentWidth, 66),
            Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right,
        };
        _profilePicker.Bounds = new Rectangle(14, 25, 196, 32);
        _profilePicker.TextAlign = ContentAlignment.MiddleLeft;
        _profilePicker.UseMnemonic = false;
        _profilePicker.BackColor = AgentTheme.SurfaceHover;
        _profilePicker.Padding = new Padding(8, 0, 0, 0);
        _profilePicker.Click += (_, _) => ShowEditorChoices(_profilePicker, _config.GetDeck().Profiles,
            profile => profile.Name, profile => profile.Id == _editingProfile?.Id, ChangeEditorProfile);
        _newProfile.Bounds = new Rectangle(220, 25, 62, 32);
        _newProfile.Click += (_, _) => CreateProfile();
        var rename = EditorButton("Rename", 288, 25, 74, RenameProfile);
        rename.Height = 32;
        _deleteProfile.Bounds = new Rectangle(368, 25, 62, 32);
        _deleteProfile.Click += (_, _) => DeleteProfile();
        _layoutPicker.Bounds = new Rectangle(ContentWidth - 112, 25, 98, 32);
        _layoutPicker.BackColor = AgentTheme.SurfaceHover;
        _layoutPicker.Anchor = AnchorStyles.Top | AnchorStyles.Right;
        _layoutPicker.Click += (_, _) => ShowEditorChoices(_layoutPicker, AppGridLayout.Presets,
            size => $"{size.Rows} × {size.Columns}", size => size == _gridSize, ChangeGridSize);
        _tooltips.SetToolTip(_layoutPicker, "Rows × columns");
        var dimensions = Caption("GRID SIZE", new Rectangle(ContentWidth - 111, 7, 98, 18), AgentTheme.SmallStrong);
        dimensions.Anchor = AnchorStyles.Top | AnchorStyles.Right;
        toolbar.Controls.AddRange(
        [
            Caption("GRID PROFILE", new Rectangle(16, 7, 190, 18), AgentTheme.SmallStrong),
            _profilePicker, _newProfile, rename, _deleteProfile, dimensions, _layoutPicker,
        ]);

        var body = new TableLayoutPanel
        {
            Bounds = new Rectangle(PagePadding, 190, ContentWidth, 362),
            Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right,
            ColumnCount = 2,
            RowCount = 1,
        };
        body.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 34));
        body.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 66));
        body.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        body.Controls.Add(BuildShortcutLibrary(), 0, 0);
        body.Controls.Add(BuildPhonePreview(), 1, 0);

        var footer = new DeckSurface
        {
            Bounds = new Rectangle(PagePadding, 568, ContentWidth, 54),
            Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right,
        };
        var apply = EditorButton("Apply to phone", ContentWidth - 174, 8, 160, ApplyProfile, primary: true);
        apply.Height = 38;
        apply.Anchor = AnchorStyles.Top | AnchorStyles.Right;
        _editorStatus.TextAlign = ContentAlignment.MiddleLeft;
        footer.Controls.AddRange([_editorStatus, apply]);
        _editorPage.Controls.AddRange([toolbar, body, footer]);

        var active = _config.GetDeck().Active;
        LoadEditor(active);
    }

    private Panel BuildShortcutLibrary()
    {
        const int width = 246;
        var library = new DeckSurface { Dock = DockStyle.Fill, Size = new Size(width, 362), Margin = new Padding(0, 0, 8, 0) };
        var source = new TableLayoutPanel
        {
            Bounds = new Rectangle(13, 46, width - 26, 32),
            Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right,
            ColumnCount = 2,
            RowCount = 1,
        };
        source.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 47));
        source.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 53));
        source.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        var chrome = Choice("Chrome presets");
        _startSource.Dock = DockStyle.Fill;
        _startSource.Margin = new Padding(0, 0, 4, 0);
        chrome.Dock = DockStyle.Fill;
        chrome.Margin = Padding.Empty;
        source.Controls.Add(_startSource, 0, 0);
        source.Controls.Add(chrome, 1, 0);
        _startSource.Checked = true;
        _startSource.CheckedChanged += (_, _) =>
        {
            _refreshApps.Visible = _startSource.Checked;
            _addChromeLink.Visible = !_startSource.Checked;
            FilterLibrary(preservePosition: false);
        };

        var searchFrame = new DeckSurface
        {
            Bounds = new Rectangle(13, 88, width - 26, 36),
            Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right,
        };
        var searchLabel = Caption("Search", new Rectangle(10, 9, 49, 22), AgentTheme.Small);
        searchLabel.Anchor = AnchorStyles.Top | AnchorStyles.Left;
        searchLabel.Click += (_, _) => _search.Focus();
        _search.Bounds = new Rectangle(61, 9, width - 97, 22);
        _search.Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right;
        _search.TextChanged += (_, _) => FilterLibrary(preservePosition: false);
        searchFrame.Controls.AddRange([searchLabel, _search]);
        _available.Bounds = new Rectangle(13, 135, width - 26, 168);
        _available.Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right;
        _available.SelectedIndexChanged += (_, _) => UpdateEditorButtons();
        _available.DoubleClick += (_, _) => AddSelectedShortcut(_draft.Count);
        _available.MouseDown += (_, e) =>
        {
            _dragStart = _available.IndexFromPoint(e.Location) >= 0 && e.Button == MouseButtons.Left ? e.Location : null;
        };
        _available.MouseMove += (_, e) => DragShortcut(e);

        _add.Bounds = new Rectangle(13, 315, 87, 34);
        _add.Click += (_, _) => AddSelectedShortcut(_draft.Count);
        _refreshApps.Bounds = new Rectangle(width - 77, 315, 64, 34);
        _refreshApps.Anchor = AnchorStyles.Top | AnchorStyles.Right;
        _refreshApps.Click += async (_, _) => await RefreshInstalledApps();
        _addChromeLink.Bounds = _refreshApps.Bounds;
        _addChromeLink.Anchor = _refreshApps.Anchor;
        _addChromeLink.AccessibleName = "Add Chrome link";
        _addChromeLink.Click += (_, _) => AddChromeLink();
        _addChromeLink.Visible = false;
        library.Controls.AddRange(
        [
            Caption("Shortcut library", new Rectangle(14, 11, width - 28, 28), AgentTheme.Title, AgentTheme.TextPrimary),
            source, searchFrame, _available, _add, _refreshApps, _addChromeLink,
        ]);
        return library;
    }

    private Panel BuildPhonePreview()
    {
        const int width = 496;
        var panel = new DeckSurface { Dock = DockStyle.Fill, Size = new Size(width, 362), Margin = new Padding(8, 0, 0, 0) };
        var title = Caption("Phone preview", new Rectangle(14, 11, 162, 28), AgentTheme.Title, AgentTheme.TextPrimary);
        title.Anchor = AnchorStyles.Top | AnchorStyles.Left;
        _previewStatus.Bounds = new Rectangle(179, 11, width - 193, 28);
        _previewStatus.TextAlign = ContentAlignment.MiddleRight;
        _preview.Bounds = new Rectangle(13, 46, width - 26, 257);
        _preview.Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right;
        _preview.SlotSelected += SelectSlot;
        _preview.SlotActivated += index =>
        {
            SelectSlot(index);
            if (index >= _draft.Count) AddSelectedShortcut(index);
        };
        _preview.ShortcutDropped += (index, id) =>
        {
            var item = _available.Items.OfType<DeckShortcut>().FirstOrDefault(app => app.Id == id);
            if (item is not null) AddShortcut(item, index);
        };

        _earlier.Bounds = new Rectangle(13, 315, 57, 34);
        _later.Bounds = new Rectangle(76, 315, 51, 34);
        _remove.Bounds = new Rectangle(133, 315, 65, 34);
        _earlier.Click += (_, _) => MoveShortcut(-1);
        _later.Click += (_, _) => MoveShortcut(1);
        _remove.Click += (_, _) => RemoveShortcut();
        _previousPage.Bounds = new Rectangle(width - 116, 315, 30, 34);
        _pageNumber.Bounds = new Rectangle(width - 86, 318, 43, 28);
        _nextPage.Bounds = new Rectangle(width - 43, 315, 30, 34);
        _pageNumber.TextAlign = ContentAlignment.MiddleCenter;
        foreach (var control in new Control[] { _previousPage, _pageNumber, _nextPage })
        {
            control.Anchor = AnchorStyles.Top | AnchorStyles.Right;
        }
        _previousPage.AccessibleName = "Previous preview page";
        _nextPage.AccessibleName = "Next preview page";
        _previousPage.Click += (_, _) => SelectPage(_page - 1);
        _nextPage.Click += (_, _) => SelectPage(_page + 1);
        panel.Controls.AddRange([title, _previewStatus, _preview, _earlier, _later, _remove, _previousPage, _pageNumber, _nextPage]);
        return panel;
    }

    private void LoadEditor(DeckProfile profile)
    {
        _editingProfile = profile;
        _draft.Clear();
        _draft.AddRange(profile.Shortcuts ?? []);
        _customTiles = profile.Shortcuts is not null;
        _draftChanged = false;
        _page = 0;
        _selectedSlot = -1;
        RefreshProfilePicker(profile.Id);
        _gridSize = (profile.Layout?.Rows ?? 2, profile.Layout?.Columns ?? 4);
        RefreshLayoutPicker();
        FilterLibrary();
        UpdatePreview();
        RefreshActiveProfile(force: true);
    }

    private void RefreshProfilePicker(string id)
    {
        var deck = _config.GetDeck();
        var profile = deck.Profiles.First(item => item.Id == id);
        _profilePicker.Text = $"▾  {profile.Name}";
        _profilePicker.AccessibleName = $"Grid profile: {profile.Name}";
        _newProfile.Enabled = deck.Profiles.Count < AgentConfig.MaxProfiles;
        _newProfile.AccessibleDescription = $"Up to {AgentConfig.MaxProfiles} grid profiles.";
        _deleteProfile.Enabled = deck.Profiles.Count > 1;
    }

    private void ChangeEditorProfile(DeckProfile profile)
    {
        if (_editingProfile?.Id != profile.Id && DiscardDraft()) LoadEditor(profile);
    }

    private void ChangeGridSize((int Rows, int Columns) size)
    {
        if (_gridSize == size) return;
        _gridSize = size;
        _page = 0;
        _selectedSlot = -1;
        RefreshLayoutPicker();
        MarkDraftChanged();
        UpdatePreview();
    }

    private void RefreshLayoutPicker()
    {
        _layoutPicker.Text = $"{_gridSize.Rows} × {_gridSize.Columns}  ▾";
        _layoutPicker.AccessibleName = $"Grid size: {_gridSize.Rows} rows and {_gridSize.Columns} columns";
    }

    private bool DiscardDraft()
        => !_draftChanged || MessageBox.Show(this, "Discard unsaved changes to this profile?", Text,
            MessageBoxButtons.YesNo, MessageBoxIcon.Question) == DialogResult.Yes;

    private void CreateProfile()
    {
        if (!DiscardDraft() || RequestProfileName("New profile", "") is not { } name) return;
        try
        {
            var size = _gridSize;
            var profile = new DeckProfile(Guid.NewGuid().ToString("N"), name,
                new AppGridLayout(size.Rows, size.Columns, Guid.NewGuid()), []);
            LoadEditor(_config.SaveProfile(profile, activate: false));
        }
        catch (Exception error) when (error is ArgumentException or IOException or UnauthorizedAccessException)
        {
            SetEditorStatus(error.Message, AgentTheme.Red);
        }
    }

    private void RenameProfile()
    {
        if (_editingProfile is not { } profile || RequestProfileName("Rename profile", profile.Name) is not { } name) return;
        try
        {
            _editingProfile = _config.SaveProfile(profile with { Name = name }, activate: false);
            RefreshProfilePicker(profile.Id);
            RefreshActiveProfile(force: true);
        }
        catch (Exception error) when (error is ArgumentException or IOException or UnauthorizedAccessException)
        {
            SetEditorStatus(error.Message, AgentTheme.Red);
        }
    }

    private void DeleteProfile()
    {
        if (_editingProfile is not { } profile || MessageBox.Show(this,
            $"Delete “{profile.Name}” and its shortcuts?", Text, MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes) return;
        try
        {
            _config.DeleteProfile(profile.Id);
            LoadEditor(_config.GetDeck().Active);
        }
        catch (Exception error) when (error is InvalidOperationException or IOException or UnauthorizedAccessException)
        {
            SetEditorStatus(error.Message, AgentTheme.Red);
        }
    }

    private string? RequestProfileName(string title, string current)
    {
        using var dialog = new Form
        {
            Text = title,
            FormBorderStyle = FormBorderStyle.FixedDialog,
            StartPosition = FormStartPosition.CenterParent,
            ShowInTaskbar = false,
            MaximizeBox = false,
            MinimizeBox = false,
            Font = AgentTheme.Body,
            AutoScaleDimensions = new SizeF(96, 96),
            AutoScaleMode = AutoScaleMode.Dpi,
            ClientSize = new Size(344, 134),
            BackColor = AgentTheme.Surface,
        };
        var input = new TextBox
        {
            AccessibleName = "Profile name",
            Bounds = new Rectangle(18, 44, 308, 26),
            BackColor = AgentTheme.SurfaceRaised,
            ForeColor = AgentTheme.TextPrimary,
            Text = current,
            MaxLength = 32,
        };
        var save = ActionButton("Save", primary: true);
        save.Bounds = new Rectangle(238, 85, 88, 34);
        save.DialogResult = DialogResult.OK;
        var cancel = ActionButton("Cancel");
        cancel.Bounds = new Rectangle(142, 85, 88, 34);
        cancel.DialogResult = DialogResult.Cancel;
        dialog.Controls.AddRange([Caption("Profile name", new Rectangle(18, 15, 308, 23)), input, save, cancel]);
        dialog.AcceptButton = save;
        dialog.CancelButton = cancel;
        dialog.Shown += (_, _) => NativeMethods.UseDarkTitleBar(dialog.Handle);
        return dialog.ShowDialog(this) == DialogResult.OK ? input.Text.Trim() : null;
    }

    private async Task RefreshInstalledApps()
    {
        if (!_refreshApps.Enabled) return;
        _refreshApps.Enabled = false;
        _refreshApps.Text = "Scanning";
        try
        {
            var apps = await ShortcutCatalog.FindInstalledAppsAsync();
            if (IsDisposed) return;
            _installedApps = apps;
            FilterLibrary();
            if (apps.Count == 0) SetEditorStatus("No Start apps found. Chrome presets are still available.", AgentTheme.TextSecondary);
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException)
        {
            if (!IsDisposed) SetEditorStatus("Could not read Start apps.", AgentTheme.Red);
        }
        finally
        {
            if (!IsDisposed)
            {
                _refreshApps.Enabled = true;
                _refreshApps.Text = "Refresh";
            }
        }
    }

    private void FilterLibrary(bool preservePosition = true)
    {
        var source = _startSource.Checked
            ? _installedApps ?? []
            : ShortcutCatalog.ChromePresets.Concat(_config.GetChromeLinks());
        var query = _search.Text.Trim();
        var added = _draft.Select(item => item.Id).ToHashSet();
        var available = source.Where(item => !added.Contains(item.Id) &&
            item.Name.Contains(query, StringComparison.CurrentCultureIgnoreCase)).ToArray();
        var oldItems = _available.Items.Cast<DeckShortcut>().ToArray();
        if (oldItems.SequenceEqual(available)) return;

        var oldTop = _available.TopIndex;
        var oldSelection = _available.SelectedIndex;
        var top = preservePosition && oldItems.Length > 0
            ? FindLibraryPosition(oldItems, available, oldTop)
            : 0;
        var selection = preservePosition && oldSelection >= 0
            ? FindLibraryPosition(oldItems, available, oldSelection)
            : -1;
        _available.BeginUpdate();
        try
        {
            _available.Items.Clear();
            _available.Items.AddRange(available.Cast<object>().ToArray());
            _available.SelectedIndex = selection;
            // Setting selection can scroll the native ListBox; restore the viewport last.
            if (available.Length > 0) _available.TopIndex = top;
        }
        finally
        {
            _available.EndUpdate();
        }
        UpdateEditorButtons();
    }

    private static int FindLibraryPosition(DeckShortcut[] previous, DeckShortcut[] current, int index)
    {
        // Keep the same row, or its nearest surviving neighbor if it was added.
        for (var next = Math.Max(0, index); next < previous.Length; next++)
        {
            var match = Array.FindIndex(current, item => item.Id == previous[next].Id);
            if (match >= 0) return match;
        }
        for (var earlier = Math.Min(index - 1, previous.Length - 1); earlier >= 0; earlier--)
        {
            var match = Array.FindIndex(current, item => item.Id == previous[earlier].Id);
            if (match >= 0) return match;
        }
        return current.Length == 0 ? -1 : 0;
    }

    private void DragShortcut(MouseEventArgs e)
    {
        if (_dragStart is not Point start || e.Button != MouseButtons.Left ||
            _available.SelectedItem is not DeckShortcut shortcut) return;
        var drag = SystemInformation.DragSize;
        if (Math.Abs(start.X - e.X) < drag.Width / 2 && Math.Abs(start.Y - e.Y) < drag.Height / 2) return;
        _dragStart = null;
        var data = new DataObject();
        data.SetData(GridPreview.ShortcutDragFormat, false, shortcut.Id);
        _available.DoDragDrop(data, DragDropEffects.Copy);
    }

    private void AddSelectedShortcut(int index)
    {
        if (_available.SelectedItem is DeckShortcut item) AddShortcut(item, index);
    }

    private void AddShortcut(DeckShortcut item, int index)
    {
        if (_draft.Count >= AgentConfig.MaxShortcuts || _draft.Any(shortcut => shortcut.Id == item.Id)) return;
        _customTiles = true;
        _selectedSlot = Math.Min(index, _draft.Count);
        _draft.Insert(_selectedSlot, item);
        UpdateDraft();
    }

    private void RemoveShortcut()
    {
        if (_selectedSlot < 0 || _selectedSlot >= _draft.Count) return;
        _draft.RemoveAt(_selectedSlot);
        _selectedSlot = Math.Min(_selectedSlot, _draft.Count - 1);
        UpdateDraft();
    }

    private void MoveShortcut(int offset)
    {
        var destination = _selectedSlot + offset;
        if (_selectedSlot < 0 || _selectedSlot >= _draft.Count || destination < 0 || destination >= _draft.Count) return;
        (_draft[_selectedSlot], _draft[destination]) = (_draft[destination], _draft[_selectedSlot]);
        _selectedSlot = destination;
        UpdateDraft();
    }

    private void UpdateDraft()
    {
        var (rows, columns) = _gridSize;
        _page = Math.Max(0, _selectedSlot) / (rows * columns);
        MarkDraftChanged();
        FilterLibrary();
        UpdatePreview();
    }

    private void SelectSlot(int index)
    {
        _selectedSlot = index;
        UpdatePreview();
    }

    private void SelectPage(int page)
    {
        _page = page;
        _selectedSlot = -1;
        UpdatePreview();
    }

    private void UpdatePreview()
    {
        var (rows, columns) = _gridSize;
        var tiles = _customTiles ? (IReadOnlyList<DeckShortcut>)_draft : BuiltInPreview;
        var pages = Math.Max(1, (tiles.Count + rows * columns - 1) / (rows * columns));
        _page = Math.Clamp(_page, 0, pages - 1);
        _preview.UpdateLayout(rows, columns, tiles, _page, _selectedSlot);
        _previewStatus.Text = _customTiles
            ? $"{_draft.Count}/{AgentConfig.MaxShortcuts} shortcuts · {rows} × {columns}"
            : "Built-in tiles · add a shortcut to customize";
        _pageNumber.Text = $"{_page + 1}/{pages}";
        _previousPage.Enabled = _page > 0;
        _nextPage.Enabled = _page + 1 < pages;
        UpdateEditorButtons();
    }

    private void UpdateEditorButtons()
    {
        var selected = _selectedSlot >= 0 && _selectedSlot < _draft.Count;
        _add.Enabled = _available.SelectedIndex >= 0 && _draft.Count < AgentConfig.MaxShortcuts;
        _remove.Enabled = selected;
        _earlier.Enabled = selected && _selectedSlot > 0;
        _later.Enabled = selected && _selectedSlot + 1 < _draft.Count;
    }

    private void MarkDraftChanged()
    {
        _draftChanged = true;
        RefreshActiveProfile(force: true);
    }

    private void RefreshActiveProfile(bool force = false)
    {
        var name = _config.GetDeck().Active.Name;
        if (!force && name == _lastActiveProfileName) return;
        _lastActiveProfileName = name;
        SetEditorStatus(_draftChanged ? $"Unsaved changes · active: {name}" : $"Active profile: {name}", AgentTheme.TextSecondary);
    }

    private void SetEditorStatus(string message, Color color)
    {
        _editorStatus.ForeColor = color;
        _editorStatus.Text = message;
    }

    private void ApplyProfile()
    {
        if (_editingProfile is not { } profile) return;
        var (rows, columns) = _gridSize;
        try
        {
            var saved = profile with
            {
                Layout = new AppGridLayout(rows, columns, Guid.NewGuid()),
                Shortcuts = _customTiles ? _draft.ToArray() : null,
            };
            _editingProfile = _config.SaveProfile(saved, activate: true);
            _lastActiveProfileName = saved.Name;
            _draftChanged = false;
            RefreshProfilePicker(profile.Id);
            SetEditorStatus($"Saved “{profile.Name}” · syncs when connected", AgentTheme.AccentSoft);
        }
        catch (Exception error) when (error is ArgumentException or IOException or UnauthorizedAccessException)
        {
            SetEditorStatus(error.Message, AgentTheme.Red);
        }
    }

    private static void ShowEditorChoices<T>(
        Control anchor, IEnumerable<T> choices, Func<T, string> display, Func<T, bool> selected, Action<T> update)
    {
        var menu = new ContextMenuStrip
        {
            Renderer = new DeckMenuRenderer(),
            ShowImageMargin = false,
            BackColor = AgentTheme.Surface,
            ForeColor = AgentTheme.TextPrimary,
            Font = AgentTheme.Body,
        };
        foreach (var choice in choices)
        {
            var name = display(choice).Replace("&", "&&");
            var item = new ToolStripMenuItem(selected(choice) ? $"✓  {name}" : $"    {name}");
            item.Click += (_, _) => update(choice);
            menu.Items.Add(item);
        }
        menu.Closed += (_, _) =>
        {
            if (anchor.IsHandleCreated) anchor.BeginInvoke((Action)menu.Dispose);
            else menu.Dispose();
        };
        menu.Show(anchor, new Point(0, anchor.Height));
    }

    private static Button EditorButton(string text, int x, int y, int width, Action onClick, bool primary = false)
    {
        var button = ActionButton(text, primary);
        button.Bounds = new Rectangle(x, y, width, 34);
        button.Click += (_, _) => onClick();
        return button;
    }
}
