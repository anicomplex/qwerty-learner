using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shapes;
using Microsoft.Win32;

namespace Qingqiao
{
    public sealed class Theme
    {
        public string Id, Name;
        public bool IsDark;
        /// <summary>The window shows Mica, the soft tint of the desktop picture that Windows 11 makes, instead of a color.</summary>
        public bool IsGlass;
        public Color Bg, Bg2, Surface, Text, Sub, Accent, Wrong;

        public static readonly List<Theme> All = Encoding.UTF8.GetString(App.Embedded("themes.tsv")).Split(new[] { '\n' }, StringSplitOptions.RemoveEmptyEntries).Select(l =>
        {
            var f = l.TrimEnd('\r').Split('\t');
            Color C(int i) { var n = int.Parse(f[i], NumberStyles.HexNumber); return Color.FromRgb((byte)(n >> 16), (byte)(n >> 8), (byte)n); }
            return new Theme { Id = f[0], Name = f[1], IsDark = f[2] == "1", Bg = C(3), Bg2 = C(4), Surface = C(5), Text = C(6), Sub = C(7), Accent = C(8), Wrong = C(9) };
        }).ToList();

        /// <summary>"auto" and "mica" follow Windows.</summary>
        public static Theme Find(string id)
        {
            if (id == "auto" || id == "mica")
            {
                var isGlass = id == "mica";
                var light = Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme", 1) as int? ?? 1;
                id = light == 0 ? "ink" : "paper";
                if (isGlass) { var glass = (Theme)All.First(t => t.Id == id).MemberwiseClone(); glass.IsGlass = true; return glass; }
            }
            return All.FirstOrDefault(t => t.Id == id) ?? All[0];
        }

        static Color Alpha(Color c, double a) => Color.FromArgb((byte)(a * 255), c.R, c.G, c.B);

        public void Apply(ResourceDictionary r)
        {
            void Set(string key, Color c) { var b = new SolidColorBrush(c); b.Freeze(); r[key] = b; }
            Set("Bg", IsGlass ? Colors.Transparent : Bg); Set("Surface", IsGlass ? Alpha(Colors.White, IsDark ? 0.06 : 0.65) : Surface); Set("Sheet", Surface); Set("Text", Text); Set("Sub", Sub); Set("Accent", Accent); Set("Wrong", Wrong);
            Set("Line", Alpha(Text, 0.12)); Set("Hover", Alpha(Text, 0.06)); Set("Track", Alpha(Text, 0.22)); Set("AccentSoft", Alpha(Accent, 0.14));
            Set("OnAccent", IsDark ? Bg : Colors.White); Set("Shade", Alpha(Colors.Black, IsDark ? 0.45 : 0.18));
        }
    }

    /// <summary>Small helpers to build the pages in code.</summary>
    public static class Ui
    {
        // From Tabler Icons, MIT License, copyright Paweł Kuna.
        public const string Eye = "M10 12a2 2 0 1 0 4 0a2 2 0 0 0 -4 0 M21 12q-3.6 6 -9 6t-9 -6q3.6 -6 9 -6t9 6",
            EyeOff = "M10.585 10.587a2 2 0 0 0 2.829 2.828 M16.681 16.673A8.7 8.7 0 0 1 12 18q-5.4 0 -9 -6q1.908 -3.18 4.32 -4.674 m2.86 -1.146A9 9 0 0 1 12 6q5.4 0 9 6q-1 1.665 -2.138 2.87 M3 3l18 18",
            Headphones = "M4 15a2 2 0 0 1 2 -2h1a2 2 0 0 1 2 2v3a2 2 0 0 1 -2 2H6a2 2 0 0 1 -2 -2z M15 15a2 2 0 0 1 2 -2h1a2 2 0 0 1 2 2v3a2 2 0 0 1 -2 2h-1a2 2 0 0 1 -2 -2z M4 15v-3a8 8 0 0 1 16 0v3",
            Leaf = "M5 21c.5 -4.5 2.5 -8 7 -10 M9 18c6.218 0 10.5 -3.288 11 -12V4h-4.014c-9 0 -11.986 4 -12 9c0 1 0 3 2 5h3z",
            Notebook = "M6 4h11a2 2 0 0 1 2 2v12a2 2 0 0 1 -2 2H6a1 1 0 0 1 -1 -1V5a1 1 0 0 1 1 -1 m3 0v18 m4 -14h2 m-2 4h2",
            Star = "M12 17.75l-6.172 3.245l1.179 -6.873l-5 -4.867l6.9 -1l3.086 -6.253l3.086 6.253l6.9 1l-5 4.867l1.179 6.873z",
            X = "M18 6L6 18M6 6l12 12", Back = "M5 12h14M5 12l6 6 m-6 -6l6 -6", Down = "M6 9l6 6l6 -6",
            Search = "M3 10a7 7 0 1 0 14 0a7 7 0 1 0 -14 0 m18 11l-6 -6", Check = "M5 12l5 5L20 7",
            Sliders = "M4 6h9 M17 6h3 M15 4v4 M4 12h3 M11 12h9 M9 10v4 M4 18h9 M17 18h3 M15 16v4",
            Volume = "M15 8a5 5 0 0 1 0 8 M6 15H4a1 1 0 0 1 -1 -1v-4a1 1 0 0 1 1 -1h2l3.5 -4.5A.8 .8 0 0 1 11 5v14a.8 .8 0 0 1 -1.5 .5z",
            Minimize = "M6 12h12", Maximize = "M6 6h12v12H6z", Restore = "M6 9h9v9H6z M9 9V6h9v9h-3";

