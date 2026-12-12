using System.Drawing.Imaging;
using System.Runtime.InteropServices;

namespace WinDeck.Agent.Native;

internal static class ShellIcon
{
    private const uint IconOnly = 0x04;

    public static Bitmap? ExtractResource(string path, int index, int size)
    {
        if (!Path.IsPathFullyQualified(path) || !File.Exists(path)) return null;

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
