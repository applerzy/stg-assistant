using System;
using System.Diagnostics;
using System.IO;
using System.Text;
using System.Reflection;
using System.Windows.Forms;

// The portable EXE carries its launcher scripts and game catalog.
internal static class AutoBombEntry {
    [STAThread]
    private static int Main(string[] args) {
        Application.EnableVisualStyles();
        string root = AppDomain.CurrentDomain.BaseDirectory;
        string data = Path.Combine(root, "Data");
        bool check = args.Length > 0 && args[0] == "--check-ui";
        try {
            string runtime = Path.Combine(data, "Runtime");
            Directory.CreateDirectory(runtime);
            var assembly = Assembly.GetExecutingAssembly();
            foreach (string name in assembly.GetManifestResourceNames()) {
                using (var source = assembly.GetManifestResourceStream(name))
                using (var target = File.Create(Path.Combine(runtime, name.Substring(3)))) source.CopyTo(target);
            }
            string script = Path.Combine(runtime, "AutoBomb-Manager.ps1");
            string powershell = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), "WindowsPowerShell", "v1.0", "powershell.exe");
            var info = new ProcessStartInfo(powershell, "-NoLogo -NoProfile -ExecutionPolicy Bypass -STA -File " + Quote(script));
            if (check) info.Arguments += " -CheckUi";
            info.EnvironmentVariables["AUTO_BOMB_ROOT"] = root;
            info.EnvironmentVariables["AUTO_BOMB_EXE"] = assembly.Location;
            info.EnvironmentVariables["AUTO_BOMB_PARENT_PID"] = Process.GetCurrentProcess().Id.ToString();
            info.UseShellExecute = false;
            info.CreateNoWindow = true;
            info.WorkingDirectory = root;
            info.RedirectStandardOutput = true;
            info.RedirectStandardError = true;
            var errors = new StringBuilder();
            using (var process = new Process()) {
                process.StartInfo = info;
                process.ErrorDataReceived += delegate(object sender, DataReceivedEventArgs e) { if (e.Data != null) errors.AppendLine(e.Data); };
                process.Start();
                process.BeginOutputReadLine();
                process.BeginErrorReadLine();
                process.WaitForExit();
                if (!check && process.ExitCode != 0 && errors.Length > 0)
                    MessageBox.Show(errors.ToString(), "STG Assistant 启动失败", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return process.ExitCode;
            }
        }
        catch (Exception error) {
            if (!check) MessageBox.Show(error.Message, "STG Assistant 无法打开", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }

    private static string Quote(string value) {
        return "\"" + System.Text.RegularExpressions.Regex.Replace(
            System.Text.RegularExpressions.Regex.Replace(value, "(\\\\*)\"", "$1$1\\\""), "(\\\\+)$", "$1$1") + "\"";
    }
}
