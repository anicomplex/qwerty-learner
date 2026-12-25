using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Threading;
using Microsoft.Win32;
using Qingqiao.Core;

namespace Qingqiao
{
    public partial class MainWindow : Window
    {
        /// <summary>How long a finished word, or a wrong letter, stays in view.</summary>
        const int DonePause = 140, WrongPause = 240;

        internal readonly Pack Pack;
        internal readonly Store Store;
        internal readonly Mixer Mixer = new Mixer();
        internal readonly Speaker Speaker;
        readonly Stopwatch clock = Stopwatch.StartNew();
        readonly DispatcherTimer pause = new DispatcherTimer(DispatcherPriority.Input), zenIdle = new DispatcherTimer { Interval = TimeSpan.FromSeconds(2.5) };

        internal Book Book { get; private set; }
        internal int Chapter { get; private set; }
        /// <summary>"errors" or "stars" while the words come from a notebook.</summary>
        string notebook;
        Session session;
        List<string> languages;
        Run[] letters;
        bool isWrong, isPeeking, hasStarted, isZen;
        /// <summary>What is typed while a finished word is still in view belongs to the next one.</summary>
        readonly StringBuilder typedAhead = new StringBuilder();
        int savedRight, savedWrong, unsavedWords;
        long savedMs;
        Button starButton, hideButton;
        WindowState stateBeforeZen;

        public MainWindow(Pack pack, Store store)
        {
            Pack = pack; Store = store;
            Speaker = new Speaker(Path.Combine(store.Folder, "发音"));
            InitializeComponent();
            ApplyTheme();
            if (store.Get("width", 0) is int w && w > 0) { Width = Math.Min(w, SystemParameters.WorkArea.Width); Height = Math.Min(store.Get("height", 680), SystemParameters.WorkArea.Height); }
            BookArrow.Content = Ui.Icon(Ui.Down, 14);
            PhoneticIcon.Content = Ui.Icon(Ui.Volume, 16);
            Ui.Tip(Phonetic, "再听一遍  Ctrl+J");
            Tools.Children.Add(hideButton = Ui.IconButton(Ui.Eye, "默写  Ctrl+D", ToggleDictation));
            Tools.Children.Add(starButton = Ui.IconButton(Ui.Star, "收进生词本  Ctrl+S", ToggleStar));
            Tools.Children.Add(Ui.IconButton(Ui.Notebook, "错题、生词和统计", () => OpenPage(new NotesView(this))));
            Tools.Children.Add(Ui.IconButton(Ui.Sliders, "主题、声音和设置", OpenSettings));
            Tools.Children.Add(Ui.IconButton(Ui.Leaf, "禅意模式  F11", ToggleZen));
            Tools.Margin = new Thickness(0, 0, 118, 0);
            AddCaptionButtons();

            pause.Tick += (_, __) => { pause.Stop(); AfterPause(); };
            zenIdle.Tick += (_, __) => { zenIdle.Stop(); if (isZen && !ZenBar.IsMouseOver) { Ui.Fade(ZenBar, 0, 400); Cursor = Cursors.None; } };
            PreviewTextInput += OnText;
            PreviewKeyDown += OnKeyDown;
            PreviewKeyUp += (_, e) => { if (e.Key == Key.Tab) Peek(false); };
            Deactivated += (_, __) => Peek(false);
            MouseMove += OnMouse;
            StateChanged += (_, __) => FitMaximized();
            SourceInitialized += (_, __) => RoundCorners();
            Closing += (_, __) => { SaveCounts(); SavePlace(); if (WindowState == WindowState.Normal && !isZen) { Store.Set("width", (int)Width); Store.Set("height", (int)Height); } };
            Closed += (_, __) => { SystemEvents.UserPreferenceChanged -= OnSystemColors; Speaker.Dispose(); Mixer.Dispose(); };
            SystemEvents.UserPreferenceChanged += OnSystemColors;

            var book = Pack.Find(Store.Get("book", "cet4")) ?? Pack.Books[0];
            Open(book, Store.Get("chapter", 0), Store.Get("word", 0));
        }

