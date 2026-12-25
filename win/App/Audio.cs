using System;
using System.Collections.Generic;
using System.IO;
using System.Net;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Speech.Synthesis;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Media;
using System.Windows.Threading;
using Qingqiao.Core;

namespace Qingqiao
{
    /// <summary>
    /// Mixes the short sounds and the sound around the zen mode, and writes them straight to the sound card:
    /// a key has to be heard at once, and several of them at the same time.
    /// </summary>
    public sealed class Mixer : IDisposable
    {
        const int Rate = 44100, Samples = 441, Buffers = 5;

        [StructLayout(LayoutKind.Sequential)] struct Format { public short Tag, Channels; public int Rate, Bytes; public short Align, Bits, Extra; }
        [StructLayout(LayoutKind.Sequential)] struct Header { public IntPtr Data; public int Length, Recorded; public IntPtr User; public int Flags, Loops; public IntPtr Next, Reserved; }
        [DllImport("winmm.dll")] static extern int waveOutOpen(out IntPtr h, int device, ref Format f, IntPtr callback, IntPtr instance, int flags);
        [DllImport("winmm.dll")] static extern int waveOutPrepareHeader(IntPtr h, IntPtr header, int size);
        [DllImport("winmm.dll")] static extern int waveOutUnprepareHeader(IntPtr h, IntPtr header, int size);
        [DllImport("winmm.dll")] static extern int waveOutWrite(IntPtr h, IntPtr header, int size);
        [DllImport("winmm.dll")] static extern int waveOutReset(IntPtr h);
        [DllImport("winmm.dll")] static extern int waveOutClose(IntPtr h);

        sealed class Playing { public short[] Data; public int At; public float Volume; }
        readonly List<Playing> playing = new List<Playing>();
        readonly Dictionary<string, short[]> sounds = new Dictionary<string, short[]>();
        readonly AutoResetEvent wake = new AutoResetEvent(false);
        readonly Noise noise = new Noise();
        volatile bool isClosing;
        volatile string ambient = "";
        volatile float ambientVolume;
        readonly Thread thread;

        public Mixer()
        {
            thread = new Thread(Run) { IsBackground = true, Priority = ThreadPriority.Highest, Name = "Mixer" };
            thread.Start();
        }

        public void Play(string name, double volume)
        {
            if (string.IsNullOrEmpty(name) || volume <= 0) return;
            lock (playing)
            {
                if (!sounds.TryGetValue(name, out var data))
                {
                    byte[] wav;
                    try { wav = App.Embedded("sounds/" + name); } catch (NullReferenceException) { return; }
                    // The files are ours: after the header comes nothing but 16-bit samples.
                    int at = 12; while (Encoding.ASCII.GetString(wav, at, 4) != "data") at += 8 + BitConverter.ToInt32(wav, at + 4);
                    data = new short[Math.Min(BitConverter.ToInt32(wav, at + 4), wav.Length - at - 8) / 2];
                    Buffer.BlockCopy(wav, at + 8, data, 0, data.Length * 2);
                    sounds[name] = data;
                }
                if (playing.Count > 12) playing.RemoveAt(0);
                playing.Add(new Playing { Data = data, Volume = (float)volume });
            }
            wake.Set();
        }

        /// <summary>"" is silence. It fades in and out.</summary>
        public void Ambient(string kind, double volume) { if (kind != "") ambient = kind; ambientVolume = kind == "" ? 0 : (float)volume; wake.Set(); }

        /// <summary>False when nothing is left to play.</summary>
        bool Fill(short[] target)
        {
            bool any;
            lock (playing)
            {
                for (int i = 0; i < target.Length; i++)
                {
                    float x = 0;
                    foreach (var p in playing) if (p.At < p.Data.Length) x += p.Data[p.At++] * p.Volume;
                    x += noise.Next(ambient, ambientVolume) * 32767;
                    target[i] = (short)Math.Max(-32768, Math.Min(32767, x));
                }
                playing.RemoveAll(p => p.At >= p.Data.Length);
                any = playing.Count > 0;
            }
            return any || !noise.IsSilent;
        }

