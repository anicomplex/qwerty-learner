using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Shapes;
using System.Windows.Shell;
using Qingqiao.Core;

namespace Qingqiao
{
    /// <summary>A page over the practice: a title row, tabs on the left, the content on the right.</summary>
    class TabbedPage : Grid
    {
        protected readonly MainWindow Window;
        protected readonly StackPanel Side = new StackPanel { Margin = new Thickness(16, 8, 8, 16), Width = 150 };
        protected readonly Grid Content = new Grid();
        protected readonly Grid Header = new Grid { Height = 60, Margin = new Thickness(16, 0, 130, 0) };

        protected TabbedPage(MainWindow window, string title)
        {
            Window = window;
            RowDefinitions.Add(new RowDefinition { Height = new GridLength(60) }); RowDefinitions.Add(new RowDefinition());
            ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto }); ColumnDefinitions.Add(new ColumnDefinition());
            var left = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Left };
            var back = Ui.IconButton(Ui.Back, "返回  Esc", () => { if (!((this as IPage)?.GoBack() ?? false)) Window.ClosePage(); });
            WindowChrome.SetIsHitTestVisibleInChrome(back, true);
            left.Children.Add(back);
            var name = Ui.Text(title, 18, "Text", FontWeights.SemiBold, new Thickness(8, 0, 0, 0)); name.VerticalAlignment = VerticalAlignment.Center;
            left.Children.Add(name);
            Header.Children.Add(left);
            SetColumnSpan(Header, 2); SetRow(Side, 1); SetRow(Content, 1); SetColumn(Content, 1);
            Children.Add(Header); Children.Add(Side); Children.Add(Content);
            Unloaded += (_, __) => work = null;
        }

        protected RadioButton AddTab(string name, bool isOn, Action onChoose)
        {
            var tab = new RadioButton { Content = name, GroupName = GetHashCode().ToString(), IsChecked = isOn, Margin = new Thickness(0, 0, 0, 2) };
            tab.SetResourceReference(StyleProperty, "SideTab");
            tab.Click += (_, __) => onChoose();
            Side.Children.Add(tab);
            return tab;
        }

        protected StackPanel NewContent()
        {
            var panel = new StackPanel { Margin = new Thickness(12, 4, 24, 32) };
            Content.Children.Clear(); Ui.Scroll(Content, panel);
            work = null;
            return panel;
        }

        IEnumerator<int> work;

        /// <summary>Fills a page piece by piece, so that a long one shows at once and never holds up the keys.</summary>
        protected void Build(IEnumerable<int> pieces) { work = pieces.GetEnumerator(); Continue(work); }

        void Continue(IEnumerator<int> mine)
        {
            if (mine != work) return;
            var time = Stopwatch.StartNew();
            while (time.ElapsedMilliseconds < 12) if (!mine.MoveNext()) return;
            Dispatcher.BeginInvoke(new Action(() => Continue(mine)), System.Windows.Threading.DispatcherPriority.Background);
        }
    }

    sealed class GalleryView : TabbedPage, IPage
    {
        readonly TextBox search = new TextBox { Width = 240, BorderThickness = new Thickness(0), Background = Brushes.Transparent, VerticalContentAlignment = VerticalAlignment.Center, FontSize = 14, Padding = new Thickness(4, 7, 8, 7) };
        readonly Dictionary<Tab, RadioButton> tabs = new Dictionary<Tab, RadioButton>();
        Tab current;
        bool isInBook;

        public GalleryView(MainWindow window) : base(window, "词库")
        {
            current = Window.Pack.Tabs.First(t => t.Shelves.Any(s => s.Items.Any(i => i == window.Book || (i as Group)?.Volumes.Contains(window.Book) == true)));
            foreach (var tab in Window.Pack.Tabs) tabs[tab] = AddTab(tab.Name, tab == current, () => { search.Text = ""; Show(tab); });

            search.SetResourceReference(TextBox.ForegroundProperty, "Text"); search.SetResourceReference(TextBox.CaretBrushProperty, "Text"); search.SetResourceReference(TextBox.FontFamilyProperty, "UiFont");
            // The practice turns the input method off. A search in Chinese needs it.
            InputMethod.SetIsInputMethodEnabled(search, true);
            var hint = Ui.Text("搜索词库和文章", 14, "Sub", null, new Thickness(7, 0, 0, 0)); hint.IsHitTestVisible = false; hint.VerticalAlignment = VerticalAlignment.Center;
            var row = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(10, 0, 0, 0) };
            var icon = Ui.Icon(Ui.Search, 16); icon.VerticalAlignment = VerticalAlignment.Center;
            var field = new Grid(); field.Children.Add(hint); field.Children.Add(search);
            row.Children.Add(icon); row.Children.Add(field);
            var box = new Border { Child = row, CornerRadius = new CornerRadius(8), BorderThickness = new Thickness(1), HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center };
            box.SetResourceReference(Border.BackgroundProperty, "Surface"); box.SetResourceReference(Border.BorderBrushProperty, "Line");
            WindowChrome.SetIsHitTestVisibleInChrome(box, true);
            Header.Children.Add(box);
            search.TextChanged += (_, __) => { hint.Visibility = search.Text == "" ? Visibility.Visible : Visibility.Collapsed; if (search.Text.Trim() == "") Show(current); else ShowFound(); };
            Loaded += (_, __) => Dispatcher.BeginInvoke(new Action(() => Keyboard.Focus(search)), System.Windows.Threading.DispatcherPriority.Input);
            Show(current);
        }

        public bool GoBack()
        {
            if (!isInBook) return false;
            if (search.Text.Trim() == "") Show(current); else ShowFound();
            return true;
        }

        void Show(Tab tab)
        {
            current = tab; isInBook = false; tabs[tab].IsChecked = true;
            Build(Shelves(tab, NewContent()));
        }

        IEnumerable<int> Shelves(Tab tab, StackPanel panel)
        {
            foreach (var shelf in tab.Shelves)
            {
                panel.Children.Add(Ui.Text(shelf.Name, 16, "Text", FontWeights.SemiBold, new Thickness(4, panel.Children.Count == 0 ? 0 : 22, 0, 8)));
                if (shelf.Hint != "") panel.Children.Add(Ui.Text(shelf.Hint, 12, "Sub", null, new Thickness(4, 0, 0, 8)));
                WrapPanel cards = null;
                foreach (var item in shelf.Items)
                {
                    if (item is Book book) { if (cards == null) panel.Children.Add(cards = new WrapPanel()); cards.Children.Add(Card(book)); yield return 0; continue; }
                    cards = null;
                    var group = (Group)item;
                    var row = new WrapPanel { Margin = new Thickness(4, 4, 0, 6) };
                    var name = new StackPanel { Width = 210, VerticalAlignment = VerticalAlignment.Center };
                    name.Children.Add(Ui.Text(group.Name)); if (group.Note != "") name.Children.Add(Ui.Text(group.Note, 12, "Sub"));
                    row.Children.Add(name);
                    foreach (var volume in group.Volumes)
                    {
                        var b = Ui.TextButton(volume.Label, () => Pick(volume), "Card"); b.Padding = new Thickness(12, 6, 12, 6); b.Margin = new Thickness(0, 0, 6, 6);
                        if (volume == Window.Book) { b.SetResourceReference(Control.BorderBrushProperty, "Accent"); b.SetResourceReference(Control.ForegroundProperty, "Accent"); }
                        Ui.Tip(b, volume.Name + "，" + volume.Count + " 词");
                        row.Children.Add(b);
                    }
                    panel.Children.Add(row);
                    yield return 0;
                }
            }
        }

        void ShowFound()
        {
            isInBook = false;
            foreach (var t in tabs.Values) t.IsChecked = false;
            var panel = NewContent();
            var found = Window.Pack.Search(search.Text.Trim());
            if (found.Count == 0) { panel.Children.Add(Ui.Text("没有找到。换个短一点的词试试，比如“雅思”“七年级”。", 14, "Sub", null, new Thickness(4, 12, 0, 0))); return; }
            var cards = new WrapPanel(); panel.Children.Add(cards);
            Build(found.Select(b => cards.Children.Add(Card(b))));
        }

        Button Card(Book book)
        {
            var body = new Grid(); body.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto }); body.RowDefinitions.Add(new RowDefinition()); body.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            var name = Ui.Text(book.Name, 15, "Text", FontWeights.SemiBold); name.TextWrapping = TextWrapping.NoWrap; name.TextTrimming = TextTrimming.CharacterEllipsis;
            var about = Ui.Text(book.Description, 12, "Sub", null, new Thickness(0, 4, 0, 0)); about.TextTrimming = TextTrimming.CharacterEllipsis;
            int done = Enumerable.Range(0, book.ChapterCount).Count(i => Window.Store.IsDone(book.Id, i));
            var state = book.IsArticle ? book.Count + " 句" + (done > 0 ? "，打过" : "") : book.Count + " 词" + (done > 0 ? $"，已打 {done} / {book.ChapterCount} 章" : "");
            var count = Ui.Text(state, 12, done > 0 ? "Accent" : "Sub", null, new Thickness(0, 6, 0, 0));
            SetRow(about, 1); SetRow(count, 2);
            body.Children.Add(name); body.Children.Add(about); body.Children.Add(count);
            var card = Ui.TextButton(body, () => Pick(book), "Card"); card.Width = 232; card.Height = 108; card.Margin = new Thickness(4);
            if (book == Window.Book) card.SetResourceReference(Control.BorderBrushProperty, "Accent");
            Ui.Tip(card, book.Name + "\n" + book.Description); ((TextBlock)((ToolTip)card.ToolTip).Content).MaxWidth = 320;
            return card;
        }

        void Pick(Book book)
        {
            if (book.IsArticle || book.ChapterCount == 1) { Window.Open(book, 0); return; }
            isInBook = true;
            var panel = NewContent();
            panel.Children.Add(Ui.Text(book.Name, 24, "Text", FontWeights.SemiBold, new Thickness(4, 0, 0, 0)));
            panel.Children.Add(Ui.Text(book.Description, 14, "Sub", null, new Thickness(4, 6, 0, 0)));
            int place = Math.Min(Window.Store.Get("place." + book.Id, 0), book.ChapterCount - 1);
            var go = Ui.TextButton(place == 0 ? "从头开始" : "从“" + book.Chapter(place).Name + "”继续", () => Window.Open(book, place), "Primary");
            go.HorizontalAlignment = HorizontalAlignment.Left; go.Margin = new Thickness(4, 18, 0, 0);
            panel.Children.Add(go);
            panel.Children.Add(Ui.Text($"{book.Count} 词，{book.ChapterCount} 章", 13, "Sub", null, new Thickness(4, 26, 0, 8)));
            var grid = new WrapPanel(); panel.Children.Add(grid);
            Build(Chapters(book, place, grid));
        }

        IEnumerable<int> Chapters(Book book, int place, WrapPanel grid)
        {
            bool isNamed = book.Sections.Length > 0;
            for (int i = 0; i < book.ChapterCount; i++)
            {
                int chapter = i; bool isDone = Window.Store.IsDone(book.Id, i);
                var b = Ui.TextButton(isNamed ? book.Chapter(i).Name : (i + 1).ToString(), () => Window.Open(book, chapter), "Card");
                b.Padding = isNamed ? new Thickness(12, 7, 12, 7) : new Thickness(0); b.Height = 36; b.Margin = new Thickness(3); b.HorizontalContentAlignment = HorizontalAlignment.Center; b.VerticalContentAlignment = VerticalAlignment.Center;
                if (!isNamed) b.Width = 50;
                if (isDone) { b.SetResourceReference(Control.BackgroundProperty, "AccentSoft"); b.SetResourceReference(Control.ForegroundProperty, "Accent"); var c = Window.Store.Done[book.Id + "\t" + i]; Ui.Tip(b, $"打过 {c.Times} 遍，最快 {c.BestWpm} WPM，上次正确率 {c.LastAccuracy}%"); }
                if (i == place) b.SetResourceReference(Control.BorderBrushProperty, "Accent");
                yield return grid.Children.Add(b);
            }
        }
    }

    sealed class NotesView : TabbedPage
    {
        const int Shown = 200;

        public NotesView(MainWindow window) : base(window, "记录")
        {
            AddTab("每日复习", true, ShowReview); AddTab("错题本", false, () => ShowNotes("errors")); AddTab("生词本", false, () => ShowNotes("stars")); AddTab("统计", false, ShowStats);
            ShowReview();
        }

        void ShowReview()
        {
            var panel = NewContent(); var store = Window.Store; int due = store.Due(DateTime.Now).Count;
            panel.Children.Add(Ui.Text(due > 0 ? $"今天有 {due} 个词该复习" : store.ReviewCount == 0 ? "还没有要复习的词" : "今天没有要复习的词", 24, "Text", FontWeights.SemiBold, new Thickness(4, 0, 0, 6)));
            panel.Children.Add(Ui.Text(store.ReviewCount == 0 ? "打过的词会自动排进来，第二天开始复习。" : "看释义写单词。记住了就隔更久再来：第 1、2、4、7、15、30、60 天。偷看或者错两次以上，从头开始。", 14, "Sub", null, new Thickness(4, 0, 0, 0)));
            if (due > 0)
            {
                var go = Ui.TextButton(due > Book.ChapterLength ? $"先复习 {Book.ChapterLength} 个" : "开始复习", () => Window.OpenNotebook("review"), "Primary");
                go.HorizontalAlignment = HorizontalAlignment.Left; go.Margin = new Thickness(4, 18, 0, 0); panel.Children.Add(go);
            }
            if (store.ReviewCount == 0) return;
            panel.Children.Add(Ui.Text("接下来七天", 16, "Text", FontWeights.SemiBold, new Thickness(4, 32, 0, 12)));
            var row = new WrapPanel { Margin = new Thickness(4, 0, 0, 0) };
            for (int i = 1; i <= 7; i++)
            {
                var day = DateTime.Today.AddDays(i); int n = store.DueOn(day);
                var cell = new StackPanel { Width = 74 };
                cell.Children.Add(Ui.Text(n.ToString(), 22, n > 0 ? "Accent" : "Sub", FontWeights.SemiBold)); cell.Children.Add(Ui.Text(i == 1 ? "明天" : i == 2 ? "后天" : $"{day:M 月 d 日}", 12, "Sub"));
                row.Children.Add(cell);
            }
            panel.Children.Add(row);
            panel.Children.Add(Ui.Text($"一共排了 {store.ReviewCount} 个词，{store.KnownCount} 个已经记牢。", 13, "Sub", null, new Thickness(4, 28, 0, 0)));
        }

        void ShowNotes(string which)
        {
            var notes = which == "errors" ? Window.Store.Errors : Window.Store.Stars;
            var panel = NewContent();
            if (notes.Count == 0)
            {
                panel.Children.Add(Ui.Text(which == "errors" ? "还没有错题" : "还没有生词", 18, "Text", FontWeights.SemiBold, new Thickness(4, 12, 0, 6)));
                panel.Children.Add(Ui.Text(which == "errors" ? "打错的词会自动记到这里。" : "练习时按 Ctrl+S，或者点右上角的星，把词收进来。", 14, "Sub", null, new Thickness(4, 0, 0, 0)));
                return;
            }
            var head = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(4, 0, 0, 14) };
            head.Children.Add(Ui.TextButton(notes.Count > Book.ChapterLength ? $"练最近的 {Book.ChapterLength} 个" : $"练这 {notes.Count} 个", () => Window.OpenNotebook(which), "Primary"));
            var about = Ui.Text(which == "errors" ? $"共 {notes.Count} 个。在这里练对了，次数减一，减到零就移出。" : $"共 {notes.Count} 个", 13, "Sub", null, new Thickness(14, 0, 0, 0)); about.VerticalAlignment = VerticalAlignment.Center;
            head.Children.Add(about); panel.Children.Add(head);
            Build(Rows(notes, which, panel));
        }

        IEnumerable<int> Rows(IReadOnlyList<Note> notes, string which, StackPanel panel)
        {
            foreach (var note in notes.Take(Shown).ToList())
            {
                var row = new Grid { Margin = new Thickness(4, 0, 0, 0), MinHeight = 44 };
                foreach (var w in new[] { new GridLength(200), new GridLength(1, GridUnitType.Star), GridLength.Auto, GridLength.Auto }) row.ColumnDefinitions.Add(new ColumnDefinition { Width = w });
                void Put(UIElement e, int c) { SetColumn(e, c); row.Children.Add(e); }
                var name = Ui.Text(note.Word.Name, 16, "Text", FontWeights.SemiBold); name.VerticalAlignment = VerticalAlignment.Center; Put(name, 0);
                var trans = Ui.Text(string.Join("　", note.Word.Trans), 13, "Sub", null, new Thickness(8, 6, 8, 6)); trans.VerticalAlignment = VerticalAlignment.Center; Put(trans, 1);
                if (which == "errors") { var count = Ui.Text(note.Count + " 次", 13, "Wrong", null, new Thickness(0, 0, 8, 0)); count.VerticalAlignment = VerticalAlignment.Center; Put(count, 2); }
                Border line = null;
                Put(Ui.IconButton(Ui.X, "移出", () => { Window.Store.Forget(note); panel.Children.Remove(line); }, 14), 3);
                line = new Border { Child = row, BorderThickness = new Thickness(0, 0, 0, 1) }; line.SetResourceReference(Border.BorderBrushProperty, "Line");
                yield return panel.Children.Add(line);
            }
            if (notes.Count > Shown) panel.Children.Add(Ui.Text($"这里只列出最近的 {Shown} 个。", 12, "Sub", null, new Thickness(4, 12, 0, 0)));
        }

        void ShowStats()
        {
            var panel = NewContent(); var store = Window.Store; var today = store.On(DateTime.Now); var all = store.Days.Values;
            long keys = all.Sum(d => (long)d.RightKeys + d.WrongKeys);
            var numbers = new WrapPanel { Margin = new Thickness(4, 4, 0, 24) };
            foreach (var (value, name) in new[] {
                (today.Words.ToString(), "今天的词"), ((today.Ms / 60000).ToString(), "今天的分钟"), (store.Streak(DateTime.Now).ToString(), "连续天数"),
                (all.Sum(d => (long)d.Words).ToString("N0"), "一共的词"), (keys == 0 ? "-" : (all.Sum(d => (long)d.RightKeys) * 100 / keys) + "%", "总正确率") })
            {
                var cell = new StackPanel { Width = 124, Margin = new Thickness(0, 0, 0, 12) };
                cell.Children.Add(Ui.Text(value, 30, "Accent", FontWeights.SemiBold)); cell.Children.Add(Ui.Text(name, 12, "Sub")); numbers.Children.Add(cell);
            }
            panel.Children.Add(numbers);
            panel.Children.Add(Ui.Text("最近半年", 16, "Text", FontWeights.SemiBold, new Thickness(4, 0, 0, 10)));
            var map = new Canvas { Height = 7 * 17, Width = 27 * 17, HorizontalAlignment = HorizontalAlignment.Left, Margin = new Thickness(4, 0, 0, 0) };
            var first = DateTime.Today.AddDays(-26 * 7 - ((int)DateTime.Today.DayOfWeek + 6) % 7);
            for (var d = first; d <= DateTime.Today; d = d.AddDays(1))
            {
                int i = (d - first).Days, words = store.On(d).Words; bool any = store.On(d).RightKeys > 0;
                var cell = new Rectangle { Width = 13, Height = 13, RadiusX = 3, RadiusY = 3 };
                cell.SetResourceReference(Shape.FillProperty, any ? "Accent" : "Line");
                if (any) cell.Opacity = words < 20 ? 0.35 : words < 60 ? 0.6 : words < 120 ? 0.8 : 1;
                Ui.Tip(cell, $"{d:M 月 d 日}，{words} 词");
                Canvas.SetLeft(cell, i / 7 * 17); Canvas.SetTop(cell, i % 7 * 17); map.Children.Add(cell);
            }
            panel.Children.Add(map);
        }
    }

    /// <summary>The sheet on the right. Every choice applies at once.</summary>
    sealed class SettingsView : Grid
    {
        public static readonly (string, string)[] Ambients = { ("", "安静"), ("rain", "雨"), ("wind", "风"), ("waves", "海浪") };
        static readonly string[] KeySounds = { "Default", "Alpacas", "Buckling Spring", "Cherry MX Blacks", "Cherry MX Blues", "Cherry MX Browns", "Gateron Black Inks", "Gateron Red Inks", "Holy Pandas", "Kailh Box Navies", "NovelKeys Creams", "SKCM Blue Alps", "Topre", "Turquoise Tealios" };
        /// <summary>Only for its picture: a little of a blue desktop.</summary>
        static readonly Theme Mica = new Theme { Id = "mica", Name = "云母", Accent = Color.FromRgb(0x4F, 0x46, 0xE5) };
        readonly StackPanel panel = new StackPanel { Margin = new Thickness(22, 14, 22, 30) };
        readonly MainWindow window;
        readonly Store store;

        public SettingsView(MainWindow window)
        {
            this.window = window; store = window.Store;
            RowDefinitions.Add(new RowDefinition { Height = new GridLength(48) }); RowDefinitions.Add(new RowDefinition());
            var body = new Grid(); SetRow(body, 1); Ui.Scroll(body, panel); Children.Add(body);
            var title = Ui.Text("设置", 18, "Text", FontWeights.SemiBold, new Thickness(22, 8, 0, 0)); title.VerticalAlignment = VerticalAlignment.Center; Children.Add(title);

            Head("主题");
            var swatches = new WrapPanel(); panel.Children.Add(swatches);
            void Swatches()
            {
                swatches.Children.Clear();
                foreach (var t in new[] { null, Mica }.Concat(Theme.All)) swatches.Children.Add(Swatch(t, Swatches));
            }
            Swatches();

            Head("按键音");
            Chips(new[] { ("", "关") }.Concat(KeySounds.Select(k => (k, k == "Default" ? "默认" : k))), "keySound", "Default", id => window.Mixer.Play(id, store.Get("keyVolume", 60) / 100.0));
            Volume("keyVolume", 60, () => window.Mixer.Play(store.Get("keySound", "Default"), store.Get("keyVolume", 60) / 100.0));
            Head("对错提示音");
            Switch("播放提示音", "hint", true);
            Volume("hintVolume", 40, () => window.Mixer.Play("_right", store.Get("hintVolume", 40) / 100.0));
            Head("发音");
            Switch("自动朗读单词", "say", true);
            Chips(new[] { ("us", "美音"), ("uk", "英音") }, "accent", "us", _ => window.SayAgain());
            Volume("sayVolume", 90, window.SayAgain);
            Head("禅意环境音");
            Chips(Ambients, "ambient", "", id => Preview(id));
            Volume("ambientVolume", 40, () => Preview(store.Get("ambient", "")));

            Head("练习");
            Label("看不看得见单词"); Chips(new[] { ("0", "跟打"), ("1", "默写"), ("2", "默写元音"), ("3", "默写辅音"), ("4", "听写") }, "hide", "0", id => { if (id != "0" && id != "4") store.Set("lastHide", id); });
            Label("每个词打几遍，下一章生效"); Chips(new[] { ("1", "1"), ("2", "2"), ("3", "3"), ("5", "5") }, "repeat", "1");
            Switch("打错后整词重打", "restart", true);
            Switch("不区分大小写", "ignoreCase", true);
            Switch("打过的词排进每日复习", "plan", true);
            Switch("章内乱序，下一章生效", "shuffle", false);

            Head("显示");
            Chips(new[] { ("mono", "等宽"), ("serif", "衬线"), ("sans", "无衬线") }, "font", "mono");
            Label("字号"); Chips(new[] { ("80", "小"), ("100", "中"), ("125", "大"), ("150", "特大") }, "size", "100");
            Switch("音标", "phonetic", true); Switch("释义", "trans", true); Switch("例句", "example", true);

            Head("快捷键");
            foreach (var (key, what) in new[] { ("Tab 按住", "偷看答案"), ("Ctrl + J", "再听一遍"), ("Ctrl + D", "默写开关"), ("Ctrl + T", "听写开关"), ("Ctrl + R", "每日复习"), ("Ctrl + S", "收进生词本"), ("Ctrl + ← →", "上一个、下一个词"), ("F11", "禅意模式"), ("Esc", "返回") })
            {
                var row = new Grid { Margin = new Thickness(0, 3, 0, 3) }; var k = Ui.Text(key, 13, "Sub"); k.HorizontalAlignment = HorizontalAlignment.Right; row.Children.Add(Ui.Text(what, 13)); row.Children.Add(k); panel.Children.Add(row);
            }

            Head("关于");
            panel.Children.Add(Ui.Text("轻敲 2.1。词库、例句和按键音来自开源项目 Qwerty Learner，带编号的例句来自 Tatoeba（CC BY 2.0 FR）。“菌译”词条选自 anicomplex/Junyi，限非商业使用。其余按 GPL-3.0 发布。只在下载单词发音时访问 dict.youdao.com。", 12, "Sub"));
            var folder = Ui.TextButton("打开数据文件夹", () => Process.Start("explorer.exe", "\"" + store.Folder + "\"")); folder.HorizontalAlignment = HorizontalAlignment.Left; folder.Margin = new Thickness(-10, 8, 0, 0); folder.SetResourceReference(Control.ForegroundProperty, "Accent"); panel.Children.Add(folder);
            Unloaded += (_, __) => { if (!window.IsZen) window.Mixer.Ambient("", 0); };
        }

        void Preview(string ambient) => window.Mixer.Ambient(ambient, store.Get("ambientVolume", 40) / 100.0);
        void Head(string text) => panel.Children.Add(Ui.Text(text, 14, "Text", FontWeights.SemiBold, new Thickness(0, panel.Children.Count == 0 ? 0 : 26, 0, 10)));
        void Label(string text) => panel.Children.Add(Ui.Text(text, 13, "Sub", null, new Thickness(0, 8, 0, 6)));
        void Chips(IEnumerable<(string, string)> choices, string key, string fallback, Action<string> then = null) => panel.Children.Add(Ui.Chips(choices, store.Get(key, fallback), id => { store.Set(key, id); then?.Invoke(id); window.Refresh(); }));

        void Switch(string text, string key, bool fallback)
        {
            var c = new CheckBox { Content = text, IsChecked = store.Get(key, fallback) };
            c.Click += (_, __) => { store.Set(key, c.IsChecked == true); window.Refresh(); };
            panel.Children.Add(c);
        }

        void Volume(string key, int fallback, Action preview)
        {
            var row = new DockPanel { Margin = new Thickness(0, 4, 0, 0) };
            var value = Ui.Text(store.Get(key, fallback) + "%", 12, "Sub"); value.Width = 36; value.Margin = new Thickness(10, 0, 0, 0); value.VerticalAlignment = VerticalAlignment.Center; DockPanel.SetDock(value, Dock.Right);
            var icon = Ui.Icon(Ui.Volume, 16); icon.VerticalAlignment = VerticalAlignment.Center; icon.Margin = new Thickness(0, 0, 8, 0); DockPanel.SetDock(icon, Dock.Left);
            var slider = new Slider { Maximum = 100, Value = store.Get(key, fallback), SmallChange = 5, LargeChange = 10 };
            slider.ValueChanged += (_, e) => value.Text = (int)e.NewValue + "%";
            // Written once the hand lets go, not for every step on the way.
            void Keep() { store.Set(key, (int)slider.Value); preview(); }
            slider.PreviewMouseLeftButtonUp += (_, __) => Dispatcher.BeginInvoke(new Action(Keep));
            row.Children.Add(value); row.Children.Add(icon); row.Children.Add(slider); panel.Children.Add(row);
        }

        Button Swatch(Theme theme, Action refresh)
        {
            string id = theme?.Id ?? "auto"; bool isOn = store.Get("theme", "auto") == id;
            var picture = new Grid { Width = 50, Height = 40 };
            Border Face(Theme t, CornerRadius r) => new Border { Background = t == Mica ? new LinearGradientBrush(Color.FromRgb(0xDC, 0xE9, 0xFB), Color.FromRgb(0xF4, 0xE4, 0xF1), 45) : (Brush)new SolidColorBrush(t.Bg), CornerRadius = r, Child = new TextBlock { Text = "Aa", FontSize = theme == null ? 12 : 15, FontWeight = FontWeights.SemiBold, Foreground = new SolidColorBrush(t.Accent), HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center } };
            if (theme != null) picture.Children.Add(Face(theme, new CornerRadius(7)));
            else
            {
                picture.ColumnDefinitions.Add(new ColumnDefinition()); picture.ColumnDefinitions.Add(new ColumnDefinition());
                var dark = Face(Theme.All.First(t => t.Id == "ink"), new CornerRadius(0, 7, 7, 0)); SetColumn(dark, 1);
                picture.Children.Add(Face(Theme.All[0], new CornerRadius(7, 0, 0, 7))); picture.Children.Add(dark);
            }
            var frame = new Border { Child = picture, BorderThickness = new Thickness(isOn ? 2 : 1), Padding = new Thickness(isOn ? 0 : 1), CornerRadius = new CornerRadius(9) };
            frame.SetResourceReference(Border.BorderBrushProperty, isOn ? "Accent" : "Line");
            var body = new StackPanel(); body.Children.Add(frame);
            var name = Ui.Text(theme?.Name ?? "跟随系统", 12, isOn ? "Accent" : "Sub", null, new Thickness(0, 4, 0, 0)); name.HorizontalAlignment = HorizontalAlignment.Center; body.Children.Add(name);
            var b = Ui.TextButton(body, () => { store.Set("theme", id); window.ApplyTheme(); refresh(); }); b.Padding = new Thickness(4); b.Margin = new Thickness(0, 0, 0, 4);
            if (theme == Mica) Ui.Tip(b, "背景透出一点桌面壁纸的颜色，深浅跟随系统。\n需要 Windows 11，并在系统设置里打开“透明效果”。");
            return b;
        }
    }
}
