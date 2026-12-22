using System;
using System.IO;
using System.Security.Cryptography;
using System.Threading;
using VixenInstaller.Core;
using Xunit;

namespace VixenInstaller.Tests;

public class DiskSafetyTests
{
    private static UsbDriveInfo ValidUsb() => new(1, "SanDisk Extreme", 31_666_995_200L, DiskSafety.UsbBusType, false, false, "E:");

    [Fact]
    public void RejectsDiskZero()
    {
        var d = ValidUsb() with { DiskNumber = 0 };
        var (ok, _) = DiskSafety.ValidateSafetyGate(d, 0, d.SizeBytes);
        Assert.False(ok);
    }

    [Fact]
    public void RejectsNonUsbBus()
    {
        var d = ValidUsb() with { BusType = 17 }; // NVMe
        var (ok, _) = DiskSafety.ValidateSafetyGate(d, d.DiskNumber, d.SizeBytes);
        Assert.False(ok);
    }

    [Fact]
    public void RejectsBootOrSystemDisk()
    {
        var boot = ValidUsb() with { IsBoot = true };
        Assert.False(DiskSafety.ValidateSafetyGate(boot, boot.DiskNumber, boot.SizeBytes).Ok);

        var sys = ValidUsb() with { IsSystem = true };
        Assert.False(DiskSafety.ValidateSafetyGate(sys, sys.DiskNumber, sys.SizeBytes).Ok);
    }

    [Fact]
    public void RejectsMismatchedSizeOrSmallDrive()
    {
        var d = ValidUsb();
        Assert.False(DiskSafety.ValidateSafetyGate(d, d.DiskNumber, d.SizeBytes + 512).Ok);

        var small = ValidUsb() with { SizeBytes = 8_000_000_000L };
        Assert.False(DiskSafety.ValidateSafetyGate(small, small.DiskNumber, small.SizeBytes).Ok);
    }

    [Fact]
    public void AcceptsValidUsbDrive()
    {
        var d = ValidUsb();
        var (ok, err) = DiskSafety.ValidateSafetyGate(d, 1, 31_666_995_200L);
        Assert.True(ok, err);
    }

    [Fact]
    public void AcceptsSdMmcAndRemovablePcieCardReader()
    {
        var sd = ValidUsb() with { BusType = DiskSafety.SdBusType, FriendlyName = "SD Card" };
        Assert.True(DiskSafety.ValidateSafetyGate(sd, 1, sd.SizeBytes).Ok);

        var mmc = ValidUsb() with { BusType = DiskSafety.MmcBusType, FriendlyName = "MMC Card" };
        Assert.True(DiskSafety.ValidateSafetyGate(mmc, 1, mmc.SizeBytes).Ok);

        var pcieReader = ValidUsb() with
        {
            BusType = DiskSafety.ScsiBusType,
            IsRemovableMedia = true,
            FriendlyName = "SDHC Card (Realtek PCIE CardReader)"
        };
        Assert.True(DiskSafety.ValidateSafetyGate(pcieReader, 1, pcieReader.SizeBytes).Ok);
    }

    [Fact]
    public void RejectsFixedScsiDisk()
    {
        var fixedScsi = ValidUsb() with
        {
            BusType = DiskSafety.ScsiBusType,
            IsRemovableMedia = false,
            FriendlyName = "Internal SCSI Disk"
        };
        Assert.False(DiskSafety.ValidateSafetyGate(fixedScsi, 1, fixedScsi.SizeBytes).Ok);
    }
}

public class ReleaseClientTests
{
    [Fact]
    public void ParsesSha256SumsAndRejectsBadDigest()
    {
        string h1 = new('a', 64);
        string h2 = new('b', 64);
        var map = ReleaseClient.ParseSha256Sums($"{h1}  vixen-os.img.xz\n{h2} *Vixen-Installer.exe\n");
        Assert.Equal(h1, map["vixen-os.img.xz"]);
        Assert.Equal(h2, map["Vixen-Installer.exe"]);
        Assert.Throws<FormatException>(() => ReleaseClient.ParseSha256Sums("not-a-hash  file.img.xz"));
    }

    [Fact]
    public void PrefersV2ReleaseWithImageAndChecksums()
    {
        string json = """
        [
          {
            "tag_name": "v2.0.0-alpha1",
            "name": "Vixen OS 2.0",
            "draft": false,
            "prerelease": true,
            "assets": [
              {"name": "vixen-os-2.0.0-alpha1-full.img.xz", "size": 1000, "browser_download_url": "https://example.test/v2.img.xz"},
              {"name": "SHA256SUMS", "size": 100, "browser_download_url": "https://example.test/SHA256SUMS"}
            ]
          },
          {
            "tag_name": "v0.1.0-rc1",
            "name": "Vixen OS 0.1",
            "draft": false,
            "prerelease": true,
            "assets": [
              {"name": "Vixen-OS-0.1.0-rc1.img.xz", "size": 900, "browser_download_url": "https://example.test/v1.img.xz"},
              {"name": "SHA256SUMS", "size": 100, "browser_download_url": "https://example.test/v1-sums"}
            ]
          }
        ]
        """;
        var rel = ReleaseClient.SelectBestRelease(json);
        Assert.Equal("v2.0.0-alpha1", rel.TagName);
        Assert.Equal("vixen-os-2.0.0-alpha1-full.img.xz", rel.ImageFileName);
    }

