using System;
using System.Collections.Generic;
using System.Management;

namespace VixenInstaller.Core;

public sealed record UsbDriveInfo(
    int DiskNumber,
    string FriendlyName,
    long SizeBytes,
    int BusType,
    bool IsBoot,
    bool IsSystem,
    string DriveLetters)
{
    public double SizeGiB => SizeBytes / (1024.0 * 1024.0 * 1024.0);
    public string DevicePath => $@"\\.\PhysicalDrive{DiskNumber}";

    public override string ToString()
    {
        var letters = string.IsNullOrWhiteSpace(DriveLetters) ? "" : $" [{DriveLetters}]";
        return $"Disk {DiskNumber}: {FriendlyName} ({SizeGiB:F1} GiB){letters}";
    }
}

public static class DiskSafety
{
    public const int UsbBusType = 7;
    public const long MinRecommendedBytes = 14_000_000_000L; // ~16 GB nominal USB stick

    /// <summary>
    /// Enforces the mandatory non-negotiable safety gate before any raw write.
    /// </summary>
    public static (bool Ok, string Error) ValidateSafetyGate(
        UsbDriveInfo disk,
        int expectedDiskNumber,
        long expectedBytes,
        bool enforceMinSize = true)
    {
        if (disk == null)
            return (false, "No USB drive selected / ما تم اختيار أي فلاشة.");
        if (disk.DiskNumber <= 0)
            return (false, $"Refusing Disk {disk.DiskNumber}: Disk 0 is always forbidden / ممنوع لمس Disk 0 نهائياً.");
        if (disk.DiskNumber != expectedDiskNumber)
            return (false, $"Disk number changed ({disk.DiskNumber} != {expectedDiskNumber}). Refresh and try again.");
        if (disk.SizeBytes != expectedBytes)
            return (false, $"Disk size mismatch ({disk.SizeBytes} != {expectedBytes} bytes). Stopped for safety.");
        if (disk.BusType != UsbBusType)
            return (false, $"Disk {disk.DiskNumber} BusType={disk.BusType} is not USB (expected 7).");
        if (disk.IsBoot || disk.IsSystem)
            return (false, $"Disk {disk.DiskNumber} is marked Boot/System — refused.");
        if (enforceMinSize && disk.SizeBytes < MinRecommendedBytes)
            return (false, $"USB drive is too small ({disk.SizeGiB:F1} GiB). Use a 16 GB or larger drive.");
        return (true, null);
    }

    public static List<UsbDriveInfo> EnumerateUsbDisks()
    {
        var result = new List<UsbDriveInfo>();
        var scope = new ManagementScope(@"\\.\root\Microsoft\Windows\Storage");
        scope.Connect();

        var lettersByDisk = new Dictionary<int, List<string>>();
        using (var partSearcher = new ManagementObjectSearcher(scope, new ObjectQuery("SELECT DiskNumber, DriveLetter FROM MSFT_Partition")))
        {
            foreach (ManagementObject p in partSearcher.Get())
            {
                try
                {
                    int dn = Convert.ToInt32(p["DiskNumber"]);
                    var dlObj = p["DriveLetter"];
                    if (dlObj == null) continue;
                    char dl = Convert.ToChar(dlObj);
                    if (dl == '\0') continue;
                    if (!lettersByDisk.TryGetValue(dn, out var list))
                    {
                        list = new List<string>();
                        lettersByDisk[dn] = list;
                    }
                    list.Add($"{dl}:");
                }
                catch { }
            }
        }

        using var diskSearcher = new ManagementObjectSearcher(
            scope,
            new ObjectQuery("SELECT Number, FriendlyName, Size, BusType, IsBoot, IsSystem, IsOffline, IsReadOnly FROM MSFT_Disk"));
        foreach (ManagementObject d in diskSearcher.Get())
        {
            try
            {
                int num = Convert.ToInt32(d["Number"]);
                int bus = Convert.ToInt32(d["BusType"]);
                bool isBoot = d["IsBoot"] != null && Convert.ToBoolean(d["IsBoot"]);
                bool isSys = d["IsSystem"] != null && Convert.ToBoolean(d["IsSystem"]);
                bool isRo = d["IsReadOnly"] != null && Convert.ToBoolean(d["IsReadOnly"]);
                long size = Convert.ToInt64(d["Size"]);
                string name = (d["FriendlyName"] ?? "USB Drive").ToString().Trim();

                if (num <= 0 || bus != UsbBusType || isBoot || isSys || isRo || size <= 0)
                    continue;

                lettersByDisk.TryGetValue(num, out var dlList);
                string letters = dlList != null ? string.Join(", ", dlList) : "";
                result.Add(new UsbDriveInfo(num, name, size, bus, isBoot, isSys, letters));
            }
            catch { }
        }

        result.Sort((a, b) => a.DiskNumber.CompareTo(b.DiskNumber));
        return result;
    }

    public static List<string> GetVolumePathsForDisk(int diskNumber)
    {
        var paths = new List<string>();
        var scope = new ManagementScope(@"\\.\root\Microsoft\Windows\Storage");
        scope.Connect();

        var accessPaths = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        using (var partSearcher = new ManagementObjectSearcher(
            scope,
            new ObjectQuery($"SELECT AccessPaths FROM MSFT_Partition WHERE DiskNumber = {diskNumber}")))
        {
            foreach (ManagementObject p in partSearcher.Get())
            {
                if (p["AccessPaths"] is string[] aps)
                {
                    foreach (var ap in aps)
                    {
                        if (!string.IsNullOrWhiteSpace(ap) && ap.StartsWith(@"\\?\Volume{", StringComparison.OrdinalIgnoreCase))
                            accessPaths.Add(ap.TrimEnd('\\'));
                    }
                }
            }
        }
        paths.AddRange(accessPaths);
        return paths;
    }
}
