using System;
using System.IO;
using System.Reflection;
using System.Threading;
using System.Windows;
using Qingqiao.Core;

namespace Qingqiao
{
    public partial class App : Application
    {
        Mutex single;
        public static string DataFolder { get; private set; }

        public static byte[] Embedded(string name)
        {
            using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream(name))
            {
                var b = new byte[s.Length];
                for (int n = 0; n < b.Length;) n += s.Read(b, n, b.Length - n);
                return b;
            }
        }

        /// <summary>Beside the program, so that moving or deleting one folder is all there is. AppData only where that cannot be written.</summary>
        static string ChooseFolder()
        {
            var beside = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "轻敲数据");
            try
            {
                Directory.CreateDirectory(beside);
                var probe = Path.Combine(beside, ".probe");
                File.WriteAllText(probe, ""); File.Delete(probe);
                return beside;
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException)
            {
                return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Qingqiao");
            }
        }

        protected override void OnStartup(StartupEventArgs e)
        {
            base.OnStartup(e);
            DataFolder = ChooseFolder();
            // Two copies would write to the same records.
            single = new Mutex(true, "Qingqiao-" + DataFolder.ToLowerInvariant().GetHashCode().ToString("x"), out var isFirst);
            if (!isFirst) { MessageBox.Show("轻敲已经打开了。", "轻敲"); Shutdown(); return; }
            DispatcherUnhandledException += (_, a) =>
            {
                try { File.AppendAllText(Path.Combine(DataFolder, "error.log"), DateTime.Now + "\n" + a.Exception + "\n\n"); } catch (IOException) { }
                MessageBox.Show("出了点问题，详情写在“轻敲数据\\error.log”里。\n\n" + a.Exception.Message, "轻敲");
                a.Handled = MainWindow != null && MainWindow.IsLoaded;
                if (!a.Handled) Shutdown(1);
            };
            var window = new MainWindow(new Pack(Embedded("words.pack")), new Store(DataFolder));
            MainWindow = window;
            window.Show();
        }
    }
}
