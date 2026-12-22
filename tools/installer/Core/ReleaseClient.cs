using System;
using System.Collections.Concurrent;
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

public sealed class ResumeState
{
    public string Sha256 { get; set; } = "";
    public long TotalBytes { get; set; }
    public long ChunkSize { get; set; }
    public List<int> CompletedChunks { get; set; } = new();
}

public static class ReleaseClient
{
    public const string DefaultReleasesApiUrl = "https://api.github.com/repos/tareknahas85-star/Vixen-OS/releases";
    private const int ParallelWorkers = 4;
    private const long ChunkSizeBytes = 16L * 1024 * 1024;
    private const int MaxChunkRetries = 12;
    private const int MaxSingleStreamRetries = 5;
    private const long ProgressThrottleMs = 100;
    private static readonly TimeSpan HeaderTimeout = TimeSpan.FromSeconds(30);
    private static readonly TimeSpan ReadIdleTimeout = TimeSpan.FromSeconds(25);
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

    public static string GetResumeStatePath(string destPath) => destPath + ".resume.json";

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

    public static ResumeState LoadResumeState(string statePath, string partPath, string expectedSha256, long totalBytes, long chunkSize)
    {
        if (!File.Exists(statePath) || !File.Exists(partPath))
            return null;

        try
        {
            if (new FileInfo(partPath).Length != totalBytes)
                return null;
            var state = JsonSerializer.Deserialize<ResumeState>(File.ReadAllText(statePath));
            if (state == null)
                return null;
            if (!string.Equals(state.Sha256, expectedSha256, StringComparison.OrdinalIgnoreCase)
                || state.TotalBytes != totalBytes
                || state.ChunkSize != chunkSize
                || state.CompletedChunks == null)
                return null;
            return state;
        }
        catch
        {
            return null;
        }
    }

    public static void SaveResumeStateAtomic(string statePath, ResumeState state)
    {
        string tmp = statePath + ".tmp";
        string json = JsonSerializer.Serialize(state);
        File.WriteAllText(tmp, json);
        File.Move(tmp, statePath, overwrite: true);
    }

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

    private static async Task<(string ResolvedUrl, bool SupportsRanges, long Total)> ProbeDownloadAsync(
        HttpClient client,
        string url,
        CancellationToken ct)
    {
        using var probeReq = new HttpRequestMessage(HttpMethod.Get, url);
        probeReq.Headers.UserAgent.ParseAdd("Vixen-OS-Installer/2.0");
        probeReq.Headers.Range = new RangeHeaderValue(0, 0);
        using var hdrCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
        hdrCts.CancelAfter(HeaderTimeout);
        using var probeResp = await client.SendAsync(probeReq, HttpCompletionOption.ResponseHeadersRead, hdrCts.Token);
        if (!probeResp.IsSuccessStatusCode)
            return (url, false, 0);

        string resolvedUrl = probeResp.RequestMessage?.RequestUri?.AbsoluteUri ?? url;
        if (probeResp.StatusCode == HttpStatusCode.PartialContent && probeResp.Content.Headers.ContentRange?.Length is > 0)
            return (resolvedUrl, true, probeResp.Content.Headers.ContentRange.Length.Value);

        return (resolvedUrl, false, probeResp.Content.Headers.ContentLength ?? 0);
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
        string statePath = GetResumeStatePath(destPath);

        var (resolvedUrl, supportsRanges, total) = await ProbeDownloadAsync(client, url, ct);

        if (supportsRanges && total >= ChunkSizeBytes && resolvedUrl.StartsWith("https://", StringComparison.OrdinalIgnoreCase))
        {
            await DownloadResumableChunksAsync(client, url, resolvedUrl, partPath, statePath, expectedSha256, total, progress, ct);
            bool ok = await VerifyExistingFileAsync(partPath, expectedSha256, ct);
            if (!ok)
            {
                TryDelete(partPath);
                TryDelete(statePath);
                throw new InvalidDataException($"SHA-256 mismatch on downloaded image (expected {expectedSha256}).");
            }
            File.Move(partPath, destPath, overwrite: true);
            TryDelete(statePath);
        }
        else
        {
            try
            {
                long done = await DownloadSingleStreamWithRetryAsync(client, url, partPath, expectedSha256, total, progress, ct);
                if (done <= 0)
                    throw new IOException("Downloaded file is empty.");
                File.Move(partPath, destPath, overwrite: true);
                TryDelete(statePath);
            }
            catch (InvalidDataException)
            {
                TryDelete(partPath);
                TryDelete(statePath);
                throw;
            }
        }
    }

