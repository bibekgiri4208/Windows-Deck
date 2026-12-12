using System.Buffers.Binary;
using System.Runtime.InteropServices;

namespace WinDeck.Agent.Native;

internal static class IconFile
{
    private const int HeaderSize = 6;
    private const int EntrySize = 16;
    private const int MaxFrameBytes = 384 * 1024;

    public static Bitmap? ReadFrame(string path, int size)
    {
        try
        {
            using var file = File.OpenRead(path);
            Span<byte> header = stackalloc byte[HeaderSize];
            if (file.ReadAtLeast(header, header.Length, false) != header.Length ||
                BinaryPrimitives.ReadUInt16LittleEndian(header) != 0 ||
                BinaryPrimitives.ReadUInt16LittleEndian(header[2..]) != 1)
                return null;

            var count = BinaryPrimitives.ReadUInt16LittleEndian(header[4..]);
            var directory = new byte[count * EntrySize];
            var endOfDirectory = HeaderSize + directory.Length;
            if (endOfDirectory > file.Length) return null;
            file.ReadExactly(directory);

            var entries = Enumerable.Range(0, count)
                .OrderBy(index => Math.Abs(size - FrameSize(directory, index)))
                .ThenByDescending(index => FrameSize(directory, index))
                .ThenByDescending(index => BinaryPrimitives.ReadUInt16LittleEndian(directory.AsSpan(index * EntrySize + 6)));
            foreach (var index in entries)
            {
                var entry = directory.AsSpan(index * EntrySize, EntrySize);
                var length = BinaryPrimitives.ReadUInt32LittleEndian(entry[8..]);
                var offset = BinaryPrimitives.ReadUInt32LittleEndian(entry[12..]);
                if (length is < 24 or > MaxFrameBytes ||
                    offset < endOfDirectory || offset > file.Length - length)
                    continue;

                var data = new byte[length];
                file.Position = offset;
                file.ReadExactly(data);
                if (DecodeFrame(entry, data) is { } image) return image;
            }
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException
            or ArgumentException or ExternalException or OutOfMemoryException)
        {
            // Let the shell handle any icon formats or files we cannot read.
        }
        return null;
    }

    private static int Dimension(byte value) => value == 0 ? 256 : value;

    private static int FrameSize(byte[] directory, int index)
        => Math.Max(Dimension(directory[index * EntrySize]), Dimension(directory[index * EntrySize + 1]));

    private static Bitmap? DecodeFrame(ReadOnlySpan<byte> entry, byte[] data)
    {
        var width = Dimension(entry[0]);
        var height = Dimension(entry[1]);
        if (data.AsSpan().StartsWith(new byte[] { 137, 80, 78, 71, 13, 10, 26, 10 }))
        {
            if (!data.AsSpan(12, 4).SequenceEqual("IHDR"u8) ||
                BinaryPrimitives.ReadUInt32BigEndian(data.AsSpan(16)) != width ||
                BinaryPrimitives.ReadUInt32BigEndian(data.AsSpan(20)) != height)
                return null;

            using var png = new MemoryStream(data);
            using var image = Image.FromStream(png);
            return new Bitmap(image);
        }

        // Give the decoder just the selected bitmap so it cannot substitute
        // the 48px frame when the ICO contains a 256px bitmap.
        var headerLength = BinaryPrimitives.ReadUInt32LittleEndian(data);
        if (headerLength is < 40 or > 124 || headerLength > data.Length ||
            BinaryPrimitives.ReadInt32LittleEndian(data.AsSpan(4)) != width ||
            BinaryPrimitives.ReadInt32LittleEndian(data.AsSpan(8)) != height * 2)
            return null;

        const int dataStart = HeaderSize + EntrySize;
        var singleIcon = new byte[dataStart + data.Length];
        singleIcon[2] = 1; // ICO type.
        singleIcon[4] = 1; // One directory entry.
        entry.CopyTo(singleIcon.AsSpan(HeaderSize));
        BinaryPrimitives.WriteUInt32LittleEndian(singleIcon.AsSpan(HeaderSize + 12), dataStart);
        data.CopyTo(singleIcon, dataStart);
        using var stream = new MemoryStream(singleIcon);
        using var icon = new Icon(stream, width, height);
        return icon.ToBitmap();
    }
}
