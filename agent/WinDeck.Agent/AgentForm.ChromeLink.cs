using WinDeck.Agent.Native;

namespace WinDeck.Agent;

internal sealed partial class AgentForm
{
    private void AddChromeLink()
    {
        using var dialog = new Form
        {
            Text = "Add Chrome link",
            FormBorderStyle = FormBorderStyle.FixedDialog,
            StartPosition = FormStartPosition.CenterParent,
            ShowInTaskbar = false,
            MaximizeBox = false,
            MinimizeBox = false,
            Font = AgentTheme.Body,
            AutoScaleDimensions = new SizeF(96, 96),
            AutoScaleMode = AutoScaleMode.Dpi,
            ClientSize = new Size(430, 239),
            BackColor = AgentTheme.Surface,
        };
        var name = ChromeLinkField("Shortcut name", 46, 64, "e.g. YouTube playlist");
        var url = ChromeLinkField("Website address", 110, 4096, "https://");
        var error = Caption("", new Rectangle(18, 145, 394, 43), AgentTheme.Small, AgentTheme.Red);
        var add = ActionButton("Add link", primary: true);
        add.Bounds = new Rectangle(312, 190, 100, 34);
        var cancel = ActionButton("Cancel");
        cancel.Bounds = new Rectangle(220, 190, 84, 34);
        cancel.DialogResult = DialogResult.Cancel;

        DeckShortcut? saved = null;
        add.Click += (_, _) =>
        {
            try
            {
                saved = _config.AddChromeLink(name.Text, url.Text);
                dialog.DialogResult = DialogResult.OK;
            }
            catch (ArgumentException exception)
            {
                error.Text = exception.Message;
            }
            catch (Exception exception) when (exception is IOException or UnauthorizedAccessException)
            {
                error.Text = "Could not save the link. Try again.";
            }
        };

        dialog.Controls.AddRange(
        [
            Caption("Shortcut name", new Rectangle(18, 21, 394, 22)),
            name,
            Caption("Website address", new Rectangle(18, 85, 394, 22)),
            url, error, add, cancel,
        ]);
        dialog.AcceptButton = add;
        dialog.CancelButton = cancel;
        dialog.HandleCreated += (_, _) => NativeMethods.UseDarkTitleBar(dialog.Handle);
        if (dialog.ShowDialog(this) != DialogResult.OK || saved is null) return;

        if (!saved.Name.Contains(_search.Text.Trim(), StringComparison.CurrentCultureIgnoreCase))
        {
            _search.Clear();
        }
        FilterLibrary();
        _available.SelectedItem = saved;
        _available.Focus();
    }

    private static TextBox ChromeLinkField(string accessibleName, int top, int maxLength, string hint)
        => new()
        {
            AccessibleName = accessibleName,
            Bounds = new Rectangle(18, top, 394, 26),
            BackColor = AgentTheme.SurfaceRaised,
            ForeColor = AgentTheme.TextPrimary,
            PlaceholderText = hint,
            MaxLength = maxLength,
        };
}
