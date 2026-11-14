// Vixen OS - media test engine.
// Raw, unbuffered, write-through I/O against a path (a physical drive or, for the
// self-test, a plain file). It knows nothing about disks or safety: the caller
// (Test-VixenMedia.ps1) is the only place that turns a disk number into a path,
// and it does that only after the safety gate has passed.
//
// Every chunk is filled with data that can be regenerated from (nonce, chunk index),
// so the verify pass needs no stored copy and can run in a later session, after the
// drive was unplugged (a truly cold read).

using System;
using System.Buffers.Binary;
using System.ComponentModel;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

namespace Vixen
{
    public sealed class MediaEngine : IDisposable
    {
        const uint GENERIC_READ = 0x80000000, GENERIC_WRITE = 0x40000000;
        const uint FILE_SHARE_READ = 1, FILE_SHARE_WRITE = 2, OPEN_EXISTING = 3;
        const uint FILE_FLAG_NO_BUFFERING = 0x20000000, FILE_FLAG_WRITE_THROUGH = 0x80000000;
        const uint MEM_COMMIT = 0x1000, MEM_RESERVE = 0x2000, MEM_RELEASE = 0x8000, PAGE_READWRITE = 4;
        const uint FSCTL_LOCK_VOLUME = 0x00090018, FSCTL_DISMOUNT_VOLUME = 0x00090020;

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

        static readonly byte[] Magic = { (byte)'V', (byte)'I', (byte)'X', (byte)'E', (byte)'N', (byte)'M', (byte)'T', (byte)'1' };

        readonly SafeFileHandle handle;
        readonly IntPtr buffer;          // page-aligned, required by FILE_FLAG_NO_BUFFERING
        readonly byte[] expect;
        readonly byte[] got;
        readonly int chunkBytes;
        readonly ulong nonce;

        // Bytes the OS confirmed, summed from the per-call counts. The caller compares
        // these with what it planned: a hash or a "success" alone proves nothing.
        public long BytesWritten { get; private set; }
        public long BytesRead { get; private set; }

