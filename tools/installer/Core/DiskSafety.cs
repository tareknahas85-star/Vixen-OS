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
    string DriveLetters,
    bool IsRemovableMedia = false)
{
    public double SizeGiB => SizeBytes / (1024.0 * 1024.0 * 1024.0);
    public string DevicePath => $@"\\.\PhysicalDrive{DiskNumber}";

    public override string ToString()
    {
        var busLabel = BusType == DiskSafety.UsbBusType ? "USB" : "SD/Card";
        var letters = string.IsNullOrWhiteSpace(DriveLetters) ? "" : $" [{DriveLetters}]";
        return $"Disk {DiskNumber}: {FriendlyName} ({SizeGiB:F1} GiB, {busLabel}){letters}";
    }
}

public static class DiskSafety
{
    public const int ScsiBusType = 1;
    public const int UsbBusType = 7;
    public const int SdBusType = 12;
    public const int MmcBusType = 13;
    public const long MinRecommendedBytes = 14_000_000_000L; // ~16 GB nominal USB/SD drive

    public static bool IsAllowedRemovableBus(int busType, bool isRemovableMedia)
    {
        if (busType == UsbBusType || busType == SdBusType || busType == MmcBusType)
            return true;
        // Built-in laptop PCIe SD/microSD card readers (e.g. Realtek PCIE CardReader)
        // report BusType=1 (SCSI) in MSFT_Disk with MediaType="Removable Media" in Win32_DiskDrive.
        if (busType == ScsiBusType && isRemovableMedia)
            return true;
        return false;
    }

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
        if (!IsAllowedRemovableBus(disk.BusType, disk.IsRemovableMedia))
            return (false, $"Disk {disk.DiskNumber} BusType={disk.BusType} (Removable={disk.IsRemovableMedia}) is not a supported USB/SD removable drive.");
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

        var mediaByDisk = new Dictionary<int, (bool IsRemovable, string Model)>();
        try
        {
            using var cimSearcher = new ManagementObjectSearcher(
                @"\\.\root\cimv2",
                "SELECT Index, MediaType, Model FROM Win32_DiskDrive");
            foreach (ManagementObject wd in cimSearcher.Get())
            {
                try
                {
                    int idx = Convert.ToInt32(wd["Index"]);
                    string media = (wd["MediaType"] ?? "").ToString();
                    string model = (wd["Model"] ?? "").ToString().Trim();
                    bool isRem = media.Contains("Removable", StringComparison.OrdinalIgnoreCase)
                              && !media.Contains("Fixed", StringComparison.OrdinalIgnoreCase);
                    mediaByDisk[idx] = (isRem, model);
                }
                catch { }
            }
        }
        catch { }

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
                string name = (d["FriendlyName"] ?? "Removable Drive").ToString().Trim();

                mediaByDisk.TryGetValue(num, out var meta);
                bool isRem = meta.IsRemovable;

                if (num <= 0 || !IsAllowedRemovableBus(bus, isRem) || isBoot || isSys || isRo || size <= 0)
                    continue;

                if (!string.IsNullOrWhiteSpace(meta.Model) && !name.Contains(meta.Model, StringComparison.OrdinalIgnoreCase))
                    name = $"{meta.Model} ({name})";

                lettersByDisk.TryGetValue(num, out var dlList);
                string letters = dlList != null ? string.Join(", ", dlList) : "";
                result.Add(new UsbDriveInfo(num, name, size, bus, isBoot, isSys, letters, isRem));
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
