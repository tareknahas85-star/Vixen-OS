using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.Net.Http;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;
using Microsoft.Win32.SafeHandles;
using Vixen;
using VixenInstaller.Core;

namespace VixenInstaller;

public sealed class GradientProgressBar : Control
{
    [System.ComponentModel.DesignerSerializationVisibility(System.ComponentModel.DesignerSerializationVisibility.Hidden)]
    public int Percent { get; set; }

    public GradientProgressBar()
    {
        DoubleBuffered = true;
        Height = 14;
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
        var rect = new Rectangle(0, 0, Width - 1, Height - 1);
        using var trackPath = RoundedRect(rect, Height / 2);
        using var bg = new SolidBrush(Color.FromArgb(11, 25, 44));
        using var border = new Pen(Color.FromArgb(30, 53, 90), 1);
        e.Graphics.FillPath(bg, trackPath);
        e.Graphics.DrawPath(border, trackPath);

        int pct = Math.Clamp(Percent, 0, 100);
        if (pct > 0)
        {
            int fw = Math.Max(Height, (int)((Width - 2) * (pct / 100.0)));
            var fillRect = new Rectangle(1, 1, Math.Min(fw, Width - 2), Height - 2);
            using var fillPath = RoundedRect(fillRect, (Height - 2) / 2);
            using var brush = new LinearGradientBrush(
                new Rectangle(0, 0, Math.Max(1, Width), Height),
                Color.FromArgb(0, 180, 216),
                Color.FromArgb(241, 90, 36),
                LinearGradientMode.Horizontal);
            e.Graphics.FillPath(brush, fillPath);
        }
    }

    private static GraphicsPath RoundedRect(Rectangle b, int r)
    {
        int d = r * 2;
        var p = new GraphicsPath();
        p.AddArc(b.X, b.Y, d, d, 180, 90);
        p.AddArc(b.Right - d, b.Y, d, d, 270, 90);
        p.AddArc(b.Right - d, b.Bottom - d, d, d, 0, 90);
        p.AddArc(b.X, b.Bottom - d, d, d, 90, 90);
        p.CloseFigure();
        return p;
    }
}

public sealed class MainForm : Form
{
    private static readonly Color BgBase = Color.FromArgb(11, 25, 44);      // #0B192C
    private static readonly Color BgCard = Color.FromArgb(16, 35, 62);      // #10233E
    private static readonly Color Stroke = Color.FromArgb(30, 53, 90);      // #1E355A
    private static readonly Color Orange = Color.FromArgb(241, 90, 36);     // #F15A24
    private static readonly Color Gold = Color.FromArgb(244, 162, 97);      // #F4A261
    private static readonly Color Cyan = Color.FromArgb(0, 180, 216);       // #00B4D8
    private static readonly Color Success = Color.FromArgb(46, 196, 182);   // #2EC4B6
    private static readonly Color Danger = Color.FromArgb(230, 57, 70);     // #E63946
    private static readonly Color TextDim = Color.FromArgb(169, 188, 208);  // #A9BCD0

    private bool _ar = true;
    private string _localImagePath;
    private CancellationTokenSource _cts;

    private Label _lblTitle, _lblSub, _lblDrivePrompt, _lblStatus, _lblMetrics, _lblDone, _lblLocal;
    private ComboBox _cmbDrives;
    private Button _btnRefresh, _btnLang, _btnLocal, _btnStart, _btnCancel;
    private CheckBox _chkTestMedia;
    private GradientProgressBar _bar;
    private TextBox _log;
    private readonly Label[] _stepLabels = new Label[4];

    public MainForm()
    {
        Text = "Vixen OS Installer";
        ClientSize = new Size(720, 540);
        MinimumSize = new Size(680, 520);
        StartPosition = FormStartPosition.CenterScreen;
        FormBorderStyle = FormBorderStyle.FixedSingle;
        MaximizeBox = false;
        BackColor = BgBase;
        ForeColor = Color.White;
        Font = new Font("Segoe UI", 10f);

        BuildUi();
        ApplyLanguage();
        RefreshDrives();
    }

    private string T(string ar, string en) => _ar ? ar : en;

