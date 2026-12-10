using System.Text;
using System.Text.RegularExpressions;
using BookTok.Api.Features.Conversion.Epub;
using UglyToad.PdfPig;
using UglyToad.PdfPig.Content;
using UglyToad.PdfPig.DocumentLayoutAnalysis;
using UglyToad.PdfPig.DocumentLayoutAnalysis.PageSegmenter;
using UglyToad.PdfPig.DocumentLayoutAnalysis.ReadingOrderDetector;
using UglyToad.PdfPig.DocumentLayoutAnalysis.WordExtractor;
using UglyToad.PdfPig.Outline;
using UglyToad.PdfPig.Tokens;

namespace BookTok.Api.Features.Conversion;

public sealed record PdfToEpubOptions(string? Title = null, string? Author = null, string? Language = null, string? FileName = null);

public sealed record PdfToEpubReport(int Pages, int Chapters, int Paragraphs, int Images);

/// <summary>
/// Converte PDF com texto em EPUB "refluível": extrai blocos na ordem de leitura,
/// tira cabeçalhos, rodapés e números de página, junta linhas e hifenização,
/// detecta títulos pelo tamanho da fonte e divide capítulos pelos marcadores do
/// PDF (ou pelos títulos). PDF escaneado (sem texto) precisa de OCR e é recusado.
/// </summary>
public sealed partial class PdfToEpubConverter
{
    /// <summary>Imagens menores que isso (em pontos) são ícones e enfeites.</summary>
    private const double MinImageSize = 72;

    private const int PagesPerChunk = 10;

    public PdfToEpubReport Convert(Stream pdf, Stream output, PdfToEpubOptions options)
    {
        PdfDocument document;
        try
        {
            document = PdfDocument.Open(pdf);
        }
        catch (Exception ex) when (ex is not OutOfMemoryException)
        {
            var encrypted = ex.GetType().Name.Contains("Encrypt", StringComparison.OrdinalIgnoreCase)
                            || ex.Message.Contains("password", StringComparison.OrdinalIgnoreCase);
            throw new ConversionException(encrypted
                ? "O PDF está protegido por senha."
                : "O arquivo enviado não é um PDF válido.");
        }

        using (document)
        {
            var pages = document.GetPages().Select(ReadPage).ToList();
            var letters = pages.Sum(p => p.LetterCount);
            if (letters < 20 * Math.Max(1, pages.Count) / 4)
                throw new ConversionException(
                    "O PDF não tem texto selecionável (provavelmente é escaneado). A conversão precisaria de OCR, que não é suportado.");

            RemoveRepeatedMargins(pages);
            var bodySize = BodyFontSize(pages);
            var blocks = Classify(pages, bodySize);
            blocks = MergeAcrossPages(blocks);

            var chapters = SplitChapters(blocks, document, pages.Count);
            var cover = FindCover(pages);

            var title = FirstNonEmpty(options.Title, Info(document, "Title"),
                            options.FileName is null ? null : Path.GetFileNameWithoutExtension(options.FileName))
                        ?? "Sem título";
            var author = FirstNonEmpty(options.Author, Info(document, "Author"));
            var book = new EpubBook(title, author, FirstNonEmpty(options.Language) ?? "pt-BR", chapters, cover);
            EpubWriter.Write(book, output);

            return new PdfToEpubReport(
                pages.Count,
                chapters.Count,
                chapters.Sum(c => c.Blocks.Count(b => b is EpubParagraph)),
                chapters.Sum(c => c.Blocks.Count(b => b is EpubImageBlock)));
        }
    }

    // ---------- Leitura das páginas ----------

    private sealed record PageItem(double Top, double Bottom, double FontSize, int Lines, string Text, EpubImage? Image)
    {
        public bool IsImage => Image is not null;
    }

    private sealed class PageData
    {
        public required int Number { get; init; }
        public required double Height { get; init; }
        public required double Width { get; init; }
        public required List<PageItem> Items { get; init; }
        public int LetterCount { get; init; }
    }