        void Run()
        {
            while (!isClosing)
            {
                wake.WaitOne();
                if (isClosing) return;
                try { PlayUntilQuiet(); } catch (Exception e) when (e is ExternalException || e is OutOfMemoryException) { }
            }
        }

        /// <summary>The device is open only while there is something to hear, and a little longer for the next key.</summary>
        void PlayUntilQuiet()
        {
            var f = new Format { Tag = 1, Channels = 1, Rate = Rate, Bytes = Rate * 2, Align = 2, Bits = 16 };
            using (var ready = new AutoResetEvent(false))
            {
                if (waveOutOpen(out var device, -1, ref f, ready.SafeWaitHandle.DangerousGetHandle(), IntPtr.Zero, 0x50000) != 0)
                {
                    lock (playing) playing.Clear();
                    Thread.Sleep(500);
                    return;
                }
                int size = Marshal.SizeOf<Header>(), quiet = 0;
                var headers = new IntPtr[Buffers];
                var block = new short[Samples];
                for (int i = 0; i < Buffers; i++)
                {
                    headers[i] = Marshal.AllocHGlobal(size);
                    Marshal.StructureToPtr(new Header { Data = Marshal.AllocHGlobal(Samples * 2), Length = Samples * 2 }, headers[i], false);
                    waveOutPrepareHeader(device, headers[i], size);
                }
                while (!isClosing && quiet < 1000)
                {
                    foreach (var h in headers)
                    {
                        var header = Marshal.PtrToStructure<Header>(h);
                        if ((header.Flags & 16) != 0) continue;
                        quiet = Fill(block) ? 0 : quiet + 1;
                        Marshal.Copy(block, 0, header.Data, Samples);
                        if (waveOutWrite(device, h, size) != 0) quiet = int.MaxValue / 2;
                    }
                    ready.WaitOne(20);
                }
                waveOutReset(device);
                foreach (var h in headers) { waveOutUnprepareHeader(device, h, size); Marshal.FreeHGlobal(Marshal.PtrToStructure<Header>(h).Data); Marshal.FreeHGlobal(h); }
                waveOutClose(device);
            }
        }

        public void Dispose() { isClosing = true; wake.Set(); thread.Join(500); }
    }

    /// <summary>Rain, wind and waves, made from random numbers instead of recordings.</summary>
    sealed class Noise
    {
        uint seed = 2463534242;
        float volume, low, lower, high, drop, dropTone;
        double time;
        public bool IsSilent => volume < 0.0005f;

        float White() { seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5; return seed / 2147483648f - 1; }

        public float Next(string kind, float target)
        {
            // About a second from silence to full.
            volume += (target - volume) * 0.00006f;
            if (IsSilent && target <= 0) return 0;
            time += 1.0 / 44100;
            float w = White();
            switch (kind)
            {
                case "rain":
                    low += (w - low) * 0.35f; high += (low - high) * 0.02f;
                    if (White() > 0.9996f) { drop = 0.5f + White() * 0.4f; dropTone = 0.25f + White() * 0.15f; }
                    drop *= 0.994f;
                    lower += (w * drop - lower) * dropTone;
                    return ((low - high) * 0.22f + lower * 0.5f) * volume;
                case "wind":
                    double gust = 0.55 + 0.3 * Math.Sin(time * 0.37) + 0.15 * Math.Sin(time * 0.91 + 1);
                    low += (w - low) * (float)(0.006 + 0.02 * gust); lower += (low - lower) * 0.03f;
                    return lower * 5f * (float)gust * volume;
                case "waves":
                    double swell = Math.Pow(0.5 + 0.5 * Math.Sin(time * 2 * Math.PI / 9), 2);
                    low += (w - low) * (float)(0.02 + 0.2 * swell); lower += (w - lower) * 0.01f;
                    return (low * (float)(0.05 + 0.3 * swell) + lower * 1.2f) * volume;
                default: return 0;
            }
        }
    }

    /// <summary>Reads words aloud: a recording from Youdao, which stays on this computer, or else a voice of Windows.</summary>
    public sealed class Speaker : IDisposable
    {
        const string Address = "https://dict.youdao.com/dictvoice?";
        readonly string folder;
        readonly MediaPlayer player = new MediaPlayer();
        readonly Dispatcher dispatcher = Dispatcher.CurrentDispatcher;
        readonly Dictionary<string, Task<string>> downloads = new Dictionary<string, Task<string>>();
        SpeechSynthesizer voice;
        bool hasNoVoice;
        int turn;
        Action onFailure;
        /// <summary>There was neither a recording nor a voice for the word.</summary>
        public event Action Silent;

