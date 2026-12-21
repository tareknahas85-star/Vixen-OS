using System;
using System.Collections.Generic;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

namespace VixenInstaller.Core;

public sealed record ReleaseInfo(
    string TagName,
    string Name,
    string ImageFileName,
    string ImageDownloadUrl,
    long ImageSizeBytes,
    string ChecksumsDownloadUrl);

public sealed record DownloadProgress(long BytesDone, long TotalBytes, double MBps);

public static class ReleaseClient
{
    public const string DefaultReleasesApiUrl = "https://api.github.com/repos/tareknahas85-star/Vixen-OS/releases";
    private const int ParallelStreams = 6;
    private const long MinParallelBytes = 8L * 1024 * 1024;
    private const long ProgressThrottleMs = 100;
    private static readonly Regex Sha256Regex = new("^[0-9a-fA-F]{64}$", RegexOptions.Compiled);

    public static string GetCachePath(string fileName)
    {
        string safeName = Path.GetFileName(fileName);
        return Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "VixenOS",
            "cache",
            safeName);
    }

    public static HttpClient CreateFastHttpClient() =>
        new(new SocketsHttpHandler
        {
            MaxConnectionsPerServer = 8,
            PooledConnectionLifetime = TimeSpan.FromMinutes(10),
            AutomaticDecompression = DecompressionMethods.None
        })
        {
            Timeout = TimeSpan.FromMinutes(30)
        };

    public static async Task<bool> VerifyExistingFileAsync(string path, string expectedSha256, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(path) || !File.Exists(path) || string.IsNullOrWhiteSpace(expectedSha256) || !Sha256Regex.IsMatch(expectedSha256))
            return false;

        try
        {
            using var hasher = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
            var buf = new byte[1024 * 1024];
            await using var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20, FileOptions.Asynchronous | FileOptions.SequentialScan);
            int n;
            while ((n = await fs.ReadAsync(buf.AsMemory(0, buf.Length), ct)) > 0)
                hasher.AppendData(buf, 0, n);
            string actual = Convert.ToHexString(hasher.GetHashAndReset()).ToLowerInvariant();
            return string.Equals(actual, expectedSha256, StringComparison.OrdinalIgnoreCase);
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch
        {
            return false;
        }
    }

    public static Dictionary<string, string> ParseSha256Sums(string text)
    {
        var map = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        if (string.IsNullOrWhiteSpace(text))
            return map;

        foreach (var raw in text.Split('\n'))
        {
            var line = raw.Trim();
            if (string.IsNullOrEmpty(line)) continue;
            var parts = line.Split((char[])null, 2, StringSplitOptions.RemoveEmptyEntries);
            if (parts.Length != 2)
                throw new FormatException($"Malformed SHA256SUMS line: {line}");
            var hash = parts[0].ToLowerInvariant();
            if (!Sha256Regex.IsMatch(hash))
                throw new FormatException($"Invalid SHA-256 digest: {parts[0]}");
            var fname = Path.GetFileName(parts[1].Trim().TrimStart('*'));
            map[fname] = hash;
        }
        return map;
    }

    public static ReleaseInfo SelectBestRelease(string releasesJson)
    {
        using var doc = JsonDocument.Parse(releasesJson);
        if (doc.RootElement.ValueKind != JsonValueKind.Array)
            throw new InvalidOperationException("GitHub releases API returned unexpected payload.");

        ReleaseInfo fallback = null;
        foreach (var rel in doc.RootElement.EnumerateArray())
        {
            bool draft = rel.TryGetProperty("draft", out var dEl) && dEl.GetBoolean();
            if (draft) continue;

            string tag = rel.TryGetProperty("tag_name", out var tEl) ? tEl.GetString() ?? "" : "";
            string name = rel.TryGetProperty("name", out var nEl) ? nEl.GetString() ?? tag : tag;

            if (!rel.TryGetProperty("assets", out var assets) || assets.ValueKind != JsonValueKind.Array)
                continue;

            string imgName = null, imgUrl = null, sumsUrl = null;
            long imgSize = 0;

            foreach (var asset in assets.EnumerateArray())
            {
                string aname = asset.TryGetProperty("name", out var ae) ? ae.GetString() ?? "" : "";
                string aurl = asset.TryGetProperty("browser_download_url", out var ue) ? ue.GetString() ?? "" : "";
                long asize = asset.TryGetProperty("size", out var se) ? se.GetInt64() : 0;

                if (aname.EndsWith(".img.xz", StringComparison.OrdinalIgnoreCase))
                {
                    imgName = aname;
                    imgUrl = aurl;
                    imgSize = asize;
                }
                else if (string.Equals(aname, "SHA256SUMS", StringComparison.OrdinalIgnoreCase))
                {
                    sumsUrl = aurl;
                }
            }

            if (imgUrl == null || sumsUrl == null) continue;
            var info = new ReleaseInfo(tag, name, imgName, imgUrl, imgSize, sumsUrl);
            if (tag.StartsWith("v2", StringComparison.OrdinalIgnoreCase))
                return info;
            fallback ??= info;
        }

        if (fallback != null) return fallback;
        throw new InvalidOperationException("No downloadable Vixen OS release (.img.xz + SHA256SUMS) found on GitHub.");
    }

    public static async Task<ReleaseInfo> FetchLatestReleaseAsync(HttpClient client, CancellationToken ct)
    {
        using var req = new HttpRequestMessage(HttpMethod.Get, DefaultReleasesApiUrl);
        req.Headers.UserAgent.ParseAdd("Vixen-OS-Installer/2.0");
        req.Headers.Accept.ParseAdd("application/vnd.github+json");
        using var resp = await client.SendAsync(req, ct);
        resp.EnsureSuccessStatusCode();
        string json = await resp.Content.ReadAsStringAsync(ct);
        return SelectBestRelease(json);
    }

    public static async Task<Dictionary<string, string>> FetchChecksumsAsync(HttpClient client, string sumsUrl, CancellationToken ct)
    {
        using var req = new HttpRequestMessage(HttpMethod.Get, sumsUrl);
        req.Headers.UserAgent.ParseAdd("Vixen-OS-Installer/2.0");
        using var resp = await client.SendAsync(req, ct);
        resp.EnsureSuccessStatusCode();
        string text = await resp.Content.ReadAsStringAsync(ct);
        return ParseSha256Sums(text);
    }

    public static async Task DownloadWithVerifyAsync(
        HttpClient client,
        string url,
        string destPath,
        string expectedSha256,
        IProgress<DownloadProgress> progress,
        CancellationToken ct)
    {
        if (!url.StartsWith("https://", StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException("Refusing non-HTTPS download URL.");
        if (!Sha256Regex.IsMatch(expectedSha256))
            throw new ArgumentException("Invalid expected SHA-256 digest.", nameof(expectedSha256));

        if (await VerifyExistingFileAsync(destPath, expectedSha256, ct))
        {
            long cachedLen = new FileInfo(destPath).Length;
            progress?.Report(new DownloadProgress(cachedLen, cachedLen, 0));
            return;
        }

        Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(destPath)) ?? ".");
        string partPath = destPath + ".part";

        try
        {
            string resolvedUrl = url;
            bool supportsRanges = false;
            long total = 0;

            using (var probeReq = new HttpRequestMessage(HttpMethod.Get, url))
            {
                probeReq.Headers.UserAgent.ParseAdd("Vixen-OS-Installer/2.0");
                probeReq.Headers.Range = new RangeHeaderValue(0, 0);
                using var probeResp = await client.SendAsync(probeReq, HttpCompletionOption.ResponseHeadersRead, ct);
                if (probeResp.IsSuccessStatusCode)
                {
                    resolvedUrl = probeResp.RequestMessage?.RequestUri?.AbsoluteUri ?? url;
                    if (probeResp.StatusCode == HttpStatusCode.PartialContent && probeResp.Content.Headers.ContentRange?.Length is > 0)
                    {
                        supportsRanges = true;
                        total = probeResp.Content.Headers.ContentRange.Length.Value;
                    }
                    else
                    {
                        total = probeResp.Content.Headers.ContentLength ?? 0;
                    }
                }
            }

            if (supportsRanges && total >= MinParallelBytes && resolvedUrl.StartsWith("https://", StringComparison.OrdinalIgnoreCase))
            {
                await DownloadParallelRangesAsync(client, resolvedUrl, partPath, total, progress, ct);
                bool ok = await VerifyExistingFileAsync(partPath, expectedSha256, ct);
                if (!ok)
                    throw new InvalidDataException($"SHA-256 mismatch on downloaded image (expected {expectedSha256}).");
            }
            else
            {
                long done = await DownloadSingleStreamAsync(client, resolvedUrl, partPath, expectedSha256, total, progress, ct);
                if (done <= 0)
                    throw new IOException("Downloaded file is empty.");
            }

            File.Move(partPath, destPath, overwrite: true);
        }
        catch
        {
            try { if (File.Exists(partPath)) File.Delete(partPath); } catch { }
            throw;
        }
    }

    private static async Task DownloadParallelRangesAsync(
        HttpClient client,
        string url,
        string partPath,
        long total,
        IProgress<DownloadProgress> progress,
        CancellationToken ct)
    {
        using (var fs = new FileStream(partPath, FileMode.Create, FileAccess.Write, FileShare.None))
            fs.SetLength(total);

        long done = 0;
        long lastReportMs = 0;
        var sw = System.Diagnostics.Stopwatch.StartNew();
        long chunkSize = (total + ParallelStreams - 1) / ParallelStreams;

        using (var handle = File.OpenHandle(partPath, FileMode.Open, FileAccess.Write, FileShare.ReadWrite, FileOptions.Asynchronous))
        {
            var tasks = new Task[ParallelStreams];
            for (int i = 0; i < ParallelStreams; i++)
            {
                long start = i * chunkSize;
                long end = Math.Min(total - 1, start + chunkSize - 1);
                if (start > end)
                {
                    tasks[i] = Task.CompletedTask;
                    continue;
                }

                tasks[i] = Task.Run(async () =>
                {
                    using var req = new HttpRequestMessage(HttpMethod.Get, url);
                    req.Headers.UserAgent.ParseAdd("Vixen-OS-Installer/2.0");
                    req.Headers.Range = new RangeHeaderValue(start, end);
                    using var resp = await client.SendAsync(req, HttpCompletionOption.ResponseHeadersRead, ct);
                    resp.EnsureSuccessStatusCode();
                    if (resp.StatusCode != HttpStatusCode.PartialContent)
                        throw new IOException($"Server ignored HTTP Range request (status {(int)resp.StatusCode}).");

                    await using var net = await resp.Content.ReadAsStreamAsync(ct);
                    var buf = new byte[512 * 1024];
                    long writePos = start;
                    long remaining = end - start + 1;
                    while (remaining > 0)
                    {
                        int toRead = (int)Math.Min(buf.Length, remaining);
                        int n = await net.ReadAsync(buf.AsMemory(0, toRead), ct);
                        if (n <= 0)
                            throw new EndOfStreamException($"Premature EOF in range {start}-{end} at offset {writePos}.");

                        await RandomAccess.WriteAsync(handle, buf.AsMemory(0, n), writePos, ct);
                        writePos += n;
                        remaining -= n;
                        long curDone = Interlocked.Add(ref done, n);

                        long now = Environment.TickCount64;
                        long prev = Interlocked.Read(ref lastReportMs);
                        if (now - prev >= ProgressThrottleMs || curDone >= total)
                        {
                            if (Interlocked.CompareExchange(ref lastReportMs, now, prev) == prev || curDone >= total)
                            {
                                double mbps = sw.Elapsed.TotalSeconds > 0.2 ? (curDone / (1024.0 * 1024.0)) / sw.Elapsed.TotalSeconds : 0;
                                progress?.Report(new DownloadProgress(curDone, total, mbps));
                            }
                        }
                    }
                }, ct);
            }

            await Task.WhenAll(tasks);
        }

        double finalMbps = sw.Elapsed.TotalSeconds > 0.2 ? (total / (1024.0 * 1024.0)) / sw.Elapsed.TotalSeconds : 0;
        progress?.Report(new DownloadProgress(total, total, finalMbps));
    }

    private static async Task<long> DownloadSingleStreamAsync(
        HttpClient client,
        string url,
        string partPath,
        string expectedSha256,
        long knownTotal,
        IProgress<DownloadProgress> progress,
        CancellationToken ct)
    {
        using var req = new HttpRequestMessage(HttpMethod.Get, url);
        req.Headers.UserAgent.ParseAdd("Vixen-OS-Installer/2.0");
        using var resp = await client.SendAsync(req, HttpCompletionOption.ResponseHeadersRead, ct);
        resp.EnsureSuccessStatusCode();

        long total = resp.Content.Headers.ContentLength ?? knownTotal;
        long done = 0;
        long lastReportMs = 0;
        var sw = System.Diagnostics.Stopwatch.StartNew();
        using var hasher = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);

        await using (var net = await resp.Content.ReadAsStreamAsync(ct))
        await using (var file = new FileStream(partPath, FileMode.Create, FileAccess.Write, FileShare.None, 1 << 20, useAsync: true))
        {
            var buf = new byte[1024 * 1024];
            int n;
            while ((n = await net.ReadAsync(buf.AsMemory(0, buf.Length), ct)) > 0)
            {
                await file.WriteAsync(buf.AsMemory(0, n), ct);
                hasher.AppendData(buf, 0, n);
                done += n;

                long now = Environment.TickCount64;
                if (now - lastReportMs >= ProgressThrottleMs || (total > 0 && done >= total))
                {
                    lastReportMs = now;
                    double mbps = sw.Elapsed.TotalSeconds > 0.2 ? (done / (1024.0 * 1024.0)) / sw.Elapsed.TotalSeconds : 0;
                    progress?.Report(new DownloadProgress(done, total, mbps));
                }
            }
        }

        string actual = Convert.ToHexString(hasher.GetHashAndReset()).ToLowerInvariant();
        if (!string.Equals(actual, expectedSha256, StringComparison.OrdinalIgnoreCase))
            throw new InvalidDataException($"SHA-256 mismatch! Expected {expectedSha256}, got {actual}.");
        return done;
    }
}