    private static PageData ReadPage(Page page)
    {
        var words = page.GetWords(NearestNeighbourWordExtractor.Instance).Where(w => !string.IsNullOrWhiteSpace(w.Text)).ToList();
        var items = new List<PageItem>();

        if (words.Count > 0)
        {
            var blocks = DocstrumBoundingBoxes.Instance.GetBlocks(words);
            var ordered = UnsupervisedReadingOrderDetector.Instance.Get(blocks.ToList()).ToList();
            foreach (var block in ordered)
            {
                // Linhas com tamanhos de fonte bem diferentes (título + subtítulo
                // agrupados) viram itens separados.
                foreach (var group in GroupBySize(block.TextLines))
                {
                    var text = JoinLines(group);
                    if (text.Length == 0) continue;
                    var top = group.Max(l => l.BoundingBox.Top);
                    var bottom = group.Min(l => l.BoundingBox.Bottom);
                    items.Add(new PageItem(top, bottom, MedianSize(group), group.Count, text, null));
                }
            }
        }

        foreach (var image in page.GetImages())
        {
            if (image.BoundingBox.Width < MinImageSize || image.BoundingBox.Height < MinImageSize) continue;
            var epubImage = ToEpubImage(image);
            if (epubImage is null) continue;

            // Coloca a imagem antes do primeiro bloco que está abaixo dela.
            // Ignora cabeçalho e rodapé, que ficam nas margens.
            var index = items.FindIndex(i =>
                !i.IsImage && i.Top < image.BoundingBox.Top - 1 &&
                i.Top < page.Height * 0.9 && i.Bottom > page.Height * 0.1);
            var item = new PageItem(image.BoundingBox.Top, image.BoundingBox.Bottom, 0, 0, "", epubImage);
            if (index < 0) items.Add(item);
            else items.Insert(index, item);
        }

        return new PageData
        {
            Number = page.Number,
            Height = page.Height,
            Width = page.Width,
            Items = items,
            LetterCount = page.Letters.Count,
        };
    }

    private static EpubImage? ToEpubImage(IPdfImage image)
    {
        try
        {
            var filters = image.ImageDictionary.TryGet(NameToken.Filter, out var token)
                ? token switch
                {
                    NameToken n => [n.Data],
                    ArrayToken a => a.Data.OfType<NameToken>().Select(n => n.Data).ToList(),
                    _ => new List<string>(),
                }
                : [];

            // JPEG (DCTDecode) vai direto, depois de desfazer filtros de transporte
            // como ASCII85 ou Flate que alguns geradores aplicam por cima.
            if (filters.Count > 0 && filters[^1] == "DCTDecode" && !image.IsImageMask)
            {
                var bytes = image.RawMemory.ToArray();
                foreach (var filter in filters.Take(filters.Count - 1))
                    bytes = TransportDecode(filter, bytes) ?? throw new NotSupportedException(filter);
                return new EpubImage(bytes, "image/jpeg");
            }

            return image.TryGetPng(out var png) ? new EpubImage(png, "image/png") : null;
        }
        catch
        {
            return null;
        }
    }

    internal static byte[]? TransportDecode(string filter, byte[] data) => filter switch
    {
        "ASCII85Decode" or "A85" => Ascii85Decode(data),
        "ASCIIHexDecode" or "AHx" => System.Convert.FromHexString(
            new string(Encoding.ASCII.GetString(data).TakeWhile(c => c != '>').Where(Uri.IsHexDigit).ToArray()) is var hex && hex.Length % 2 == 1 ? hex + "0" : hex),
        "FlateDecode" or "Fl" => Inflate(data),
        _ => null,
    };

    private static byte[] Inflate(byte[] data)
    {
        using var input = new System.IO.Compression.ZLibStream(new MemoryStream(data), System.IO.Compression.CompressionMode.Decompress);
        using var output = new MemoryStream();
        input.CopyTo(output);
        return output.ToArray();
    }

    internal static byte[] Ascii85Decode(byte[] data)
    {
        var output = new MemoryStream();
        var tuple = new int[5];
        var count = 0;
        var text = Encoding.ASCII.GetString(data);
        var start = text.StartsWith("<~", StringComparison.Ordinal) ? 2 : 0;
        for (var i = start; i < text.Length; i++)
        {
            var c = text[i];
            if (c == '~') break;
            if (char.IsWhiteSpace(c)) continue;
            if (c == 'z' && count == 0)
            {
                output.Write([0, 0, 0, 0]);
                continue;
            }
            if (c < '!' || c > 'u') throw new FormatException("ASCII85 inválido");
            tuple[count++] = c - '!';
            if (count == 5)
            {
                WriteTuple(output, tuple, 4);
                count = 0;
            }
        }
        if (count > 0)
        {
            for (var i = count; i < 5; i++) tuple[i] = 'u' - '!';
            WriteTuple(output, tuple, count - 1);
        }
        return output.ToArray();

        static void WriteTuple(MemoryStream output, int[] t, int bytes)
        {
            long value = 0;
            foreach (var digit in t) value = value * 85 + digit;
            for (var i = 0; i < bytes; i++) output.WriteByte((byte)(value >> (24 - 8 * i)));
        }
    }

    private static double MedianSize(IEnumerable<TextLine> lines)
    {
        var sizes = lines.SelectMany(l => l.Words).SelectMany(w => w.Letters).Select(l => l.PointSize).Order().ToList();
        return sizes.Count == 0 ? 0 : sizes[sizes.Count / 2];
    }