        // ---- The window

        [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int attribute, ref int value, int size);
        void RoundCorners() { int round = 2; try { DwmSetWindowAttribute(new WindowInteropHelper(this).Handle, 33, ref round, 4); } catch (Exception e) when (e is DllNotFoundException || e is EntryPointNotFoundException) { } }

        void OnSystemColors(object sender, UserPreferenceChangedEventArgs e) => Dispatcher.BeginInvoke(new Action(() => { if (Store.Get("theme", "auto") == "auto") ApplyTheme(); }));

        internal void ApplyTheme()
        {
            var theme = Theme.Find(Store.Get("theme", "auto"));
            theme.Apply(Application.Current.Resources);
            var glow = new RadialGradientBrush { GradientOrigin = new Point(0.5, 0.35), Center = new Point(0.5, 0.4), RadiusX = 0.7, RadiusY = 0.75 };
            glow.GradientStops.Add(new GradientStop(theme.Bg2, 0)); glow.GradientStops.Add(new GradientStop(theme.Bg, 1));
            ZenBack.Background = glow;
            if (isZen) Breathe();
            if (session != null) { Render(); RenderMarks(); }
        }

        void AddCaptionButtons()
        {
            Button Add(string icon, string tip, Action click) { var b = Ui.IconButton(icon, tip, click, 16); b.Padding = new Thickness(10); CaptionButtons.Children.Add(b); return b; }
            Add(Ui.Minimize, "最小化", () => WindowState = WindowState.Minimized);
            Add(Ui.Maximize, "最大化或还原", () => WindowState = WindowState == WindowState.Maximized ? WindowState.Normal : WindowState.Maximized);
            Add(Ui.X, "关闭", Close);
        }

        /// <summary>A maximized window without a frame reaches a little over the edges of the screen.</summary>
        void FitMaximized() => Root.Margin = WindowState == WindowState.Maximized && !isZen ? new Thickness(7) : new Thickness(0);

        // ---- Words

        internal void Open(Book book, int chapter, int word = 0)
        {
            SaveCounts();
            Book = book; Chapter = Math.Max(0, Math.Min(chapter, book.ChapterCount - 1)); notebook = null;
            var words = Pack.Words(book, Chapter);
            if (Store.Get("shuffle", false) && !book.IsArticle) { Shuffle(words); word = 0; }
            BookName.Text = book.Group == null || book.Name.Contains(book.Label) ? book.Name : book.Group.Name + " " + book.Label;
            ChapterName.Text = book.IsArticle ? "" : book.Chapter(Chapter).Name;
            Start(words, words.Select(_ => book.Language).ToList(), word);
            SavePlace();
        }

        internal void OpenNotebook(string which)
        {
            var notes = (which == "errors" ? Store.Errors : Store.Stars).Take(Book.ChapterLength).ToList();
            if (notes.Count == 0) return;
            SaveCounts();
            notebook = which;
            BookName.Text = which == "errors" ? "错题本" : "生词本";
            ChapterName.Text = notes.Count + " 词";
            Start(notes.Select(n => n.Word).ToList(), notes.Select(n => n.Language).ToList(), 0);
        }

        static void Shuffle(List<Word> list)
        {
            var random = new Random();
            for (int i = list.Count - 1; i > 0; i--) { int j = random.Next(i + 1); var t = list[i]; list[i] = list[j]; list[j] = t; }
        }

        bool IsArticle => notebook == null && Book.IsArticle;
        string WordLanguage => languages[Math.Min(session.Index, languages.Count - 1)];
        bool British => Store.Get("accent", "us") == "uk";

