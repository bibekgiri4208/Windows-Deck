using System.Drawing.Drawing2D;

namespace WinDeck.Agent;

internal sealed class GridPreview : Control
{
    private const int AppCount = 8;
    private int _rows = 2;
    private int _columns = 4;

    public GridPreview()
    {
        DoubleBuffered = true;
        ResizeRedraw = true;
        BackColor = AgentTheme.SurfaceRaised;
        AccessibleRole = AccessibleRole.Graphic;
        UpdateLayout(2, 4);
    }

    public void UpdateLayout(int rows, int columns)
    {
        _rows = rows;
        _columns = columns;
        AccessibleName = $"Grid preview: {rows} rows and {columns} columns";
        Invalidate();
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var graphics = e.Graphics;
        graphics.SmoothingMode = SmoothingMode.AntiAlias;

        var gap = LogicalToDeviceUnits(8);
        var padding = LogicalToDeviceUnits(16);
        var widthPerCell = (Width - 2 * padding - (_columns - 1) * gap) / _columns;
        var heightPerCell = (Height - 2 * padding - (_rows - 1) * gap) / _rows;
        var height = Math.Min(Math.Min(heightPerCell, (int)(widthPerCell / 1.55)), LogicalToDeviceUnits(46));
        if (height < 4)
        {
            return;
        }

        var width = (int)(height * 1.55);
        var left = (Width - _columns * width - (_columns - 1) * gap) / 2;
        var top = (Height - _rows * height - (_rows - 1) * gap) / 2;
        var radius = Math.Min(height / 4, LogicalToDeviceUnits(6));
        using var appTile = new SolidBrush(AgentTheme.AccentSurface);
        using var emptyTile = new SolidBrush(AgentTheme.Surface);
        using var icon = new SolidBrush(AgentTheme.AccentSoft);
        for (var row = 0; row < _rows; row++)
        {
            for (var column = 0; column < _columns; column++)
            {
                var bounds = new Rectangle(left + column * (width + gap), top + row * (height + gap), width, height);
                var occupied = row * _columns + column < AppCount;
                using var tile = new GraphicsPath();
                tile.AddRoundedRectangle(bounds, new Size(radius, radius));
                graphics.FillPath(occupied ? appTile : emptyTile, tile);
                if (occupied)
                {
                    var dot = Math.Max(2, height / 4);
                    graphics.FillEllipse(icon, bounds.X + (width - dot) / 2, bounds.Y + (height - dot) / 2, dot, dot);
                }
            }
        }
    }
}

internal sealed class DeckMenuRenderer : ToolStripProfessionalRenderer
{
    public DeckMenuRenderer()
        : base(new DeckMenuColorTable())
    {
        RoundedEdges = false;
    }

    protected override void OnRenderMenuItemBackground(ToolStripItemRenderEventArgs e)
    {
        if (!e.Item.Selected || !e.Item.Enabled) return;

        using var fill = new SolidBrush(AgentTheme.AccentSurface);
        e.Graphics.FillRectangle(fill, 3, 0, e.Item.Width - 6, e.Item.Height);
    }

    protected override void OnRenderItemText(ToolStripItemTextRenderEventArgs e)
    {
        e.TextColor = e.Item.ForeColor;
        base.OnRenderItemText(e);
    }

    protected override void OnRenderSeparator(ToolStripSeparatorRenderEventArgs e)
    {
        var y = e.Item.Height / 2;
        using var pen = new Pen(AgentTheme.Divider);
        e.Graphics.DrawLine(pen, 8, y, e.Item.Width - 8, y);
    }
}

internal sealed class DeckMenuColorTable : ProfessionalColorTable
{
    public DeckMenuColorTable()
    {
        UseSystemColors = false;
    }

    public override Color ToolStripDropDownBackground => AgentTheme.Surface;
    public override Color MenuBorder => AgentTheme.Divider;
}
