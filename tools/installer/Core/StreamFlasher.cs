using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Threading;
using Microsoft.Win32.SafeHandles;
using SharpCompress.Compressors.Xz;
using Vixen;

namespace VixenInstaller.Core;

public sealed record StepProgress(int Percent, string Detail, double MBps = 0);
public sealed record FlashResult(long BytesWritten, long BytesRead, string Sha256);

/// <summary>
/// Unbuffered raw writer supporting streaming .img.xz decompression directly
/// onto \\.\PhysicalDriveN (or a plain temp file for unit tests), followed by
/// full unbuffered read-back SHA-256 verification.
/// </summary>
public static class StreamFlasher
{
    const uint GENERIC_READ = 0x80000000, GENERIC_WRITE = 0x40000000;
    const uint FILE_SHARE_READ = 1, FILE_SHARE_WRITE = 2, OPEN_EXISTING = 3;
    const uint FILE_FLAG_NO_BUFFERING = 0x20000000, FILE_FLAG_WRITE_THROUGH = 0x80000000;
    const uint MEM_COMMIT = 0x1000, MEM_RESERVE = 0x2000, MEM_RELEASE = 0x8000, PAGE_READWRITE = 4;
    const uint IOCTL_DISK_DELETE_DRIVE_LAYOUT = 0x0007C100;
    const uint IOCTL_DISK_UPDATE_PROPERTIES = 0x00070140;
    const uint FSCTL_ALLOW_EXTENDED_DASD_IO = 0x00090083;
    const long ProgressThrottleMs = 100;

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern SafeFileHandle CreateFileW(string name, uint access, uint share, IntPtr sa, uint disp, uint flags, IntPtr tmpl);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool WriteFile(SafeFileHandle h, IntPtr buf, uint n, out uint done, IntPtr ov);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool ReadFile(SafeFileHandle h, IntPtr buf, uint n, out uint done, IntPtr ov);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool SetFilePointerEx(SafeFileHandle h, long dist, out long pos, uint method);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool FlushFileBuffers(SafeFileHandle h);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern IntPtr VirtualAlloc(IntPtr addr, UIntPtr size, uint type, uint protect);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool VirtualFree(IntPtr addr, UIntPtr size, uint type);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool DeviceIoControl(SafeFileHandle h, uint code, IntPtr inBuf, uint inSize, IntPtr outBuf, uint outSize, out uint ret, IntPtr ov);

    public static void RunMediaHealthCheck(
        string devicePath,
        long sizeBytes,
        int regions,
        int chunkBytes,
        IProgress<StepProgress> progress,
        CancellationToken ct)
    {
        if (chunkBytes <= 0 || chunkBytes % 4096 != 0)
            throw new ArgumentException("chunkBytes must be a positive multiple of 4096");
        if (regions < 2) regions = 2;
        long maxOffset = sizeBytes - chunkBytes;
        if (maxOffset < 0)
            throw new ArgumentException("Target is smaller than one test chunk.");

        ulong nonce = BitConverter.ToUInt64(RandomNumberGenerator.GetBytes(8), 0);
        long alignedMax = (maxOffset / 4096) * 4096;
        long[] offsets = new long[regions];
        for (int i = 0; i < regions; i++)
        {
            long raw = (regions == 1) ? 0 : (long)((double)alignedMax * i / (regions - 1));
            offsets[i] = (raw / 4096) * 4096;
        }

        long planned = (long)regions * chunkBytes;
        using var engine = new MediaEngine(devicePath, writable: true, chunkBytes: chunkBytes, nonce: nonce);
        for (int i = 0; i < regions; i++)
        {
            ct.ThrowIfCancellationRequested();
            string err = engine.WriteChunk(i, offsets[i], chunkBytes);
            if (err != null) throw new IOException($"Media write test failed at region {i + 1}/{regions}: {err}");
            int pct = (int)((i + 1) * 50.0 / regions);
            progress?.Report(new StepProgress(pct, $"Write test {i + 1}/{regions}"));
        }
        if (!engine.Flush())
            throw new Win32Exception(Marshal.GetLastWin32Error(), "FlushFileBuffers failed during media test.");
        if (engine.BytesWritten != planned)
            throw new IOException($"Media test byte count mismatch: wrote {engine.BytesWritten}, expected {planned}.");

        for (int i = 0; i < regions; i++)
        {
            ct.ThrowIfCancellationRequested();
            string err = engine.VerifyChunk(i, offsets[i], chunkBytes);
            if (err != null) throw new IOException($"Media verify FAILED at region {i + 1}/{regions}: {err}");
            int pct = 50 + (int)((i + 1) * 50.0 / regions);
            progress?.Report(new StepProgress(pct, $"Verify test {i + 1}/{regions}"));
        }
        if (engine.BytesRead != planned)
            throw new IOException($"Media verify byte count mismatch: read {engine.BytesRead}, expected {planned}.");
    }