        void Start(List<Word> words, List<string> wordLanguages, int from)
        {
            pause.Stop(); typedAhead.Clear(); isWrong = false;
            languages = wordLanguages;
            session = new Session(words, from) { Repeat = IsArticle ? 1 : Store.Get("repeat", 1) };
            ApplyRules();
            savedRight = savedWrong = 0; savedMs = 0;
            hasStarted = isZen;
            StartHint.Visibility = hasStarted ? Visibility.Collapsed : Visibility.Visible;
            ResultLayer.Visibility = Visibility.Collapsed;
            ClosePage();
            ShowWord();
        }

        internal void ApplyRules()
        {
            session.IgnoreCase = Store.Get("ignoreCase", true);
            // Nobody wants to type a whole sentence again for one letter.
            session.RestartWord = !IsArticle && Store.Get("restart", true);
        }

        static readonly Dictionary<string, FontFamily> WordFonts = new Dictionary<string, FontFamily>
        {
            ["mono"] = new FontFamily("Cascadia Mono, Consolas, Microsoft YaHei UI"),
            ["serif"] = new FontFamily("Sitka Display, Georgia, Microsoft YaHei UI"),
            ["sans"] = new FontFamily("Segoe UI Variable Display, Segoe UI, Microsoft YaHei UI"),
        };

        internal void ShowWord()
        {
            var word = session.Current;
            if (word == null) return;
            var isLong = IsArticle || word.Name.Length > 42;
            WordText.FontFamily = WordFonts[Store.Get("font", "mono")];
            var scale = Store.Get("size", 100) / 100.0;
            WordText.FontSize = scale * (isLong ? 28 : word.Name.Length > 24 ? 40 : 60);
            WordText.LineHeight = WordText.FontSize * 1.45;
            // Lines that run over read better from a fixed edge.
            WordText.TextAlignment = isLong ? TextAlignment.Left : TextAlignment.Center;
            WordText.Inlines.Clear();
            letters = isLong ? null : word.Name.Select(c => new Run(c.ToString())).ToArray();
            if (!isLong) WordText.Inlines.AddRange(letters);
            isPeeking = false;

            var phonetic = (British ? word.Uk : word.Us).Trim();
            if (phonetic == "") phonetic = (word.Us + word.Uk).Trim();
            PhoneticText.Text = WordLanguage == "en" || WordLanguage == "code" ? phonetic == "" ? "" : "/" + phonetic.Trim('/', '[', ']') + "/" : word.Notation;
            PhoneticText.Margin = new Thickness(0, 0, PhoneticText.Text == "" ? 0 : 8, 0);
            Phonetic.Visibility = IsArticle || isZen ? Visibility.Collapsed : Visibility.Visible;
            PhoneticText.Visibility = Store.Get("phonetic", true) ? Visibility.Visible : Visibility.Collapsed;
            TransText.Text = string.Join(word.Trans.Length > 3 ? "　" : "\n", word.Trans);
            TransText.FontSize = IsArticle ? 16 : 19;
            TransText.Visibility = Store.Get("trans", true) ? Visibility.Visible : Visibility.Collapsed;
            Example.Visibility = !isZen && word.ExampleEn != "" && Store.Get("example", true) ? Visibility.Visible : Visibility.Collapsed;
            Render(); RenderMarks(); RenderStatus();

            if (hasStarted) Say();
            var next = session.Index + 1;
            if (hasStarted && Store.Get("say", true) && !IsArticle && next < session.Words.Count) Speaker.Prepare(session.Words[next], languages[next], British);
        }

        internal HideMode Hiding => IsArticle ? HideMode.None : (HideMode)Store.Get("hide", 0);

