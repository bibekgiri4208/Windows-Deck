using WinDeck.Agent.Native;

namespace WinDeck.Agent;

internal sealed partial class AgentForm
{
    private static readonly DeckShortcut[] BuiltInPreview =
        new[] { ("Chrome", "chrome"), ("GitHub", "github"), ("VS Code", "vscode"), ("ChatGPT", "chatgpt"),
                ("Gemini", "gemini"), ("Unity Hub", "unity"), ("File Explorer", "explorer"), ("Claude", "claude") }
            .Select((item, slot) => new DeckShortcut("", item.Item1, "", "", item.Item2) { Slot = slot })
            .ToArray();

    private readonly Button _profilePicker = ActionButton("");
    private readonly Button _layoutPicker = ActionButton("");
    private readonly Button _newProfile = ActionButton("New");
    private readonly Button _deleteProfile = ActionButton("Delete");
    private readonly RadioButton _startSource = Choice("PC apps");
    private readonly RadioButton _webSource = Choice("Web links");
    private readonly RadioButton _toolsSource = Choice("Windows tools");
    private readonly ShortcutLibraryList _available = new();
    private readonly DeckPageViewport _libraryViewport = new()
    {
        Name = "ShortcutLibraryViewport", Dock = DockStyle.None,
        BackColor = AgentTheme.SurfaceRaised,
    };
    private readonly TextBox _search = new()
    {
        AccessibleName = "Search shortcuts",
        BackColor = AgentTheme.Input,
        ForeColor = AgentTheme.TextPrimary,
        BorderStyle = BorderStyle.None,
    };
    private readonly Button _refreshApps = ActionButton("Refresh");
    private readonly Button _addChromeLink = ActionButton("Add link");
    private readonly Button _add = ActionButton("Add to grid", primary: true);
    private readonly Button _remove = ActionButton("Remove");
    private readonly Button _earlier = ActionButton("Move");
    private readonly Button _later = ActionButton("Move");
    private readonly Button _previousPage = ActionButton("‹");
    private readonly Button _nextPage = ActionButton("›");
    private readonly Label _pageNumber = Caption("", new Rectangle(0, 0, 42, 28), AgentTheme.Small);
    private readonly Label _previewStatus = Caption("", new Rectangle(0, 0, 480, 28), AgentTheme.Small);
    private readonly Label _editorStatus = Caption("", new Rectangle(54, 10, ContentWidth - 426, 40), AgentTheme.Small);
    private readonly Label _saveState = Caption("", new Rectangle(PageWidth - 228, 36, 200, 26), AgentTheme.SmallStrong);
    private readonly Label _libraryCount = Caption("", new Rectangle(16, 144, 280, 24), AgentTheme.Small);
    private readonly Label _libraryEmpty = Caption("", new Rectangle(24, 172, 378, 120), AgentTheme.Body);
    private readonly Label _selectedShortcut = Caption("", new Rectangle(18, 350, 480, 30), AgentTheme.Small);
    private readonly Button _clearSearch = ActionButton("×");
    private readonly Label _searchHint = Caption("Search PC apps…", Rectangle.Empty, AgentTheme.Body);
    private readonly Button _apply = ActionButton("Save & use profile", primary: true);
    private readonly Button _revert = ActionButton("Discard changes");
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
    private bool _libraryLoadFailed;

