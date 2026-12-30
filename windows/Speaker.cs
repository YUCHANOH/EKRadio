using System.Runtime.InteropServices;

namespace EKRadio;

/// <summary>방송을 이 컴퓨터의 기본 스피커로 들려준다.</summary>
public static class Speaker
{
    const int Rate = 44100, BufferSize = Rate * 4 / 10, Buffers = 5;  // 16비트 스테레오 0.1초씩
    const int DefaultDevice = -1, InQueue = 0x10;

    [StructLayout(LayoutKind.Sequential, Pack = 1)]
    struct WaveFormat { public short Tag, Channels; public int Rate, BytesPerSecond; public short BlockAlign, Bits, Extra; }

    [StructLayout(LayoutKind.Sequential)]
    struct WaveHeader { public IntPtr Data; public int Length, Recorded; public IntPtr User; public int Flags, Loops; public IntPtr Next, Reserved; }

    [DllImport("winmm.dll")] static extern int waveOutOpen(out IntPtr output, int device, in WaveFormat format, IntPtr callback, IntPtr instance, int flags);
    [DllImport("winmm.dll")] static extern int waveOutPrepareHeader(IntPtr output, IntPtr header, int size);
    [DllImport("winmm.dll")] static extern int waveOutUnprepareHeader(IntPtr output, IntPtr header, int size);
    [DllImport("winmm.dll")] static extern int waveOutWrite(IntPtr output, IntPtr header, int size);
    [DllImport("winmm.dll")] static extern int waveOutReset(IntPtr output);
    [DllImport("winmm.dll")] static extern int waveOutClose(IntPtr output);

    /// <summary>stop이 취소되거나 방송이 끝날 때까지 돌아오지 않는다.</summary>
    public static void Play(string ffmpeg, string url, Action started, Action<string> detail, CancellationToken stop)
    {
        var format = new WaveFormat { Tag = 1, Channels = 2, Rate = Rate, BytesPerSecond = Rate * 4, BlockAlign = 4, Bits = 16 };
        if (waveOutOpen(out var output, DefaultDevice, format, 0, 0, 0) != 0) throw new RadioError("소리를 낼 장치를 찾지 못했습니다.");
        var size = Marshal.SizeOf<WaveHeader>();
        var memory = Marshal.AllocHGlobal(Buffers * (size + BufferSize));
        IntPtr Header(int i) => memory + i * size;
        IntPtr Data(int i) => memory + Buffers * size + i * BufferSize;
        for (var i = 0; i < Buffers; i++)
        {
            Marshal.StructureToPtr(new WaveHeader { Data = Data(i), Length = BufferSize }, Header(i), false);
            waveOutPrepareHeader(output, Header(i), size);
        }
        try
        {
            using var process = Core.Launch(ffmpeg, url, detail, "-c:a", "pcm_s16le", "-f", "s16le");
            using var kill = stop.Register(() => { try { process.Kill(); } catch (InvalidOperationException) { } });
            try
            {
                var flags = (int)Marshal.OffsetOf<WaveHeader>(nameof(WaveHeader.Flags));
                var pcm = new byte[BufferSize];
                for (var n = 0; process.StandardOutput.BaseStream.ReadAtLeast(pcm, BufferSize, throwOnEndOfStream: false) == BufferSize; n++)
                {
                    var i = n % Buffers;
                    while ((Marshal.ReadInt32(Header(i), flags) & InQueue) != 0)  // 앞서 맡긴 소리가 다 나올 때까지
                    {
                        if (stop.IsCancellationRequested) return;
                        Thread.Sleep(10);
                    }
                    Marshal.Copy(pcm, 0, Data(i), BufferSize);
                    if (waveOutWrite(output, Header(i), size) != 0) throw new RadioError("소리를 내던 장치가 없어졌습니다.");
                    if (n == 0) started();
                }
            }
            finally { try { process.Kill(); } catch (InvalidOperationException) { } }
        }
        finally
        {
            waveOutReset(output);
            for (var i = 0; i < Buffers; i++) waveOutUnprepareHeader(output, Header(i), size);
            waveOutClose(output);
            Marshal.FreeHGlobal(memory);
        }
    }
}