        public MediaEngine(string path, bool writable, int chunkBytes, ulong nonce)
        {
            if (chunkBytes <= 0 || chunkBytes % 4096 != 0) throw new ArgumentException("chunkBytes must be a positive multiple of 4096");
            this.chunkBytes = chunkBytes;
            this.nonce = nonce;
            uint access = writable ? (GENERIC_READ | GENERIC_WRITE) : GENERIC_READ;
            handle = CreateFileW(path, access, FILE_SHARE_READ | FILE_SHARE_WRITE, IntPtr.Zero, OPEN_EXISTING,
                                 FILE_FLAG_NO_BUFFERING | FILE_FLAG_WRITE_THROUGH, IntPtr.Zero);
            if (handle.IsInvalid) throw new Win32Exception(Marshal.GetLastWin32Error(), "cannot open " + path);
            buffer = VirtualAlloc(IntPtr.Zero, (UIntPtr)(uint)chunkBytes, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
            if (buffer == IntPtr.Zero) { handle.Dispose(); throw new Win32Exception(Marshal.GetLastWin32Error(), "VirtualAlloc failed"); }
            expect = new byte[chunkBytes];
            got = new byte[chunkBytes];
        }

        void Fill(long index, int len)
        {
            ulong s = nonce ^ ((ulong)(index + 1) * 0x9E3779B97F4A7C15UL);
            if (s == 0) s = 0x243F6A8885A308D3UL;
            for (int i = 0; i + 8 <= len; i += 8)
            {
                s ^= s << 13; s ^= s >> 7; s ^= s << 17;
                BinaryPrimitives.WriteUInt64LittleEndian(expect.AsSpan(i, 8), s);
            }
            // Stamp: lets the verify pass tell "this is another chunk's data" (address
            // wrap, the counterfeit-capacity signature) apart from plain corruption.
            Buffer.BlockCopy(Magic, 0, expect, 0, 8);
            BinaryPrimitives.WriteUInt64LittleEndian(expect.AsSpan(8, 8), nonce);
            BinaryPrimitives.WriteInt64LittleEndian(expect.AsSpan(16, 8), index);
        }

        static void CheckLen(int len, int max)
        {
            if (len < 512 || len > max || len % 512 != 0) throw new ArgumentException("length must be a multiple of 512 within the chunk size");
        }

        /// <summary>Returns null on success, otherwise a short error description.</summary>
        public string WriteChunk(long index, long offset, int len)
        {
            CheckLen(len, chunkBytes);
            Fill(index, len);
            Marshal.Copy(expect, 0, buffer, len);
            long pos;
            if (!SetFilePointerEx(handle, offset, out pos, 0) || pos != offset) return "SEEK_FAILED win32=" + Marshal.GetLastWin32Error();
            uint done;
            if (!WriteFile(handle, buffer, (uint)len, out done, IntPtr.Zero))
            {
                BytesWritten += done;
                return "WRITE_FAILED win32=" + Marshal.GetLastWin32Error() + " done=" + done;
            }
            BytesWritten += done;
            if (done != (uint)len) return "SHORT_WRITE done=" + done + " wanted=" + len;
            return null;
        }

        /// <summary>Returns null when the chunk on the media equals what was written.</summary>
        public string VerifyChunk(long index, long offset, int len)
        {
            CheckLen(len, chunkBytes);
            Fill(index, len);
            long pos;
            if (!SetFilePointerEx(handle, offset, out pos, 0) || pos != offset) return "SEEK_FAILED win32=" + Marshal.GetLastWin32Error();
            uint done;
            if (!ReadFile(handle, buffer, (uint)len, out done, IntPtr.Zero))
            {
                BytesRead += done;
                return "READ_FAILED win32=" + Marshal.GetLastWin32Error() + " done=" + done;
            }
            BytesRead += done;
            if (done != (uint)len) return "SHORT_READ done=" + done + " wanted=" + len;
            Marshal.Copy(buffer, got, 0, len);
            if (got.AsSpan(0, len).SequenceEqual(expect.AsSpan(0, len))) return null;

            int first = -1; long diff = 0; bool zeros = true;
            for (int i = 0; i < len; i++)
            {
                if (got[i] != 0) zeros = false;
                if (got[i] != expect[i]) { if (first < 0) first = i; diff++; }
            }
            if (zeros) return "ZEROS (nothing stored)";
            if (got.AsSpan(0, 8).SequenceEqual(Magic) && BinaryPrimitives.ReadUInt64LittleEndian(got.AsSpan(8, 8)) == nonce)
            {
                long stored = BinaryPrimitives.ReadInt64LittleEndian(got.AsSpan(16, 8));
                if (stored != index) return "ADDRESS_WRAP holds_chunk=" + stored;
            }
            return "CORRUPT first_diff=" + first + " diff_bytes=" + diff;
        }

        public bool Flush() { return FlushFileBuffers(handle); }

        /// <summary>Locks and dismounts a volume (\\?\Volume{guid}). Keep the handle open while writing.</summary>
        /// With force=true a failed lock is ignored and the volume is dismounted anyway,
        /// which invalidates whatever other programs had open on it.
        public static SafeFileHandle LockAndDismount(string volumePath, bool force)
        {
            SafeFileHandle vh = CreateFileW(volumePath, GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE,
                                            IntPtr.Zero, OPEN_EXISTING, 0, IntPtr.Zero);
            if (vh.IsInvalid) throw new Win32Exception(Marshal.GetLastWin32Error(), "cannot open volume " + volumePath);
            uint ret;
            if (!DeviceIoControl(vh, FSCTL_LOCK_VOLUME, IntPtr.Zero, 0, IntPtr.Zero, 0, out ret, IntPtr.Zero) && !force)
            {
                int e = Marshal.GetLastWin32Error(); vh.Dispose();
                throw new Win32Exception(e, "cannot lock volume " + volumePath + " (a program is using it)");
            }
            if (!DeviceIoControl(vh, FSCTL_DISMOUNT_VOLUME, IntPtr.Zero, 0, IntPtr.Zero, 0, out ret, IntPtr.Zero))
            {
                int e = Marshal.GetLastWin32Error(); vh.Dispose();
                throw new Win32Exception(e, "cannot dismount volume " + volumePath);
            }
            return vh;
        }

        public void Dispose()
        {
            if (buffer != IntPtr.Zero) VirtualFree(buffer, UIntPtr.Zero, MEM_RELEASE);
            handle.Dispose();
        }
    }
}