    private void BuildDeckEditor()
    {
        _editorPage.Controls.AddRange(
        [
            Caption("Make it your deck", new Rectangle(PagePadding, 24, ContentWidth - 220, 46), AgentTheme.Display, AgentTheme.TextPrimary),
            Caption("Choose a profile, add your shortcuts, then save it to your phone.", new Rectangle(PagePadding, 76, ContentWidth, 26)),
            _saveState,
        ]);
        _saveState.TextAlign = ContentAlignment.MiddleRight;

        var toolbar = new DeckSurface
        {
            Bounds = new Rectangle(PagePadding, 108, ContentWidth, 76),
            Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right,
        };
        _profilePicker.Bounds = new Rectangle(18, 29, 240, 34);
        SetGlyph(_profilePicker, DeckGlyph.Gamepad, DeckGlyph.Down);
        _profilePicker.TextAlign = ContentAlignment.MiddleLeft;
        _profilePicker.UseMnemonic = false;
        _profilePicker.BackColor = AgentTheme.SurfaceHover;
        _profilePicker.Padding = new Padding(8, 0, 0, 0);
        _profilePicker.Click += (_, _) => ShowEditorChoices(_profilePicker, _config.GetDeck().Profiles,
            profile => profile.Name, profile => profile.Id == _editingProfile?.Id, ChangeEditorProfile);
        _newProfile.Bounds = new Rectangle(274, 29, 84, 34);
        SetGlyph(_newProfile, DeckGlyph.Plus);
        _newProfile.Click += (_, _) => CreateProfile();
        var rename = EditorButton("Rename", 370, 29, 100, RenameProfile);
        SetGlyph(rename, DeckGlyph.Pencil);
        _deleteProfile.Bounds = new Rectangle(482, 29, 94, 34);
        SetGlyph(_deleteProfile, DeckGlyph.Trash);
        _deleteProfile.ForeColor = AgentTheme.Red;
        _deleteProfile.Click += (_, _) => DeleteProfile();
        _layoutPicker.Bounds = new Rectangle(ContentWidth - 170, 29, 152, 34);
        SetGlyph(_layoutPicker, DeckGlyph.Grid, DeckGlyph.Down);
        _layoutPicker.BackColor = AgentTheme.SurfaceHover;
        _layoutPicker.Anchor = AnchorStyles.Top | AnchorStyles.Right;
        _layoutPicker.Click += (_, _) => ShowEditorChoices(_layoutPicker, AppGridLayout.Presets,
            size => $"{size.Rows} × {size.Columns}", size => size == _gridSize, ChangeGridSize);
        _tooltips.SetToolTip(_layoutPicker, "Rows × columns");
        var dimensions = Caption("ROWS × COLUMNS", new Rectangle(ContentWidth - 170, 9, 152, 20), AgentTheme.Small);
        dimensions.Anchor = AnchorStyles.Top | AnchorStyles.Right;
        var profileLabel = Caption("GRID PROFILE", new Rectangle(18, 8, 190, 20), AgentTheme.Small);
        profileLabel.Anchor = AnchorStyles.Top | AnchorStyles.Left;
        toolbar.Controls.AddRange(
        [
            profileLabel,
            _profilePicker, _newProfile, rename, _deleteProfile, dimensions, _layoutPicker,
        ]);

        var body = new TableLayoutPanel
        {
            Bounds = new Rectangle(PagePadding, 200, ContentWidth, 510),
            Anchor = AnchorStyles.Top | AnchorStyles.Bottom | AnchorStyles.Left | AnchorStyles.Right,
            ColumnCount = 2,
            RowCount = 1,
        };
        body.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 37));
        body.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 63));
        body.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        body.Controls.Add(BuildShortcutLibrary(), 0, 0);
        body.Controls.Add(BuildPhonePreview(), 1, 0);

        var footer = new DeckSurface
        {
            Bounds = new Rectangle(PagePadding, 728, ContentWidth, 58),
            Anchor = AnchorStyles.Bottom | AnchorStyles.Left | AnchorStyles.Right,
        };
        _apply.Name = "SaveProfile";
        _apply.Bounds = new Rectangle(ContentWidth - 210, 10, 192, 38);
        SetGlyph(_apply, DeckGlyph.Check);
        _apply.Anchor = AnchorStyles.Top | AnchorStyles.Right;
        _apply.Click += (_, _) => ApplyProfile();
        _revert.Name = "DiscardChanges";
        _revert.Bounds = new Rectangle(ContentWidth - 364, 10, 142, 38);
        _revert.Anchor = AnchorStyles.Top | AnchorStyles.Right;
        _revert.Click += (_, _) =>
        {
            if (_editingProfile is { } profile && DiscardDraft())
                LoadEditor(_config.GetDeck().Profiles.First(item => item.Id == profile.Id));
        };
        _editorStatus.TextAlign = ContentAlignment.MiddleLeft;
        footer.Controls.AddRange([Glyph(DeckGlyph.Layers, new Rectangle(20, 19, 22, 22)), _editorStatus, _revert, _apply]);
        _editorPage.Controls.AddRange([toolbar, body, footer]);
        _tooltips.SetToolTip(_apply, "Save and activate this profile. It syncs when your phone connects. Ctrl+S");
        _tooltips.SetToolTip(_revert, "Restore the last saved version of this profile.");

        var active = _config.GetDeck().Active;
        LoadEditor(active);
    }

    private Panel BuildShortcutLibrary()
    {
        const int width = 426;
        var library = new DeckSurface { Dock = DockStyle.Fill, Size = new Size(width, 510), Margin = new Padding(0, 0, 10, 0) };
        var sourceFrame = new DeckSurface
        {
            Name = "ShortcutLibraryTabs",
            SurfaceColor = AgentTheme.Background,
            Bounds = new Rectangle(18, 48, width - 36, 76),
            Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right,
        };
        var source = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            Padding = new Padding(1), Margin = Padding.Empty,
            BackColor = Color.Transparent,
            ColumnCount = 3,
            RowCount = 1,
        };
        for (var i = 0; i < 3; i++) source.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 1));
        source.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        _startSource.Name = "PcAppsSource";
        _webSource.Name = "WebLinksSource";
        _toolsSource.Name = "WindowsToolsSource";
        var tabs = new[] { _startSource, _webSource, _toolsSource };
        for (var index = 0; index < tabs.Length; index++)
        {
            var tab = (DeckChoiceButton)tabs[index];
            tab.LibraryTab = true;
            tab.Dock = DockStyle.Fill;
            tab.Margin = new Padding(3);
            tab.Font = AgentTheme.SmallStrong;
            tab.TabIndex = index;
            tab.AccessibleName = tab.Text;
            _tooltips.SetToolTip(tab, tab.Text);
            tab.CheckedChanged += (_, _) =>
            {
                if (!tab.Checked) return;
                _refreshApps.Visible = _startSource.Checked;
                _addChromeLink.Visible = _webSource.Checked;
                _searchHint.Text = _startSource.Checked ? "Search PC apps…"
                    : _webSource.Checked ? "Search web links…" : "Search Windows tools…";
                _dragStart = null;
                FilterLibrary(preservePosition: false);
            };
        }
        source.Controls.Add(_startSource, 0, 0);
        source.Controls.Add(_webSource, 1, 0);
        source.Controls.Add(_toolsSource, 2, 0);
        sourceFrame.Controls.Add(source);
        SetGlyph(_startSource, DeckGlyph.Pc);
        SetGlyph(_webSource, DeckGlyph.Link);
        SetGlyph(_toolsSource, DeckGlyph.Tools);
        _startSource.Checked = true;

        var searchFrame = new DeckSurface
        {
            SurfaceColor = AgentTheme.Input,
            Bounds = new Rectangle(18, 136, width - 36, 36),
            Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right,
        };
        _search.Name = "ShortcutSearch";
        var searchLabel = Glyph(DeckGlyph.Search, new Rectangle(12, 8, 20, 20));
        searchLabel.Anchor = AnchorStyles.Top | AnchorStyles.Left;
        searchLabel.Click += (_, _) => _search.Focus();
        _search.Bounds = new Rectangle(44, 9, width - 124, 22);
        _search.Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right;
        _searchHint.Bounds = _search.Bounds;
        _searchHint.Name = "ShortcutSearchHint";
        _searchHint.BackColor = AgentTheme.Input;
        _searchHint.Click += (_, _) => _search.Focus();
        _search.GotFocus += (_, _) => _searchHint.Visible = false;
        _search.LostFocus += (_, _) => _searchHint.Visible = _search.Text.Length == 0;
        _search.TextChanged += (_, _) =>
        {
            _clearSearch.Visible = _search.Text.Length > 0;
            _searchHint.Visible = _search.Text.Length == 0 && !_search.Focused;
            FilterLibrary(preservePosition: false);
        };
        _clearSearch.Bounds = new Rectangle(width - 70, 3, 30, 30);
        _clearSearch.Anchor = AnchorStyles.Top | AnchorStyles.Right;
        _clearSearch.BackColor = AgentTheme.Input;
        _clearSearch.Visible = false;
        _clearSearch.AccessibleName = "Clear search";
        _clearSearch.Click += (_, _) => { _search.Clear(); _search.Focus(); };
        _tooltips.SetToolTip(_search, "Search this library. Ctrl+F");
        searchFrame.Controls.AddRange([searchLabel, _search, _searchHint, _clearSearch]);
        _searchHint.BringToFront();
        _available.Name = "ShortcutLibrary";
        _libraryCount.Bounds = new Rectangle(18, 182, width - 36, 22);
        _libraryViewport.Bounds = new Rectangle(18, 210, width - 36, 244);
        _libraryViewport.Anchor = AnchorStyles.Top | AnchorStyles.Bottom | AnchorStyles.Left | AnchorStyles.Right;
        _available.Dock = DockStyle.Top;
        _available.Height = 1;
        _libraryViewport.Controls.Add(_available);
        _libraryEmpty.Bounds = new Rectangle(18, 210, width - 36, 120);
        _libraryEmpty.Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right;
        _available.SelectedIndexChanged += (_, _) => UpdateEditorButtons();
        _available.DoubleClick += (_, _) => AddSelectedShortcut(DeckSlots.FirstEmpty(_draft));
        _available.KeyDown += (_, e) =>
        {
            if (e.KeyCode != Keys.Enter) return;
            AddSelectedShortcut(DeckSlots.FirstEmpty(_draft));
            e.Handled = e.SuppressKeyPress = true;
        };
        _available.MouseDown += (_, e) =>
        {
            _dragStart = _available.IndexFromPoint(e.Location) >= 0 && e.Button == MouseButtons.Left ? e.Location : null;
        };
        _available.MouseMove += (_, e) => DragShortcut(e);
        _available.MouseUp += (_, _) => _dragStart = null;

        _add.Bounds = new Rectangle(18, 462, 134, 34);
        SetGlyph(_add, DeckGlyph.Plus);
        _add.Anchor = AnchorStyles.Bottom | AnchorStyles.Left;
        _add.Click += (_, _) => AddSelectedShortcut(DeckSlots.FirstEmpty(_draft));
        _refreshApps.Bounds = new Rectangle(width - 120, 462, 102, 34);
        SetGlyph(_refreshApps, DeckGlyph.Refresh);
        _refreshApps.Anchor = AnchorStyles.Bottom | AnchorStyles.Right;
        _refreshApps.Click += async (_, _) => await RefreshInstalledApps();
        _addChromeLink.Bounds = _refreshApps.Bounds;
        _addChromeLink.Anchor = _refreshApps.Anchor;
        _addChromeLink.AccessibleName = "Add Chrome link";
        SetGlyph(_addChromeLink, DeckGlyph.Plus);
        _addChromeLink.Click += (_, _) => AddChromeLink();
        _addChromeLink.Visible = false;
        _libraryEmpty.TextAlign = ContentAlignment.MiddleCenter;
        _libraryEmpty.BackColor = AgentTheme.SurfaceRaised;
        _libraryEmpty.Name = "LibraryEmptyState";
        library.Controls.AddRange(
        [
            Glyph(DeckGlyph.Layers, new Rectangle(18, 16, 22, 22)),
            Caption("Shortcut library", new Rectangle(52, 13, width - 70, 28), AgentTheme.Title, AgentTheme.TextPrimary),
            sourceFrame, searchFrame, _libraryCount, _libraryViewport, _libraryEmpty, _add, _refreshApps, _addChromeLink,
        ]);
        _libraryEmpty.BringToFront();
        return library;
    }

    private Panel BuildPhonePreview()
    {
        const int width = 730;
        var panel = new DeckSurface { Dock = DockStyle.Fill, Size = new Size(width, 510), Margin = new Padding(10, 0, 0, 0) };
        var title = Caption("Your phone layout", new Rectangle(52, 13, width - 70, 28), AgentTheme.Title, AgentTheme.TextPrimary);
        title.Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right;
        _previewStatus.Bounds = new Rectangle(52, 42, width - 70, 24);
        _preview.Name = "PhonePreview";
        _preview.Bounds = new Rectangle(10, 70, width - 20, 358);
        _preview.Anchor = AnchorStyles.Top | AnchorStyles.Bottom | AnchorStyles.Left | AnchorStyles.Right;
        _selectedShortcut.Bounds = new Rectangle(22, 434, width - 44, 22);
        _selectedShortcut.Anchor = AnchorStyles.Bottom | AnchorStyles.Left | AnchorStyles.Right;
        _preview.KeyDown += (_, e) =>
        {
            if (e.KeyCode != Keys.Delete) return;
            RemoveShortcut();
            e.Handled = e.SuppressKeyPress = true;
        };
        _preview.SlotSelected += SelectSlot;
        _preview.SlotActivated += index =>
        {
            SelectSlot(index);
            if (DeckSlots.At(_draft, index) is null) AddSelectedShortcut(index);
        };
        _preview.ShortcutDropped += (index, id) =>
        {
            var item = _available.Items.OfType<DeckShortcut>().FirstOrDefault(app => app.Id == id);
            if (item is not null) AddShortcut(item, index);
        };
        _preview.AcceptShortcut = id => _draft.Count < AgentConfig.MaxShortcuts &&
            _available.Items.OfType<DeckShortcut>().Any(item => item.Id == id);
        _preview.ShortcutMoved += (id, destination) =>
        {
            if (!DeckSlots.Move(_draft, id, destination)) return;
            _selectedSlot = destination;
            UpdateDraft();
        };

        _earlier.Bounds = new Rectangle(22, 462, 88, 34);
        _later.Bounds = new Rectangle(120, 462, 88, 34);
        _remove.Bounds = new Rectangle(218, 462, 104, 34);
        SetGlyph(_earlier, DeckGlyph.Left);
        SetGlyph(_later, DeckGlyph.None, DeckGlyph.Right);
        SetGlyph(_remove, DeckGlyph.Trash);
        _remove.ForeColor = AgentTheme.Red;
        foreach (var control in new[] { _earlier, _later, _remove })
            control.Anchor = AnchorStyles.Bottom | AnchorStyles.Left;
        _earlier.Click += (_, _) => MoveShortcut(-1);
        _later.Click += (_, _) => MoveShortcut(1);
        _remove.Click += (_, _) => RemoveShortcut();
        _previousPage.Bounds = new Rectangle(width - 138, 462, 34, 34);
        _pageNumber.Bounds = new Rectangle(width - 104, 465, 48, 28);
        _nextPage.Bounds = new Rectangle(width - 56, 462, 34, 34);
        _pageNumber.TextAlign = ContentAlignment.MiddleCenter;
        foreach (var control in new Control[] { _previousPage, _pageNumber, _nextPage })
        {
            control.Anchor = AnchorStyles.Bottom | AnchorStyles.Right;
        }
        _previousPage.AccessibleName = "Previous preview page";
        _nextPage.AccessibleName = "Next preview page";
        _previousPage.Click += (_, _) => SelectPage(_page - 1);
        _nextPage.Click += (_, _) => SelectPage(_page + 1);
        panel.Controls.AddRange([Glyph(DeckGlyph.Phone, new Rectangle(20, 15, 20, 24)), title, _previewStatus, _preview, _selectedShortcut, _earlier, _later, _remove, _previousPage, _pageNumber, _nextPage]);
        _tooltips.SetToolTip(_preview, "Drag an app from the library to place it. Hold and drag a grid tile to move it; drop on another tile to swap. Arrow keys select; Delete removes.");
        return panel;
    }

    private void LoadEditor(DeckProfile profile)
    {
        _editingProfile = profile;
        _draft.Clear();
        _draft.AddRange(DeckSlots.Normalize(profile.Shortcuts ?? []));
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
        _profilePicker.Text = profile.Name;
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
        _layoutPicker.Text = $"{_gridSize.Rows} × {_gridSize.Columns}";
        _layoutPicker.AccessibleName = $"Grid size: {_gridSize.Rows} rows and {_gridSize.Columns} columns";
    }

    private bool DiscardDraft()
        => !_draftChanged || MessageBox.Show(this, "Discard unsaved changes to this profile?", Text,
            MessageBoxButtons.YesNo, MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) == DialogResult.Yes;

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
            $"Delete “{profile.Name}” and its shortcuts?", Text, MessageBoxButtons.YesNo, MessageBoxIcon.Warning,
            MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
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
        _libraryLoadFailed = false;
        FilterLibrary();
        try
        {
            var apps = await ShortcutCatalog.FindInstalledAppsAsync();
            if (IsDisposed) return;
            _installedApps = apps;
            FilterLibrary();
            if (apps.Count == 0) SetEditorStatus("No PC apps found. Web links and Windows tools are still available.", AgentTheme.TextSecondary);
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException)
        {
            _libraryLoadFailed = true;
            if (!IsDisposed) SetEditorStatus("Could not read PC apps. Try Refresh.", AgentTheme.Red);
        }
        finally
        {
            if (!IsDisposed)
            {
                _refreshApps.Enabled = true;
                _refreshApps.Text = "Refresh";
                FilterLibrary();
            }
        }
    }

    private void FilterLibrary(bool preservePosition = true)
    {
        IEnumerable<DeckShortcut> source = _startSource.Checked
            ? _installedApps ?? []
            : _webSource.Checked
                ? ShortcutCatalog.ChromePresets.Concat(_config.GetChromeLinks())
                : ShortcutCatalog.WindowsTools;
        var query = _search.Text.Trim();
        var added = _draft.Select(item => item.Id).ToHashSet();
        var available = source.Where(item => !added.Contains(item.Id) &&
            item.Name.Contains(query, StringComparison.CurrentCultureIgnoreCase)).ToArray();
        _libraryCount.Text = available.Length == 1 ? "1 shortcut available" : $"{available.Length} shortcuts available";
        _libraryEmpty.Visible = available.Length == 0;
        _libraryViewport.Visible = available.Length > 0;
        _libraryEmpty.Text = _startSource.Checked && !_refreshApps.Enabled
            ? "Finding your PC apps…\nThis may take a moment."
            : query.Length > 0 ? "No matching shortcuts.\nTry another search."
            : _startSource.Checked && _libraryLoadFailed ? "Couldn't load your apps.\nSelect Refresh to try again."
            : _startSource.Checked && _installedApps is null ? "Your apps will appear here.\nSelect Refresh to scan your PC."
            : _toolsSource.Checked ? "All Windows tools are already in this grid."
            : _webSource.Checked ? "No more web links to add.\nChoose Add link to create one."
            : "No more PC apps to add.\nTry Web links or Windows tools.";
        var oldItems = _available.Items.Cast<DeckShortcut>().ToArray();
        if (oldItems.SequenceEqual(available)) return;

        var oldScroll = -_libraryViewport.AutoScrollPosition.Y;
        var oldTop = oldScroll / Math.Max(1, _available.ItemHeight);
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
            _available.FitContent();
            // Retain the pixel offset within the first visible row as well as
            // its identity. Native list selection remains fully accessible.
            _libraryViewport.JumpTo(new Point(0, Math.Max(0, top) * _available.ItemHeight +
                (preservePosition ? oldScroll % Math.Max(1, _available.ItemHeight) : 0)));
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
        if (!DeckSlots.Place(_draft, item, index)) return;
        _customTiles = true;
        _selectedSlot = index;
        UpdateDraft();
    }

    private void RemoveShortcut()
    {
        if (DeckSlots.At(_draft, _selectedSlot) is not { } shortcut) return;
        _draft.Remove(shortcut);
        UpdateDraft();
    }

    private void MoveShortcut(int offset)
    {
        var destination = _selectedSlot + offset;
        var shortcut = DeckSlots.At(_draft, _selectedSlot);
        if (shortcut is null || !DeckSlots.Move(_draft, shortcut.Id, destination)) return;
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
        var pages = Math.Max(1, (DeckSlots.Extent(tiles) + rows * columns - 1) / (rows * columns));
        _page = Math.Clamp(_page, 0, pages - 1);
        _preview.UpdateLayout(rows, columns, tiles, _page, _selectedSlot);
        _preview.CanReorder = _customTiles;
        _previewStatus.Text = _customTiles
            ? $"{_draft.Count}/{AgentConfig.MaxShortcuts} shortcuts · {rows} × {columns}"
            : "Built-in tiles · add a shortcut to customize";
        _pageNumber.Text = $"{_page + 1} / {pages}";
        _previousPage.Enabled = _page > 0;
        _nextPage.Enabled = _page + 1 < pages;
        _selectedShortcut.Text = DeckSlots.At(_draft, _selectedSlot) is { } selected
            ? $"Selected: {selected.Name}"
            : "Drag an app here. Hold and drag a tile to rearrange it.";
        _tooltips.SetToolTip(_selectedShortcut, _selectedShortcut.Text);
        UpdateEditorButtons();
    }

    private void UpdateEditorButtons()
    {
        var selected = DeckSlots.At(_draft, _selectedSlot) is not null;
        _add.Enabled = _available.SelectedIndex >= 0 && _draft.Count < AgentConfig.MaxShortcuts;
        _remove.Enabled = selected;
        _earlier.Enabled = selected && _selectedSlot > 0;
        _later.Enabled = selected && _selectedSlot + 1 < DeckSlots.Capacity;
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
        var editingActive = _editingProfile?.Id == _config.GetDeck().Active.Id;
        _saveState.Text = _draftChanged ? "●  Unsaved changes" : "✓  All changes saved";
        _saveState.ForeColor = _draftChanged ? AgentTheme.Amber : AgentTheme.Green;
        _revert.Enabled = _draftChanged;
        _apply.Enabled = _draftChanged || !editingActive;
        _apply.Text = !_draftChanged && !editingActive ? "Use this profile" : "Save & use profile";
        SetEditorStatus(_draftChanged
            ? "Your changes aren't on the phone yet. Save when ready."
            : $"Active profile: {name} · syncs when connected",
            _draftChanged ? AgentTheme.Amber : AgentTheme.TextSecondary);
    }

    private void SetEditorStatus(string message, Color color)
    {
        _editorStatus.ForeColor = color;
        _editorStatus.Text = message;
        _tooltips.SetToolTip(_editorStatus, message);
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
            RefreshActiveProfile(force: true);
            SetEditorStatus($"Saved “{profile.Name}” · syncs when connected", AgentTheme.Green);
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
