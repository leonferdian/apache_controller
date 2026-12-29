using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.IO.Compression;
using System.Management;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: AssemblyTitle("XAMPP Apache Monitor Setup")]
[assembly: AssemblyDescription("Per-user installer for XAMPP Apache Monitor")]
[assembly: AssemblyProduct("XAMPP Apache Monitor")]
[assembly: AssemblyCompany("leon ferdian")]
[assembly: AssemblyCopyright("Copyright (c) 2026 leon ferdian")]

namespace XamppApacheMonitor.Setup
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

    internal sealed class InstallOptions
    {
        public bool Silent;
        public string InstallDir;
        public string XamppDir;
        public bool CreateStartMenu = true;
        public bool CreateDesktop = true;
        public bool AutoStart;
        public bool LaunchAfter = true;
    }

    internal static class InstallerEngine
    {
        public const string AppName = "XAMPP Apache Monitor";
        public const string Publisher = "leon ferdian";
        public const string RepoUrl = "https://github.com/leonferdian/apache_controller";
        public const string RegUninstallKey = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\XamppApacheMonitor";
        public const string RegRunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
        public const string RegRunValue = "XamppApacheMonitor";

        public static string GetAppVersion()
        {
            Version v = Assembly.GetExecutingAssembly().GetName().Version;
            if (v == null) return "1.0.0";
            return string.Format("{0}.{1}.{2}", v.Major, v.Minor, v.Build);
        }

        public static string GetDefaultInstallDir()
        {
            try
            {
                using (RegistryKey key = Registry.CurrentUser.OpenSubKey(RegUninstallKey, false))
                {
                    if (key != null)
                    {
                        object existing = key.GetValue("InstallLocation");
                        if (existing != null)
                        {
                            string existingDir = existing.ToString().Trim();
                            if (!string.IsNullOrEmpty(existingDir))
                            {
                                return existingDir;
                            }
                        }
                    }
                }
            }
            catch
            {
            }

            return Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                @"Programs\" + AppName
            );
        }

        public static string GetExistingConfigValue(string installDir, string keyName)
        {
            try
            {
                string configPath = Path.Combine(installDir, "config.json");
                if (!File.Exists(configPath)) return null;

                string json = File.ReadAllText(configPath, Encoding.UTF8);
                Match m = Regex.Match(
                    json,
                    "\"" + Regex.Escape(keyName) + "\"\\s*:\\s*\"((?:\\\\.|[^\"])*)\"",
                    RegexOptions.IgnoreCase
                );
                if (m.Success)
                {
                    return UnescapeJsonString(m.Groups[1].Value);
                }
            }
            catch
            {
            }
            return null;
        }

        public static int GetExistingConfigInt(string installDir, string keyName, int defaultValue)
        {
            try
            {
                string configPath = Path.Combine(installDir, "config.json");
                if (!File.Exists(configPath)) return defaultValue;

                string json = File.ReadAllText(configPath, Encoding.UTF8);
                Match m = Regex.Match(
                    json,
                    "\"" + Regex.Escape(keyName) + "\"\\s*:\\s*(\\d+)",
                    RegexOptions.IgnoreCase
                );
                int parsed;
                if (m.Success && int.TryParse(m.Groups[1].Value, out parsed) && parsed > 0)
                {
                    return parsed;
                }
            }
            catch
            {
            }
            return defaultValue;
        }

        public static bool IsAutoStartEnabled()
        {
            try
            {
                using (RegistryKey key = Registry.CurrentUser.OpenSubKey(RegRunKey, false))
                {
                    return key != null && key.GetValue(RegRunValue) != null;
                }
            }
            catch
            {
                return false;
            }
        }

        public static bool HasXamppHttpd(string xamppDir)
        {
            if (string.IsNullOrEmpty(xamppDir)) return false;
            try
            {
                string httpd = Path.Combine(xamppDir.Trim(), @"apache\bin\httpd.exe");
                return File.Exists(httpd);
            }
            catch
            {
                return false;
            }
        }

        public static void RunInstall(InstallOptions opts, Action<int, string> reportProgress)
        {
            Action<int, string> report = delegate(int pct, string msg)
            {
                if (reportProgress != null) reportProgress(pct, msg);
            };

            string installDir = (opts.InstallDir ?? string.Empty).Trim();
            if (string.IsNullOrEmpty(installDir))
            {
                throw new InvalidOperationException("Please specify a valid installation directory.");
            }
            installDir = Path.GetFullPath(installDir).TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);

            string xamppDir = (opts.XamppDir ?? "C:\\xampp").Trim();
            if (string.IsNullOrEmpty(xamppDir)) xamppDir = "C:\\xampp";

            // Preserve custom config values on upgrade
            string existingServiceUrl = GetExistingConfigValue(installDir, "serviceUrl");
            string serviceUrl = !string.IsNullOrEmpty(existingServiceUrl) ? existingServiceUrl : "http://localhost";
            int actionTimeout = GetExistingConfigInt(installDir, "actionTimeout", 10);

            report(10, "Closing running monitor instances...");
            StopRunningMonitor();

            report(25, "Creating installation directory...");
            Directory.CreateDirectory(installDir);

            report(40, "Extracting application files...");
            ExtractPayload(installDir);

            report(65, "Writing configuration...");
            WriteConfigFile(installDir, xamppDir, serviceUrl, actionTimeout);

            string exePath = Path.Combine(installDir, "ApacheMonitor.exe");
            string uninstPath = Path.Combine(installDir, "Uninstall.exe");
            string icoPath = Path.Combine(installDir, "app.ico");

            report(78, "Creating shortcuts...");
            if (opts.CreateStartMenu)
            {
                string startMenuDir = Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.Programs),
                    AppName
                );
                Directory.CreateDirectory(startMenuDir);
                CreateShortcut(
                    Path.Combine(startMenuDir, AppName + ".lnk"),
                    exePath,
                    installDir,
                    icoPath,
                    "Launch XAMPP Apache Controller & Live Tray Monitor"
                );
                CreateShortcut(
                    Path.Combine(startMenuDir, "Uninstall " + AppName + ".lnk"),
                    uninstPath,
                    installDir,
                    icoPath,
                    "Uninstall " + AppName
                );
            }

            if (opts.CreateDesktop)
            {
                string desktopShortcut = Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory),
                    AppName + ".lnk"
                );
                CreateShortcut(
                    desktopShortcut,
                    exePath,
                    installDir,
                    icoPath,
                    "Launch XAMPP Apache Controller & Live Tray Monitor"
                );
            }

            report(88, "Configuring startup preference...");
            using (RegistryKey runKey = Registry.CurrentUser.CreateSubKey(RegRunKey))
            {
                if (runKey != null)
                {
                    if (opts.AutoStart)
                    {
                        runKey.SetValue(RegRunValue, "\"" + exePath + "\"", RegistryValueKind.String);
                    }
                    else if (runKey.GetValue(RegRunValue) != null)
                    {
                        runKey.DeleteValue(RegRunValue, false);
                    }
                }
            }

            report(95, "Registering application with Windows...");
            WriteUninstallRegistry(installDir, icoPath, uninstPath);

            if (opts.LaunchAfter && File.Exists(exePath))
            {
                report(98, "Launching " + AppName + "...");
                try
                {
                    ProcessStartInfo psi = new ProcessStartInfo();
                    psi.FileName = exePath;
                    psi.WorkingDirectory = installDir;
                    psi.UseShellExecute = true;
                    Process.Start(psi);
                }
                catch
                {
                }
            }

            report(100, "Installation complete.");
        }

        private static void StopRunningMonitor()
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
                        }
                    }
                }
            }
            catch
            {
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
                    }
                    finally
                    {
                        p.Dispose();
                    }
                }
            }
            catch
            {
            }

            Thread.Sleep(200);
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
            }
        }

        private static void ExtractPayload(string installDir)
        {
            Assembly asm = Assembly.GetExecutingAssembly();
            using (Stream stream = asm.GetManifestResourceStream("payload.zip"))
            {
                if (stream == null)
                {
                    throw new InvalidOperationException("Embedded payload.zip resource was not found.");
                }

                using (ZipArchive archive = new ZipArchive(stream, ZipArchiveMode.Read))
                {
                    string fullInstallDir = Path.GetFullPath(installDir) + Path.DirectorySeparatorChar;
                    foreach (ZipArchiveEntry entry in archive.Entries)
                    {
                        string relPath = entry.FullName.Replace('/', Path.DirectorySeparatorChar);
                        if (string.IsNullOrEmpty(relPath)) continue;

                        string destPath = Path.GetFullPath(Path.Combine(installDir, relPath));
                        if (!destPath.StartsWith(fullInstallDir, StringComparison.OrdinalIgnoreCase))
                        {
                            throw new InvalidOperationException("Unsafe archive entry path: " + entry.FullName);
                        }

                        if (string.IsNullOrEmpty(entry.Name))
                        {
                            Directory.CreateDirectory(destPath);
                        }
                        else
                        {
                            string parent = Path.GetDirectoryName(destPath);
                            if (!string.IsNullOrEmpty(parent)) Directory.CreateDirectory(parent);
                            entry.ExtractToFile(destPath, true);
                        }
                    }
                }
            }
        }

        private static void WriteConfigFile(string installDir, string xamppDir, string serviceUrl, int actionTimeout)
        {
            StringBuilder sb = new StringBuilder();
            sb.AppendLine("{");
            sb.AppendLine("  \"xamppPath\": \"" + EscapeJsonString(xamppDir) + "\",");
            sb.AppendLine("  \"serviceUrl\": \"" + EscapeJsonString(serviceUrl) + "\",");
            sb.AppendLine("  \"actionTimeout\": " + actionTimeout);
            sb.AppendLine("}");

            string configPath = Path.Combine(installDir, "config.json");
            File.WriteAllText(configPath, sb.ToString(), new UTF8Encoding(false));
        }

        private static string EscapeJsonString(string value)
        {
            if (value == null) return string.Empty;
            StringBuilder sb = new StringBuilder(value.Length + 8);
            foreach (char c in value)
            {
                switch (c)
                {
                    case '\\': sb.Append("\\\\"); break;
                    case '"': sb.Append("\\\""); break;
                    case '\b': sb.Append("\\b"); break;
                    case '\f': sb.Append("\\f"); break;
                    case '\n': sb.Append("\\n"); break;
                    case '\r': sb.Append("\\r"); break;
                    case '\t': sb.Append("\\t"); break;
                    default: sb.Append(c); break;
                }
            }
            return sb.ToString();
        }

        private static string UnescapeJsonString(string value)
        {
            if (string.IsNullOrEmpty(value)) return value;
            StringBuilder sb = new StringBuilder(value.Length);
            for (int i = 0; i < value.Length; i++)
            {
                char c = value[i];
                if (c == '\\' && i + 1 < value.Length)
                {
                    char next = value[i + 1];
                    switch (next)
                    {
                        case '\\': sb.Append('\\'); i++; break;
                        case '"': sb.Append('"'); i++; break;
                        case '/': sb.Append('/'); i++; break;
                        case 'b': sb.Append('\b'); i++; break;
                        case 'f': sb.Append('\f'); i++; break;
                        case 'n': sb.Append('\n'); i++; break;
                        case 'r': sb.Append('\r'); i++; break;
                        case 't': sb.Append('\t'); i++; break;
                        default: sb.Append(next); i++; break;
                    }
                }
                else
                {
                    sb.Append(c);
                }
            }
            return sb.ToString();
        }

        private static void CreateShortcut(string shortcutPath, string targetPath, string workingDir, string iconPath, string description)
        {
            Type shellType = Type.GetTypeFromProgID("WScript.Shell");
            if (shellType == null) return;

            object shell = Activator.CreateInstance(shellType);
            object shortcut = null;
            try
            {
                shortcut = shellType.InvokeMember(
                    "CreateShortcut",
                    BindingFlags.InvokeMethod,
                    null,
                    shell,
                    new object[] { shortcutPath }
                );
                Type scType = shortcut.GetType();
                scType.InvokeMember("TargetPath", BindingFlags.SetProperty, null, shortcut, new object[] { targetPath });
                scType.InvokeMember("WorkingDirectory", BindingFlags.SetProperty, null, shortcut, new object[] { workingDir });
                scType.InvokeMember("Description", BindingFlags.SetProperty, null, shortcut, new object[] { description });
                if (File.Exists(iconPath))
                {
                    scType.InvokeMember("IconLocation", BindingFlags.SetProperty, null, shortcut, new object[] { iconPath + ",0" });
                }
                scType.InvokeMember("Save", BindingFlags.InvokeMethod, null, shortcut, null);
            }
            finally
            {
                if (shortcut != null && Marshal.IsComObject(shortcut)) Marshal.ReleaseComObject(shortcut);
                if (shell != null && Marshal.IsComObject(shell)) Marshal.ReleaseComObject(shell);
            }
        }

        private static void WriteUninstallRegistry(string installDir, string icoPath, string uninstPath)
        {
            long totalBytes = 0;
            try
            {
                string[] files = Directory.GetFiles(installDir, "*", SearchOption.AllDirectories);
                foreach (string f in files)
                {
                    try { totalBytes += new FileInfo(f).Length; } catch { }
                }
            }
            catch
            {
            }
            int estimatedKb = (int)Math.Max(1, (totalBytes + 1023) / 1024);

            using (RegistryKey key = Registry.CurrentUser.CreateSubKey(RegUninstallKey))
            {
                if (key == null) return;
                key.SetValue("DisplayName", AppName, RegistryValueKind.String);
                key.SetValue("DisplayVersion", GetAppVersion(), RegistryValueKind.String);
                key.SetValue("Publisher", Publisher, RegistryValueKind.String);
                key.SetValue("DisplayIcon", icoPath, RegistryValueKind.String);
                key.SetValue("InstallLocation", installDir, RegistryValueKind.String);
                key.SetValue("UninstallString", "\"" + uninstPath + "\"", RegistryValueKind.String);
                key.SetValue("QuietUninstallString", "\"" + uninstPath + "\" /S", RegistryValueKind.String);
                key.SetValue("URLInfoAbout", RepoUrl, RegistryValueKind.String);
                key.SetValue("InstallDate", DateTime.Now.ToString("yyyyMMdd"), RegistryValueKind.String);
                key.SetValue("EstimatedSize", estimatedKb, RegistryValueKind.DWord);
                key.SetValue("NoModify", 1, RegistryValueKind.DWord);
                key.SetValue("NoRepair", 1, RegistryValueKind.DWord);
            }
        }
    }

    internal sealed class SetupForm : Form
    {
        private static readonly Color cBg = Color.FromArgb(15, 23, 42);
        private static readonly Color cHeader = Color.FromArgb(11, 17, 32);
        private static readonly Color cCard = Color.FromArgb(30, 41, 59);
        private static readonly Color cInput = Color.FromArgb(15, 23, 42);
        private static readonly Color cBorder = Color.FromArgb(51, 65, 85);
        private static readonly Color cText = Color.FromArgb(248, 250, 252);
        private static readonly Color cTextSub = Color.FromArgb(203, 213, 225);
        private static readonly Color cMuted = Color.FromArgb(148, 163, 184);
        private static readonly Color cGreen = Color.FromArgb(5, 150, 105);
        private static readonly Color cGreenHover = Color.FromArgb(16, 185, 129);
        private static readonly Color cGreenText = Color.FromArgb(110, 231, 183);
        private static readonly Color cAmberText = Color.FromArgb(252, 211, 77);
        private static readonly Color cRed = Color.FromArgb(220, 38, 38);
        private static readonly Color cSlateBtn = Color.FromArgb(51, 65, 85);
        private static readonly Color cSlateHover = Color.FromArgb(71, 85, 105);

        private readonly InstallOptions _opts;
        private bool _useFallbackBorder;
        private bool _installed;
        private Icon _appIcon;
        private Bitmap _headerIconBmp;

        private TextBox _txtInstallDir;
        private TextBox _txtXamppDir;
        private Label _lblXamppStatus;
        private CheckBox _chkStartMenu;
        private CheckBox _chkDesktop;
        private CheckBox _chkAutoStart;
        private CheckBox _chkLaunch;
        private ProgressBar _progress;
        private Label _lblStatus;
        private Button _btnBrowseInstall;
        private Button _btnBrowseXampp;
        private Button _btnCancel;
        private Button _btnInstall;

        public SetupForm(InstallOptions opts)
        {
            _opts = opts;

            this.Text = InstallerEngine.AppName + " Setup";
            this.ClientSize = new Size(510, 455);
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
            UpdateXamppStatus();
        }

        private void BuildUi()
        {
            // Header
            Panel header = new Panel();
            header.Dock = DockStyle.Top;
            header.Height = 42;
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
                pic.Location = new Point(14, 12);
                pic.Size = new Size(18, 18);
                pic.MouseDown += dragHandler;
                header.Controls.Add(pic);
                titleX = 38;
            }

            Label lblTitle = new Label();
            lblTitle.Text = InstallerEngine.AppName + " Setup";
            lblTitle.Font = new Font("Segoe UI", 9.5F, FontStyle.Bold);
            lblTitle.ForeColor = Color.FromArgb(226, 232, 240);
            lblTitle.Location = new Point(titleX, 11);
            lblTitle.AutoSize = true;
            lblTitle.MouseDown += dragHandler;
            header.Controls.Add(lblTitle);

            Label lblVersion = new Label();
            lblVersion.Text = "v" + InstallerEngine.GetAppVersion();
            lblVersion.Font = new Font("Segoe UI", 7.25F, FontStyle.Bold);
            lblVersion.ForeColor = cGreenText;
            lblVersion.BackColor = Color.FromArgb(6, 78, 59);
            lblVersion.TextAlign = ContentAlignment.MiddleCenter;
            lblVersion.Location = new Point(408, 11);
            lblVersion.Size = new Size(52, 20);
            lblVersion.MouseDown += dragHandler;
            header.Controls.Add(lblVersion);

            Button btnClose = new Button();
            btnClose.Text = "\u00D7";
            btnClose.Font = new Font("Segoe UI", 11F, FontStyle.Regular);
            btnClose.Location = new Point(470, 9);
            btnClose.Size = new Size(28, 24);
            btnClose.FlatStyle = FlatStyle.Flat;
            btnClose.FlatAppearance.BorderSize = 0;
            btnClose.BackColor = cHeader;
            btnClose.ForeColor = cMuted;
            btnClose.Cursor = Cursors.Hand;
            btnClose.TabStop = false;
            btnClose.MouseEnter += delegate { btnClose.BackColor = cRed; btnClose.ForeColor = cText; };
            btnClose.MouseLeave += delegate { btnClose.BackColor = cHeader; btnClose.ForeColor = cMuted; };
            btnClose.Click += delegate { this.Close(); };
            header.Controls.Add(btnClose);

            // Intro card
            Panel introCard = CreateCardPanel(18, 56, 474, 54);
            this.Controls.Add(introCard);

            Label lblIntro = new Label();
            lblIntro.Text = "Install " + InstallerEngine.AppName + " with native launcher & tray monitor.";
            lblIntro.Font = new Font("Segoe UI", 9.25F, FontStyle.Bold);
            lblIntro.ForeColor = cText;
            lblIntro.BackColor = cCard;
            lblIntro.Location = new Point(14, 9);
            lblIntro.Size = new Size(446, 18);
            introCard.Controls.Add(lblIntro);

            Label lblSub = new Label();
            lblSub.Text = "Per-user installation \u2014 no Administrator privileges required.";
            lblSub.Font = new Font("Segoe UI", 8.25F);
            lblSub.ForeColor = cMuted;
            lblSub.BackColor = cCard;
            lblSub.Location = new Point(14, 28);
            lblSub.Size = new Size(446, 18);
            introCard.Controls.Add(lblSub);

            // Install Location
            Label lblInstall = new Label();
            lblInstall.Text = "Install Location";
            lblInstall.Font = new Font("Segoe UI", 8.5F, FontStyle.Bold);
            lblInstall.ForeColor = cTextSub;
            lblInstall.Location = new Point(18, 122);
            lblInstall.Size = new Size(200, 18);
            this.Controls.Add(lblInstall);

            _txtInstallDir = CreateDarkTextBox(18, 142, 384, _opts.InstallDir);
            this.Controls.Add(_txtInstallDir);

            _btnBrowseInstall = CreateSecondaryButton("Browse...", 410, 141, 82, 26);
            _btnBrowseInstall.Click += delegate
            {
                using (FolderBrowserDialog dlg = new FolderBrowserDialog())
                {
                    dlg.Description = "Select installation folder";
                    dlg.SelectedPath = _txtInstallDir.Text;
                    if (dlg.ShowDialog(this) == DialogResult.OK)
                    {
                        _txtInstallDir.Text = dlg.SelectedPath;
                    }
                }
            };
            this.Controls.Add(_btnBrowseInstall);

            // XAMPP Directory
            Label lblXampp = new Label();
            lblXampp.Text = "XAMPP Directory";
            lblXampp.Font = new Font("Segoe UI", 8.5F, FontStyle.Bold);
            lblXampp.ForeColor = cTextSub;
            lblXampp.Location = new Point(18, 178);
            lblXampp.Size = new Size(200, 18);
            this.Controls.Add(lblXampp);

            _txtXamppDir = CreateDarkTextBox(18, 198, 384, _opts.XamppDir);
            _txtXamppDir.TextChanged += delegate { UpdateXamppStatus(); };
            this.Controls.Add(_txtXamppDir);

            _btnBrowseXampp = CreateSecondaryButton("Browse...", 410, 197, 82, 26);
            _btnBrowseXampp.Click += delegate
            {
                using (FolderBrowserDialog dlg = new FolderBrowserDialog())
                {
                    dlg.Description = "Select XAMPP root folder (e.g. C:\\xampp)";
                    dlg.SelectedPath = _txtXamppDir.Text;
                    if (dlg.ShowDialog(this) == DialogResult.OK)
                    {
                        _txtXamppDir.Text = dlg.SelectedPath;
                    }
                }
            };
            this.Controls.Add(_btnBrowseXampp);

            _lblXamppStatus = new Label();
            _lblXamppStatus.Font = new Font("Segoe UI", 7.75F);
            _lblXamppStatus.Location = new Point(18, 226);
            _lblXamppStatus.Size = new Size(474, 16);
            this.Controls.Add(_lblXamppStatus);

            // Options Card
            Panel optsCard = CreateCardPanel(18, 250, 474, 108);
            this.Controls.Add(optsCard);

            _chkStartMenu = CreateOptionCheckBox("Create Start Menu shortcut", 14, 10, _opts.CreateStartMenu);
            _chkDesktop = CreateOptionCheckBox("Create Desktop shortcut", 14, 33, _opts.CreateDesktop);
            _chkAutoStart = CreateOptionCheckBox("Start automatically with Windows", 14, 56, _opts.AutoStart);
            _chkLaunch = CreateOptionCheckBox("Launch " + InstallerEngine.AppName + " after setup", 14, 79, _opts.LaunchAfter);

            optsCard.Controls.Add(_chkStartMenu);
            optsCard.Controls.Add(_chkDesktop);
            optsCard.Controls.Add(_chkAutoStart);
            optsCard.Controls.Add(_chkLaunch);

            // Progress & status
            _progress = new ProgressBar();
            _progress.Location = new Point(18, 370);
            _progress.Size = new Size(474, 10);
            _progress.Minimum = 0;
            _progress.Maximum = 100;
            _progress.Value = 0;
            _progress.Style = ProgressBarStyle.Continuous;
            this.Controls.Add(_progress);

            _lblStatus = new Label();
            _lblStatus.Text = "Ready to install.";
            _lblStatus.Font = new Font("Segoe UI", 8.25F);
            _lblStatus.ForeColor = cMuted;
            _lblStatus.Location = new Point(18, 384);
            _lblStatus.Size = new Size(474, 18);
            this.Controls.Add(_lblStatus);

            // Footer Buttons
            _btnCancel = CreateSecondaryButton("Cancel", 292, 408, 94, 34);
            _btnCancel.Click += delegate { this.Close(); };
            this.Controls.Add(_btnCancel);

            _btnInstall = new Button();
            _btnInstall.Text = "Install";
            _btnInstall.Font = new Font("Segoe UI", 9.25F, FontStyle.Bold);
            _btnInstall.Location = new Point(396, 408);
            _btnInstall.Size = new Size(96, 34);
            _btnInstall.FlatStyle = FlatStyle.Flat;
            _btnInstall.FlatAppearance.BorderSize = 0;
            _btnInstall.BackColor = cGreen;
            _btnInstall.ForeColor = cText;
            _btnInstall.Cursor = Cursors.Hand;
            _btnInstall.TabStop = false;
            _btnInstall.MouseEnter += delegate { if (_btnInstall.Enabled) _btnInstall.BackColor = cGreenHover; };
            _btnInstall.MouseLeave += delegate { if (_btnInstall.Enabled) _btnInstall.BackColor = cGreen; };
            _btnInstall.Click += OnInstallClick;
            this.Controls.Add(_btnInstall);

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

        private Panel CreateCardPanel(int x, int y, int width, int height)
        {
            Panel panel = new Panel();
            panel.Location = new Point(x, y);
            panel.Size = new Size(width, height);
            panel.BackColor = cBg;
            panel.Paint += delegate(object s, PaintEventArgs e)
            {
                e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
                using (GraphicsPath path = CreateRoundedRect(0, 0, panel.Width - 1, panel.Height - 1, 10))
                using (SolidBrush fill = new SolidBrush(cCard))
                using (Pen border = new Pen(cBorder, 1))
                {
                    e.Graphics.FillPath(fill, path);
                    e.Graphics.DrawPath(border, path);
                }
            };
            return panel;
        }

        private TextBox CreateDarkTextBox(int x, int y, int width, string value)
        {
            TextBox tb = new TextBox();
            tb.Location = new Point(x, y);
            tb.Size = new Size(width, 24);
            tb.BackColor = cInput;
            tb.ForeColor = cText;
            tb.BorderStyle = BorderStyle.FixedSingle;
            tb.Font = new Font("Segoe UI", 8.75F);
            tb.Text = value;
            return tb;
        }

        private Button CreateSecondaryButton(string text, int x, int y, int width, int height)
        {
            Button btn = new Button();
            btn.Text = text;
            btn.Font = new Font("Segoe UI", 8.5F, FontStyle.Bold);
            btn.Location = new Point(x, y);
            btn.Size = new Size(width, height);
            btn.FlatStyle = FlatStyle.Flat;
            btn.FlatAppearance.BorderSize = 0;
            btn.BackColor = cSlateBtn;
            btn.ForeColor = cText;
            btn.Cursor = Cursors.Hand;
            btn.TabStop = false;
            btn.MouseEnter += delegate { if (btn.Enabled) btn.BackColor = cSlateHover; };
            btn.MouseLeave += delegate { if (btn.Enabled) btn.BackColor = cSlateBtn; };
            return btn;
        }

        private CheckBox CreateOptionCheckBox(string text, int x, int y, bool isChecked)
        {
            CheckBox chk = new CheckBox();
            chk.Text = text;
            chk.Font = new Font("Segoe UI", 8.75F);
            chk.ForeColor = cTextSub;
            chk.BackColor = cCard;
            chk.Location = new Point(x, y);
            chk.Size = new Size(440, 20);
            chk.Checked = isChecked;
            chk.Cursor = Cursors.Hand;
            return chk;
        }

        private void UpdateXamppStatus()
        {
            if (InstallerEngine.HasXamppHttpd(_txtXamppDir.Text))
            {
                _lblXamppStatus.ForeColor = cGreenText;
                _lblXamppStatus.Text = "\u2713 httpd.exe found";
            }
            else
            {
                _lblXamppStatus.ForeColor = cAmberText;
                _lblXamppStatus.Text = "! httpd.exe not found (can be configured later in config.json)";
            }
        }

        private void SetInputsEnabled(bool enabled)
        {
            _txtInstallDir.Enabled = enabled;
            _txtXamppDir.Enabled = enabled;
            _btnBrowseInstall.Enabled = enabled;
            _btnBrowseXampp.Enabled = enabled;
            _chkStartMenu.Enabled = enabled;
            _chkDesktop.Enabled = enabled;
            _chkAutoStart.Enabled = enabled;
            _chkLaunch.Enabled = enabled;
            _btnCancel.Enabled = enabled;
        }

        private void OnInstallClick(object sender, EventArgs e)
        {
            if (_installed)
            {
                this.DialogResult = DialogResult.OK;
                this.Close();
                return;
            }

            _opts.InstallDir = _txtInstallDir.Text.Trim();
            _opts.XamppDir = _txtXamppDir.Text.Trim();
            _opts.CreateStartMenu = _chkStartMenu.Checked;
            _opts.CreateDesktop = _chkDesktop.Checked;
            _opts.AutoStart = _chkAutoStart.Checked;
            _opts.LaunchAfter = _chkLaunch.Checked;

            SetInputsEnabled(false);
            _btnInstall.Enabled = false;
            _btnInstall.Text = "Installing...";

            try
            {
                InstallerEngine.RunInstall(_opts, delegate(int pct, string msg)
                {
                    _progress.Value = Math.Max(0, Math.Min(100, pct));
                    _lblStatus.ForeColor = pct == 100 ? cGreenText : cTextSub;
                    _lblStatus.Text = msg;
                    Application.DoEvents();
                });

                _installed = true;
                _btnInstall.Enabled = true;
                _btnInstall.Text = "Finish";
                _btnCancel.Visible = false;
            }
            catch (Exception ex)
            {
                _lblStatus.ForeColor = Color.FromArgb(252, 165, 165);
                _lblStatus.Text = "Installation failed: " + ex.Message;
                MessageBox.Show(
                    "Installation failed:\n" + ex.Message,
                    InstallerEngine.AppName + " Setup",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Error
                );
                SetInputsEnabled(true);
                _btnInstall.Enabled = true;
                _btnInstall.Text = "Install";
            }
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
        private static InstallOptions ParseArgs(string[] args)
        {
            InstallOptions opts = new InstallOptions();
            opts.InstallDir = InstallerEngine.GetDefaultInstallDir();
            string existingXampp = InstallerEngine.GetExistingConfigValue(opts.InstallDir, "xamppPath");
            opts.XamppDir = !string.IsNullOrEmpty(existingXampp) ? existingXampp : @"C:\xampp";
            opts.AutoStart = InstallerEngine.IsAutoStartEnabled();

            if (args != null)
            {
                foreach (string raw in args)
                {
                    if (string.IsNullOrEmpty(raw)) continue;

                    if (string.Equals(raw, "/S", StringComparison.OrdinalIgnoreCase) ||
                        string.Equals(raw, "--silent", StringComparison.OrdinalIgnoreCase))
                    {
                        opts.Silent = true;
                    }
                    else if (raw.StartsWith("--install-dir=", StringComparison.OrdinalIgnoreCase))
                    {
                        opts.InstallDir = raw.Substring("--install-dir=".Length).Trim().Trim('"');
                    }
                    else if (raw.StartsWith("--xampp-dir=", StringComparison.OrdinalIgnoreCase))
                    {
                        opts.XamppDir = raw.Substring("--xampp-dir=".Length).Trim().Trim('"');
                    }
                    else if (string.Equals(raw, "--no-desktop", StringComparison.OrdinalIgnoreCase))
                    {
                        opts.CreateDesktop = false;
                    }
                    else if (string.Equals(raw, "--no-startmenu", StringComparison.OrdinalIgnoreCase))
                    {
                        opts.CreateStartMenu = false;
                    }
                    else if (string.Equals(raw, "--autostart", StringComparison.OrdinalIgnoreCase))
                    {
                        opts.AutoStart = true;
                    }
                    else if (string.Equals(raw, "--no-launch", StringComparison.OrdinalIgnoreCase))
                    {
                        opts.LaunchAfter = false;
                    }
                }
            }

            return opts;
        }

        [STAThread]
        private static int Main(string[] args)
        {
            InstallOptions opts = ParseArgs(args);

            if (opts.Silent)
            {
                try
                {
                    InstallerEngine.RunInstall(opts, null);
                    return 0;
                }
                catch
                {
                    return 1;
                }
            }

            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);

            using (SetupForm form = new SetupForm(opts))
            {
                Application.Run(form);
            }
            return 0;
        }
    }
}