    private static List<List<TextLine>> GroupBySize(IReadOnlyList<TextLine> lines)
    {
        var groups = new List<List<TextLine>>();
        double current = -1;
        foreach (var line in lines)
        {
            var size = MedianSize([line]);
            if (groups.Count == 0 || Math.Abs(size - current) > current * 0.15)
            {
                groups.Add([]);
                current = size;
            }
            groups[^1].Add(line);
        }
        return groups;
    }

    /// <summary>Junta as linhas de um bloco desfazendo a hifenização de fim de linha.</summary>
    internal static string JoinLines(IEnumerable<TextLine> lines) =>
        JoinLines(lines.Select(l => l.Text));

    internal static string JoinLines(IEnumerable<string> lines)
    {
        var sb = new StringBuilder();
        foreach (var raw in lines)
        {
            var line = WhitespaceRegex().Replace(raw, " ").Trim();
            if (line.Length == 0) continue;
            if (sb.Length == 0)
            {
                sb.Append(line);
                continue;
            }

            var endsWithHyphen = sb[^1] is '-' or '­' && sb.Length >= 2 && char.IsLetter(sb[^2]);
            if (endsWithHyphen && char.IsLower(line[0]))
            {
                sb.Length--;
                sb.Append(line);
            }
            else
            {
                sb.Append(' ').Append(line);
            }
        }
        return sb.ToString();
    }

    // ---------- Limpeza ----------

    /// <summary>Remove cabeçalhos, rodapés e números de página que se repetem nas margens.</summary>
    private static void RemoveRepeatedMargins(List<PageData> pages)
    {
        static bool InMargin(PageItem item, PageData page) =>
            !item.IsImage && item.Lines <= 2 &&
            (item.Bottom > page.Height * 0.90 || item.Top < page.Height * 0.10);

        static string Key(string text) => DigitsRegex().Replace(text.ToLowerInvariant(), "#").Trim();

        var counts = new Dictionary<string, int>();
        foreach (var page in pages)
            foreach (var key in page.Items.Where(i => InMargin(i, page)).Select(i => Key(i.Text)).Distinct())
                counts[key] = counts.GetValueOrDefault(key) + 1;

        var threshold = Math.Max(3, (int)Math.Ceiling(pages.Count * 0.3));
        foreach (var page in pages)
        {
            page.Items.RemoveAll(i =>
                InMargin(i, page) &&
                (PageNumberRegex().IsMatch(i.Text) || (pages.Count >= 3 && counts.GetValueOrDefault(Key(i.Text)) >= threshold)));
        }
    }

    /// <summary>Tamanho de fonte mais usado, ponderado pela quantidade de texto.</summary>
    private static double BodyFontSize(List<PageData> pages)
    {
        var histogram = pages.SelectMany(p => p.Items)
            .Where(i => !i.IsImage && i.FontSize > 0)
            .GroupBy(i => Math.Round(i.FontSize * 2) / 2)
            .Select(g => (Size: g.Key, Weight: g.Sum(i => i.Text.Length)))
            .OrderByDescending(g => g.Weight)
            .FirstOrDefault();
        return histogram.Size > 0 ? histogram.Size : 11;
    }

    private sealed record FlowBlock(int Page, EpubBlock Block);

    private static List<FlowBlock> Classify(List<PageData> pages, double bodySize)
    {
        var result = new List<FlowBlock>();
        foreach (var page in pages)
        {
            foreach (var item in page.Items)
            {
                if (item.Image is not null)
                {
                    result.Add(new FlowBlock(page.Number, new EpubImageBlock(item.Image)));
                    continue;
                }

                var isHeading = item.Text.Length <= 150 && item.Lines <= 3 && item.FontSize >= bodySize * 1.2;
                EpubBlock block = isHeading
                    ? new EpubHeading(item.Text, item.FontSize >= bodySize * 1.6 ? 1 : 2)
                    : new EpubParagraph(item.Text);
                result.Add(new FlowBlock(page.Number, block));
            }
        }

        // Se nenhum título chegou ao nível 1, promove o maior nível encontrado.
        if (result.All(b => b.Block is not EpubHeading { Level: 1 }))
            result = result.Select(b => b.Block is EpubHeading h ? b with { Block = h with { Level = 1 } } : b).ToList();
        return result;
    }

    /// <summary>Parágrafo que termina sem pontuação e continua em minúscula na página seguinte vira um só.</summary>
    private static List<FlowBlock> MergeAcrossPages(List<FlowBlock> blocks)
    {
        var result = new List<FlowBlock>();
        foreach (var block in blocks)
        {
            if (result.Count > 0 &&
                result[^1] is { Block: EpubParagraph prev } last &&
                block.Block is EpubParagraph next &&
                block.Page != last.Page &&
                !SentenceEndRegex().IsMatch(prev.Text) &&
                next.Text.Length > 0 && char.IsLower(next.Text[0]))
            {
                result[^1] = last with { Block = new EpubParagraph(JoinLines([prev.Text, next.Text])) };
                continue;
            }
            result.Add(block);
        }
        return result;
    }