    private static async Task DownloadResumableChunksAsync(
        HttpClient client,
        string originalUrl,
        string initialResolvedUrl,
        string partPath,
        string statePath,
        string expectedSha256,
        long total,
        IProgress<DownloadProgress> progress,
        CancellationToken ct)
    {
        int totalChunks = (int)((total + ChunkSizeBytes - 1) / ChunkSizeBytes);
        var state = LoadResumeState(statePath, partPath, expectedSha256, total, ChunkSizeBytes);
        var completed = new HashSet<int>();

        if (state != null)
        {
            foreach (int idx in state.CompletedChunks)
            {
                if (idx >= 0 && idx < totalChunks)
                    completed.Add(idx);
            }
        }
        else
        {
            using (var fs = new FileStream(partPath, FileMode.Create, FileAccess.Write, FileShare.None))
                fs.SetLength(total);
            state = new ResumeState
            {
                Sha256 = expectedSha256.ToLowerInvariant(),
                TotalBytes = total,
                ChunkSize = ChunkSizeBytes,
                CompletedChunks = new List<int>()
            };
            SaveResumeStateAtomic(statePath, state);
        }

        long alreadyDone = 0;
        var queue = new ConcurrentQueue<int>();
        for (int idx = 0; idx < totalChunks; idx++)
        {
            if (completed.Contains(idx))
            {
                long s = idx * ChunkSizeBytes;
                long e = Math.Min(total - 1, s + ChunkSizeBytes - 1);
                alreadyDone += (e - s + 1);
            }
            else
            {
                queue.Enqueue(idx);
            }
        }

        long totalDone = alreadyDone;
        long sessionBytes = 0;
        long lastReportMs = 0;
        var sw = System.Diagnostics.Stopwatch.StartNew();
        var stateLock = new object();
        var urlRefreshLock = new SemaphoreSlim(1, 1);
        string currentResolvedUrl = initialResolvedUrl;

        void ReportProgress(bool force = false)
        {
            long now = Environment.TickCount64;
            long prev = Interlocked.Read(ref lastReportMs);
            if (!force && now - prev < ProgressThrottleMs)
                return;
            if (force || Interlocked.CompareExchange(ref lastReportMs, now, prev) == prev)
            {
                long curTotal = Interlocked.Read(ref totalDone);
                long curSession = Interlocked.Read(ref sessionBytes);
                double mbps = sw.Elapsed.TotalSeconds > 0.2 ? (curSession / (1024.0 * 1024.0)) / sw.Elapsed.TotalSeconds : 0;
                progress?.Report(new DownloadProgress(Math.Min(curTotal, total), total, mbps));
            }
        }

        async Task<string> RefreshResolvedUrlAsync(string failedUrl)
        {
            await urlRefreshLock.WaitAsync(ct);
            try
            {
                if (!string.Equals(currentResolvedUrl, failedUrl, StringComparison.Ordinal))
                    return currentResolvedUrl;
                var (freshUrl, _, _) = await ProbeDownloadAsync(client, originalUrl, ct);
                if (!string.IsNullOrWhiteSpace(freshUrl) && freshUrl.StartsWith("https://", StringComparison.OrdinalIgnoreCase))
                    currentResolvedUrl = freshUrl;
                return currentResolvedUrl;
            }
            catch
            {
                return originalUrl;
            }
            finally
            {
                urlRefreshLock.Release();
            }
        }

        ReportProgress(force: true);

        using (var handle = File.OpenHandle(partPath, FileMode.Open, FileAccess.Write, FileShare.ReadWrite, FileOptions.Asynchronous))
        {
            var workers = new Task[Math.Min(ParallelWorkers, Math.Max(1, queue.Count))];
            for (int w = 0; w < workers.Length; w++)
            {
                workers[w] = Task.Run(async () =>
                {
                    var buf = new byte[256 * 1024];
                    while (queue.TryDequeue(out int chunkIdx))
                    {
                        long start = chunkIdx * ChunkSizeBytes;
                        long end = Math.Min(total - 1, start + ChunkSizeBytes - 1);
                        long writePos = start;
                        long remaining = end - start + 1;
                        int attempt = 0;

                        while (remaining > 0)
                        {
                            ct.ThrowIfCancellationRequested();
                            string activeUrl = Volatile.Read(ref currentResolvedUrl);
                            try
                            {
                                using var req = new HttpRequestMessage(HttpMethod.Get, activeUrl);
                                req.Headers.UserAgent.ParseAdd("Vixen-OS-Installer/2.0");
                                req.Headers.Range = new RangeHeaderValue(writePos, end);
                                using var hdrCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
                                hdrCts.CancelAfter(HeaderTimeout);
                                using var resp = await client.SendAsync(req, HttpCompletionOption.ResponseHeadersRead, hdrCts.Token);

                                if (resp.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden or HttpStatusCode.Gone)
                                {
                                    activeUrl = await RefreshResolvedUrlAsync(activeUrl);
                                    throw new HttpRequestException($"Signed download URL expired ({(int)resp.StatusCode}); refreshed URL.", null, resp.StatusCode);
                                }

                                resp.EnsureSuccessStatusCode();
                                if (resp.StatusCode != HttpStatusCode.PartialContent)
                                    throw new IOException($"Server ignored HTTP Range request (status {(int)resp.StatusCode}).");

                                await using var net = await resp.Content.ReadAsStreamAsync(ct);
                                while (remaining > 0)
                                {
                                    int toRead = (int)Math.Min(buf.Length, remaining);
                                    using var readCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
                                    readCts.CancelAfter(ReadIdleTimeout);
                                    int n = await net.ReadAsync(buf.AsMemory(0, toRead), readCts.Token);
                                    if (n <= 0)
                                        throw new IOException($"Connection closed early in chunk {chunkIdx + 1}/{totalChunks} at offset {writePos}.");

                                    await RandomAccess.WriteAsync(handle, buf.AsMemory(0, n), writePos, ct);
                                    writePos += n;
                                    remaining -= n;
                                    Interlocked.Add(ref totalDone, n);
                                    Interlocked.Add(ref sessionBytes, n);
                                    ReportProgress();
                                }
                            }
                            catch (Exception ex) when (ex is IOException or HttpRequestException or OperationCanceledException && !ct.IsCancellationRequested)
                            {
                                attempt++;
                                if (attempt >= MaxChunkRetries)
                                    throw new IOException($"Chunk {chunkIdx + 1}/{totalChunks} failed after {MaxChunkRetries} retries: {ex.Message}", ex);

                                int delayMs = Math.Min(10_000, 1000 * (1 << Math.Min(attempt - 1, 3)));
                                await Task.Delay(delayMs, ct);
                                if (attempt % 2 == 0)
                                    await RefreshResolvedUrlAsync(activeUrl);
                            }
                        }

                        lock (stateLock)
                        {
                            if (completed.Add(chunkIdx))
                            {
                                state.CompletedChunks.Add(chunkIdx);
                                SaveResumeStateAtomic(statePath, state);
                            }
                        }
                    }
                }, ct);
            }

            await Task.WhenAll(workers);
        }

        ReportProgress(force: true);
    }

