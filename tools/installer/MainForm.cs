using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.Net.Http;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;
using Microsoft.Win32.SafeHandles;
using Vixen;
using VixenInstaller.Core;

namespace VixenInstaller;

public sealed class GradientProgressBar : Control
{
    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    public int Percent { get; set; }

    public GradientProgressBar()
    {
        DoubleBuffered = true;
        Height = 16;
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        if (Width <= 4 || Height <= 4) return;

        e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
        var rect = new Rectangle(0, 0, Width - 1, Height - 1);
        int radius = Math.Max(1, rect.Height / 2);
        using var trackPath = RoundedRect(rect, radius);
        using var bg = new SolidBrush(Color.FromArgb(11, 25, 44));
        using var border = new Pen(Color.FromArgb(30, 53, 90), 1);
        e.Graphics.FillPath(bg, trackPath);
        e.Graphics.DrawPath(border, trackPath);

        int pct = Math.Clamp(Percent, 0, 100);
        if (pct > 0)
        {
            int fw = Math.Max(rect.Height, (int)((Width - 2) * (pct / 100.0)));
            var fillRect = new Rectangle(1, 1, Math.Min(fw, Width - 2), Height - 2);
            int fillRadius = Math.Max(1, fillRect.Height / 2);
            using var fillPath = RoundedRect(fillRect, fillRadius);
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
        int maxR = Math.Min(b.Width, b.Height) / 2;
        int rr = Math.Clamp(r, 1, Math.Max(1, maxR));
        int d = rr * 2;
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
    private const int DwmwaUseImmersiveDarkMode = 20;
    private const int DwmwaUseImmersiveDarkModeLegacy = 19;
    private const int DwmwaCaptionColor = 35;
    private const int DwmwaTextColor = 36;

    [DllImport("dwmapi.dll", PreserveSig = true)]
    private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

    [DllImport("uxtheme.dll", ExactSpelling = true, CharSet = CharSet.Unicode)]
    private static extern int SetWindowTheme(IntPtr hWnd, string pszSubAppName, string pszSubIdList);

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

    private TableLayoutPanel _root, _headerPanel, _stepPanel, _cardGrid, _driveRow, _optionsRow, _actionRow, _statusRow;
    private Panel _card, _comboBorder;
    private Label _lblTitle, _lblSub, _lblDrivePrompt, _lblStatus, _lblMetrics, _lblDone, _lblLocal;
    private ComboBox _cmbDrives;
    private Button _btnRefresh, _btnLang, _btnLocal, _btnStart, _btnCancel;
    private CheckBox _chkTestMedia;
    private GradientProgressBar _bar;
    private TextBox _log;
    private readonly Label[] _stepLabels = new Label[4];

    private int D(int px) => (int)Math.Round(px * (DeviceDpi / 96.0));

    public MainForm()
    {
        AutoScaleMode = AutoScaleMode.None;
        Text = "Vixen OS Installer";
        StartPosition = FormStartPosition.CenterScreen;
        FormBorderStyle = FormBorderStyle.Sizable;
        MaximizeBox = true;
        BackColor = BgBase;
        ForeColor = Color.White;
        Font = new Font("Segoe UI", 10f);

        BuildUi();
        ApplyScaledMetrics();
        ApplyWindowBounds();
        ApplyLanguage();
        RefreshDrives();
    }

    private string T(string ar, string en) => _ar ? ar : en;

    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        ApplyDarkChrome();
    }

    protected override void OnDpiChanged(DpiChangedEventArgs e)
    {
        base.OnDpiChanged(e);
        SuspendLayout();
        ApplyScaledMetrics();
        ResumeLayout(true);
    }

    private void ApplyDarkChrome()
    {
        try
        {
            int useDark = 1;
            if (DwmSetWindowAttribute(Handle, DwmwaUseImmersiveDarkMode, ref useDark, sizeof(int)) != 0)
                DwmSetWindowAttribute(Handle, DwmwaUseImmersiveDarkModeLegacy, ref useDark, sizeof(int));

            // COLORREF is 0x00BBGGRR: #0B192C -> 0x002C190B, #FFFFFF -> 0x00FFFFFF
            int captionColor = 0x002C190B;
            int textColor = 0x00FFFFFF;
            DwmSetWindowAttribute(Handle, DwmwaCaptionColor, ref captionColor, sizeof(int));
            DwmSetWindowAttribute(Handle, DwmwaTextColor, ref textColor, sizeof(int));
        }
        catch
        {
            // Ignore on older Windows versions that do not support these DWM attributes.
        }

        try
        {
            if (_cmbDrives != null && _cmbDrives.IsHandleCreated)
                SetWindowTheme(_cmbDrives.Handle, "DarkMode_CFD", null);
            if (_log != null && _log.IsHandleCreated)
                SetWindowTheme(_log.Handle, "DarkMode_Explorer", null);
        }
        catch
        {
            // Ignore if uxtheme dark sub-app names are unavailable.
        }
    }

    private void ApplyWindowBounds()
    {
        Rectangle work = Screen.FromPoint(Cursor.Position).WorkingArea;
        int targetW = Math.Min(D(820), Math.Max(480, work.Width - D(40)));
        int targetH = Math.Min(D(640), Math.Max(420, work.Height - D(40)));
        MinimumSize = new Size(Math.Min(D(720), targetW), Math.Min(D(560), targetH));
        ClientSize = new Size(targetW, targetH);
    }

    private void BuildUi()
    {
        _root = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            ColumnCount = 1,
            RowCount = 6,
            BackColor = BgBase
        };
        _root.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100f));
        _root.RowStyles.Add(new RowStyle(SizeType.AutoSize));     // Header
        _root.RowStyles.Add(new RowStyle(SizeType.AutoSize));     // 4-step timeline
        _root.RowStyles.Add(new RowStyle(SizeType.AutoSize));     // Main card
        _root.RowStyles.Add(new RowStyle(SizeType.AutoSize));     // Progress area
        _root.RowStyles.Add(new RowStyle(SizeType.AutoSize));     // Done/Error banner
        _root.RowStyles.Add(new RowStyle(SizeType.Percent, 100f));// Log box

        // --- Header ---
        _headerPanel = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            ColumnCount = 2,
            RowCount = 1,
            BackColor = BgBase
        };
        _headerPanel.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100f));
        _headerPanel.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));

        var titleStack = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            ColumnCount = 1,
            RowCount = 2,
            Margin = Padding.Empty
        };
        titleStack.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100f));
        titleStack.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        titleStack.RowStyles.Add(new RowStyle(SizeType.AutoSize));

        _lblTitle = new Label
        {
            AutoSize = true,
            Dock = DockStyle.Fill,
            RightToLeft = RightToLeft.No,
            Font = new Font("Segoe UI", 20f, FontStyle.Bold),
            ForeColor = Color.White,
            Margin = Padding.Empty
        };
        _lblSub = new Label
        {
            AutoSize = true,
            Dock = DockStyle.Fill,
            ForeColor = TextDim,
            Font = new Font("Segoe UI", 9.5f),
            Margin = Padding.Empty
        };
        titleStack.Controls.Add(_lblTitle, 0, 0);
        titleStack.Controls.Add(_lblSub, 0, 1);

        _btnLang = new Button
        {
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            Anchor = AnchorStyles.Top | AnchorStyles.Right,
            FlatStyle = FlatStyle.Flat,
            BackColor = BgCard,
            ForeColor = Cyan,
            Font = new Font("Segoe UI", 9.5f, FontStyle.Bold),
            Cursor = Cursors.Hand,
            UseVisualStyleBackColor = false
        };
        _btnLang.FlatAppearance.BorderColor = Cyan;
        _btnLang.FlatAppearance.MouseOverBackColor = Stroke;
        _btnLang.Click += (_, _) => { _ar = !_ar; ApplyLanguage(); };

        _headerPanel.Controls.Add(titleStack, 0, 0);
        _headerPanel.Controls.Add(_btnLang, 1, 0);

        // --- 4-step visual timeline ---
        _stepPanel = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            ColumnCount = 4,
            RowCount = 1,
            BackColor = BgBase
        };
        for (int i = 0; i < 4; i++)
        {
            _stepPanel.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 25f));
            var lbl = new Label
            {
                Dock = DockStyle.Fill,
                AutoSize = true,
                TextAlign = ContentAlignment.MiddleCenter,
                BackColor = BgCard,
                ForeColor = TextDim,
                BorderStyle = BorderStyle.FixedSingle,
                Font = new Font("Segoe UI", 9f, FontStyle.Bold)
            };
            _stepLabels[i] = lbl;
            _stepPanel.Controls.Add(lbl, i, 0);
        }

        // --- Main card ---
        _card = new Panel
        {
            Dock = DockStyle.Fill,
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            BackColor = BgCard,
            BorderStyle = BorderStyle.FixedSingle
        };

        _cardGrid = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            ColumnCount = 1,
            RowCount = 5,
            BackColor = BgCard
        };
        _cardGrid.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100f));
        for (int i = 0; i < 5; i++)
            _cardGrid.RowStyles.Add(new RowStyle(SizeType.AutoSize));

        _lblDrivePrompt = new Label
        {
            AutoSize = true,
            Dock = DockStyle.Fill,
            ForeColor = Color.White,
            Font = new Font("Segoe UI", 10.5f, FontStyle.Bold)
        };

        // Drive row
        _driveRow = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            ColumnCount = 2,
            RowCount = 1,
            Margin = Padding.Empty
        };
        _driveRow.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100f));
        _driveRow.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));

        _comboBorder = new Panel
        {
            Dock = DockStyle.Fill,
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            BackColor = Stroke,
            Padding = new Padding(1)
        };
        _cmbDrives = new ComboBox
        {
            Dock = DockStyle.Fill,
            DropDownStyle = ComboBoxStyle.DropDownList,
            DrawMode = DrawMode.OwnerDrawFixed,
            FlatStyle = FlatStyle.Flat,
            BackColor = BgBase,
            ForeColor = Color.White,
            Font = new Font("Segoe UI", 10f),
            IntegralHeight = false
        };
        _cmbDrives.HandleCreated += (_, _) =>
        {
            try { SetWindowTheme(_cmbDrives.Handle, "DarkMode_CFD", null); } catch { }
        };
        _cmbDrives.DrawItem += DrawDriveItem;
        _comboBorder.Controls.Add(_cmbDrives);

        _btnRefresh = new Button
        {
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            Anchor = AnchorStyles.Top | AnchorStyles.Bottom | AnchorStyles.Left | AnchorStyles.Right,
            FlatStyle = FlatStyle.Flat,
            BackColor = BgBase,
            ForeColor = Cyan,
            Font = new Font("Segoe UI", 9.5f, FontStyle.Bold),
            Cursor = Cursors.Hand,
            UseVisualStyleBackColor = false
        };
        _btnRefresh.FlatAppearance.BorderColor = Stroke;
        _btnRefresh.FlatAppearance.MouseOverBackColor = Stroke;
        _btnRefresh.Click += (_, _) => RefreshDrives();

        _driveRow.Controls.Add(_comboBorder, 0, 0);
        _driveRow.Controls.Add(_btnRefresh, 1, 0);

        // Options row
        _optionsRow = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            ColumnCount = 2,
            RowCount = 1,
            Margin = Padding.Empty
        };
        _optionsRow.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100f));
        _optionsRow.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));

        _chkTestMedia = new CheckBox
        {
            AutoSize = true,
            Dock = DockStyle.Fill,
            Checked = true,
            ForeColor = TextDim,
            BackColor = BgCard,
            Font = new Font("Segoe UI", 9.5f)
        };

        _btnLocal = new Button
        {
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            Anchor = AnchorStyles.Right,
            FlatStyle = FlatStyle.Flat,
            BackColor = BgBase,
            ForeColor = Gold,
            Font = new Font("Segoe UI", 9.5f),
            Cursor = Cursors.Hand,
            UseVisualStyleBackColor = false
        };
        _btnLocal.FlatAppearance.BorderColor = Stroke;
        _btnLocal.FlatAppearance.MouseOverBackColor = Stroke;
        _btnLocal.Click += OnPickLocalImage;

        _optionsRow.Controls.Add(_chkTestMedia, 0, 0);
        _optionsRow.Controls.Add(_btnLocal, 1, 0);

        _lblLocal = new Label
        {
            AutoSize = true,
            Dock = DockStyle.Fill,
            ForeColor = Gold,
            Font = new Font("Segoe UI", 8.75f)
        };

        // Action row
        _actionRow = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            ColumnCount = 2,
            RowCount = 1,
            Margin = Padding.Empty
        };
        _actionRow.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100f));
        _actionRow.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));

        _btnStart = new Button
        {
            Dock = DockStyle.Fill,
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            FlatStyle = FlatStyle.Flat,
            BackColor = Orange,
            ForeColor = Color.White,
            Font = new Font("Segoe UI", 11.5f, FontStyle.Bold),
            Cursor = Cursors.Hand,
            UseVisualStyleBackColor = false
        };
        _btnStart.FlatAppearance.BorderSize = 0;
        _btnStart.FlatAppearance.MouseOverBackColor = Color.FromArgb(255, 110, 56);
        _btnStart.Click += OnStartClicked;

        _btnCancel = new Button
        {
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            Anchor = AnchorStyles.Top | AnchorStyles.Bottom | AnchorStyles.Left | AnchorStyles.Right,
            FlatStyle = FlatStyle.Flat,
            BackColor = BgBase,
            ForeColor = TextDim,
            Font = new Font("Segoe UI", 10f, FontStyle.Bold),
            Enabled = false,
            Cursor = Cursors.Hand,
            UseVisualStyleBackColor = false
        };
        _btnCancel.FlatAppearance.BorderColor = Stroke;
        _btnCancel.FlatAppearance.MouseOverBackColor = Stroke;
        _btnCancel.Click += (_, _) => _cts?.Cancel();

        _actionRow.Controls.Add(_btnStart, 0, 0);
        _actionRow.Controls.Add(_btnCancel, 1, 0);

        _cardGrid.Controls.Add(_lblDrivePrompt, 0, 0);
        _cardGrid.Controls.Add(_driveRow, 0, 1);
        _cardGrid.Controls.Add(_optionsRow, 0, 2);
        _cardGrid.Controls.Add(_lblLocal, 0, 3);
        _cardGrid.Controls.Add(_actionRow, 0, 4);
        _card.Controls.Add(_cardGrid);

        // --- Progress area ---
        _statusRow = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            ColumnCount = 2,
            RowCount = 2,
            BackColor = BgBase
        };
        _statusRow.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100f));
        _statusRow.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        _statusRow.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        _statusRow.RowStyles.Add(new RowStyle(SizeType.AutoSize));

        _lblStatus = new Label
        {
            AutoSize = true,
            Dock = DockStyle.Fill,
            ForeColor = Color.White,
            Font = new Font("Segoe UI", 10f, FontStyle.Bold)
        };
        _lblMetrics = new Label
        {
            AutoSize = true,
            RightToLeft = RightToLeft.No,
            ForeColor = Gold,
            TextAlign = ContentAlignment.MiddleRight,
            Font = new Font("Consolas", 9.5f, FontStyle.Bold)
        };
        _bar = new GradientProgressBar
        {
            Dock = DockStyle.Fill
        };
        _statusRow.Controls.Add(_lblStatus, 0, 0);
        _statusRow.Controls.Add(_lblMetrics, 1, 0);
        _statusRow.Controls.Add(_bar, 0, 1);
        _statusRow.SetColumnSpan(_bar, 2);

        // --- Done / Error label ---
        _lblDone = new Label
        {
            AutoSize = true,
            Dock = DockStyle.Fill,
            ForeColor = Success,
            Font = new Font("Segoe UI", 10f, FontStyle.Bold),
            Visible = false
        };

        // --- Log box ---
        _log = new TextBox
        {
            Dock = DockStyle.Fill,
            Multiline = true,
            ReadOnly = true,
            ScrollBars = ScrollBars.Vertical,
            BackColor = BgCard,
            ForeColor = TextDim,
            BorderStyle = BorderStyle.FixedSingle,
            Font = new Font("Consolas", 9f)
        };
        _log.HandleCreated += (_, _) =>
        {
            try { SetWindowTheme(_log.Handle, "DarkMode_Explorer", null); } catch { }
        };

        _root.Controls.Add(_headerPanel, 0, 0);
        _root.Controls.Add(_stepPanel, 0, 1);
        _root.Controls.Add(_card, 0, 2);
        _root.Controls.Add(_statusRow, 0, 3);
        _root.Controls.Add(_lblDone, 0, 4);
        _root.Controls.Add(_log, 0, 5);
        Controls.Add(_root);
    }

    private void ApplyScaledMetrics()
    {
        _root.Padding = new Padding(D(22), D(18), D(22), D(18));

        _headerPanel.Margin = new Padding(0, 0, 0, D(14));
        _lblSub.Margin = new Padding(0, D(4), 0, 0);
        _btnLang.Padding = new Padding(D(14), D(6), D(14), D(6));
        _btnLang.MinimumSize = new Size(D(96), D(36));
        _btnLang.Margin = new Padding(D(12), D(4), D(12), 0);

        _stepPanel.Margin = new Padding(0, 0, 0, D(14));
        for (int i = 0; i < 4; i++)
        {
            _stepLabels[i].Padding = new Padding(D(6), D(8), D(6), D(8));
            _stepLabels[i].Margin = new Padding(D(4), 0, D(4), 0);
            _stepLabels[i].MinimumSize = new Size(0, D(38));
        }

        _card.Margin = new Padding(0, 0, 0, D(14));
        _cardGrid.Padding = new Padding(D(18), D(16), D(18), D(16));
        _lblDrivePrompt.Margin = new Padding(0, 0, 0, D(10));

        _driveRow.Margin = new Padding(0, 0, 0, D(12));
        _comboBorder.Margin = new Padding(0, 0, 0, 0);
        _cmbDrives.ItemHeight = D(30);
        _btnRefresh.Padding = new Padding(D(14), D(4), D(14), D(4));
        _btnRefresh.MinimumSize = new Size(D(104), D(36));
        _btnRefresh.Margin = new Padding(D(8), 0, D(8), 0);

        _optionsRow.Margin = new Padding(0, 0, 0, D(6));
        _chkTestMedia.Margin = new Padding(0, D(4), D(8), D(4));
        _btnLocal.Padding = new Padding(D(12), D(4), D(12), D(4));
        _btnLocal.MinimumSize = new Size(D(156), D(34));
        _btnLocal.Margin = new Padding(D(8), 0, D(8), 0);

        _lblLocal.Margin = new Padding(0, D(2), 0, D(12));

        _btnStart.Padding = new Padding(D(16), D(9), D(16), D(9));
        _btnStart.MinimumSize = new Size(0, D(46));
        _btnStart.Margin = new Padding(0);
        _btnCancel.Padding = new Padding(D(18), D(9), D(18), D(9));
        _btnCancel.MinimumSize = new Size(D(116), D(46));
        _btnCancel.Margin = new Padding(D(8), 0, D(8), 0);

        _statusRow.Margin = new Padding(0, 0, 0, D(8));
        _bar.Height = D(16);
        _bar.Margin = new Padding(0, D(8), 0, D(2));

        _lblDone.Margin = new Padding(0, 0, 0, D(8));
        _log.MinimumSize = new Size(0, D(110));
    }

    private void DrawDriveItem(object sender, DrawItemEventArgs e)
    {
        bool selected = (e.State & DrawItemState.Selected) == DrawItemState.Selected
                     && (e.State & DrawItemState.ComboBoxEdit) != DrawItemState.ComboBoxEdit;
        bool focused = (e.State & DrawItemState.Focus) == DrawItemState.Focus
                    && (e.State & DrawItemState.ComboBoxEdit) == DrawItemState.ComboBoxEdit;

        Color bg = selected ? Stroke : BgBase;
        Color fg = e.Index < 0 ? TextDim : Color.White;

        using (var brush = new SolidBrush(bg))
            e.Graphics.FillRectangle(brush, e.Bounds);

        if (selected || focused)
        {
            var borderRect = new Rectangle(e.Bounds.X, e.Bounds.Y, Math.Max(0, e.Bounds.Width - 1), Math.Max(0, e.Bounds.Height - 1));
            using var pen = new Pen(Cyan, 1);
            e.Graphics.DrawRectangle(pen, borderRect);
        }

        string text = e.Index >= 0
            ? _cmbDrives.Items[e.Index]?.ToString() ?? string.Empty
            : T("ما في فلاشات USB أو كروت SD موصولة...", "No USB drives or SD cards detected...");

        var textBounds = Rectangle.Inflate(e.Bounds, -D(8), 0);
        TextFormatFlags flags = TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis;
        flags |= _ar ? (TextFormatFlags.Right | TextFormatFlags.RightToLeft) : TextFormatFlags.Left;
        TextRenderer.DrawText(e.Graphics, text, _cmbDrives.Font, textBounds, fg, flags);
    }

    private void ApplyLanguage()
    {
        RightToLeft rtl = _ar ? RightToLeft.Yes : RightToLeft.No;
        _root.RightToLeft = rtl;
        _headerPanel.RightToLeft = rtl;
        _stepPanel.RightToLeft = rtl;
        _cardGrid.RightToLeft = rtl;
        _driveRow.RightToLeft = rtl;
        _optionsRow.RightToLeft = rtl;
        _actionRow.RightToLeft = rtl;
        _statusRow.RightToLeft = rtl;
        _log.RightToLeft = rtl;
        _cmbDrives.RightToLeft = rtl;
        _chkTestMedia.RightToLeft = rtl;
        _chkTestMedia.CheckAlign = _ar ? ContentAlignment.MiddleRight : ContentAlignment.MiddleLeft;
        _chkTestMedia.TextAlign = _ar ? ContentAlignment.MiddleRight : ContentAlignment.MiddleLeft;

        // Keep brand title and numeric metrics LTR internally so word/symbol order stays natural.
        _lblTitle.RightToLeft = RightToLeft.No;
        _lblTitle.TextAlign = _ar ? ContentAlignment.MiddleRight : ContentAlignment.MiddleLeft;
        _lblMetrics.RightToLeft = RightToLeft.No;

        ContentAlignment align = _ar ? ContentAlignment.MiddleRight : ContentAlignment.MiddleLeft;
        _lblSub.TextAlign = align;
        _lblDrivePrompt.TextAlign = align;
        _lblLocal.TextAlign = align;
        _lblStatus.TextAlign = align;
        _lblDone.TextAlign = align;

        _btnRefresh.Margin = _ar ? new Padding(0, 0, D(8), 0) : new Padding(D(8), 0, 0, 0);
        _btnLocal.Margin = _ar ? new Padding(0, 0, D(8), 0) : new Padding(D(8), 0, 0, 0);
        _btnCancel.Margin = _ar ? new Padding(0, 0, D(8), 0) : new Padding(D(8), 0, 0, 0);
        _btnLang.Margin = _ar ? new Padding(0, D(4), D(12), 0) : new Padding(D(12), D(4), 0, 0);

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
            "اختار فلاشة USB أو كرت ذاكرة SD (16GB أو أكتر) — كل شي عليها رح ينمسح:",
            "Select USB drive or SD card (16 GB or larger) — everything on it will be erased:");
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

        _cmbDrives.Invalidate();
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
            _cmbDrives.Invalidate();
            AppendLog(T($"تم العثور على {drives.Count} فلاشة/كرت ذاكرة (USB/SD).", $"Found {drives.Count} removable drive(s) (USB/SD)."));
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
            MessageBox.Show(this, T("وصل فلاشة USB أو كرت ذاكرة SD أولاً واضغط تحديث.", "Plug in a USB drive or SD card and click Refresh."), "Vixen OS", MessageBoxButtons.OK, MessageBoxIcon.Warning);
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
        var lockedVolumes = new List<SafeFileHandle>();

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
                await Task.Run(() => StreamFlasher.RunMediaHealthCheck(drive.DevicePath, drive.SizeBytes, 16, 1 * 1024 * 1024, mediaProg, ct), ct);
                AppendLog("Media health check PASSED.");
            }

            // Step 2: Download from GitHub (with persistent SHA-256 cache & 6 parallel streams)
            if (string.IsNullOrEmpty(sourcePath))
            {
                SetActiveStep(1);
                SetProgress(0, T("عم ندور على أحدث نسخة على GitHub...", "Checking latest release on GitHub..."));
                using var http = ReleaseClient.CreateFastHttpClient();
                var rel = await ReleaseClient.FetchLatestReleaseAsync(http, ct);
                AppendLog($"Found release {rel.TagName}: {rel.ImageFileName} ({rel.ImageSizeBytes / (1024.0 * 1024.0):F0} MiB)");
                var sums = await ReleaseClient.FetchChecksumsAsync(http, rel.ChecksumsDownloadUrl, ct);
                if (!sums.TryGetValue(rel.ImageFileName, out string expectedSha))
                    throw new InvalidDataException($"Checksum for {rel.ImageFileName} missing from SHA256SUMS.");

                string cachePath = ReleaseClient.GetCachePath(rel.ImageFileName);
                if (await ReleaseClient.VerifyExistingFileAsync(cachePath, expectedSha, ct))
                {
                    AppendLog(T("تم إيجاد نسخة محفوظة ومطابقة لـ SHA-256 — تخطّي التحميل!", "Verified cached image found — skipping download!"));
                    SetProgress(100, T("نسخة محفوظة جاهزة!", "Cached image ready!"));
                    sourcePath = cachePath;
                }
                else
                {
                    AppendLog("Downloading with 4 parallel resumable streams (16 MiB chunks)...");
                    var dlProg = new Progress<DownloadProgress>(p =>
                    {
                        int pct = p.TotalBytes > 0 ? (int)(p.BytesDone * 100.0 / p.TotalBytes) : 0;
                        SetProgress(pct, T($"عم نحمّل {rel.ImageFileName}...", $"Downloading {rel.ImageFileName}..."), p.MBps);
                    });
                    await ReleaseClient.DownloadWithVerifyAsync(http, rel.ImageDownloadUrl, cachePath, expectedSha, dlProg, ct);
                    sourcePath = cachePath;
                    AppendLog($"Download verified & cached at {cachePath} (SHA-256={expectedSha[..16]}...).");
                }
            }

            // Re-lock and freshly dismount all volumes right before raw write so Windows doesn't interfere.
            foreach (var h in lockedVolumes) { try { h.Dispose(); } catch { } }
            lockedVolumes.Clear();
            foreach (var vp in DiskSafety.GetVolumePathsForDisk(drive.DiskNumber))
            {
                try { lockedVolumes.Add(MediaEngine.LockAndDismount(vp, force: true)); }
                catch (Exception ex) { AppendLog($"Note: volume re-lock skipped for {vp}: {ex.Message}"); }
            }

            // Step 3: Stream decompress/write + cold verify
            SetActiveStep(2);
            SetProgress(0, T("عم نكتب الصورة عالفلاشة ونتحقق منها...", "Writing and verifying image..."));
            AppendLog($"Streaming {Path.GetFileName(sourcePath)} -> {drive.DevicePath} (no-buffering, write-through)...");
            var flashProg = new Progress<StepProgress>(p => SetProgress(p.Percent, p.Detail, p.MBps));
            var result = await Task.Run(() => StreamFlasher.FlashAndVerifyStream(sourcePath, drive.DevicePath, drive.SizeBytes, 1 * 1024 * 1024, flashProg, ct), ct);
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