    [Fact]
    public async System.Threading.Tasks.Task VerifyExistingFileAsyncDetectsMatchAndMismatch()
    {
        string tmp = Path.Combine(Path.GetTempPath(), $"vixen-cache-{Guid.NewGuid():N}.bin");
        try
        {
            Assert.False(await ReleaseClient.VerifyExistingFileAsync(tmp, new string('a', 64), CancellationToken.None));
            byte[] data = RandomNumberGenerator.GetBytes(128 * 1024);
            await File.WriteAllBytesAsync(tmp, data);
            string good = Convert.ToHexString(SHA256.HashData(data)).ToLowerInvariant();
            string bad = good[0] == 'a' ? "b" + good[1..] : "a" + good[1..];

            Assert.True(await ReleaseClient.VerifyExistingFileAsync(tmp, good, CancellationToken.None));
            Assert.False(await ReleaseClient.VerifyExistingFileAsync(tmp, bad, CancellationToken.None));
            Assert.EndsWith("test.img.xz", ReleaseClient.GetCachePath("test.img.xz"));
        }
        finally
        {
            if (File.Exists(tmp)) File.Delete(tmp);
        }
    }

    [Fact]
    public void ResumeStateRoundTripsAndRejectsMismatch()
    {
        string part = Path.Combine(Path.GetTempPath(), $"vixen-part-{Guid.NewGuid():N}.part");
        string statePath = ReleaseClient.GetResumeStatePath(part);
        try
        {
            using (var fs = new FileStream(part, FileMode.Create, FileAccess.Write))
                fs.SetLength(64);
            string sha = new('c', 64);
            var st = new ResumeState { Sha256 = sha, TotalBytes = 64, ChunkSize = 16, CompletedChunks = new() { 0, 2 } };
            ReleaseClient.SaveResumeStateAtomic(statePath, st);

            var loaded = ReleaseClient.LoadResumeState(statePath, part, sha, 64, 16);
            Assert.NotNull(loaded);
            Assert.Equal(new[] { 0, 2 }, loaded.CompletedChunks);

            Assert.Null(ReleaseClient.LoadResumeState(statePath, part, new string('d', 64), 64, 16));
            Assert.Null(ReleaseClient.LoadResumeState(statePath, part, sha, 128, 16));
        }
        finally
        {
            if (File.Exists(part)) File.Delete(part);
            if (File.Exists(statePath)) File.Delete(statePath);
        }
    }
}

public class StreamFlasherTests
{
    [Fact]
    public void MediaHealthCheckPassesOnCleanTempFile()
    {
        string tmp = Path.Combine(Path.GetTempPath(), $"vixen-mt-{Guid.NewGuid():N}.bin");
        try
        {
            long size = 4 * 1024 * 1024;
            using (var fs = new FileStream(tmp, FileMode.Create, FileAccess.Write))
                fs.SetLength(size);

            StreamFlasher.RunMediaHealthCheck(tmp, size, regions: 4, chunkBytes: 256 * 1024, progress: null, CancellationToken.None);
        }
        finally
        {
            if (File.Exists(tmp)) File.Delete(tmp);
        }
    }

    [Fact]
    public void FlashAndVerifyRawImageMatchesSha256()
    {
        string src = Path.Combine(Path.GetTempPath(), $"vixen-src-{Guid.NewGuid():N}.img");
        string dst = Path.Combine(Path.GetTempPath(), $"vixen-dst-{Guid.NewGuid():N}.bin");
        try
        {
            byte[] payload = RandomNumberGenerator.GetBytes(512 * 1024);
            File.WriteAllBytes(src, payload);
            string expectedSha = Convert.ToHexString(SHA256.HashData(payload)).ToLowerInvariant();

            using (var fs = new FileStream(dst, FileMode.Create, FileAccess.Write))
                fs.SetLength(1024 * 1024);

            var res = StreamFlasher.FlashAndVerifyStream(src, dst, 1024 * 1024, 256 * 1024, progress: null, CancellationToken.None);
            Assert.Equal(payload.Length, res.BytesWritten);
            Assert.Equal(payload.Length, res.BytesRead);
            Assert.Equal(expectedSha, res.Sha256);
        }
        finally
        {
            if (File.Exists(src)) File.Delete(src);
            if (File.Exists(dst)) File.Delete(dst);
        }
    }

    [Fact]
    public void FlashAndVerifySingleChunkImageMatchesSha256()
    {
        string src = Path.Combine(Path.GetTempPath(), $"vixen-src1-{Guid.NewGuid():N}.img");
        string dst = Path.Combine(Path.GetTempPath(), $"vixen-dst1-{Guid.NewGuid():N}.bin");
        try
        {
            byte[] payload = RandomNumberGenerator.GetBytes(128 * 1024);
            File.WriteAllBytes(src, payload);
            string expectedSha = Convert.ToHexString(SHA256.HashData(payload)).ToLowerInvariant();

            using (var fs = new FileStream(dst, FileMode.Create, FileAccess.Write))
                fs.SetLength(512 * 1024);

            var res = StreamFlasher.FlashAndVerifyStream(src, dst, 512 * 1024, 256 * 1024, progress: null, CancellationToken.None);
            Assert.Equal(payload.Length, res.BytesWritten);
            Assert.Equal(payload.Length, res.BytesRead);
            Assert.Equal(expectedSha, res.Sha256);
        }
        finally
        {
            if (File.Exists(src)) File.Delete(src);
            if (File.Exists(dst)) File.Delete(dst);
        }
    }
}
