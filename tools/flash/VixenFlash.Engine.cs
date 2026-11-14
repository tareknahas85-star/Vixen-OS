// Vixen OS - image flasher engine: copies an image file to a path with raw,
// unbuffered, write-through I/O, and compares it back byte for byte.
// Like the media-test engine it knows nothing about disks or safety; the calling
// script builds the device path only after its safety gate has passed.

using System;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using Microsoft.Win32.SafeHandles;

namespace Vixen
{
    public sealed class ImageFlasher : IDisposable
    {
        const uint GENERIC_READ = 0x80000000, GENERIC_WRITE = 0x40000000;
        const uint FILE_SHARE_READ = 1, FILE_SHARE_WRITE = 2, OPEN_EXISTING = 3;
        const uint FILE_FLAG_NO_BUFFERING = 0x20000000, FILE_FLAG_WRITE_THROUGH = 0x80000000;
        const uint MEM_COMMIT = 0x1000, MEM_RESERVE = 0x2000, MEM_RELEASE = 0x8000, PAGE_READWRITE = 4;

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

        readonly SafeFileHandle device;
        readonly FileStream image;
        readonly IntPtr buffer;
        readonly byte[] fromImage;
        readonly byte[] fromDevice;
        readonly int chunkBytes;
        readonly IncrementalHash imageHash = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
        readonly IncrementalHash deviceHash = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);

        public long ImageBytes { get; private set; }
        public long BytesWritten { get; private set; }   // confirmed by the OS, per call
        public long BytesRead { get; private set; }

        public ImageFlasher(string imagePath, string devicePath, bool writable, int chunkBytes)
        {
            if (chunkBytes <= 0 || chunkBytes % 4096 != 0) throw new ArgumentException("chunkBytes must be a positive multiple of 4096");
            this.chunkBytes = chunkBytes;
            image = new FileStream(imagePath, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20, FileOptions.SequentialScan);
            ImageBytes = image.Length;
            if (ImageBytes == 0 || ImageBytes % 512 != 0) { image.Dispose(); throw new ArgumentException("image size must be a non-zero multiple of 512"); }
            uint access = writable ? (GENERIC_READ | GENERIC_WRITE) : GENERIC_READ;
            device = CreateFileW(devicePath, access, FILE_SHARE_READ | FILE_SHARE_WRITE, IntPtr.Zero, OPEN_EXISTING,
                                 FILE_FLAG_NO_BUFFERING | FILE_FLAG_WRITE_THROUGH, IntPtr.Zero);
            if (device.IsInvalid) { int e = Marshal.GetLastWin32Error(); image.Dispose(); throw new Win32Exception(e, "cannot open " + devicePath); }
            buffer = VirtualAlloc(IntPtr.Zero, (UIntPtr)(uint)chunkBytes, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
            if (buffer == IntPtr.Zero) { device.Dispose(); image.Dispose(); throw new Win32Exception(Marshal.GetLastWin32Error(), "VirtualAlloc failed"); }
            fromImage = new byte[chunkBytes];
            fromDevice = new byte[chunkBytes];
        }

        int LoadImageChunk(long offset)
        {
            int len = (int)Math.Min(chunkBytes, ImageBytes - offset);
            image.Position = offset;
            int got = 0;
            while (got < len) { int n = image.Read(fromImage, got, len - got); if (n <= 0) throw new IOException("image read ended early at " + (offset + got)); got += n; }
            return len;
        }

        /// <summary>Writes the image chunk that starts at offset. Returns null on success.</summary>
        public string WriteAt(long offset)
        {
            int len = LoadImageChunk(offset);
            Marshal.Copy(fromImage, 0, buffer, len);
            long pos;
            if (!SetFilePointerEx(device, offset, out pos, 0) || pos != offset) return "SEEK_FAILED win32=" + Marshal.GetLastWin32Error();
            uint done;
            bool ok = WriteFile(device, buffer, (uint)len, out done, IntPtr.Zero);
            BytesWritten += done;
            if (!ok) return "WRITE_FAILED win32=" + Marshal.GetLastWin32Error() + " done=" + done;
            if (done != (uint)len) return "SHORT_WRITE done=" + done + " wanted=" + len;
            return null;
        }

        /// <summary>Reads the same range back from the device and compares. Call in ascending order for the hashes.</summary>
        public string VerifyAt(long offset)
        {
            int len = LoadImageChunk(offset);
            long pos;
            if (!SetFilePointerEx(device, offset, out pos, 0) || pos != offset) return "SEEK_FAILED win32=" + Marshal.GetLastWin32Error();
            uint done;
            bool ok = ReadFile(device, buffer, (uint)len, out done, IntPtr.Zero);
            BytesRead += done;
            if (!ok) return "READ_FAILED win32=" + Marshal.GetLastWin32Error() + " done=" + done;
            if (done != (uint)len) return "SHORT_READ done=" + done + " wanted=" + len;
            Marshal.Copy(buffer, fromDevice, 0, len);
            imageHash.AppendData(fromImage, 0, len);
            deviceHash.AppendData(fromDevice, 0, len);
            if (fromDevice.AsSpan(0, len).SequenceEqual(fromImage.AsSpan(0, len))) return null;
            int first = 0; while (first < len && fromDevice[first] == fromImage[first]) first++;
            return "MISMATCH first_diff_at=" + (offset + first);
        }

        public bool Flush() { return FlushFileBuffers(device); }
        public string FinishImageSha256() { return Convert.ToHexString(imageHash.GetHashAndReset()).ToLowerInvariant(); }
        public string FinishDeviceSha256() { return Convert.ToHexString(deviceHash.GetHashAndReset()).ToLowerInvariant(); }

        public void Dispose()
        {
            if (buffer != IntPtr.Zero) VirtualFree(buffer, UIntPtr.Zero, MEM_RELEASE);
            device.Dispose(); image.Dispose(); imageHash.Dispose(); deviceHash.Dispose();
        }
    }
}
