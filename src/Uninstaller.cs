using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.Management;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: AssemblyTitle("XAMPP Apache Monitor Uninstaller")]
[assembly: AssemblyDescription("Uninstaller for XAMPP Apache Monitor")]
[assembly: AssemblyProduct("XAMPP Apache Monitor")]
[assembly: AssemblyCompany("leon ferdian")]
[assembly: AssemblyCopyright("Copyright (c) 2026 leon ferdian")]

namespace XamppApacheMonitor.Uninstaller
{
    internal static class NativeMethods
    {
        [DllImport("user32.dll")]
        public static extern bool ReleaseCapture();

        [DllImport("user32.dll")]
        public static extern IntPtr SendMessage(IntPtr hWnd, int msg, int wParam, int lParam);

        [DllImport("dwmapi.dll")]
        public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);
    }

    internal static class UninstallEngine
    {
        public const string AppName = "XAMPP Apache Monitor";
        public const string RegUninstallKey = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\XamppApacheMonitor";
        public const string RegRunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
        public const string RegRunValue = "XamppApacheMonitor";

        private static readonly string[] KnownFiles = new string[]
        {
            "ApacheMonitor.exe",
            "ApacheMonitor.ps1",
            "ApacheControl.vbs",
            "app.ico",
            "config.json",
            "LICENSE",
            "README.md"
        };

        public static void StopRunningMonitor()
        {
            int selfPid = Process.GetCurrentProcess().Id;

            try
            {
                using (ManagementObjectSearcher searcher = new ManagementObjectSearcher(
                    "SELECT ProcessId, CommandLine FROM Win32_Process WHERE Name = 'powershell.exe'"))
                {
                    foreach (ManagementObject obj in searcher.Get())
                    {
                        try
                        {
                            object cmdObj = obj["CommandLine"];
                            string cmd = cmdObj != null ? cmdObj.ToString() : string.Empty;
                            if (cmd.IndexOf("ApacheMonitor.ps1", StringComparison.OrdinalIgnoreCase) >= 0)
                            {
                                int pid = Convert.ToInt32(obj["ProcessId"]);
                                if (pid != selfPid)
                                {
                                    KillProcessSafe(pid);
                                }
                            }
                        }
                        catch
                        {
                            // Ignore individual process access failures
                        }
                    }
                }
            }
            catch
            {
                // Ignore WMI query errors
            }

            try
            {
                Process[] launchers = Process.GetProcessesByName("ApacheMonitor");
                foreach (Process p in launchers)
                {
                    try
                    {
                        if (p.Id != selfPid)
                        {
                            p.Kill();
                            p.WaitForExit(2000);
                        }
                    }
                    catch
                    {
                        // Ignore access/exit errors
                    }
                    finally
                    {
                        p.Dispose();
                    }
                }
            }
            catch
            {
                // Ignore process enumeration errors
            }

            Thread.Sleep(250);
        }

        private static void KillProcessSafe(int pid)
        {
            try
            {
                using (Process p = Process.GetProcessById(pid))
                {
                    p.Kill();
                    p.WaitForExit(2000);
                }
            }
            catch
            {
                // Process already exited or access denied
            }
        }

        public static void PerformUninstall(string installDir)
        {
            string cleanDir = Path.GetFullPath(installDir).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);

            // 1. Stop running monitor instances (never touches httpd.exe)
            StopRunningMonitor();

            // 2. Remove auto-start Run registry value
            try
            {
                using (RegistryKey runKey = Registry.CurrentUser.OpenSubKey(RegRunKey, true))
                {
                    if (runKey != null && runKey.GetValue(RegRunValue) != null)
                    {
                        runKey.DeleteValue(RegRunValue, false);
                    }
                }
            }
            catch
            {
            }

            // 3. Remove Desktop shortcut
            try
            {
                string desktopShortcut = Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory),
                    AppName + ".lnk"
                );
                if (File.Exists(desktopShortcut))
                {
                    File.Delete(desktopShortcut);
                }
            }
            catch
            {
            }

            // 4. Remove Start Menu folder
            try
            {
                string startMenuDir = Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.Programs),
                    AppName
                );
                if (Directory.Exists(startMenuDir))
                {
                    Directory.Delete(startMenuDir, true);
                }
            }
            catch
            {
            }

            // 5. Remove Uninstall registry entry
            try
            {
                Registry.CurrentUser.DeleteSubKeyTree(RegUninstallKey, false);
            }
            catch
            {
            }

            // 6. Remove known installed files
            foreach (string fileName in KnownFiles)
            {
                try
                {
                    string filePath = Path.Combine(cleanDir, fileName);
                    if (File.Exists(filePath))
                    {
                        File.SetAttributes(filePath, FileAttributes.Normal);
                        File.Delete(filePath);
                    }
                }
                catch
                {
                }
            }

            // 7. Safely schedule deletion of install directory including Uninstall.exe
            if (IsSafeToDeleteDirectory(cleanDir))
            {
                try
                {
                    ProcessStartInfo psi = new ProcessStartInfo();
                    psi.FileName = "cmd.exe";
                    psi.Arguments = string.Format("/c ping 127.0.0.1 -n 3 > nul & rd /s /q \"{0}\"", cleanDir);
                    psi.UseShellExecute = false;
                    psi.CreateNoWindow = true;
                    psi.WindowStyle = ProcessWindowStyle.Hidden;
                    Process.Start(psi);
                }
                catch
                {
                }
            }
        }

        private static bool IsSafeToDeleteDirectory(string dir)
        {
            if (string.IsNullOrEmpty(dir)) return false;

            string full;
            try
            {
                full = Path.GetFullPath(dir).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
            }
            catch
            {
                return false;
            }

            string root = Path.GetPathRoot(full);
            if (!string.IsNullOrEmpty(root))
            {
                string cleanRoot = root.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
                if (string.Equals(full, cleanRoot, StringComparison.OrdinalIgnoreCase)) return false;
            }

            string[] protectedDirs = new string[]
            {
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs"),
                Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),
                Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86),
                Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),
                Environment.GetFolderPath(Environment.SpecialFolder.Windows),
                Environment.GetFolderPath(Environment.SpecialFolder.System)
            };

            foreach (string pDir in protectedDirs)
            {
                if (!string.IsNullOrEmpty(pDir))
                {
                    string cleanP = Path.GetFullPath(pDir).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
                    if (string.Equals(full, cleanP, StringComparison.OrdinalIgnoreCase))
                    {
                        return false;
                    }
                }
            }

            string uninstExe = Path.Combine(full, "Uninstall.exe");
            return File.Exists(uninstExe);
        }
    }

    internal sealed class UninstallForm : Form
    {
        private static readonly Color cBg = Color.FromArgb(15, 23, 42);
        private static readonly Color cHeader = Color.FromArgb(11, 17, 32);
        private static readonly Color cCard = Color.FromArgb(30, 41, 59);
        private static readonly Color cBorder = Color.FromArgb(51, 65, 85);
        private static readonly Color cText = Color.FromArgb(248, 250, 252);
        private static readonly Color cTextSub = Color.FromArgb(203, 213, 225);
        private static readonly Color cMuted = Color.FromArgb(148, 163, 184);
        private static readonly Color cRed = Color.FromArgb(220, 38, 38);
        private static readonly Color cRedHover = Color.FromArgb(239, 68, 68);
        private static readonly Color cSlateBtn = Color.FromArgb(51, 65, 85);
        private static readonly Color cSlateHover = Color.FromArgb(71, 85, 105);

        private readonly string _installDir;
        private bool _useFallbackBorder;
        private Icon _appIcon;
        private Bitmap _headerIconBmp;

        public UninstallForm(string installDir)
        {
            _installDir = installDir;

            this.Text = "Uninstall " + UninstallEngine.AppName;
            this.ClientSize = new Size(430, 220);
            this.FormBorderStyle = FormBorderStyle.None;
            this.StartPosition = FormStartPosition.CenterScreen;
            this.BackColor = cBg;
            this.Font = new Font("Segoe UI", 9F);
            this.MaximizeBox = false;
            this.MinimizeBox = false;

            try
            {
                _appIcon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
                if (_appIcon != null)
                {
                    this.Icon = _appIcon;
                    _headerIconBmp = _appIcon.ToBitmap();
                }
            }
            catch
            {
            }

            BuildUi();
        }

        private void BuildUi()
        {
            Panel header = new Panel();
            header.Dock = DockStyle.Top;
            header.Height = 40;
            header.BackColor = cHeader;
            header.Paint += delegate(object s, PaintEventArgs e)
            {
                using (Pen pen = new Pen(cCard, 1))
                {
                    e.Graphics.DrawLine(pen, 0, header.Height - 1, header.Width, header.Height - 1);
                }
            };
            this.Controls.Add(header);

            MouseEventHandler dragHandler = delegate(object s, MouseEventArgs e)
            {
                if (e.Button == MouseButtons.Left)
                {
                    NativeMethods.ReleaseCapture();
                    NativeMethods.SendMessage(this.Handle, 0xA1, 0x2, 0);
                }
            };
            header.MouseDown += dragHandler;

            int titleX = 16;
            if (_headerIconBmp != null)
            {
                PictureBox pic = new PictureBox();
                pic.Image = _headerIconBmp;
                pic.SizeMode = PictureBoxSizeMode.StretchImage;
                pic.BackColor = cHeader;
                pic.Location = new Point(14, 11);
                pic.Size = new Size(18, 18);
                pic.MouseDown += dragHandler;
                header.Controls.Add(pic);
                titleX = 38;
            }

            Label lblTitle = new Label();
            lblTitle.Text = "Uninstall " + UninstallEngine.AppName;
            lblTitle.Font = new Font("Segoe UI", 9.5F, FontStyle.Bold);
            lblTitle.ForeColor = Color.FromArgb(226, 232, 240);
            lblTitle.Location = new Point(titleX, 10);
            lblTitle.Size = new Size(340, 22);
            lblTitle.MouseDown += dragHandler;
            header.Controls.Add(lblTitle);

            Button btnClose = new Button();
            btnClose.Text = "\u00D7";
            btnClose.Font = new Font("Segoe UI", 11F, FontStyle.Regular);
            btnClose.Location = new Point(392, 8);
            btnClose.Size = new Size(28, 24);
            btnClose.FlatStyle = FlatStyle.Flat;
            btnClose.FlatAppearance.BorderSize = 0;
            btnClose.BackColor = cHeader;
            btnClose.ForeColor = cMuted;
            btnClose.Cursor = Cursors.Hand;
            btnClose.TabStop = false;
            btnClose.MouseEnter += delegate { btnClose.BackColor = cRed; btnClose.ForeColor = cText; };
            btnClose.MouseLeave += delegate { btnClose.BackColor = cHeader; btnClose.ForeColor = cMuted; };
            btnClose.Click += delegate { this.DialogResult = DialogResult.Cancel; this.Close(); };
            header.Controls.Add(btnClose);

            Panel card = new Panel();
            card.Location = new Point(16, 56);
            card.Size = new Size(398, 100);
            card.BackColor = cBg;
            card.Paint += delegate(object s, PaintEventArgs e)
            {
                e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
                using (GraphicsPath path = CreateRoundedRect(0, 0, card.Width - 1, card.Height - 1, 10))
                using (SolidBrush fill = new SolidBrush(cCard))
                using (Pen border = new Pen(cBorder, 1))
                {
                    e.Graphics.FillPath(fill, path);
                    e.Graphics.DrawPath(border, path);
                }
            };
            this.Controls.Add(card);

            Label lblPrompt = new Label();
            lblPrompt.Text = "Remove " + UninstallEngine.AppName + " from this location?";
            lblPrompt.Font = new Font("Segoe UI", 9.5F, FontStyle.Bold);
            lblPrompt.ForeColor = cText;
            lblPrompt.BackColor = cCard;
            lblPrompt.Location = new Point(16, 14);
            lblPrompt.Size = new Size(366, 20);
            card.Controls.Add(lblPrompt);

            Label lblDir = new Label();
            lblDir.Text = _installDir;
            lblDir.Font = new Font("Segoe UI", 8.25F);
            lblDir.ForeColor = cTextSub;
            lblDir.BackColor = cCard;
            lblDir.Location = new Point(16, 38);
            lblDir.Size = new Size(366, 20);
            lblDir.AutoEllipsis = true;
            card.Controls.Add(lblDir);

            Label lblNote = new Label();
            lblNote.Text = "Apache (httpd.exe) and your XAMPP installation will NOT be affected.";
            lblNote.Font = new Font("Segoe UI", 8.25F);
            lblNote.ForeColor = Color.FromArgb(110, 231, 183);
            lblNote.BackColor = cCard;
            lblNote.Location = new Point(16, 66);
            lblNote.Size = new Size(366, 20);
            card.Controls.Add(lblNote);

            Button btnCancel = new Button();
            btnCancel.Text = "Cancel";
            btnCancel.Font = new Font("Segoe UI", 9F, FontStyle.Bold);
            btnCancel.Location = new Point(214, 170);
            btnCancel.Size = new Size(94, 34);
            btnCancel.FlatStyle = FlatStyle.Flat;
            btnCancel.FlatAppearance.BorderSize = 0;
            btnCancel.BackColor = cSlateBtn;
            btnCancel.ForeColor = cText;
            btnCancel.Cursor = Cursors.Hand;
            btnCancel.TabStop = false;
            btnCancel.MouseEnter += delegate { btnCancel.BackColor = cSlateHover; };
            btnCancel.MouseLeave += delegate { btnCancel.BackColor = cSlateBtn; };
            btnCancel.Click += delegate { this.DialogResult = DialogResult.Cancel; this.Close(); };
            this.Controls.Add(btnCancel);

            Button btnUninstall = new Button();
            btnUninstall.Text = "Uninstall";
            btnUninstall.Font = new Font("Segoe UI", 9F, FontStyle.Bold);
            btnUninstall.Location = new Point(318, 170);
            btnUninstall.Size = new Size(96, 34);
            btnUninstall.FlatStyle = FlatStyle.Flat;
            btnUninstall.FlatAppearance.BorderSize = 0;
            btnUninstall.BackColor = cRed;
            btnUninstall.ForeColor = cText;
            btnUninstall.Cursor = Cursors.Hand;
            btnUninstall.TabStop = false;
            btnUninstall.MouseEnter += delegate { btnUninstall.BackColor = cRedHover; };
            btnUninstall.MouseLeave += delegate { btnUninstall.BackColor = cRed; };
            btnUninstall.Click += delegate
            {
                btnUninstall.Enabled = false;
                btnCancel.Enabled = false;
                btnUninstall.Text = "Removing...";
                Application.DoEvents();

                UninstallEngine.PerformUninstall(_installDir);
                this.DialogResult = DialogResult.OK;
                this.Close();
            };
            this.Controls.Add(btnUninstall);

            this.Shown += delegate
            {
                try
                {
                    int roundPref = 2;
                    int borderColor = 0x00554133;
                    NativeMethods.DwmSetWindowAttribute(this.Handle, 33, ref roundPref, 4);
                    int hr = NativeMethods.DwmSetWindowAttribute(this.Handle, 34, ref borderColor, 4);
                    if (hr != 0) { _useFallbackBorder = true; this.Invalidate(); }
                }
                catch
                {
                    _useFallbackBorder = true;
                    this.Invalidate();
                }
            };

            this.Paint += delegate(object s, PaintEventArgs e)
            {
                if (_useFallbackBorder)
                {
                    using (Pen pen = new Pen(cBorder, 1))
                    {
                        e.Graphics.DrawRectangle(pen, 0, 0, this.Width - 1, this.Height - 1);
                    }
                }
            };
        }

        private static GraphicsPath CreateRoundedRect(float x, float y, float width, float height, float radius)
        {
            GraphicsPath path = new GraphicsPath();
            float d = radius * 2F;
            path.AddArc(x, y, d, d, 180, 90);
            path.AddArc(x + width - d, y, d, d, 270, 90);
            path.AddArc(x + width - d, y + height - d, d, d, 0, 90);
            path.AddArc(x, y + height - d, d, d, 90, 90);
            path.CloseFigure();
            return path;
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                if (_headerIconBmp != null) { _headerIconBmp.Dispose(); _headerIconBmp = null; }
                if (_appIcon != null) { _appIcon.Dispose(); _appIcon = null; }
            }
            base.Dispose(disposing);
        }
    }

    internal static class Program
    {
        [STAThread]
        private static int Main(string[] args)
        {
            bool silent = false;
            if (args != null)
            {
                foreach (string arg in args)
                {
                    if (string.Equals(arg, "/S", StringComparison.OrdinalIgnoreCase) ||
                        string.Equals(arg, "--silent", StringComparison.OrdinalIgnoreCase))
                    {
                        silent = true;
                    }
                }
            }

            string installDir = AppDomain.CurrentDomain.BaseDirectory.TrimEnd(
                Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);

            if (silent)
            {
                UninstallEngine.PerformUninstall(installDir);
                return 0;
            }

            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);

            using (UninstallForm form = new UninstallForm(installDir))
            {
                if (form.ShowDialog() == DialogResult.OK)
                {
                    MessageBox.Show(
                        UninstallEngine.AppName + " has been uninstalled.",
                        UninstallEngine.AppName,
                        MessageBoxButtons.OK,
                        MessageBoxIcon.Information
                    );
                }
            }
            return 0;
        }
    }
}
