// [INPUT]: 已嵌入的 Flutter Release 压缩包和当前用户的缓存目录。
// [OUTPUT]: 启动旧梦泥巴并提供外层 EXE 的更新路径，首启迁移配置。
// [POS]: Windows 分发入口。游戏逻辑和密码存储仍由客户端负责。
// [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md

using System;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Windows.Forms;

[assembly: AssemblyProduct("旧梦泥巴")]
[assembly: AssemblyTitle("旧梦泥巴")]

internal static class Launcher
{
    [STAThread]
    private static int Main()
    {
        try
        {
            Assembly package = Assembly.GetExecutingAssembly();
            string runtime = RuntimeDirectory(package);
            var app = new ProcessStartInfo(Path.Combine(runtime, "jiumeng.exe"));
            app.WorkingDirectory = runtime;
            app.UseShellExecute = false;
            app.EnvironmentVariables["JIUMENG_LAUNCHER_PATH"] = package.Location;
            string configRoot = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "Jiumeng", "config");
            Directory.CreateDirectory(configRoot);
            string config = Path.Combine(configRoot, "config.ini");
            string previous = Path.Combine(Path.GetDirectoryName(package.Location), "config.ini");
            if (!File.Exists(config) && File.Exists(previous))
            {
                try { File.Copy(previous, config); }
                catch (IOException) { if (!File.Exists(config)) throw; }
            }
            using (Process child = Process.Start(app)) { }
            return 0;
        }
        catch (Exception error)
        {
            MessageBox.Show(error.Message, "旧梦泥巴启动失败", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }

    private static string RuntimeDirectory(Assembly package)
    {
        string root = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "Jiumeng", "runtime");
        // 模块标识属于本次封装；同一个 EXE 移动或改名后仍复用此缓存。
        string target = Path.Combine(root, package.ManifestModule.ModuleVersionId.ToString("N"));
        if (Directory.Exists(target)) return target;
        string staging = Path.Combine(root, Guid.NewGuid().ToString("N") + ".partial");
        Directory.CreateDirectory(staging);
        try
        {
            using (Stream payload = package.GetManifestResourceStream("release.zip"))
            using (var archive = new ZipArchive(payload, ZipArchiveMode.Read))
                archive.ExtractToDirectory(staging);
            try { Directory.Move(staging, target); }
            catch (IOException) { if (!Directory.Exists(target)) throw; }
            return target;
        }
        finally
        {
            // 此目录名由本进程生成。首次同时双击时，只移除自己未发布的副本。
            if (Directory.Exists(staging)) Directory.Delete(staging, true);
        }
    }
}