        void Render()
        {
            var word = session.Current;
            if (word == null) return;
            Brush text = B("Text"), sub = B("Sub"), accent = B("Accent"), wrong = B("Wrong"), soft = B("AccentSoft");
            var name = word.Name;
            // A long line is laid out again for every key, so neighbours that look the same share one run.
            // In a word every letter keeps its own, or kerning would make the letters shift as they are typed.
            Run last = null;
            var runs = new List<Run>();
            for (int i = 0; i < name.Length; i++)
            {
                bool isTyped = i < session.Position, isHidden = !isTyped && !isPeeking && Dictation.Hides(Hiding, name[i]);
                var shown = isHidden ? "_" : name[i] == ' ' && !IsArticle ? "·" : name[i].ToString();
                var color = isWrong && (i == session.Position || session.RestartWord && isTyped) ? wrong
                    : IsArticle ? (isTyped ? text : sub)
                    : isTyped ? accent : name[i] == ' ' ? sub : text;
                var back = letters == null && i == session.Position ? soft : null;
                if (letters == null)
                {
                    if (last == null || last.Foreground != color || last.Background != back) runs.Add(last = new Run { Foreground = color, Background = back });
                    last.Text += shown;
                    continue;
                }
                if (letters[i].Text != shown) letters[i].Text = shown;
                if (letters[i].Foreground != color) letters[i].Foreground = color;
            }
            if (letters == null) { WordText.Inlines.Clear(); WordText.Inlines.AddRange(runs); }
            if (Example.Visibility == Visibility.Visible) RenderExample(word);
        }

        Brush B(string key) => (Brush)Application.Current.Resources[key];

        /// <summary>The word stands out in its sentence. In dictation it is left out, or the sentence would give it away.</summary>
        void RenderExample(Word word)
        {
            bool isHidden = Hiding != HideMode.None && !isPeeking && session.Position < word.Name.Length;
            var key = word.Line + isHidden + isPeeking;
            if (Equals(ExampleEn.Tag, key)) return;
            ExampleEn.Tag = key;
            ExampleEn.Inlines.Clear();
            string s = word.ExampleEn, form = word.ExampleForm == "" ? word.Name : word.ExampleForm;
            int at = s.IndexOf(form, StringComparison.OrdinalIgnoreCase);
            if (at < 0) ExampleEn.Inlines.Add(isHidden ? "" : s);
            else
            {
                ExampleEn.Inlines.Add(s.Substring(0, at));
                ExampleEn.Inlines.Add(new Run(isHidden ? new string('_', form.Length) : s.Substring(at, form.Length)) { FontWeight = FontWeights.SemiBold });
                ExampleEn.Inlines.Add(s.Substring(at + form.Length));
            }
            ExampleZh.Text = word.ExampleZh + (word.ExampleSource == "" ? "" : "　Tatoeba #" + word.ExampleSource);
        }

        void RenderMarks()
        {
            if (session?.Current == null) return;
            var isStarred = Store.IsStarred(session.Current);
            starButton.Content = Ui.Icon(Ui.Star, 18, isStarred ? "Accent" : "Sub", isStarred);
            starButton.Visibility = hideButton.Visibility = IsArticle ? Visibility.Collapsed : Visibility.Visible;
            hideButton.Content = Ui.Icon(Hiding == HideMode.None ? Ui.Eye : Ui.EyeOff, 18, Hiding == HideMode.None ? "Sub" : "Accent");
        }

        void RenderStatus()
        {
            int done = Math.Min(session.Index, session.Words.Count);
            Progress.Width = 280.0 * done / session.Words.Count;
            var t = TimeSpan.FromMilliseconds(session.ActiveMs);
            StatusText.Text = $"{Math.Min(done + 1, session.Words.Count)} / {session.Words.Count}　　{session.Wpm:0} WPM　　{session.Accuracy * 100:0}%　　{(int)t.TotalMinutes:00}:{t.Seconds:00}";
        }

        // ---- Typing

        bool IsCovered => PageLayer.Visibility == Visibility.Visible || SheetLayer.Visibility == Visibility.Visible || ResultLayer.Visibility == Visibility.Visible;

        void OnText(object sender, TextCompositionEventArgs e)
        {
            if (IsCovered || Keyboard.FocusedElement is TextBox) return;
            e.Handled = true;
            foreach (var c in e.Text) TypeLetter(c);
        }

