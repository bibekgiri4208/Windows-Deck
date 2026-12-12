using System.Collections.Concurrent;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Net;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using WinDeck.Agent.Native;

namespace WinDeck.Agent;

internal static partial class ShortcutIcons
{
    public const int IconSize = 256;
    private const int LegacyIconSize = 64;
    private const int DownloadLimit = 256 * 1024;
    private static readonly ConcurrentDictionary<(string Kind, string Source, string Icon, string Name), Lazy<Task<byte[]?>>> Cache = new();
    private static readonly ConcurrentDictionary<Task<byte[]?>, Lazy<Task<byte[]?>>> LegacyCache = new();
    private static readonly HttpClient Websites = new(new HttpClientHandler
    {
        AllowAutoRedirect = false,
        UseCookies = false,
    });

    public static Task<byte[]?> GetAsync(DeckShortcut shortcut)
    {
        // Custom links to the same site share an icon, without exposing the
        // saved page path, query, or fragment to the favicon request.
        var source = shortcut.Kind == "chrome-link" && Uri.TryCreate(shortcut.Target, UriKind.Absolute, out var url)
            ? url.GetLeftPart(UriPartial.Authority) + "/"
            : shortcut.Target;
        var key = (shortcut.Kind, source, shortcut.Icon, shortcut.Kind == "windows" ? shortcut.Name : "");
        return Cache.GetOrAdd(key, item =>
            new Lazy<Task<byte[]?>>(() => Task.Run(() => LoadAsync(item.Kind, item.Source, item.Icon, item.Name)))).Value;
    }

    public static Task<byte[]?> GetLegacyAsync(DeckShortcut shortcut)
        => LegacyCache.GetOrAdd(GetAsync(shortcut),
            pending => new Lazy<Task<byte[]?>>(() => ResizeLegacyAsync(pending))).Value;

    private static async Task<byte[]?> ResizeLegacyAsync(Task<byte[]?> pending)
    {
        var png = await pending.ConfigureAwait(false);
        if (png is null) return null;
        using var stream = new MemoryStream(png);
        using var image = Image.FromStream(stream);
        return Math.Max(image.Width, image.Height) <= LegacyIconSize ? png : Encode(image, LegacyIconSize);
    }

    private static async Task<byte[]?> LoadAsync(string kind, string source, string icon, string name)
    {
        Uri? origin = null;
        if (kind == "chrome-link" && Uri.TryCreate(source, UriKind.Absolute, out var site) &&
            site.Scheme is "http" or "https" && string.IsNullOrEmpty(site.UserInfo))
        {
            origin = site;
            icon = ShortcutCatalog.WebsiteIcon(site);
        }

        try
        {
            if (kind == "tool")
            {
                var tool = WindowsToolCatalog.Find(source);
                using var image = ShellIcon.ExtractResource(tool.IconPath, 0, IconSize)
                    ?? ShellIcon.Extract(tool.IconPath, IconSize);
                if (image is not null && FindArtworkBounds(image) is { } artwork)
                    return Encode(image, artwork: artwork);

                // A tool may not be installed (notably Windows Terminal).
                // Still provide scalable artwork to the preview and phone.
                using var fallback = new Bitmap(IconSize, IconSize, PixelFormat.Format32bppArgb);
                using (var graphics = Graphics.FromImage(fallback))
                    DeckGlyphPainter.Draw(graphics,
                        source == "file-explorer" ? DeckGlyph.Folder : DeckGlyph.Pc,
                        new Rectangle(24, 24, IconSize - 48, IconSize - 48), AgentTheme.AccentSoft);
                return Encode(fallback);
            }

            if (kind is "windows" or "link")
            {
                // AULA's driver only ships soft raster artwork. The bundled
                // substitute is the high-resolution mark from aulagear.com.
                if (source.EndsWith(@"\AULA\F75\OemDrv.exe", StringComparison.OrdinalIgnoreCase) &&
                    ReadBundledIcon("aula-f75") is { } aulaIcon)
                    return aulaIcon;

                using var image = kind == "windows"
                    ? StartMenuIcon.ExtractApp(name, source, IconSize)
                    : StartMenuIcon.ExtractLink(source, IconSize);
                if (image is not null && FindArtworkBounds(image) is { } artwork)
                    return Encode(image, artwork: artwork);
            }

            if (icon is not ("app" or "website") && ReadBundledIcon(icon) is { } artworkAsset)
                return artworkAsset;

            if (origin is not null) return await WebsiteIconAsync(origin).ConfigureAwait(false);
        }
        catch (Exception error) when (error is ArgumentException or IOException or HttpRequestException
            or OperationCanceledException or ExternalException or InvalidOperationException or UnauthorizedAccessException)
        {
            // No icon available: callers retain their local fallback glyph.
        }
        return null;
    }

