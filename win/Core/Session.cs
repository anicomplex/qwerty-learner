using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text;

namespace Qingqiao.Core
{
    public enum KeyResult { Ignored, Right, Wrong, WordDone, AllDone }

    /// <summary>One run through a list of words. It knows nothing of windows or sounds; the time comes in with each key.</summary>
    public sealed class Session
    {
        /// <summary>A longer gap between two keys counts as a rest, of which only this much is practice.</summary>
        public const long MaxGap = 3000;

        public readonly IReadOnlyList<Word> Words;
        public readonly int[] Mistakes;
        public bool IgnoreCase = true;
        /// <summary>After a wrong key the word starts over. Otherwise it waits for the right key.</summary>
        public bool RestartWord = true;
        /// <summary>How often each word is typed.</summary>
        public int Repeat = 1;

        public int Index { get; private set; }
        public int Position { get; private set; }
        public int Round { get; private set; }
        public int RightKeys { get; private set; }
        public int WrongKeys { get; private set; }
        public long ActiveMs { get; private set; }
        public bool IsDone => Index >= Words.Count;
        public Word Current => IsDone ? null : Words[Index];
        long lastKey = -1;

        public Session(IReadOnlyList<Word> words, int start = 0)
        {
            Words = words;
            Mistakes = new int[words.Count];
            Index = Math.Max(0, Math.Min(start, words.Count - 1));
        }

        public double Accuracy => RightKeys + WrongKeys == 0 ? 1 : (double)RightKeys / (RightKeys + WrongKeys);
        /// <summary>Five right keys are a word, as everywhere.</summary>
        public double Wpm => ActiveMs < 1000 ? 0 : RightKeys / 5.0 / (ActiveMs / 60000.0);

        public KeyResult Type(char c, long now)
        {
            if (IsDone || char.IsControl(c)) return KeyResult.Ignored;
            if (lastKey >= 0 && now > lastKey) ActiveMs += Math.Min(now - lastKey, MaxGap);
            lastKey = now;
            var name = Current.Name;
            if (!Matches(name[Position], c, IgnoreCase))
            {
                WrongKeys++; Mistakes[Index]++;
                return KeyResult.Wrong;
            }
            RightKeys++; Position++;
            if (Position < name.Length) return KeyResult.Right;
            if (++Round < Repeat) { Position = 0; return KeyResult.WordDone; }
            return KeyResult.AllDone == Peek() ? KeyResult.AllDone : KeyResult.WordDone;
        }

        KeyResult Peek() => Index + 1 >= Words.Count && Round >= Repeat ? KeyResult.AllDone : KeyResult.WordDone;

        /// <summary>To be called once the wrong letter has been shown for a moment.</summary>
        public void AfterWrong() { if (RestartWord) Position = 0; }

        /// <summary>Goes on after WordDone or AllDone, unless the word has another round.</summary>
        public void Advance() { if (!IsDone && Position >= Current.Name.Length) Move(1); }

        /// <summary>Skips a word, or goes back to one. Past the last word, the run is done.</summary>
        public void Move(int step)
        {
            Index = Math.Max(0, Math.Min(Index + step, Words.Count));
            Position = 0; Round = 0;
        }

        /// <summary>
        /// "e" also types é, and "s" types ß, because most keyboards have no key for them. A character that no
        /// keyboard has at all, such as γ or a Chinese one, takes any key.
        /// </summary>
        public static bool Matches(char expected, char typed, bool ignoreCase)
        {
            char e = Fold(expected), t = Fold(typed);
            if (expected == typed || e == t) return true;
            if (e > 127) return true;
            return ignoreCase && char.ToLowerInvariant(e) == char.ToLowerInvariant(t);
        }

        static char Fold(char c)
        {
            if (c < 128) return c;
            switch (c)
            {
                case '\u2018': case '\u2019': return '\'';
                case '\u201c': case '\u201d': return '"';
                case 'ß': return 's';
                case '\u3000': return ' ';
            }
            if (c >= '\uff01' && c <= '\uff5e') return (char)(c - 0xfee0);
            var d = c.ToString().Normalize(NormalizationForm.FormD);
            return d[0] < 128 ? d[0] : c;
        }
    }

    /// <summary>Listen also hides the meaning: only the voice tells the word.</summary>
    public enum HideMode { None, All, Vowels, Consonants, Listen }

    public static class Dictation
    {
        public static bool Hides(HideMode hide, char c)
        {
            if (hide == HideMode.None || !char.IsLetterOrDigit(c)) return false;
            if (hide == HideMode.All || hide == HideMode.Listen) return true;
            return "aeiouAEIOU".IndexOf(c) >= 0 == (hide == HideMode.Vowels);
        }
    }

    /// <summary>What to ask Youdao for. Null when it has no such recordings.</summary>
    public static class Voice
    {
        public static string Text(Word w, string language)
        {
            var s = w.Name;
            if (language == "romaji" && w.Notation != "") s = w.Notation;
            if (language == "hapin") s = Cyrillic(w.Notation) ? w.Notation : w.Trans.FirstOrDefault(Cyrillic) ?? "";
            var b = new StringBuilder();
            // Youdao refuses brackets, quotation marks and slashes.
            foreach (var c in s.Split('/', '(', '（')[0].Replace("&", " and ")) if ("\"“”「」)）~～".IndexOf(c) < 0) b.Append(c);
            return b.ToString().Trim();
        }

        static bool Cyrillic(string s) => s.Any(c => c >= '\u0400' && c <= '\u04ff');

        public static string Query(Word w, string language, bool british)
        {
            var text = Text(w, language);
            if (text == "") return null;
            var q = "audio=" + Uri.EscapeDataString(text);
            switch (language)
            {
                case "romaji": case "ja": return q + "&le=jap";
                case "zh": return q + "&le=zh";
                case "de": return q + "&le=de";
                case "id": return q + "&le=id";
                case "kk": case "hapin": return q + "&le=ru";
                default: return q + (british ? "&type=1" : "&type=2");
            }
        }

        public static string Culture(string language, bool british)
        {
            switch (language)
            {
                case "romaji": case "ja": return "ja-JP";
                case "zh": return "zh-CN";
                case "de": return "de-DE";
                case "id": return "id-ID";
                case "kk": case "hapin": return "kk-KZ";
                default: return british ? "en-GB" : "en-US";
            }
        }
    }
}
