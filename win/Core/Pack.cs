using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Text;

namespace Qingqiao.Core
{
    /// <summary>One entry of a dictionary, or one line of an article.</summary>
    public sealed class Word
    {
        public readonly string Line, Name, Us, Uk, Notation, ExampleEn, ExampleZh, ExampleForm, ExampleSource;
        public readonly string[] Trans;

        public Word(string line)
        {
            Line = line;
            var f = line.Split('\t');
            string At(int i) => i < f.Length ? f[i] : "";
            Name = At(0);
            Trans = At(1).Split(new[] { '\x1f' }, StringSplitOptions.RemoveEmptyEntries);
            Us = At(2); Uk = At(3); Notation = At(4);
            ExampleEn = At(5); ExampleZh = At(6); ExampleForm = At(7); ExampleSource = At(8);
        }

        /// <summary>Tells a word in the notebooks: the same spelling can have several meanings.</summary>
        public string Key => Name + "\t" + string.Join("\x1f", Trans);
    }

    public struct Section { public string Name; public int Start, End; }

    public sealed class Book
    {
        public const int ChapterLength = 20;
        public int Index, Count;
        public string Id, Name, Description, Language, Label;
        public bool IsArticle;
        public Group Group;
        public Section[] Sections;

        public int ChapterCount => IsArticle ? 1 : Sections.Length > 0 ? Sections.Length : (Count + ChapterLength - 1) / ChapterLength;

        public Section Chapter(int i)
        {
            if (IsArticle) return new Section { Name = "", Start = 0, End = Count };
            if (Sections.Length > 0) return Sections[i];
            return new Section { Name = "第 " + (i + 1) + " 章", Start = i * ChapterLength, End = Math.Min((i + 1) * ChapterLength, Count) };
        }
    }

    /// <summary>Volumes that belong together.</summary>
    public sealed class Group { public string Name, Note; public readonly List<Book> Volumes = new List<Book>(); }
    /// <summary>Its items are books and groups.</summary>
    public sealed class Shelf { public string Name, Hint; public readonly List<object> Items = new List<object>(); }
    public sealed class Tab { public string Name; public readonly List<Shelf> Shelves = new List<Shelf>(); }

    /// <summary>Reads data/words.pack, which tools/pack.js writes.</summary>
    public sealed class Pack
    {
        readonly byte[] data;
        readonly int blockCount, perBlock, bookCount;
        readonly Dictionary<int, string[]> blocks = new Dictionary<int, string[]>();
        readonly Queue<int> blockOrder = new Queue<int>();
        public readonly List<Tab> Tabs = new List<Tab>();
        public readonly List<Book> Books = new List<Book>();
        readonly Dictionary<string, Book> byId = new Dictionary<string, Book>();

        public Pack(byte[] bytes)
        {
            data = bytes;
            if (Encoding.ASCII.GetString(data, 0, 4) != "QP01") throw new InvalidDataException("words.pack");
            blockCount = BitConverter.ToInt32(data, 4);
            perBlock = BitConverter.ToInt32(data, 8);
            bookCount = BitConverter.ToInt32(data, 12);
            ReadCatalog();
        }

        public Book Find(string id) => id != null && byId.TryGetValue(id, out var b) ? b : null;

        byte[] Part(int i)
        {
            int at = 16 + i * 12, offset = BitConverter.ToInt32(data, at), length = BitConverter.ToInt32(data, at + 4), raw = BitConverter.ToInt32(data, at + 8);
            var result = new byte[raw];
            using (var s = new DeflateStream(new MemoryStream(data, offset, length), CompressionMode.Decompress))
                for (int n = 0, k; n < raw; n += k)
                    if ((k = s.Read(result, n, raw - n)) == 0) throw new InvalidDataException("words.pack");
            return result;
        }

        void ReadCatalog()
        {
            Tab tab = null; Shelf shelf = null; Group group = null;
            foreach (var line in Encoding.UTF8.GetString(Part(blockCount + bookCount)).Split('\n'))
            {
                var f = line.Split('\t');
                switch (f[0])
                {
                    case "T": Tabs.Add(tab = new Tab { Name = f[1] }); break;
                    case "S": tab.Shelves.Add(shelf = new Shelf { Name = f[1], Hint = f[2] }); break;
                    case "G": shelf.Items.Add(group = new Group { Name = f[1], Note = f[2] }); break;
                    case "E": group = null; break;
                    case "D":
                        var b = new Book
                        {
                            Index = int.Parse(f[1]), Id = f[2], Name = f[3], Description = f[4], Count = int.Parse(f[5]), Language = f[6],
                            IsArticle = f[7] == "article", Label = f[8], Group = group,
                            Sections = f[9].Split(new[] { '\x1e' }, StringSplitOptions.RemoveEmptyEntries).Select(s =>
                            {
                                var p = s.Split('\x1f');
                                return new Section { Name = p[0], Start = int.Parse(p[1]), End = int.Parse(p[2]) };
                            }).ToArray(),
                        };
                        Books.Add(b); byId[b.Id] = b;
                        if (group != null) group.Volumes.Add(b); else shelf.Items.Add(b);
                        break;
                }
            }
        }

        int[] EntryNumbers(Book book)
        {
            var numbers = new int[book.Count];
            int last = 0, value = 0, shift = 0, n = 0;
            foreach (var x in Part(blockCount + book.Index))
            {
                value |= (x & 127) << shift; shift += 7;
                if (x >= 128) continue;
                last += (value & 1) == 0 ? value >> 1 : -((value + 1) >> 1);
                numbers[n++] = last; value = shift = 0;
            }
            return numbers;
        }

        Word Entry(int number)
        {
            int block = number / perBlock;
            if (!blocks.TryGetValue(block, out var lines))
            {
                // Text is ten times the size of the pack, so only some of it stays in memory.
                if (blockOrder.Count >= 24) blocks.Remove(blockOrder.Dequeue());
                blocks[block] = lines = Encoding.UTF8.GetString(Part(block)).Split('\n');
                blockOrder.Enqueue(block);
            }
            return new Word(lines[number % perBlock]);
        }

        public List<Word> Words(Book book, int chapter)
        {
            var c = book.Chapter(chapter);
            return EntryNumbers(book).Skip(c.Start).Take(c.End - c.Start).Select(Entry).ToList();
        }

        /// <summary>Books whose name, set or description has every part of the query. Names come first.</summary>
        public List<Book> Search(string query)
        {
            var parts = query.ToLowerInvariant().Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries);
            if (parts.Length == 0) return new List<Book>();
            string Name(Book b) => (b.Name + " " + b.Group?.Name + " " + b.Label).ToLowerInvariant();
            return Books.Where(b => { var t = Name(b) + " " + b.Description.ToLowerInvariant(); return parts.All(t.Contains); })
                .OrderBy(b => parts.All(Name(b).Contains) ? 0 : 1).Take(60).ToList();
        }
    }
}