        void TypeLetter(char c)
        {
            if (char.IsControl(c)) return;
            if (pause.IsEnabled) { if (!isWrong) typedAhead.Append(c); return; }
            if (!hasStarted)
            {
                hasStarted = true; Ui.Fade(StartHint, 0, 200, () => { StartHint.Visibility = Visibility.Collapsed; StartHint.BeginAnimation(OpacityProperty, null); });
                Say();
            }
            var result = session.Type(c, clock.ElapsedMilliseconds);
            if (result == KeyResult.Ignored) return;
            Mixer.Play(Store.Get("keySound", "Default"), Store.Get("keyVolume", 60) / 100.0);
            if (result == KeyResult.Wrong)
            {
                isWrong = true;
                Hint("_wrong"); Shake();
                Wait(IsArticle ? 120 : WrongPause);
            }
            else if (result != KeyResult.Right)
            {
                Hint("_right");
                if (session.Round >= session.Repeat) FinishWord();
                Wait(DonePause);
            }
            Render(); RenderStatus();
        }

        void Hint(string sound) { if (Store.Get("hint", true) && !(IsArticle && sound == "_right")) Mixer.Play(sound, Store.Get("hintVolume", 40) / 100.0); }
        void Wait(int ms) { pause.Interval = TimeSpan.FromMilliseconds(ms); pause.Start(); }

        void AfterPause()
        {
            if (isWrong) { isWrong = false; session.AfterWrong(); Render(); return; }
            session.Advance();
            if (session.IsDone) { FinishChapter(); return; }
            ShowWord();
            var ahead = typedAhead.ToString(); typedAhead.Clear();
            foreach (var c in ahead) TypeLetter(c);
        }

        void Shake()
        {
            if (!Ui.HasMotion) return;
            var a = new DoubleAnimationUsingKeyFrames { Duration = TimeSpan.FromMilliseconds(200) };
            foreach (var (x, at) in new[] { (-6, .2), (5, .45), (-3, .7), (0, 1.0) }) a.KeyFrames.Add(new LinearDoubleKeyFrame(x, KeyTime.FromPercent(at)));
            WordText.RenderTransform.BeginAnimation(TranslateTransform.XProperty, a);
        }

        void Say()
        {
            if (session.Current != null && Store.Get("say", true)) Speaker.Say(session.Current, WordLanguage, British, Store.Get("sayVolume", 90) / 100.0, IsArticle);
        }
        void OnSay(object sender, RoutedEventArgs e) => SayAgain();
        internal void SayAgain() { if (session.Current != null) Speaker.Say(session.Current, WordLanguage, British, Math.Max(0.3, Store.Get("sayVolume", 90) / 100.0), IsArticle); }

        void FinishWord()
        {
            if (!IsArticle) Store.Learn(session.Current, WordLanguage, session.Mistakes[session.Index], notebook == "errors", DateTime.Now);
            if (++unsavedWords >= 10) SaveCounts();
        }

        void SaveCounts()
        {
            if (session == null) return;
            Store.Count(IsArticle ? 0 : unsavedWords, session.RightKeys - savedRight, session.WrongKeys - savedWrong, session.ActiveMs - savedMs, DateTime.Now);
            unsavedWords = 0; savedRight = session.RightKeys; savedWrong = session.WrongKeys; savedMs = session.ActiveMs;
        }

        void SavePlace()
        {
            if (notebook != null || Book == null) return;
            Store.Set("book", Book.Id); Store.Set("chapter", Chapter); Store.Set("word", session.IsDone ? 0 : session.Index);
            Store.Set("place." + Book.Id, Chapter);
        }

        void Move(int step)
        {
            if (pause.IsEnabled || session.IsDone) return;
            // The last word is not skipped: that would finish a chapter which was not typed.
            if (step > 0 && session.Index + 1 >= session.Words.Count) return;
            session.Move(step); hasStarted = true; StartHint.Visibility = Visibility.Collapsed;
            ShowWord();
        }

