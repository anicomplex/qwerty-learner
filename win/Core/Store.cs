using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;

namespace Qingqiao.Core
{
    /// <summary>A word in the notebooks.</summary>
    public sealed class Note { public Word Word; public string Language; public int Count; public string Day; }
    /// <summary>A word that comes back on a day. Step says how far it got; Due is empty once it is known by heart.</summary>
    public sealed class Review { public Word Word; public string Language, Due; public int Step; }
    public sealed class DayStats { public int Words, RightKeys, WrongKeys; public long Ms; }
    public sealed class ChapterDone { public int Times; public int BestWpm; public int LastAccuracy; }

    /// <summary>
    /// The records of the user, as small text files in one folder: anyone can read them, and copying the folder is a backup.
    /// Every file is written beside the old one first, so that a crash leaves one of the two.
    /// </summary>
    public sealed class Store
    {
        public readonly string Folder;
        readonly Dictionary<string, string> settings = new Dictionary<string, string>();
        public readonly List<Note> Errors, Stars;
        public readonly SortedDictionary<string, DayStats> Days = new SortedDictionary<string, DayStats>(StringComparer.Ordinal);
        public readonly Dictionary<string, ChapterDone> Done = new Dictionary<string, ChapterDone>();
        /// <summary>The days until a word comes back, longer each time it is remembered.</summary>
        public static readonly int[] Steps = { 1, 2, 4, 7, 15, 30, 60 };
        readonly List<Review> reviews = new List<Review>();
        readonly Dictionary<string, Review> reviewOf = new Dictionary<string, Review>();
        bool areReviewsChanged;
        static readonly UTF8Encoding Utf8 = new UTF8Encoding(false);

        public Store(string folder)
        {
            Folder = folder;
            Directory.CreateDirectory(folder);
            foreach (var l in Lines("settings.txt")) { var i = l.IndexOf('='); if (i > 0) settings[l.Substring(0, i)] = l.Substring(i + 1); }
            Errors = ReadNotes("errors.tsv"); Stars = ReadNotes("stars.tsv");
            foreach (var l in Lines("days.tsv"))
            {
                var f = l.Split('\t');
                if (f.Length >= 5 && Int(f[1], out var w) && Int(f[2], out var r) && Int(f[3], out var x) && long.TryParse(f[4], out var ms))
                    Days[f[0]] = new DayStats { Words = w, RightKeys = r, WrongKeys = x, Ms = ms };
            }
            foreach (var l in Lines("review.tsv"))
            {
                var f = l.Split(new[] { '\t' }, 4);
                if (f.Length == 4 && Int(f[1], out var step)) Add(new Review { Due = f[0], Step = Math.Max(0, Math.Min(step, Steps.Length)), Language = f[2], Word = new Word(f[3]) });
            }
            foreach (var l in Lines("chapters.tsv"))
            {
                var f = l.Split('\t');
                if (f.Length >= 5 && Int(f[2], out var t) && Int(f[3], out var b) && Int(f[4], out var a))
                    Done[f[0] + "\t" + f[1]] = new ChapterDone { Times = t, BestWpm = b, LastAccuracy = a };
            }
        }

        static bool Int(string s, out int n) => int.TryParse(s, NumberStyles.Integer, CultureInfo.InvariantCulture, out n);

        IEnumerable<string> Lines(string name)
        {
            var p = Path.Combine(Folder, name);
            return File.Exists(p) ? File.ReadAllLines(p, Utf8).Where(l => l.Length > 0) : Enumerable.Empty<string>();
        }

        void Write(string name, IEnumerable<string> lines)
        {
            string p = Path.Combine(Folder, name), t = p + ".tmp";
            File.WriteAllText(t, string.Concat(lines.Select(l => l + "\n")), Utf8);
            if (File.Exists(p)) File.Replace(t, p, null); else File.Move(t, p);
        }

        public string Get(string key, string fallback) => settings.TryGetValue(key, out var v) ? v : fallback;
        public bool Get(string key, bool fallback) => Get(key, fallback ? "1" : "0") == "1";
        public int Get(string key, int fallback) => settings.TryGetValue(key, out var v) && Int(v, out var n) ? n : fallback;
        public void Set(string key, string value) { if (Get(key, null) == value) return; settings[key] = value; SaveSettings(); }
        public void Set(string key, bool value) => Set(key, value ? "1" : "0");
        public void Set(string key, int value) => Set(key, value.ToString(CultureInfo.InvariantCulture));
        void SaveSettings() => Write("settings.txt", settings.OrderBy(p => p.Key, StringComparer.Ordinal).Select(p => p.Key + "=" + p.Value));

        List<Note> ReadNotes(string name) => Lines(name).Select(l => l.Split(new[] { '\t' }, 4)).Where(f => f.Length == 4 && Int(f[0], out _))
            .Select(f => new Note { Count = int.Parse(f[0], CultureInfo.InvariantCulture), Day = f[1], Language = f[2], Word = new Word(f[3]) }).ToList();
        void WriteNotes(string name, List<Note> notes) => Write(name, notes.Select(n => n.Count + "\t" + n.Day + "\t" + n.Language + "\t" + n.Word.Line));

        static string Day(DateTime d) => d.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);