    private void BuildUi()
    {
        // Header
        _lblTitle = new Label
        {
            Location = new Point(28, 20),
            Size = new Size(520, 38),
            Font = new Font("Segoe UI", 20f, FontStyle.Bold),
            ForeColor = Color.White
        };
        _lblSub = new Label
        {
            Location = new Point(28, 58),
            Size = new Size(540, 22),
            ForeColor = TextDim
        };
        _btnLang = new Button
        {
            Location = new Point(588, 24),
            Size = new Size(104, 34),
            FlatStyle = FlatStyle.Flat,
            BackColor = BgCard,
            ForeColor = Cyan,
            Cursor = Cursors.Hand
        };
        _btnLang.FlatAppearance.BorderColor = Cyan;
        _btnLang.Click += (_, _) => { _ar = !_ar; ApplyLanguage(); };
        Controls.AddRange(new Control[] { _lblTitle, _lblSub, _btnLang });

        // 4-step visual timeline
        var stepPanel = new Panel { Location = new Point(28, 92), Size = new Size(664, 42), BackColor = BgBase };
        for (int i = 0; i < 4; i++)
        {
            var lbl = new Label
            {
                Location = new Point(i * 168, 6),
                Size = new Size(160, 30),
                TextAlign = ContentAlignment.MiddleCenter,
                BackColor = BgCard,
                ForeColor = TextDim,
                BorderStyle = BorderStyle.FixedSingle,
                Font = new Font("Segoe UI", 9.5f, FontStyle.Bold)
            };
            _stepLabels[i] = lbl;
            stepPanel.Controls.Add(lbl);
        }
        Controls.Add(stepPanel);

        // Main card
        var card = new Panel
        {
            Location = new Point(28, 146),
            Size = new Size(664, 190),
            BackColor = BgCard,
            BorderStyle = BorderStyle.FixedSingle
        };
        _lblDrivePrompt = new Label
        {
            Location = new Point(20, 16),
            Size = new Size(620, 24),
            ForeColor = Color.White,
            Font = new Font("Segoe UI", 10.5f, FontStyle.Bold)
        };
        _cmbDrives = new ComboBox
        {
            Location = new Point(20, 46),
            Size = new Size(510, 32),
            DropDownStyle = ComboBoxStyle.DropDownList,
            BackColor = BgBase,
            ForeColor = Color.White,
            Font = new Font("Segoe UI", 10f)
        };
        _btnRefresh = new Button
        {
            Location = new Point(540, 45),
            Size = new Size(104, 30),
            FlatStyle = FlatStyle.Flat,
            BackColor = BgBase,
            ForeColor = Cyan,
            Cursor = Cursors.Hand
        };
        _btnRefresh.FlatAppearance.BorderColor = Stroke;
        _btnRefresh.Click += (_, _) => RefreshDrives();

        _chkTestMedia = new CheckBox
        {
            Location = new Point(20, 90),
            Size = new Size(420, 26),
            Checked = true,
            ForeColor = TextDim
        };
        _btnLocal = new Button
        {
            Location = new Point(440, 86),
            Size = new Size(204, 30),
            FlatStyle = FlatStyle.Flat,
            BackColor = BgBase,
            ForeColor = Gold,
            Cursor = Cursors.Hand
        };
        _btnLocal.FlatAppearance.BorderColor = Stroke;
        _btnLocal.Click += OnPickLocalImage;

        _lblLocal = new Label
        {
            Location = new Point(20, 120),
            Size = new Size(624, 20),
            ForeColor = Gold,
            Font = new Font("Segoe UI", 8.5f)
        };

        _btnStart = new Button
        {
            Location = new Point(20, 144),
            Size = new Size(490, 36),
            FlatStyle = FlatStyle.Flat,
            BackColor = Orange,
            ForeColor = Color.White,
            Font = new Font("Segoe UI", 11f, FontStyle.Bold),
            Cursor = Cursors.Hand
        };
        _btnStart.FlatAppearance.BorderSize = 0;
        _btnStart.Click += OnStartClicked;

        _btnCancel = new Button
        {
            Location = new Point(522, 144),
            Size = new Size(122, 36),
            FlatStyle = FlatStyle.Flat,
            BackColor = BgBase,
            ForeColor = TextDim,
            Enabled = false,
            Cursor = Cursors.Hand
        };
        _btnCancel.FlatAppearance.BorderColor = Stroke;
        _btnCancel.Click += (_, _) => _cts?.Cancel();

        card.Controls.AddRange(new Control[] {
            _lblDrivePrompt, _cmbDrives, _btnRefresh, _chkTestMedia, _btnLocal, _lblLocal, _btnStart, _btnCancel
        });
        Controls.Add(card);

        // Progress area
        _lblStatus = new Label
        {
            Location = new Point(28, 350),
            Size = new Size(480, 22),
            ForeColor = Color.White,
            Font = new Font("Segoe UI", 10f, FontStyle.Bold)
        };
        _lblMetrics = new Label
        {
            Location = new Point(512, 350),
            Size = new Size(180, 22),
            ForeColor = Gold,
            TextAlign = ContentAlignment.MiddleRight,
            Font = new Font("Consolas", 9.5f, FontStyle.Bold)
        };
        _bar = new GradientProgressBar { Location = new Point(28, 378), Size = new Size(664, 16) };

        _lblDone = new Label
        {
            Location = new Point(28, 400),
            Size = new Size(664, 24),
            ForeColor = Success,
            Font = new Font("Segoe UI", 10f, FontStyle.Bold),
            Visible = false
        };

        _log = new TextBox
        {
            Location = new Point(28, 428),
            Size = new Size(664, 92),
            Multiline = true,
            ReadOnly = true,
            ScrollBars = ScrollBars.Vertical,
            BackColor = BgBase,
            ForeColor = TextDim,
            BorderStyle = BorderStyle.FixedSingle,
            Font = new Font("Consolas", 8.5f)
        };
        Controls.AddRange(new Control[] { _lblStatus, _lblMetrics, _bar, _lblDone, _log });
    }

