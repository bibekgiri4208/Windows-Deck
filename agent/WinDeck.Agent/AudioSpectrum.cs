using System.Buffers.Binary;

namespace WinDeck.Agent;

/// <summary>Hann-windowed FFT; logarithmic bands from bass to treble.</summary>
internal sealed class AudioSpectrum
{
    public const int BandCount = 32;
    internal const int WindowSize = 2048;
    private const int Hop = WindowSize / 2;
    private readonly int _sampleRate;
    private readonly double[] _samples = new double[WindowSize];
    private readonly double[] _real = new double[WindowSize];
    private readonly double[] _imaginary = new double[WindowSize];
    private readonly double[] _window = new double[WindowSize];
    private readonly double[] _levels = new double[BandCount];
    private int _write;
    private int _sinceFrame;
    private int _count;

    public AudioSpectrum(int sampleRate)
    {
        if (sampleRate is < 8000 or > 384000) throw new ArgumentOutOfRangeException(nameof(sampleRate));
        _sampleRate = sampleRate;
        for (var i = 0; i < WindowSize; i++)
            _window[i] = 0.5 * (1 - Math.Cos(2 * Math.PI * i / (WindowSize - 1)));
    }

    public byte[]? Push(double sample)
    {
        _samples[_write] = double.IsFinite(sample) ? Math.Clamp(sample, -1, 1) : 0;
        _write = (_write + 1) % WindowSize;
        _count = Math.Min(_count + 1, WindowSize);
        _sinceFrame++;
        if (_count < WindowSize || _sinceFrame < Hop) return null;
        _sinceFrame = 0;
        return Analyze();
    }

    public void Reset()
    {
        Array.Clear(_samples);
        Array.Clear(_levels);
        _write = _count = _sinceFrame = 0;
    }

    internal double CenterFrequency(int band) =>
        50 * Math.Pow(Math.Min(16000, _sampleRate * 0.475) / 50, (band + 0.5) / BandCount);

    private byte[] Analyze()
    {
        var mean = _samples.Sum() / WindowSize;
        for (var i = 0; i < WindowSize; i++)
        {
            _real[i] = (_samples[(_write + i) % WindowSize] - mean) * _window[i];
            _imaginary[i] = 0;
        }
        for (int i = 1, j = 0; i < WindowSize; i++)
        {
            var bit = WindowSize >> 1;
            for (; (j & bit) != 0; bit >>= 1) j ^= bit;
            j ^= bit;
            if (i < j) (_real[i], _real[j]) = (_real[j], _real[i]);
        }
        for (var length = 2; length <= WindowSize; length <<= 1)
        {
            var angle = -2 * Math.PI / length;
            var stepReal = Math.Cos(angle);
            var stepImaginary = Math.Sin(angle);
            for (var start = 0; start < WindowSize; start += length)
            {
                var wr = 1d;
                var wi = 0d;
                for (var j = 0; j < length / 2; j++)
                {
                    var even = start + j;
                    var odd = even + length / 2;
                    var real = wr * _real[odd] - wi * _imaginary[odd];
                    var imaginary = wr * _imaginary[odd] + wi * _real[odd];
                    _real[odd] = _real[even] - real;
                    _imaginary[odd] = _imaginary[even] - imaginary;
                    _real[even] += real;
                    _imaginary[even] += imaginary;
                    (wr, wi) = (wr * stepReal - wi * stepImaginary, wr * stepImaginary + wi * stepReal);
                }
            }
        }
        var result = new byte[BandCount];
        var maximum = Math.Min(16000, _sampleRate * 0.475);
        for (var band = 0; band < BandCount; band++)
        {
            var low = 50 * Math.Pow(maximum / 50, band / (double)BandCount);
            var high = 50 * Math.Pow(maximum / 50, (band + 1) / (double)BandCount);
            var first = Math.Max(1, (int)Math.Floor(low * WindowSize / _sampleRate));
            var last = Math.Clamp((int)Math.Ceiling(high * WindowSize / _sampleRate), first + 1, WindowSize / 2);
            var magnitude = 0d;
            for (var bin = first; bin < last; bin++)
                magnitude = Math.Max(magnitude, Math.Sqrt(_real[bin] * _real[bin] + _imaginary[bin] * _imaginary[bin]));
            // Hann coherent gain: a full-scale sine has magnitude N/4.
            var db = 20 * Math.Log10(Math.Max(1e-9, magnitude * 4 / WindowSize));
            var target = Math.Clamp((db + 72) / 72, 0, 1);
            var smoothing = target > _levels[band] ? 0.7 : 0.2;
            _levels[band] += (target - _levels[band]) * smoothing;
            result[band] = (byte)Math.Round(_levels[band] * 255);
        }
        return result;
    }
}

internal sealed record AudioPcmFormat(int SampleRate, int Channels, int Bits, int BlockAlign, bool Float)
{
    public void Validate()
    {
        if (SampleRate is < 8000 or > 384000 || Channels is < 1 or > 32 ||
            (Float ? Bits is not (32 or 64) : Bits is not (8 or 16 or 24 or 32)) ||
            BlockAlign < Channels * (Bits / 8))
            throw new NotSupportedException("Unsupported Windows mix format.");
    }

    public double ReadMono(ReadOnlySpan<byte> frame)
    {
        var sum = 0d;
        for (var channel = 0; channel < Channels; channel++)
        {
            var sample = frame.Slice(channel * (Bits / 8), Bits / 8);
            var value = Float
                ? Bits == 32 ? BitConverter.ToSingle(sample) : BitConverter.ToDouble(sample)
                : Bits switch
                {
                    8 => (sample[0] - 128) / 128d,
                    16 => BinaryPrimitives.ReadInt16LittleEndian(sample) / 32768d,
                    24 => ((sample[0] | sample[1] << 8 | sample[2] << 16) << 8 >> 8) / 8388608d,
                    32 => BinaryPrimitives.ReadInt32LittleEndian(sample) / 2147483648d,
                    _ => 0,
                };
            if (double.IsFinite(value)) sum += Math.Clamp(value, -1, 1);
        }
        return sum / Channels;
    }
}
