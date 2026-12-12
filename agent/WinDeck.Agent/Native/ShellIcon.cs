using System.Drawing.Imaging;
using System.Runtime.InteropServices;

namespace WinDeck.Agent.Native;

internal static class ShellIcon
{
    private const uint IconOnly = 0x04;

    public static Bitmap? ExtractResource(string path, int index, int size)
    {
        if (!Path.IsPathFullyQualified(path) || !File.Exists(path)) return null;

        var isIconFile = index == 0 && path.EndsWith(".ico", StringComparison.OrdinalIgnoreCase);
        var nativeFrame = isIconFile ? IconFile.ReadFrame(path, size) : null;
        // Preserve genuine large frames. Windows can silently substitute a
        // smaller frame even when the full canvas comes back at 256 pixels.
        if (nativeFrame is not null && Math.Max(nativeFrame.Width, nativeFrame.Height) >= size)
            return nativeFrame;

        var best = nativeFrame ?? ExtractResourceFrame(path, index, size);
        if (best is null || size <= 96) return best;

        try
        {
            var original = IconDetail.Sample(best);
            var bestDetail = IconDetail.Measure(original);
            // Keep the large frame unless a smaller version of the same
            // artwork has substantially sharper edges.
            foreach (var frameSize in new[] { 128, 96, 64 })
            {
                if (frameSize >= size) continue;
                var candidate = ExtractResourceFrame(path, index, frameSize);
                if (candidate is null) continue;
                try
                {
                    var sample = IconDetail.Sample(candidate);
                    var detail = IconDetail.Measure(sample);
                    if (detail <= bestDetail * 1.5 || !IconDetail.SameArtwork(original, sample)) continue;
                    best.Dispose();
                    best = candidate;
                    bestDetail = detail;
                    candidate = null;
                }
                finally
                {
                    candidate?.Dispose();
                }
            }
        }
        catch (Exception error) when (error is ArgumentException or ExternalException)
        {
            // A failed comparison should not discard the available icon.
        }
        return best;
    }

    private static Bitmap? ExtractResourceFrame(string path, int index, int size)
    {
        // Keep the dimensions of the original bitmap when an ICO has no
        // frame at the requested size. The deck can scale it directly.
        if (index == 0 && path.EndsWith(".ico", StringComparison.OrdinalIgnoreCase) &&
            IconFile.ReadFrame(path, size) is { } iconBitmap)
            return iconBitmap;

        var result = SHDefExtractIcon(path, index, 0, out var handle, 0, (uint)size);
        if (handle == 0) return null;
        try
        {
            if (result != 0) return null;
            using var icon = Icon.FromHandle(handle);
            return icon.ToBitmap();
        }
        finally
        {
            DestroyIcon(handle);
        }
    }

    public static Bitmap? Extract(string item, int size)
    {
        var initialized = CoInitializeEx(0, 0) >= 0;
        ImageFactory? factory = null;
        nint image = 0;
        try
        {
            var iid = typeof(ImageFactory).GUID;
            if (SHCreateItemFromParsingName(item, 0, in iid, out factory) < 0 ||
                factory.GetImage(new Size(size, size), IconOnly, out image) < 0 || image == 0)
            {
                return null;
            }

            // The shell returns a 32-bit DIB with premultiplied alpha. Copy it
            // directly: Bitmap.FromHbitmap can drop that alpha channel.
            if (GetObject(image, Marshal.SizeOf<DibSection>(), out var dib) != 0 &&
                dib.Bitmap is { Bits: not 0, BitsPerPixel: 32, Width: > 0, Height: > 0 } source)
            {
                var stride = source.Width * 4;
                var row = new byte[stride];
                var bitmap = new Bitmap(source.Width, source.Height, PixelFormat.Format32bppPArgb);
                var data = bitmap.LockBits(new Rectangle(Point.Empty, bitmap.Size), ImageLockMode.WriteOnly, bitmap.PixelFormat);
                try
                {
                    for (var y = 0; y < source.Height; y++)
                    {
                        var sourceRow = dib.Header.Height < 0 ? y : source.Height - 1 - y;
                        Marshal.Copy(source.Bits + sourceRow * source.WidthBytes, row, 0, stride);
                        Marshal.Copy(row, 0, data.Scan0 + y * data.Stride, stride);
                    }
                }
                finally
                {
                    bitmap.UnlockBits(data);
                }
                return bitmap;
            }

            return Image.FromHbitmap(image);
        }
        finally
        {
            if (image != 0) DeleteObject(image);
            if (factory is not null) Marshal.ReleaseComObject(factory);
            if (initialized) CoUninitialize();
        }
    }

    [ComImport, Guid("bcc18b79-ba16-442f-80c4-8a59c30c463b"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface ImageFactory
    {
        [PreserveSig]
        int GetImage(Size size, uint flags, out nint image);
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct NativeBitmap
    {
        public int Type, Width, Height, WidthBytes;
        public ushort Planes, BitsPerPixel;
        public nint Bits;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct BitmapHeader
    {
        public uint Size;
        public int Width, Height;
        public ushort Planes, BitCount;
        public uint Compression, SizeImage;
        public int XPelsPerMeter, YPelsPerMeter;
        public uint ClrUsed, ClrImportant;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct DibSection
    {
        public NativeBitmap Bitmap;
        public BitmapHeader Header;
        public uint RedMask, GreenMask, BlueMask;
        public nint Section;
        public uint Offset;
    }

    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    private static extern int SHCreateItemFromParsingName(string path, nint binding, in Guid iid, out ImageFactory factory);

    [DllImport("shell32.dll", EntryPoint = "SHDefExtractIconW", CharSet = CharSet.Unicode)]
    private static extern int SHDefExtractIcon(string path, int index, uint flags, out nint largeIcon, nint smallIcon, uint size);

    [DllImport("user32.dll")]
    private static extern bool DestroyIcon(nint handle);

    [DllImport("ole32.dll")]
    private static extern int CoInitializeEx(nint reserved, uint mode);

    [DllImport("ole32.dll")]
    private static extern void CoUninitialize();

    [DllImport("gdi32.dll", EntryPoint = "GetObjectW")]
    private static extern int GetObject(nint bitmap, int size, out DibSection data);

    [DllImport("gdi32.dll")]
    private static extern bool DeleteObject(nint handle);
}