    private void ApplyLanguage()
    {
        RightToLeft = _ar ? RightToLeft.Yes : RightToLeft.No;
        _lblTitle.Text = "Vixen OS Installer";
        _lblSub.Text = T(
            "تثبيت نظام Vixen OS عالفلاشة بخطوة وحدة — فحص + تحميل + كتابة + تحقق",
            "One-click USB setup — health check + download + write + verify");
        _btnLang.Text = _ar ? "English" : "عربي";
        _stepLabels[0].Text = T("1. فحص الفلاشة", "1. Health Check");
        _stepLabels[1].Text = T("2. تحميل الصورة", "2. Download");
        _stepLabels[2].Text = T("3. كتابة وتحقق", "3. Write & Verify");
        _stepLabels[3].Text = T("4. خلصنا!", "4. Done!");
        _lblDrivePrompt.Text = T(
            "اختار فلاشة USB (16GB أو أكتر) — كل شي عليها رح ينمسح:",
            "Select USB drive (16 GB or larger) — everything on it will be erased:");
        _btnRefresh.Text = T("تحديث", "Refresh");
        _chkTestMedia.Text = T("فحص الفلاشة قبل الحرق (مقترح جداً)", "Test USB drive health before flashing (recommended)");
        _btnLocal.Text = T("ملف محلي (.img/.xz)", "Use local file...");
        _btnStart.Text = T("ابدأ التثبيت", "Start Install");
        _btnCancel.Text = T("إلغاء", "Cancel");
        if (string.IsNullOrEmpty(_lblStatus.Text) || _lblStatus.Text.StartsWith("جاهز") || _lblStatus.Text.StartsWith("Ready"))
            _lblStatus.Text = T("جاهز للبدء", "Ready");
        _lblLocal.Text = string.IsNullOrEmpty(_localImagePath)
            ? T("المصدر: أحدث نسخة رسمية من GitHub تلقائياً", "Source: latest release automatically from GitHub")
            : T($"المصدر المحلي: {Path.GetFileName(_localImagePath)}", $"Local file: {Path.GetFileName(_localImagePath)}");
    }

    private void SetActiveStep(int active, bool doneAll = false)
    {
        for (int i = 0; i < 4; i++)
        {
            if (doneAll || i < active)
            {
                _stepLabels[i].ForeColor = Success;
                _stepLabels[i].BackColor = Color.FromArgb(14, 48, 58);
            }
            else if (i == active)
            {
                _stepLabels[i].ForeColor = Color.White;
                _stepLabels[i].BackColor = Orange;
            }
            else
            {
                _stepLabels[i].ForeColor = TextDim;
                _stepLabels[i].BackColor = BgCard;
            }
        }
    }

    private void AppendLog(string msg)
    {
        if (InvokeRequired) { BeginInvoke(() => AppendLog(msg)); return; }
        _log.AppendText($"[{DateTime.Now:HH:mm:ss}] {msg}{Environment.NewLine}");
    }

