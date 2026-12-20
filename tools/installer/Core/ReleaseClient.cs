using System;
using System.Collections.Generic;
using System.IO;
using System.Net.Http;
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
    private static readonly Regex Sha256Regex = new("^[0-9a-fA-F]{64}$", RegexOptions.Compiled);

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

        Directory.CreateDirectory(Path.GetDirectoryName(destPath) ?? ".");
        using var req = new HttpRequestMessage(HttpMethod.Get, url);
        req.Headers.UserAgent.ParseAdd("Vixen-OS-Installer/2.0");
        using var resp = await client.SendAsync(req, HttpCompletionOption.ResponseHeadersRead, ct);
        resp.EnsureSuccessStatusCode();

        long total = resp.Content.Headers.ContentLength ?? 0;
        long done = 0;
        var sw = System.Diagnostics.Stopwatch.StartNew();
        using var hasher = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);

        await using (var net = await resp.Content.ReadAsStreamAsync(ct))
        await using (var file = new FileStream(destPath, FileMode.Create, FileAccess.Write, FileShare.None, 1 << 20, useAsync: true))
        {
            var buf = new byte[1024 * 1024];
            int n;
            while ((n = await net.ReadAsync(buf.AsMemory(0, buf.Length), ct)) > 0)
            {
                await file.WriteAsync(buf.AsMemory(0, n), ct);
                hasher.AppendData(buf, 0, n);
                done += n;
                double mbps = sw.Elapsed.TotalSeconds > 0.2 ? (done / (1024.0 * 1024.0)) / sw.Elapsed.TotalSeconds : 0;
                progress?.Report(new DownloadProgress(done, total, mbps));
            }
        }

        if (done <= 0)
            throw new IOException("Downloaded file is empty.");

        string actual = Convert.ToHexString(hasher.GetHashAndReset()).ToLowerInvariant();
        if (!string.Equals(actual, expectedSha256, StringComparison.OrdinalIgnoreCase))
            throw new InvalidDataException($"SHA-256 mismatch! Expected {expectedSha256}, got {actual}.");
    }
}
