using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;

namespace BookTok.Api.Features.Identify;

/// <summary>Comparação de títulos e autores tolerante a acento, caixa, pontuação e palavras soltas.</summary>
public static partial class TextMatch
{
    private static readonly HashSet<string> StopWords =
    [
        "a", "o", "as", "os", "e", "de", "da", "do", "das", "dos", "the", "of", "and", "an", "el", "la", "los", "las", "y", "le", "les", "et",
        "vol", "volume", "edicao", "edition", "ed", "livro", "book", "tomo", "parte", "part",
    ];

    /// <summary>Minúsculas, sem acento, só letras/dígitos e espaço simples.</summary>
    public static string Normalize(string? s)
    {
        if (string.IsNullOrWhiteSpace(s)) return "";
        var decomposed = s.ToLowerInvariant().Normalize(NormalizationForm.FormD);
        var sb = new StringBuilder(decomposed.Length);
        foreach (var c in decomposed)
        {
            var cat = CharUnicodeInfo.GetUnicodeCategory(c);
            if (cat == UnicodeCategory.NonSpacingMark) continue;
            sb.Append(char.IsLetterOrDigit(c) ? c : ' ');
        }
        return SpacesRegex().Replace(sb.ToString(), " ").Trim();
    }

    public static IReadOnlyList<string> Tokens(string? s) =>
        Normalize(s).Split(' ', StringSplitOptions.RemoveEmptyEntries).Where(t => !StopWords.Contains(t)).ToList();

    /// <summary>Chave da obra no nosso banco: título|primeiro autor (sobrenome).</summary>
    public static string WorkKey(string title, string? firstAuthor)
    {
        var author = Tokens(firstAuthor).LastOrDefault() ?? "";
        var key = $"{string.Join(' ', Tokens(title))}|{author}";
        return key.Length > 300 ? key[..300] : key;
    }

    /// <summary>
    /// Semelhança de 0 a 1 entre dois títulos: Dice nos tokens, ou continência
    /// (um título inteiro dentro do outro, ex.: com subtítulo) com pequeno desconto.
    /// </summary>
    public static double TitleSimilarity(string? a, string? b)
    {
        var ta = Tokens(a).ToHashSet();
        var tb = Tokens(b).ToHashSet();
        if (ta.Count == 0 || tb.Count == 0) return 0;
        var common = ta.Intersect(tb).Count();
        var dice = 2.0 * common / (ta.Count + tb.Count);
        var containment = (double)common / Math.Min(ta.Count, tb.Count);
        return Math.Max(dice, containment >= 1 ? 0.9 : 0);
    }

    /// <summary>1 se algum sobrenome bate, parcial se só iniciais/nomes batem.</summary>
    public static double AuthorSimilarity(IEnumerable<string> wanted, IEnumerable<string> found)
    {
        var w = wanted.Select(Tokens).Where(t => t.Count > 0).ToList();
        var f = found.Select(Tokens).Where(t => t.Count > 0).ToList();
        if (w.Count == 0 || f.Count == 0) return 0;
        if (w.Any(a => f.Any(b => a[^1] == b[^1]))) return 1;
        var wt = w.SelectMany(t => t).Where(t => t.Length > 1).ToHashSet();
        var ft = f.SelectMany(t => t).Where(t => t.Length > 1).ToHashSet();
        return wt.Overlaps(ft) ? 0.5 : 0;
    }

    /// <summary>Tira do nome do arquivo o que não é título: extensão, colchetes, parênteses, números de scan.</summary>
    public static (string Title, string? Author) FromFileName(string fileName)
    {
        var name = Path.GetFileNameWithoutExtension(fileName);
        name = BracketsRegex().Replace(name, " ").Replace('_', ' ');
        string? author = null;
        var parts = name.Split(" - ", 2, StringSplitOptions.TrimEntries);
        if (parts.Length == 2 && parts[1].Length > 0 && !parts[1].Any(char.IsDigit))
        {
            name = parts[0];
            author = SpacesRegex().Replace(parts[1], " ").Trim();
        }
        name = name.Replace('.', ' ');
        return (SpacesRegex().Replace(name, " ").Trim(), author);
    }

    [GeneratedRegex("\\s+")]
    private static partial Regex SpacesRegex();

    [GeneratedRegex("[\\[(\\{][^\\])\\}]*[\\])\\}]")]
    private static partial Regex BracketsRegex();
}