    private void SetProgress(int pct, string status, double mbps = 0)
    {
        if (InvokeRequired) { BeginInvoke(() => SetProgress(pct, status, mbps)); return; }
        _bar.Percent = Math.Clamp(pct, 0, 100);
        _bar.Invalidate();
        _lblStatus.Text = status;
        _lblMetrics.Text = mbps > 0 ? $"{pct}% · {mbps:F1} MB/s" : $"{pct}%";
    }

    private void RefreshDrives()
    {
        _cmbDrives.Items.Clear();
        try
        {
            var drives = DiskSafety.EnumerateUsbDisks();
            foreach (var d in drives) _cmbDrives.Items.Add(d);
            if (_cmbDrives.Items.Count > 0) _cmbDrives.SelectedIndex = 0;
            AppendLog(T($"تم العثور على {drives.Count} فلاشة USB.", $"Found {drives.Count} USB drive(s)."));
        }
        catch (Exception ex)
        {
            AppendLog($"Drive scan error: {ex.Message}");
        }
    }

    private void OnPickLocalImage(object sender, EventArgs e)
    {
        using var ofd = new OpenFileDialog
        {
            Title = T("اختار ملف صورة Vixen OS", "Select Vixen OS image"),
            Filter = "Vixen OS Images (*.img.xz;*.img)|*.img.xz;*.img|All files (*.*)|*.*"
        };
        if (ofd.ShowDialog(this) == DialogResult.OK)
        {
            _localImagePath = ofd.FileName;
            ApplyLanguage();
            AppendLog($"Local image selected: {_localImagePath}");
        }
    }

