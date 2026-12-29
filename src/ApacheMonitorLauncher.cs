using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

[assembly: AssemblyTitle("XAMPP Apache Monitor")]
[assembly: AssemblyDescription("XAMPP Apache Controller & Live Tray Monitor")]
[assembly: AssemblyProduct("XAMPP Apache Monitor")]
[assembly: AssemblyCompany("leon ferdian")]
[assembly: AssemblyCopyright("Copyright (c) 2026 leon ferdian")]

namespace XamppApacheMonitor
{
    internal static class Launcher
    {
        [STAThread]
        private static int Main()
        {
            string exeDir = AppDomain.CurrentDomain.BaseDirectory;
            string psScript = Path.Combine(exeDir, "ApacheMonitor.ps1");

            if (!File.Exists(psScript))
            {
                MessageBox.Show(
                    "Could not find ApacheMonitor.ps1 in:\n" + exeDir,
                    "XAMPP Apache Monitor",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Error
                );
                return 1;
            }

            try
            {
                ProcessStartInfo psi = new ProcessStartInfo();
                psi.FileName = "powershell.exe";
                psi.Arguments = string.Format(
                    "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File \"{0}\"",
                    psScript
                );
                psi.WorkingDirectory = exeDir;
                psi.UseShellExecute = false;
                psi.CreateNoWindow = true;
                psi.WindowStyle = ProcessWindowStyle.Hidden;

                Process.Start(psi);
                return 0;
            }
            catch (Exception ex)
            {
                MessageBox.Show(
                    "Failed to launch XAMPP Apache Monitor:\n" + ex.Message,
                    "XAMPP Apache Monitor",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Error
                );
                return 1;
            }
        }
    }
}