    private static byte[]? ReadBundledIcon(string icon)
    {
        using var asset = typeof(ShortcutIcons).Assembly.GetManifestResourceStream($"WinDeck.Icons.{icon}.png");
        if (asset is null) return null;
        using var copy = new MemoryStream();
        asset.CopyTo(copy);
        return copy.ToArray();
    }

    private static async Task<byte[]?> WebsiteIconAsync(Uri origin)
    {
        using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(4));
        var token = timeout.Token;
        var favicon = await DownloadAsync(new Uri(origin, "favicon.ico"), token).ConfigureAwait(false);
        var best = Decode(favicon?.Data);
        if (best is { Size: >= IconSize }) return best.Value.Png;

        // A site may ship a small legacy favicon and declare a larger icon
        // for touch devices. Keep the best source found before the deadline.
        try
        {
            var html = await DownloadAsync(origin, token, allowPrefix: true).ConfigureAwait(false);
            if (html is null) return best?.Png;
            var seen = new HashSet<Uri>();
            if (favicon is { } initial) seen.Add(initial.Address);
            foreach (Match tag in LinkTag().Matches(Encoding.UTF8.GetString(html.Value.Data)))
            {
                var rel = LinkAttribute("rel", tag.Value);
                var href = LinkAttribute("href", tag.Value);
                if (!rel.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries).Any(value =>
                        value.Equals("icon", StringComparison.OrdinalIgnoreCase) ||
                        value.Equals("apple-touch-icon", StringComparison.OrdinalIgnoreCase)) ||
                    !Uri.TryCreate(html.Value.Address, WebUtility.HtmlDecode(href), out var icon) ||
                    !SameWebsite(html.Value.Address, icon) || !seen.Add(icon))
                {
                    continue;
                }
                var download = await DownloadAsync(icon, token).ConfigureAwait(false);
                if (Decode(download?.Data) is not { } candidate || candidate.Size <= (best?.Size ?? 0)) continue;
                best = candidate;
                if (candidate.Size >= IconSize) break;
            }
        }
        catch (Exception error) when (error is OperationCanceledException or HttpRequestException or IOException)
        {
            // A failed higher-resolution candidate should not hide the favicon.
        }
        return best?.Png;
    }

    private static string LinkAttribute(string name, string tag)
    {
        var match = Regex.Match(tag, $"""(?:\s){name}\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))""",
            RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
        return match.Groups.Values.Skip(1).FirstOrDefault(group => group.Success)?.Value ?? "";
    }

    [GeneratedRegex(@"<link\b[^>]*>", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant)]
    private static partial Regex LinkTag();

    private static bool SameWebsite(Uri from, Uri to)
    {
        static string Host(Uri uri) => uri.IdnHost.StartsWith("www.", StringComparison.OrdinalIgnoreCase)
            ? uri.IdnHost[4..]
            : uri.IdnHost;
        return to.Scheme is "http" or "https" &&
            (from.Scheme == "http" || to.Scheme == "https") &&
            (from.Port == to.Port || (from.IsDefaultPort && to.IsDefaultPort)) &&
            string.IsNullOrEmpty(to.UserInfo) && Host(from).Equals(Host(to), StringComparison.OrdinalIgnoreCase);
    }

    private static async Task<(Uri Address, byte[] Data)?> DownloadAsync(
        Uri address, CancellationToken token, bool allowPrefix = false)
    {
        for (var redirects = 0; redirects <= 3; redirects++)
        {
            using var response = await Websites.GetAsync(address, HttpCompletionOption.ResponseHeadersRead, token).ConfigureAwait(false);
            if ((int)response.StatusCode is 301 or 302 or 303 or 307 or 308 &&
                response.Headers.Location is { } location &&
                Uri.TryCreate(address, location, out var next) && SameWebsite(address, next))
            {
                address = next;
                continue;
            }

            if (!response.IsSuccessStatusCode || (!allowPrefix && response.Content.Headers.ContentLength > DownloadLimit))
                return null;
            await using var stream = await response.Content.ReadAsStreamAsync(token).ConfigureAwait(false);
            var bytes = new byte[allowPrefix ? DownloadLimit : DownloadLimit + 1];
            var count = await stream.ReadAtLeastAsync(bytes, bytes.Length, false, token).ConfigureAwait(false);
            return count > DownloadLimit ? null : (address, bytes[..count]);
        }
        return null;
    }

    private static (byte[] Png, int Size)? Decode(byte[]? bytes)
    {
        if (bytes is null || bytes.Length < 4) return null;
        try
        {
            using var stream = new MemoryStream(bytes);
            var header = bytes.AsSpan();
            if (header.StartsWith(new byte[] { 0, 0, 1, 0 }))
            {
                using var icon = new Icon(stream, IconSize, IconSize);
                using var bitmap = icon.ToBitmap();
                return (Encode(bitmap), Math.Min(bitmap.Width, bitmap.Height));
            }

            if (!header.StartsWith(new byte[] { 137, 80, 78, 71, 13, 10, 26, 10 }) &&
                !header.StartsWith(new byte[] { 0xff, 0xd8, 0xff }) &&
                !header.StartsWith("GIF8"u8))
                return null;
            using var image = Image.FromStream(stream);
            return image.Width <= 1024 && image.Height <= 1024
                ? (Encode(image), Math.Min(image.Width, image.Height))
                : null;
        }
        catch (Exception error) when (error is ArgumentException or ExternalException or OutOfMemoryException)
        {
            return null;
        }
    }

    private static Rectangle? FindArtworkBounds(Bitmap bitmap)
    {
        var canvas = new Rectangle(Point.Empty, bitmap.Size);
        var pixels = bitmap.LockBits(canvas, ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        try
        {
            var left = canvas.Width;
            var top = canvas.Height;
            var right = -1;
            var bottom = -1;
            var row = new byte[canvas.Width * 4];
            for (var y = 0; y < canvas.Height; y++)
            {
                Marshal.Copy(pixels.Scan0 + y * pixels.Stride, row, 0, row.Length);
                for (var x = 0; x < canvas.Width; x++)
                {
                    if (row[x * 4 + 3] == 0) continue;
                    left = Math.Min(left, x);
                    right = Math.Max(right, x);
                    top = Math.Min(top, y);
                    bottom = y;
                }
            }

            // Keep the anti-aliased edges; only crop fully transparent pixels.
            return right < 0 ? null : Rectangle.FromLTRB(left, top, right + 1, bottom + 1);
        }
        finally
        {
            bitmap.UnlockBits(pixels);
        }
    }

    private static byte[] Encode(Image image, int maximumSize = IconSize, Rectangle? artwork = null)
    {
        var canvasSize = Math.Max(image.Width, image.Height);
        var size = Math.Min(maximumSize, canvasSize);
        var source = artwork ?? new Rectangle(Point.Empty, image.Size);
        var sourceSize = Math.Max(source.Width, source.Height);
        // Bring padded images close to the edge without shrinking artwork
        // that already fills the original canvas.
        var fill = artwork.HasValue
            ? Math.Min(canvasSize, Math.Max(sourceSize, (int)Math.Round(canvasSize * 0.96)))
            : canvasSize;
        using var bitmap = new Bitmap(size, size, PixelFormat.Format32bppArgb);
        using (var graphics = Graphics.FromImage(bitmap))
        {
            var scale = (double)size * fill / (canvasSize * sourceSize);
            var width = Math.Max(1, (int)Math.Round(source.Width * scale));
            var height = Math.Max(1, (int)Math.Round(source.Height * scale));
            graphics.InterpolationMode = InterpolationMode.HighQualityBicubic;
            graphics.PixelOffsetMode = PixelOffsetMode.Half;
            using var edges = new ImageAttributes();
            edges.SetWrapMode(WrapMode.TileFlipXY);
            var bounds = new Rectangle((size - width) / 2, (size - height) / 2, width, height);
            graphics.DrawImage(image, bounds, source.X, source.Y, source.Width, source.Height, GraphicsUnit.Pixel, edges);
        }
        using var output = new MemoryStream();
        bitmap.Save(output, ImageFormat.Png);
        return output.ToArray();
    }
}