        /// <summary>A mistake puts the word on top of the list. Each time it is typed without one brings it closer to leaving.</summary>
        public void Learn(Word word, string language, int mistakes, bool isErrorPractice, DateTime now)
        {
            int i = Errors.FindIndex(n => n.Word.Key == word.Key);
            if (mistakes > 0)
            {
                var note = i >= 0 ? Errors[i] : new Note { Word = word, Language = language };
                if (i >= 0) Errors.RemoveAt(i);
                note.Count = Math.Min(note.Count + 1, 9); note.Day = Day(now);
                Errors.Insert(0, note);
            }
            else if (i >= 0 && isErrorPractice) { if (--Errors[i].Count <= 0) Errors.RemoveAt(i); }
            else return;
            WriteNotes("errors.tsv", Errors);
        }

        // Many books have the same word with other words for its meaning. It is reviewed once.
        static string ReviewKey(Word word, string language) => language + "\t" + word.Name;
        void Add(Review r) { var key = ReviewKey(r.Word, r.Language); if (reviewOf.ContainsKey(key)) return; reviewOf[key] = r; reviews.Add(r); }

        /// <summary>A word typed for the first time comes back tomorrow.</summary>
        public void Plan(Word word, string language, DateTime now)
        {
            if (reviewOf.ContainsKey(ReviewKey(word, language))) return;
            Add(new Review { Word = word, Language = language, Due = Day(now.AddDays(Steps[0])) });
            areReviewsChanged = true;
        }

        /// <summary>One slip of the finger keeps the word where it is. After more of them, or a look at the answer, it starts over.</summary>
        public void Reviewed(Word word, string language, int mistakes, bool hasPeeked, DateTime now)
        {
            if (!reviewOf.TryGetValue(ReviewKey(word, language), out var r)) return;
            r.Step = hasPeeked || mistakes > 1 ? 0 : mistakes == 1 ? Math.Min(r.Step, Steps.Length - 1) : Math.Min(r.Step + 1, Steps.Length);
            r.Due = r.Step < Steps.Length ? Day(now.AddDays(Steps[r.Step])) : "";
            areReviewsChanged = true;
        }

        /// <summary>What is due today or was due before, the oldest first.</summary>
        public List<Review> Due(DateTime now) { var today = Day(now); return reviews.Where(r => r.Due != "" && string.CompareOrdinal(r.Due, today) <= 0).OrderBy(r => r.Due, StringComparer.Ordinal).ToList(); }
        public int DueOn(DateTime day) { var d = Day(day); return reviews.Count(r => r.Due == d); }
        public int ReviewCount => reviews.Count;
        public int KnownCount => reviews.Count(r => r.Due == "");

        /// <summary>The list gets long, so it is written now and then instead of after every word.</summary>
        public void SaveReviews()
        {
            if (!areReviewsChanged) return;
            Write("review.tsv", reviews.Select(r => r.Due + "\t" + r.Step + "\t" + r.Language + "\t" + r.Word.Line));
            areReviewsChanged = false;
        }

        public bool IsStarred(Word word) => Stars.Any(n => n.Word.Key == word.Key);
        public void ToggleStar(Word word, string language, DateTime now)
        {
            if (Stars.RemoveAll(n => n.Word.Key == word.Key) == 0) Stars.Insert(0, new Note { Word = word, Language = language, Count = 1, Day = Day(now) });
            WriteNotes("stars.tsv", Stars);
        }
        public void Forget(Note note) { if (Errors.Remove(note)) WriteNotes("errors.tsv", Errors); if (Stars.Remove(note)) WriteNotes("stars.tsv", Stars); }

        public void Count(int words, int right, int wrong, long ms, DateTime now)
        {
            if (words + right + wrong == 0) return;
            if (!Days.TryGetValue(Day(now), out var d)) Days[Day(now)] = d = new DayStats();
            d.Words += words; d.RightKeys += right; d.WrongKeys += wrong; d.Ms += ms;
            Write("days.tsv", Days.Select(p => string.Join("\t", p.Key, p.Value.Words, p.Value.RightKeys, p.Value.WrongKeys, p.Value.Ms)));
        }

        public void Finish(string book, int chapter, int wpm, int accuracy)
        {
            var key = book + "\t" + chapter;
            if (!Done.TryGetValue(key, out var c)) Done[key] = c = new ChapterDone();
            c.Times++; c.BestWpm = Math.Max(c.BestWpm, wpm); c.LastAccuracy = accuracy;
            Write("chapters.tsv", Done.Select(p => string.Join("\t", p.Key, p.Value.Times, p.Value.BestWpm, p.Value.LastAccuracy)));
        }
        public bool IsDone(string book, int chapter) => Done.ContainsKey(book + "\t" + chapter);

        /// <summary>Days in a row, up to today or yesterday: the day is not lost before it is over.</summary>
        public int Streak(DateTime now)
        {
            int n = 0; var d = now.Date;
            if (!Days.ContainsKey(Day(d))) d = d.AddDays(-1);
            for (; Days.ContainsKey(Day(d)); d = d.AddDays(-1)) n++;
            return n;
        }
        public DayStats On(DateTime day) => Days.TryGetValue(Day(day), out var d) ? d : new DayStats();
    }
}