    private static async Task<long> DownloadSingleStreamWithRetryAsync(
        HttpClient client,
        string url,
        string partPath,
        string expectedSha256,
        long knownTotal,
        IProgress<DownloadProgress> progress,
        CancellationToken ct)
    {
        Exception lastErr = null;
        for (int attempt = 1; attempt <= MaxSingleStreamRetries; attempt++)
        {
            ct.ThrowIfCancellationRequested();
            try
            {
                using var req = new HttpRequestMessage(HttpMethod.Get, url);
                req.Headers.UserAgent.ParseAdd("Vixen-OS-Installer/2.0");
                using var hdrCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
                hdrCts.CancelAfter(HeaderTimeout);
                using var resp = await client.SendAsync(req, HttpCompletionOption.ResponseHeadersRead, hdrCts.Token);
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
                    while (true)
                    {
                        using var readCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
                        readCts.CancelAfter(ReadIdleTimeout);
                        int n = await net.ReadAsync(buf.AsMemory(0, buf.Length), readCts.Token);
                        if (n <= 0) break;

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
            catch (Exception ex) when (ex is IOException or HttpRequestException or OperationCanceledException && !ct.IsCancellationRequested)
            {
                lastErr = ex;
                if (attempt < MaxSingleStreamRetries)
                    await Task.Delay(Math.Min(10_000, 1000 * attempt), ct);
            }
        }
        throw new IOException($"Single-stream download failed after {MaxSingleStreamRetries} retries: {lastErr?.Message}", lastErr);
    }

    private static void TryDelete(string path)
    {
        try { if (File.Exists(path)) File.Delete(path); } catch { }
    }
}