        void FinishChapter()
        {
            SaveCounts();
            int wpm = (int)Math.Round(session.Wpm), accuracy = (int)Math.Floor(session.Accuracy * 100);
            if (notebook == null) { Store.Finish(Book.Id, Chapter, wpm, accuracy); SavePlace(); }
            RenderStatus();
            if (isZen && NextChapter()) return;
            if (isZen) ToggleZen();
            ShowResult(wpm, accuracy);
        }

        /// <summary>False when nothing follows.</summary>
        bool NextChapter()
        {
            if (notebook != null)
            {
                // Practiced stars stay, so there is no next part that would ever end.
                if (notebook != "errors" || Store.Errors.Count == 0) return false;
                OpenNotebook("errors"); return true;
            }
            if (Chapter + 1 < Book.ChapterCount) { Open(Book, Chapter + 1); hasStarted = true; StartHint.Visibility = Visibility.Collapsed; Say(); return true; }
            var volumes = Book.Group?.Volumes; int i = volumes?.IndexOf(Book) ?? -1;
            if (i >= 0 && i + 1 < volumes.Count) { Open(volumes[i + 1], 0); return true; }
            return false;
        }

        void Again(HideMode hide)
        {
            if (hide != HideMode.None) Store.Set("hide", (int)hide);
            if (notebook != null) { var n = notebook; if ((n == "errors" ? Store.Errors : Store.Stars).Count == 0) { ResultLayer.Visibility = Visibility.Collapsed; OpenPage(new GalleryView(this)); } else OpenNotebook(n); }
            else Open(Book, Chapter);
        }