    // ---------- Capítulos ----------

    private static List<EpubChapter> SplitChapters(List<FlowBlock> blocks, PdfDocument document, int pageCount)
    {
        // 1) Marcadores do PDF (sumário) com página.
        var marks = Bookmarks(document);
        if (marks.Count >= 2)
        {
            var chapters = new List<EpubChapter>();
            var before = blocks.Where(b => b.Page < marks[0].Page).Select(b => b.Block).ToList();
            if (before.Count > 0)
                chapters.Add(new EpubChapter(before.OfType<EpubHeading>().FirstOrDefault()?.Text ?? "Início", before));
            for (var i = 0; i < marks.Count; i++)
            {
                var start = marks[i].Page;
                var end = i + 1 < marks.Count ? marks[i + 1].Page : int.MaxValue;
                var content = blocks.Where(b => b.Page >= start && b.Page < end).Select(b => b.Block).ToList();
                if (content.Count == 0) continue;
                if (content.FirstOrDefault() is not EpubHeading)
                    content.Insert(0, new EpubHeading(marks[i].Title, 1));
                chapters.Add(new EpubChapter(marks[i].Title, content));
            }
            if (chapters.Count > 0) return chapters;
        }

        // 2) Títulos de nível 1.
        var headings = blocks.Count(b => b.Block is EpubHeading { Level: 1 });
        if (headings >= 2)
        {
            var chapters = new List<EpubChapter>();
            var current = new List<EpubBlock>();
            var title = "Início";
            foreach (var b in blocks)
            {
                if (b.Block is EpubHeading { Level: 1 } h)
                {
                    if (current.Count > 0) chapters.Add(new EpubChapter(title, current));
                    current = [];
                    title = h.Text;
                }
                current.Add(b.Block);
            }
            if (current.Count > 0) chapters.Add(new EpubChapter(title, current));
            return chapters;
        }

        // 3) Blocos de páginas.
        if (pageCount <= PagesPerChunk)
            return [new EpubChapter(headings == 1 ? ((EpubHeading)blocks.First(b => b.Block is EpubHeading).Block).Text : "Texto", blocks.Select(b => b.Block).ToList())];

        return blocks
            .GroupBy(b => (b.Page - 1) / PagesPerChunk)
            .Select(g => new EpubChapter(
                $"Páginas {g.Key * PagesPerChunk + 1}–{Math.Min(pageCount, (g.Key + 1) * PagesPerChunk)}",
                g.Select(b => b.Block).ToList()))
            .ToList();
    }

    private static List<(string Title, int Page)> Bookmarks(PdfDocument document)
    {
        try
        {
            if (!document.TryGetBookmarks(out var bookmarks)) return [];
            return bookmarks.Roots
                .OfType<DocumentBookmarkNode>()
                .Where(n => !string.IsNullOrWhiteSpace(n.Title) && n.PageNumber > 0)
                .Select(n => (Title: n.Title.Trim(), Page: n.PageNumber))
                .OrderBy(n => n.Page)
                .ToList();
        }
        catch
        {
            return [];
        }
    }

    /// <summary>Uma imagem grande na primeira página vira a capa.</summary>
    private static EpubImage? FindCover(List<PageData> pages)
    {
        var first = pages.FirstOrDefault();
        var image = first?.Items.FirstOrDefault(i => i.IsImage && (i.Top - i.Bottom) > first.Height * 0.5);
        if (image is null) return null;
        first!.Items.Remove(image);
        return image.Image;
    }

    private static string? Info(PdfDocument document, string key)
    {
        try
        {
            var dict = document.Information.DocumentInformationDictionary;
            if (dict is null || !dict.TryGet(NameToken.Create(key), out var token)) return null;
            return token switch
            {
                StringToken s => s.Data,
                HexToken h => h.Data,
                _ => null,
            };
        }
        catch
        {
            return null;
        }
    }

    private static string? FirstNonEmpty(params string?[] values) =>
        values.Select(v => v?.Trim()).FirstOrDefault(v => !string.IsNullOrWhiteSpace(v));

    [GeneratedRegex("\\s+")]
    private static partial Regex WhitespaceRegex();

    [GeneratedRegex("\\d+")]
    private static partial Regex DigitsRegex();

    [GeneratedRegex("^\\s*(\\d+|[ivxlcdm]+|p(á|a)gina\\s+\\d+|page\\s+\\d+|\\d+\\s*(/|de|of)\\s*\\d+)\\s*$", RegexOptions.IgnoreCase)]
    private static partial Regex PageNumberRegex();

    [GeneratedRegex("[.!?…:;\"”»)]\\s*$")]
    private static partial Regex SentenceEndRegex();
}