        public static Path Icon(string data, double size = 18, string brush = "Sub", bool isFilled = false)
        {
            var p = new Path { Data = Geometry.Parse(data), StrokeThickness = 1.6, Stretch = Stretch.None, StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round, StrokeLineJoin = PenLineJoin.Round, Width = 24, Height = 24, LayoutTransform = new ScaleTransform(size / 24, size / 24) };
            p.SetResourceReference(Shape.StrokeProperty, brush);
            if (isFilled) p.SetResourceReference(Shape.FillProperty, brush);
            return p;
        }

        public static TextBlock Text(string text, double size = 14, string brush = "Text", FontWeight? weight = null, Thickness margin = default)
        {
            var t = new TextBlock { Text = text, FontSize = size, FontWeight = weight ?? FontWeights.Normal, Margin = margin, TextWrapping = TextWrapping.Wrap };
            t.SetResourceReference(TextBlock.ForegroundProperty, brush);
            return t;
        }

        public static Button IconButton(string icon, string tip, Action onClick, double size = 18)
        {
            var b = new Button { Content = Icon(icon, size), Padding = new Thickness(9), VerticalAlignment = VerticalAlignment.Center };
            Tip(b, tip);
            b.Click += (_, __) => onClick();
            return b;
        }

        public static Button TextButton(object content, Action onClick, string style = null)
        {
            var b = new Button { Content = content };
            if (style != null) b.SetResourceReference(FrameworkElement.StyleProperty, style);
            b.Click += (_, __) => onClick();
            return b;
        }

        public static void Tip(FrameworkElement e, string tip) => e.ToolTip = new ToolTip { Content = Text(tip, 12) };

        public static WrapPanel Chips(IEnumerable<(string id, string name)> choices, string current, Action<string> onChoose)
        {
            var panel = new WrapPanel();
            var group = Guid.NewGuid().ToString();
            foreach (var (id, name) in choices)
            {
                var chip = new RadioButton { Content = name, GroupName = group, IsChecked = id == current };
                chip.SetResourceReference(FrameworkElement.StyleProperty, "Chip");
                chip.Click += (_, __) => onChoose(id);
                panel.Children.Add(chip);
            }
            return panel;
        }

        public static bool HasMotion => SystemParameters.ClientAreaAnimation;

        public static void Fade(UIElement e, double to, int ms, Action then = null)
        {
            if (!HasMotion) ms = 0;
            var a = new DoubleAnimation(to, TimeSpan.FromMilliseconds(ms)) { EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseOut } };
            if (then != null) a.Completed += (_, __) => then();
            e.BeginAnimation(UIElement.OpacityProperty, a);
        }

        public static void Scroll(Panel into, UIElement content)
        {
            into.Children.Add(new ScrollViewer { Content = content, VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Focusable = false, HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled });
        }
    }
}
