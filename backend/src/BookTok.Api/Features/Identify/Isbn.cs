namespace BookTok.Api.Features.Identify;

public static class Isbn
{
    /// <summary>ISBN-10 ou 13 (com ou sem hífens) → ISBN-13 válido, ou null.</summary>
    public static string? ToIsbn13(string? value)
    {
        if (string.IsNullOrWhiteSpace(value)) return null;
        var chars = value.Where(c => char.IsDigit(c) || c is 'X' or 'x').Select(char.ToUpperInvariant).ToArray();
        var s = new string(chars);
        if (s.Length == 13 && s.All(char.IsDigit) && (s.StartsWith("978") || s.StartsWith("979")))
            return Check13(s[..12]) == s[12] ? s : null;
        if (s.Length == 10 && s[..9].All(char.IsDigit) && (char.IsDigit(s[9]) || s[9] == 'X'))
        {
            var sum = 0;
            for (var i = 0; i < 9; i++) sum += (s[i] - '0') * (10 - i);
            sum += s[9] == 'X' ? 10 : s[9] - '0';
            if (sum % 11 != 0) return null;
            var body = "978" + s[..9];
            return body + Check13(body);
        }
        return null;
    }

    private static char Check13(string first12)
    {
        var sum = 0;
        for (var i = 0; i < 12; i++) sum += (first12[i] - '0') * (i % 2 == 0 ? 1 : 3);
        return (char)('0' + (10 - sum % 10) % 10);
    }
}
