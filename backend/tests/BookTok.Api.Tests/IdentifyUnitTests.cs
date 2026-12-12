using BookTok.Api.Features.Catalog;
using BookTok.Api.Features.Identify;

namespace BookTok.Api.Tests;

public class IsbnTests
{
    [Theory]
    [InlineData("9780747532699", "9780747532699")]
    [InlineData("978-0-7475-3269-9", "9780747532699")]
    [InlineData("0747532699", "9780747532699")]
    [InlineData("0-8044-2957-X", "9780804429573")]
    [InlineData("urn:isbn:9780747532699", "9780747532699")]
    [InlineData("9780747532690", null)]
    [InlineData("0747532698", null)]
    [InlineData("1234", null)]
    [InlineData(null, null)]
    public void Normalizes_to_isbn13(string? input, string? expected) => Assert.Equal(expected, Isbn.ToIsbn13(input));
}

public class TextMatchTests
{
    [Fact]
    public void Title_similarity_ignores_accents_case_and_subtitles()
    {
        Assert.Equal(1, TextMatch.TitleSimilarity("Memórias Póstumas de Brás Cubas", "memorias postumas de bras cubas"));
        Assert.True(TextMatch.TitleSimilarity("Dom Casmurro", "Dom Casmurro: edição comentada") >= 0.9);
        Assert.True(TextMatch.TitleSimilarity("Dom Casmurro", "Quincas Borba") < 0.2);
    }

    [Fact]
    public void Author_similarity_matches_by_surname()
    {
        Assert.Equal(1, TextMatch.AuthorSimilarity(["J.K. Rowling"], ["J. K. Rowling"]));
        Assert.Equal(1, TextMatch.AuthorSimilarity(["Machado de Assis"], ["Joaquim Maria Machado de Assis"]));
        Assert.Equal(0, TextMatch.AuthorSimilarity(["Stephen King"], ["Neil Gaiman"]));
    }

    [Theory]
    [InlineData("Harry Potter e a Pedra Filosofal - J.K. Rowling.epub", "Harry Potter e a Pedra Filosofal", "J.K. Rowling")]
    [InlineData("Daredevil 004 (1964) (Digital) [Empire].cbz", "Daredevil 004", null)]
    [InlineData("dom_casmurro.pdf", "dom casmurro", null)]
    public void Cleans_file_names(string file, string title, string? author)
    {
        var (t, a) = TextMatch.FromFileName(file);
        Assert.Equal(title, t);
        Assert.Equal(author, a);
    }

    [Fact]
    public void Score_without_author_never_auto_matches()
    {
        var request = new IdentifyRequest { Title = "Dom Casmurro" };
        var score = IdentifyService.Score("Dom Casmurro", null, request, "Dom Casmurro", ["Machado de Assis"], 1899, null, isTopResult: true);
        Assert.True(score < IdentifyService.AutoMatchScore);
    }

    [Fact]
    public void Score_with_title_and_author_auto_matches()
    {
        var request = new IdentifyRequest { Title = "Dom Casmurro", Author = "Machado de Assis" };
        var score = IdentifyService.Score("Dom Casmurro", "Machado de Assis", request, "Dom Casmurro", ["Machado de Assis"], 1899, null, isTopResult: false);
        Assert.True(score >= IdentifyService.AutoMatchScore);
    }

    [Fact]
    public void Score_drops_with_very_different_page_count()
    {
        var request = new IdentifyRequest { Title = "Dom Casmurro", Author = "Machado de Assis", PageCount = 40, Kind = CatalogKind.Book };
        var score = IdentifyService.Score("Dom Casmurro", "Machado de Assis", request, "Dom Casmurro", ["Machado de Assis"], null, 300, isTopResult: false);
        Assert.Equal(80, score);
    }
}