        public Speaker(string folder)
        {
            this.folder = folder;
            player.MediaFailed += (_, __) => { var f = onFailure; onFailure = null; f?.Invoke(); };
        }

        /// <summary>The path of the recording, or null. To be called on the thread of the window.</summary>
        Task<string> Get(string query)
        {
            if (query == null) return Task.FromResult<string>(null);
            string name;
            using (var sha = SHA256.Create()) name = BitConverter.ToString(sha.ComputeHash(Encoding.UTF8.GetBytes(query)), 0, 16).Replace("-", "").ToLowerInvariant();
            var path = Path.Combine(folder, name + ".mp3");
            if (File.Exists(path)) return Task.FromResult(path);
            if (downloads.TryGetValue(name, out var running)) return running;
            var task = Task.Run(() => Download(Address + query, path));
            downloads[name] = task;
            task.ContinueWith(_ => dispatcher.BeginInvoke(new Action(() => downloads.Remove(name))));
            return task;
        }

        string Download(string address, string path)
        {
            try
            {
                var request = (HttpWebRequest)WebRequest.Create(address);
                request.Timeout = request.ReadWriteTimeout = 4000;
                using (var response = (HttpWebResponse)request.GetResponse())
                {
                    if (response.StatusCode != HttpStatusCode.OK || !(response.ContentType ?? "").StartsWith("audio/")) return null;
                    Directory.CreateDirectory(folder);
                    var temp = path + "." + Guid.NewGuid().ToString("N");
                    using (var file = File.Create(temp)) response.GetResponseStream().CopyTo(file);
                    if (new FileInfo(temp).Length == 0) { File.Delete(temp); return null; }
                    if (File.Exists(path)) File.Delete(temp); else File.Move(temp, path);
                    return path;
                }
            }
            catch (Exception e) when (e is WebException || e is IOException || e is UnauthorizedAccessException) { return null; }
        }

        public void Prepare(Word word, string language, bool british) { if (word != null) Get(Voice.Query(word, language, british)); }

        public async void Say(Word word, string language, bool british, double volume, bool isSentence)
        {
            Stop();
            int mine = turn;
            // Youdao has words, not sentences.
            var path = isSentence ? null : await Get(Voice.Query(word, language, british));
            if (mine != turn) return;
            var text = Voice.Text(word, language);
            if (isSentence) text = word.Name;
            void Read() { if (!ReadWithWindows(text, Voice.Culture(language, british), volume)) Silent?.Invoke(); }
            if (path == null) { Read(); return; }
            onFailure = () => { if (mine == turn) Read(); };
            player.Open(new Uri(path));
            player.Volume = volume;
            player.Play();
        }

        bool ReadWithWindows(string text, string culture, double volume)
        {
            if (hasNoVoice || text == "") return false;
            try
            {
                voice = voice ?? new SpeechSynthesizer();
                VoiceInfo best = null;
                foreach (var v in voice.GetInstalledVoices())
                {
                    if (!v.Enabled) continue;
                    var name = v.VoiceInfo.Culture.Name;
                    if (name == culture) { best = v.VoiceInfo; break; }
                    if (best == null && name.Substring(0, 2) == culture.Substring(0, 2)) best = v.VoiceInfo;
                }
                // A voice of another language would only spell the word out.
                if (best == null) return false;
                voice.SelectVoice(best.Name);
                voice.Volume = (int)(volume * 100);
                voice.SpeakAsync(text);
                return true;
            }
            // Some editions of Windows come without voices.
            catch (Exception) { hasNoVoice = true; return false; }
        }

        public void Stop()
        {
            turn++; onFailure = null;
            player.Stop();
            if (!hasNoVoice) try { voice?.SpeakAsyncCancelAll(); } catch (Exception) { hasNoVoice = true; }
        }

        public void Dispose() { Stop(); player.Close(); voice?.Dispose(); }
    }
}