    private async void OnStartClicked(object sender, EventArgs e)
    {
        if (_cmbDrives.SelectedItem is not UsbDriveInfo drive)
        {
            MessageBox.Show(this, T("وصل فلاشة USB أولاً واضغط تحديث.", "Plug in a USB drive and click Refresh."), "Vixen OS", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            return;
        }

        var (ok, err) = DiskSafety.ValidateSafetyGate(drive, drive.DiskNumber, drive.SizeBytes);
        if (!ok)
        {
            MessageBox.Show(this, err, "Safety Gate", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return;
        }

        var confirm = MessageBox.Show(
            this,
            T($"رح نمسح كل البيانات الموجودة على:\n\n{drive}\n\nالحجم الدقيق: {drive.SizeBytes:N0} بايت\n\nمتأكد بدك تكمل؟",
              $"ALL data on this drive will be ERASED:\n\n{drive}\n\nExact size: {drive.SizeBytes:N0} bytes\n\nContinue?"),
            T("تأكيد المسح والتثبيت", "Confirm Erase & Install"),
            MessageBoxButtons.YesNo,
            MessageBoxIcon.Warning);
        if (confirm != DialogResult.Yes) return;

        ToggleBusy(true);
        _lblDone.Visible = false;
        _cts = new CancellationTokenSource();
        var ct = _cts.Token;
        string tempDownload = null;
        var lockedVolumes = new System.Collections.Generic.List<SafeFileHandle>();

        try
        {
            string sourcePath = _localImagePath;

            // Lock & dismount all mounted volumes on the selected USB stick.
            AppendLog("Locking and dismounting USB volumes...");
            foreach (var vp in DiskSafety.GetVolumePathsForDisk(drive.DiskNumber))
            {
                try { lockedVolumes.Add(MediaEngine.LockAndDismount(vp, force: true)); }
                catch (Exception ex) { AppendLog($"Note: volume lock skipped for {vp}: {ex.Message}"); }
            }

            // Step 1: Health check
            if (_chkTestMedia.Checked)
            {
                SetActiveStep(0);
                SetProgress(0, T("عم نفحص صحة الفلاشة...", "Testing USB drive health..."));
                AppendLog($"Running 16-region unbuffered media health check on {drive.DevicePath}...");
                var mediaProg = new Progress<StepProgress>(p => SetProgress(p.Percent, T("فحص الفلاشة: ", "Health check: ") + p.Detail, p.MBps));
                await Task.Run(() => StreamFlasher.RunMediaHealthCheck(drive.DevicePath, drive.SizeBytes, 16, 4 * 1024 * 1024, mediaProg, ct), ct);
                AppendLog("Media health check PASSED.");
            }

            // Step 2: Download from GitHub if no local file chosen
            if (string.IsNullOrEmpty(sourcePath))
            {
                SetActiveStep(1);
                SetProgress(0, T("عم ندور على أحدث نسخة على GitHub...", "Checking latest release on GitHub..."));
                using var http = new HttpClient { Timeout = TimeSpan.FromMinutes(30) };
                var rel = await ReleaseClient.FetchLatestReleaseAsync(http, ct);
                AppendLog($"Found release {rel.TagName}: {rel.ImageFileName} ({rel.ImageSizeBytes / (1024.0 * 1024.0):F0} MiB)");
                var sums = await ReleaseClient.FetchChecksumsAsync(http, rel.ChecksumsDownloadUrl, ct);
                if (!sums.TryGetValue(rel.ImageFileName, out string expectedSha))
                    throw new InvalidDataException($"Checksum for {rel.ImageFileName} missing from SHA256SUMS.");

                tempDownload = Path.Combine(Path.GetTempPath(), $"vixen-dl-{rel.ImageFileName}");
                var dlProg = new Progress<DownloadProgress>(p =>
                {
                    int pct = p.TotalBytes > 0 ? (int)(p.BytesDone * 100.0 / p.TotalBytes) : 0;
                    SetProgress(pct, T($"عم نحمّل {rel.ImageFileName}...", $"Downloading {rel.ImageFileName}..."), p.MBps);
                });
                await ReleaseClient.DownloadWithVerifyAsync(http, rel.ImageDownloadUrl, tempDownload, expectedSha, dlProg, ct);
                sourcePath = tempDownload;
                AppendLog($"Download verified (SHA-256={expectedSha[..16]}...).");
            }

            // Step 3: Stream decompress/write + cold verify
            SetActiveStep(2);
            SetProgress(0, T("عم نكتب الصورة عالفلاشة ونتحقق منها...", "Writing and verifying image..."));
            AppendLog($"Streaming {Path.GetFileName(sourcePath)} -> {drive.DevicePath} (no-buffering, write-through)...");
            var flashProg = new Progress<StepProgress>(p => SetProgress(p.Percent, p.Detail, p.MBps));
            var result = await Task.Run(() => StreamFlasher.FlashAndVerifyStream(sourcePath, drive.DevicePath, drive.SizeBytes, 4 * 1024 * 1024, flashProg, ct), ct);
            AppendLog($"VERIFIED! Wrote & read back {result.BytesWritten:N0} bytes (SHA-256={result.Sha256[..16]}...).");

            // Step 4: Done!
            SetActiveStep(3, doneAll: true);
            SetProgress(100, T("خلصنا! (Done!)", "Done!"));
            _lblDone.ForeColor = Success;
            _lblDone.Text = T(
                "دن! الفلاشة جاهزة — أعد تشغيل الجهاز واكبس F12 / F10 / Esc / Del للإقلاع منها.",
                "Done! Your USB drive is ready — reboot and press F12 / F10 / Esc / Del to boot.");
            _lblDone.Visible = true;
            MessageBox.Show(this, _lblDone.Text, "Vixen OS", MessageBoxButtons.OK, MessageBoxIcon.Information);
        }
        catch (OperationCanceledException)
        {
            SetProgress(0, T("تم الإلغاء.", "Cancelled."));
            AppendLog("Cancelled by user.");
        }
        catch (Exception ex)
        {
            _lblDone.ForeColor = Danger;
            _lblDone.Text = T($"صار خطأ: {ex.Message}", $"Error: {ex.Message}");
            _lblDone.Visible = true;
            SetProgress(_bar.Percent, T("فشل التثبيت", "Install failed"));
            AppendLog($"ERROR: {ex}");
            MessageBox.Show(this, ex.Message, "Vixen OS — Error", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
        finally
        {
            foreach (var h in lockedVolumes) { try { h.Dispose(); } catch { } }
            if (tempDownload != null && File.Exists(tempDownload))
            {
                try { File.Delete(tempDownload); } catch { }
            }
            ToggleBusy(false);
        }
    }

    private void ToggleBusy(bool busy)
    {
        _cmbDrives.Enabled = !busy;
        _btnRefresh.Enabled = !busy;
        _btnLocal.Enabled = !busy;
        _chkTestMedia.Enabled = !busy;
        _btnStart.Enabled = !busy;
        _btnCancel.Enabled = busy;
    }
}