        void ShowResult(int wpm, int accuracy)
        {
            var panel = new StackPanel { VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Center, MaxWidth = 640, Margin = new Thickness(24) };
            var missed = session.Words.Where((_, i) => session.Mistakes[i] > 0).Select(w => w.Name).Distinct().ToList();
            panel.Children.Add(Center(Ui.Text(IsArticle ? "打完了" : missed.Count == 0 ? "全对" : "完成", 34, "Text", FontWeights.SemiBold)));
            panel.Children.Add(Center(Ui.Text($"{BookName.Text}  {ChapterName.Text}".Trim(), 14, "Sub", null, new Thickness(0, 6, 0, 28))));
            var numbers = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Center };
            var t = TimeSpan.FromMilliseconds(session.ActiveMs);
            foreach (var (value, name) in new[] { ($"{wpm}", "WPM"), ($"{accuracy}%", "正确率"), ($"{(int)t.TotalMinutes}:{t.Seconds:00}", "用时") })
            {
                var cell = new StackPanel { Width = 130 };
                cell.Children.Add(Center(Ui.Text(value, 30, "Accent", FontWeights.SemiBold))); cell.Children.Add(Center(Ui.Text(name, 12, "Sub")));
                numbers.Children.Add(cell);
            }
            panel.Children.Add(numbers);
            if (!IsArticle && missed.Count > 0)
            {
                panel.Children.Add(Center(Ui.Text("打错过，已记入错题本", 12, "Sub", null, new Thickness(0, 30, 0, 8))));
                var line = Ui.Text(string.Join("　", missed), 16); line.TextAlignment = TextAlignment.Center; panel.Children.Add(Center(line));
            }
            var buttons = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(0, 36, 0, 0) };
            buttons.Children.Add(Ui.TextButton("再来一遍", () => Again(HideMode.None)));
            if (!IsArticle && Hiding == HideMode.None) buttons.Children.Add(Ui.TextButton("默写一遍", () => Again(HideMode.All)));
            var next = Ui.TextButton(HasNext ? "继续  Enter" : "选词库  Enter", Continue, "Primary"); next.Margin = new Thickness(10, 0, 0, 0);
            buttons.Children.Add(next);
            panel.Children.Add(buttons);
            ResultLayer.Children.Clear(); ResultLayer.Children.Add(panel);
            ResultLayer.Opacity = 0; ResultLayer.Visibility = Visibility.Visible; Ui.Fade(ResultLayer, 1, 180);
        }

        static TextBlock Center(TextBlock t) { t.HorizontalAlignment = HorizontalAlignment.Center; return t; }
        bool HasNext => notebook != null ? notebook == "errors" && Store.Errors.Count > 0
            : Chapter + 1 < Book.ChapterCount || Book.Group != null && Book.Group.Volumes.IndexOf(Book) + 1 < Book.Group.Volumes.Count;
        void Continue() { if (!NextChapter()) OpenPage(new GalleryView(this)); }

        // ---- Keys

        void OnKeyDown(object sender, KeyEventArgs e)
        {
            bool ctrl = (Keyboard.Modifiers & ModifierKeys.Control) != 0 && (Keyboard.Modifiers & ModifierKeys.Alt) == 0;
            var handled = true;
            if (e.Key == Key.Escape) Escape();
            else if (e.Key == Key.F11 && !e.IsRepeat) ToggleZen();
            else if (ResultLayer.Visibility == Visibility.Visible && PageLayer.Visibility != Visibility.Visible && SheetLayer.Visibility != Visibility.Visible)
            {
                // The Enter or the letter of the last word must not leave the results before they are seen.
                if (e.Key == Key.Enter && !e.IsRepeat) Continue(); else handled = false;
            }
            else if (IsCovered) handled = false;
            else if (e.Key == Key.Tab) Peek(true);
            else if (ctrl && e.Key == Key.J) SayAgain();
            else if (ctrl && e.Key == Key.D) ToggleDictation();
            else if (ctrl && e.Key == Key.S) ToggleStar();
            else if (ctrl && e.Key == Key.Right) Move(1);
            else if (ctrl && e.Key == Key.Left) Move(-1);
            else handled = false;
            e.Handled = handled;
        }

        void Escape()
        {
            if (SheetLayer.Visibility == Visibility.Visible) CloseSettings();
            else if (PageLayer.Visibility == Visibility.Visible) { if (!((PageLayer.Children[0] as IPage)?.GoBack() ?? false)) ClosePage(); }
            else if (isZen) ToggleZen();
        }

        void Peek(bool on) { if (isPeeking == on || session.IsDone) return; isPeeking = on; Render(); }

        void ToggleDictation()
        {
            if (IsArticle) return;
            Store.Set("hide", Hiding == HideMode.None ? Store.Get("lastHide", 1) : 0);
            if (Hiding != HideMode.None) Store.Set("lastHide", (int)Hiding);
            Render(); RenderMarks();
        }

        void ToggleStar() { if (IsArticle || session.Current == null) return; Store.ToggleStar(session.Current, WordLanguage, DateTime.Now); RenderMarks(); }

        // ---- Zen

        internal bool IsZen => isZen;

        void ToggleZen()
        {
            if (!isZen)
            {
                CloseSettings(); ClosePage(); if (ResultLayer.Visibility == Visibility.Visible) Continue();
                if (PageLayer.Visibility == Visibility.Visible) return;
                isZen = true; stateBeforeZen = WindowState;
                Topmost = false; WindowStyle = WindowStyle.None; ResizeMode = ResizeMode.NoResize;
                // A window that is maximized already would leave the taskbar in view.
                WindowState = WindowState.Normal; WindowState = WindowState.Maximized;
                foreach (UIElement e in new UIElement[] { TopBar, Status, CaptionButtons }) e.Visibility = Visibility.Hidden;
                StartHint.Visibility = Visibility.Collapsed;
                BuildZenBar(); ShowZenBar();
                Ui.Fade(ZenBack, 1, 900); Breathe();
                Mixer.Ambient(Store.Get("ambient", ""), Store.Get("ambientVolume", 40) / 100.0);
            }
            else
            {
                isZen = false;
                WindowStyle = WindowStyle.SingleBorderWindow; ResizeMode = ResizeMode.CanResize; WindowState = stateBeforeZen;
                foreach (UIElement e in new UIElement[] { TopBar, Status, CaptionButtons }) e.Visibility = Visibility.Visible;
                ZenBar.Visibility = Visibility.Collapsed; zenIdle.Stop(); Cursor = null;
                Ui.Fade(ZenBack, 0, 300);
                Mixer.Ambient("", 0);
            }
            FitMaximized(); Refresh();
        }

        void Breathe()
        {
            if (!Ui.HasMotion || !(ZenBack.Background is RadialGradientBrush glow)) return;
            var a = new DoubleAnimation(0.55, 0.95, TimeSpan.FromSeconds(7)) { AutoReverse = true, RepeatBehavior = RepeatBehavior.Forever, EasingFunction = new SineEase { EasingMode = EasingMode.EaseInOut } };
            Timeline.SetDesiredFrameRate(a, 20);
            glow.BeginAnimation(RadialGradientBrush.RadiusXProperty, a); glow.BeginAnimation(RadialGradientBrush.RadiusYProperty, a);
        }

        void BuildZenBar()
        {
            ZenBar.Children.Clear();
            var chips = Ui.Chips(SettingsView.Ambients, Store.Get("ambient", ""), id => { Store.Set("ambient", id); Mixer.Ambient(id, Store.Get("ambientVolume", 40) / 100.0); });
            ZenBar.Children.Add(chips);
            var hint = Ui.Text("Esc 退出", 13, "Sub", null, new Thickness(14, 0, 0, 6)); hint.VerticalAlignment = VerticalAlignment.Center;
            ZenBar.Children.Add(hint);
        }

        void ShowZenBar() { ZenBar.Visibility = Visibility.Visible; Ui.Fade(ZenBar, 1, 200); Cursor = null; zenIdle.Stop(); zenIdle.Start(); }

        Point lastMouse;
        void OnMouse(object sender, MouseEventArgs e)
        {
            // Windows also sends this when the page moves under a mouse that rests.
            var p = PointToScreen(e.GetPosition(this));
            if (isZen && (p - lastMouse).Length > 3) ShowZenBar();
            lastMouse = p;
        }

        // ---- Pages

        void OnBook(object sender, RoutedEventArgs e) => OpenPage(new GalleryView(this));

        internal void OpenPage(UIElement page)
        {
            Speaker.Stop();
            PageLayer.Children.Clear(); PageLayer.Children.Add(page);
            PageLayer.Opacity = 0; PageLayer.Visibility = Visibility.Visible; Ui.Fade(PageLayer, 1, 140);
        }

        internal void ClosePage()
        {
            if (PageLayer.Visibility != Visibility.Visible) return;
            PageLayer.Visibility = Visibility.Collapsed; PageLayer.Children.Clear();
            Keyboard.ClearFocus(); Focus(); RenderMarks();
        }

        void OpenSettings()
        {
            Sheet.Child = new SettingsView(this);
            SheetLayer.Opacity = 0; SheetLayer.Visibility = Visibility.Visible; Ui.Fade(SheetLayer, 1, 140);
        }
        internal void CloseSettings()
        {
            if (SheetLayer.Visibility != Visibility.Visible) return;
            SheetLayer.Visibility = Visibility.Collapsed; Sheet.Child = null; Focus();
        }
        /// <summary>Shows a changed setting behind the sheet, without reading the word again.</summary>
        internal void Refresh() { ApplyRules(); if (session.IsDone) return; var h = hasStarted; hasStarted = false; ShowWord(); hasStarted = h; }
        void OnShade(object sender, MouseButtonEventArgs e) => CloseSettings();
    }

    interface IPage { /** Whether there was a step to go back inside the page. */ bool GoBack(); }
}