    public static FlashResult FlashAndVerifyStream(
        string sourcePath,
        string devicePath,
        long targetCapacityBytes,
        int chunkBytes,
        IProgress<StepProgress> progress,
        CancellationToken ct)
    {
        if (chunkBytes <= 0 || chunkBytes % 4096 != 0)
            throw new ArgumentException("chunkBytes must be a positive multiple of 4096");

        bool isXz = sourcePath.EndsWith(".xz", StringComparison.OrdinalIgnoreCase);
        long sourceFileSize = new FileInfo(sourcePath).Length;

        using var devHandle = CreateFileW(
            devicePath,
            GENERIC_READ | GENERIC_WRITE,
            FILE_SHARE_READ | FILE_SHARE_WRITE,
            IntPtr.Zero,
            OPEN_EXISTING,
            FILE_FLAG_NO_BUFFERING | FILE_FLAG_WRITE_THROUGH,
            IntPtr.Zero);
        if (devHandle.IsInvalid)
            throw new Win32Exception(Marshal.GetLastWin32Error(), $"Cannot open {devicePath}");

        bool isPhysicalDrive = devicePath.StartsWith(@"\\.\PhysicalDrive", StringComparison.OrdinalIgnoreCase);
        if (isPhysicalDrive)
        {
            // Clear existing partition layout so Windows does not auto-mount stale volumes mid-flash.
            DeviceIoControl(devHandle, FSCTL_ALLOW_EXTENDED_DASD_IO, IntPtr.Zero, 0, IntPtr.Zero, 0, out _, IntPtr.Zero);
            DeviceIoControl(devHandle, IOCTL_DISK_DELETE_DRIVE_LAYOUT, IntPtr.Zero, 0, IntPtr.Zero, 0, out _, IntPtr.Zero);
        }

        IntPtr nativeBuf = VirtualAlloc(IntPtr.Zero, (UIntPtr)(uint)chunkBytes, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
        if (nativeBuf == IntPtr.Zero)
            throw new Win32Exception(Marshal.GetLastWin32Error(), "VirtualAlloc failed");

        try
        {
            if (isPhysicalDrive)
            {
                // Wipe MBR + primary GPT header + partition array so Windows sees a blank disk
                // and does not auto-mount any stale/new volume while we write.
                int zeroLen = Math.Min(65536, chunkBytes);
                byte[] zeroBuf = new byte[zeroLen];
                Marshal.Copy(zeroBuf, 0, nativeBuf, zeroLen);
                if (SetFilePointerEx(devHandle, 0, out long zpos, 0) && zpos == 0)
                {
                    WriteFile(devHandle, nativeBuf, (uint)zeroLen, out _, IntPtr.Zero);
                    FlushFileBuffers(devHandle);
                }
                DeviceIoControl(devHandle, IOCTL_DISK_UPDATE_PROPERTIES, IntPtr.Zero, 0, IntPtr.Zero, 0, out _, IntPtr.Zero);
            }

            byte[] buf = new byte[chunkBytes];
            byte[] deferredChunk0 = null;
            var chunkHashes = new List<byte[]>();
            long totalWritten = 0;
            long lastReportMs = 0;
            using var srcHash = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
            var sw = System.Diagnostics.Stopwatch.StartNew();

            using (var rawFile = new FileStream(sourcePath, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20, FileOptions.SequentialScan))
            using (Stream inStream = isXz ? new XZStream(rawFile) : rawFile)
            {
                if (!SetFilePointerEx(devHandle, 0, out long pos, 0) || pos != 0)
                    throw new Win32Exception(Marshal.GetLastWin32Error(), "Seek to 0 failed.");

                while (true)
                {
                    ct.ThrowIfCancellationRequested();
                    int filled = 0;
                    while (filled < chunkBytes)
                    {
                        int n = inStream.Read(buf, filled, chunkBytes - filled);
                        if (n <= 0) break;
                        filled += n;
                    }
                    if (filled == 0) break;

                    // Pad tail to 4096-byte boundary for FILE_FLAG_NO_BUFFERING.
                    int writeLen = filled;
                    if (writeLen % 4096 != 0)
                    {
                        int padded = ((writeLen + 4095) / 4096) * 4096;
                        Array.Clear(buf, writeLen, padded - writeLen);
                        writeLen = padded;
                    }

                    if (totalWritten + writeLen > targetCapacityBytes)
                        throw new IOException($"Image exceeds target USB capacity ({targetCapacityBytes} bytes).");

                    srcHash.AppendData(buf, 0, writeLen);
                    chunkHashes.Add(SHA256.HashData(buf.AsSpan(0, writeLen)));

                    if (totalWritten == 0)
                    {
                        // Defer writing Chunk 0 (MBR/GPT header) until the very end so Windows
                        // never auto-mounts the newly written ESP/partitions mid-flash.
                        deferredChunk0 = new byte[writeLen];
                        Buffer.BlockCopy(buf, 0, deferredChunk0, 0, writeLen);
                        if (!SetFilePointerEx(devHandle, writeLen, out long skipPos, 0) || skipPos != writeLen)
                        {
                            int err = Marshal.GetLastWin32Error();
                            throw new Win32Exception(err, $"Seek past deferred chunk 0 failed: win32={err} ({new Win32Exception(err).Message}).");
                        }
                    }
                    else
                    {
                        Marshal.Copy(buf, 0, nativeBuf, writeLen);
                        if (!WriteFile(devHandle, nativeBuf, (uint)writeLen, out uint done, IntPtr.Zero) || done != (uint)writeLen)
                        {
                            int err = Marshal.GetLastWin32Error();
                            throw new Win32Exception(err, $"WriteFile failed at offset {totalWritten} (done={done}/{writeLen}): win32={err} ({new Win32Exception(err).Message}).");
                        }
                    }

                    totalWritten += writeLen;

                    long now = Environment.TickCount64;
                    if (now - lastReportMs >= ProgressThrottleMs)
                    {
                        lastReportMs = now;
                        double mbps = sw.Elapsed.TotalSeconds > 0.2 ? (totalWritten / (1024.0 * 1024.0)) / sw.Elapsed.TotalSeconds : 0;
                        int pct = 0;
                        if (sourceFileSize > 0)
                        {
                            double frac = Math.Min(1.0, (double)rawFile.Position / sourceFileSize);
                            pct = (int)(frac * 65.0);
                        }
                        progress?.Report(new StepProgress(pct, $"Writing {totalWritten / (1024.0 * 1024.0):F0} MiB", mbps));
                    }
                }
            }

            if (totalWritten <= 0)
                throw new IOException("No image bytes were written.");

            if (deferredChunk0 != null)
            {
                if (!SetFilePointerEx(devHandle, 0, out long c0pos, 0) || c0pos != 0)
                {
                    int err = Marshal.GetLastWin32Error();
                    throw new Win32Exception(err, $"Seek to 0 for deferred chunk 0 failed: win32={err} ({new Win32Exception(err).Message}).");
                }
                Marshal.Copy(deferredChunk0, 0, nativeBuf, deferredChunk0.Length);
                if (!WriteFile(devHandle, nativeBuf, (uint)deferredChunk0.Length, out uint c0done, IntPtr.Zero) || c0done != (uint)deferredChunk0.Length)
                {
                    int err = Marshal.GetLastWin32Error();
                    throw new Win32Exception(err, $"WriteFile failed for deferred chunk 0 (done={c0done}/{deferredChunk0.Length}): win32={err} ({new Win32Exception(err).Message}).");
                }
            }

            if (!FlushFileBuffers(devHandle))
                throw new Win32Exception(Marshal.GetLastWin32Error(), "FlushFileBuffers failed after write.");

            string srcSha = Convert.ToHexString(srcHash.GetHashAndReset()).ToLowerInvariant();

            // Cold unbuffered read-back verification over every written byte.
            if (!SetFilePointerEx(devHandle, 0, out long rpos, 0) || rpos != 0)
                throw new Win32Exception(Marshal.GetLastWin32Error(), "Seek to 0 failed for verify pass.");

            long totalRead = 0;
            long lastVerifyReportMs = 0;
            int chunkIdx = 0;
            int firstBadChunk = -1;
            long firstBadOffsetBytes = 0;
            int badChunkCount = 0;
            using var devHash = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
            var vsw = System.Diagnostics.Stopwatch.StartNew();

            while (totalRead < totalWritten)
            {
                ct.ThrowIfCancellationRequested();
                int toRead = (int)Math.Min(chunkBytes, totalWritten - totalRead);
                if (!ReadFile(devHandle, nativeBuf, (uint)toRead, out uint done, IntPtr.Zero) || done != (uint)toRead)
                    throw new Win32Exception(Marshal.GetLastWin32Error(), $"ReadFile verify failed at offset {totalRead} (done={done}/{toRead}).");

                Marshal.Copy(nativeBuf, buf, 0, toRead);
                devHash.AppendData(buf, 0, toRead);

                if (chunkIdx < chunkHashes.Count)
                {
                    byte[] gotChunk = SHA256.HashData(buf.AsSpan(0, toRead));
                    if (!gotChunk.AsSpan().SequenceEqual(chunkHashes[chunkIdx]))
                    {
                        if (firstBadChunk < 0)
                        {
                            firstBadChunk = chunkIdx;
                            firstBadOffsetBytes = totalRead;
                        }
                        badChunkCount++;
                    }
                }
                chunkIdx++;
                totalRead += toRead;

                long now = Environment.TickCount64;
                if (now - lastVerifyReportMs >= ProgressThrottleMs || totalRead >= totalWritten)
                {
                    lastVerifyReportMs = now;
                    double mbps = vsw.Elapsed.TotalSeconds > 0.2 ? (totalRead / (1024.0 * 1024.0)) / vsw.Elapsed.TotalSeconds : 0;
                    int pct = 65 + (int)(35.0 * totalRead / totalWritten);
                    progress?.Report(new StepProgress(pct, $"Verifying {totalRead / (1024.0 * 1024.0):F0} / {totalWritten / (1024.0 * 1024.0):F0} MiB", mbps));
                }
            }

            if (totalRead != totalWritten)
                throw new IOException($"Read-back byte count mismatch: {totalRead} != {totalWritten}.");

            string devSha = Convert.ToHexString(devHash.GetHashAndReset()).ToLowerInvariant();
            if (!string.Equals(srcSha, devSha, StringComparison.OrdinalIgnoreCase))
            {
                string detail = firstBadChunk >= 0
                    ? $" at offset {firstBadOffsetBytes / (1024 * 1024)} MiB ({badChunkCount}/{chunkHashes.Count} chunks mismatched)"
                    : "";
                throw new InvalidDataException($"USB verify FAILED{detail}! Image SHA-256={srcSha}, USB SHA-256={devSha}.");
            }

            if (isPhysicalDrive)
                DeviceIoControl(devHandle, IOCTL_DISK_UPDATE_PROPERTIES, IntPtr.Zero, 0, IntPtr.Zero, 0, out _, IntPtr.Zero);

            return new FlashResult(totalWritten, totalRead, devSha);
        }
        finally
        {
            VirtualFree(nativeBuf, UIntPtr.Zero, MEM_RELEASE);
        }
    }
}
