using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;

namespace WinDeck.Agent.Native;

internal static class IconDetail
{
    private const int SampleSize = 128;
    private const int BytesPerPixel = 4;

    public static byte[] Sample(Image image)
    {
        var bounds = new Rectangle(0, 0, SampleSize, SampleSize);
        using var bitmap = new Bitmap(SampleSize, SampleSize, PixelFormat.Format32bppPArgb);
        using (var graphics = Graphics.FromImage(bitmap))
        using (var edges = new ImageAttributes())
        {
            graphics.InterpolationMode = InterpolationMode.HighQualityBicubic;
            graphics.PixelOffsetMode = PixelOffsetMode.Half;
            edges.SetWrapMode(WrapMode.TileFlipXY);
            graphics.DrawImage(image, bounds, 0, 0, image.Width, image.Height, GraphicsUnit.Pixel, edges);
        }

        var rowSize = SampleSize * BytesPerPixel;
        var pixels = new byte[SampleSize * rowSize];
        var data = bitmap.LockBits(bounds, ImageLockMode.ReadOnly, bitmap.PixelFormat);
        try
        {
            for (var y = 0; y < SampleSize; y++)
                Marshal.Copy(data.Scan0 + y * data.Stride, pixels, y * rowSize, rowSize);
        }
        finally
        {
            bitmap.UnlockBits(data);
        }
        return pixels;
    }

    public static bool SameArtwork(byte[] original, byte[] candidate)
    {
        // ICO sizes sometimes contain different artwork. Compare their
        // premultiplied color and alpha at the same size before swapping.
        var difference = 0;
        for (var i = 0; i < original.Length; i++)
            difference += Math.Abs(original[i] - candidate[i]);
        return difference <= 8 * original.Length;
    }

    public static double Measure(byte[] pixels)
    {
        var luminance = new double[SampleSize * SampleSize];
        for (var i = 0; i < luminance.Length; i++)
        {
            var offset = i * BytesPerPixel;
            luminance[i] = (19 * pixels[offset] + 183 * pixels[offset + 1] + 54 * pixels[offset + 2]) / 256d;
        }

        // A soft, enlarged frame has weaker edges than a detailed native
        // frame when both are sampled at the same display size.
        var detail = 0.0;
        for (var y = 1; y < SampleSize - 1; y++)
        for (var x = 1; x < SampleSize - 1; x++)
        {
            var i = y * SampleSize + x;
            var edge = 4 * luminance[i] - luminance[i - 1] - luminance[i + 1]
                - luminance[i - SampleSize] - luminance[i + SampleSize];
            detail += edge * edge;
        }
        return detail;
    }
}
