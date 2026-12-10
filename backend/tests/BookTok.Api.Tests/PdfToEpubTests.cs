using System.IO.Compression;
using System.Net;
using System.Net.Http.Headers;
using System.Text.RegularExpressions;
using System.Xml.Linq;
using BookTok.Api.Features.Conversion;
using Microsoft.AspNetCore.Mvc.Testing;
using UglyToad.PdfPig.Core;
using UglyToad.PdfPig.Fonts.Standard14Fonts;
using UglyToad.PdfPig.Writer;

namespace BookTok.Api.Tests;

public class PdfToEpubTests(WebApplicationFactory<Program> factory) : IClassFixture<WebApplicationFactory<Program>>
{
    private static byte[] Fixture(string name) => File.ReadAllBytes(Path.Combine(AppContext.BaseDirectory, "Fixtures", name));

    private static MultipartFormDataContent Upload(byte[] bytes, string name, params (string Key, string Value)[] fields)
    {
        var content = new ByteArrayContent(bytes);
        content.Headers.ContentType = new MediaTypeHeaderValue("application/pdf");
        var form = new MultipartFormDataContent { { content, "file", name } };
        foreach (var (key, value) in fields) form.Add(new StringContent(value), key);
        return form;
    }

    private sealed record Epub(ZipArchive Zip)
    {
        public string Text(string path)
        {
            using var reader = new StreamReader(Zip.GetEntry(path)!.Open());
            return reader.ReadToEnd();
        }

        public IEnumerable<string> Chapters => Zip.Entries.Select(e => e.FullName).Where(n => n.StartsWith("OEBPS/chapter")).Order();

        public List<string> Paragraphs(string chapter) =>
            Regex.Matches(Text(chapter), "<p>(.*?)</p>").Select(m => System.Net.WebUtility.HtmlDecode(m.Groups[1].Value)).ToList();
    }

    private async Task<Epub> ConvertAsync(byte[] pdf, string name, params (string, string)[] fields)
    {
        var client = factory.CreateClient();
        var response = await client.PostAsync("/api/conversions/pdf-to-epub", Upload(pdf, name, fields));
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.Equal("application/epub+zip", response.Content.Headers.ContentType?.MediaType);
        return new Epub(new ZipArchive(new MemoryStream(await response.Content.ReadAsByteArrayAsync())));
    }

    [Fact]
    public async Task Livro_com_marcadores_vira_capitulos_limpos()
    {
        var epub = await ConvertAsync(Fixture("livro.pdf"), "livro.pdf");

        // mimetype primeiro e sem compressão (exigência do EPUB).
        var first = epub.Zip.Entries[0];
        Assert.Equal("mimetype", first.FullName);
        Assert.Equal(first.Length, first.CompressedLength);

        var opf = XDocument.Parse(epub.Text("OEBPS/content.opf"));
        XNamespace dc = "http://purl.org/dc/elements/1.1/";
        Assert.Equal("Dom Casmurro", opf.Descendants(dc + "title").Single().Value);
        Assert.Equal("Machado de Assis", opf.Descendants(dc + "creator").Single().Value);

        var nav = epub.Text("OEBPS/nav.xhtml");
        foreach (var title in new[] { "Dom Casmurro", "I. Do título", "II. Do livro", "III. A denúncia" })
            Assert.Contains($">{title}</a>", nav);

        var chapters = epub.Chapters.ToList();
        Assert.Equal(4, chapters.Count);
        foreach (var chapter in chapters.Skip(1))
        {
            var paragraphs = epub.Paragraphs(chapter);
            // 6 parágrafos por capítulo, mesmo os que atravessam a página.
            Assert.Equal(6, paragraphs.Count);
            Assert.All(paragraphs, p => Assert.StartsWith("Uma noite destas", p));
            Assert.All(paragraphs, p => Assert.EndsWith("inteiramente maus.", p));
        }

        // Cabeçalho e número de página somem.
        var all = string.Join("\n", chapters.Select(epub.Text));
        Assert.DoesNotContain("Dom Casmurro — Machado de Assis", all);
        Assert.DoesNotMatch("<p>\\d+</p>", all);

        // A figura do capítulo II vira imagem JPEG.
        Assert.Contains("<img src=\"images/img0001.jpg\"", epub.Text(chapters[2]));
        var image = epub.Zip.GetEntry("OEBPS/images/img0001.jpg")!;
        using var imageStream = image.Open();
        var magic = new byte[2];
        imageStream.ReadExactly(magic);
        Assert.Equal([0xFF, 0xD8], magic);
    }

    [Fact]
    public async Task Titulo_e_autor_do_formulario_tem_prioridade()
    {
        var epub = await ConvertAsync(Fixture("livro.pdf"), "x.pdf", ("title", "Outro título"), ("author", "Fulano"), ("language", "en"));
        var opf = epub.Text("OEBPS/content.opf");
        Assert.Contains("<dc:title>Outro título</dc:title>", opf);
        Assert.Contains("<dc:creator>Fulano</dc:creator>", opf);
        Assert.Contains("<dc:language>en</dc:language>", opf);
    }

    [Fact]
    public async Task Sem_marcadores_usa_titulos_maiores_como_capitulos()
    {
        var builder = new PdfDocumentBuilder();
        var regular = builder.AddStandard14Font(Standard14Font.Helvetica);
        var bold = builder.AddStandard14Font(Standard14Font.HelveticaBold);
        string[] titles = ["Primeira parte", "Segunda parte"];
        foreach (var title in titles)
        {
            var page = builder.AddPage(UglyToad.PdfPig.Content.PageSize.A5);
            page.AddText("Cabecalho repetido", 8, new PdfPoint(40, 570), regular);
            page.AddText(title, 22, new PdfPoint(40, 500), bold);
            page.AddText("Texto corrido da parte com uma pala-", 11, new PdfPoint(40, 450), regular);
            page.AddText("vra quebrada no fim da linha.", 11, new PdfPoint(40, 436), regular);
            page.AddText("Cabecalho repetido", 8, new PdfPoint(40, 20), regular);
        }
        // Terceira página só para o cabeçalho passar do limite de repetição.
        var extra = builder.AddPage(UglyToad.PdfPig.Content.PageSize.A5);
        extra.AddText("Cabecalho repetido", 8, new PdfPoint(40, 570), regular);
        extra.AddText("Fim do texto.", 11, new PdfPoint(40, 450), regular);

        var epub = await ConvertAsync(builder.Build(), "partes.pdf");
        var nav = epub.Text("OEBPS/nav.xhtml");
        Assert.Contains(">Primeira parte</a>", nav);
        Assert.Contains(">Segunda parte</a>", nav);

        var first = epub.Paragraphs(epub.Chapters.First());
        Assert.Equal("Texto corrido da parte com uma palavra quebrada no fim da linha.", Assert.Single(first));
        Assert.DoesNotContain("Cabecalho", string.Join(" ", epub.Chapters.Select(epub.Text)));
    }

    [Fact]
    public async Task PDF_escaneado_retorna_422()
    {
        var response = await factory.CreateClient().PostAsync("/api/conversions/pdf-to-epub", Upload(Fixture("escaneado.pdf"), "scan.pdf"));
        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
        Assert.Contains("OCR", await response.Content.ReadAsStringAsync());
    }

    [Fact]
    public async Task Arquivo_que_nao_e_PDF_retorna_400()
    {
        var response = await factory.CreateClient().PostAsync("/api/conversions/pdf-to-epub", Upload("oi"u8.ToArray(), "x.pdf"));
        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
    }

    [Theory]
    [InlineData(new[] { "uma pala-", "vra" }, "uma palavra")]
    [InlineData(new[] { "bem-", "Vindo" }, "bem- Vindo")]
    [InlineData(new[] { "  linha   um ", "linha dois" }, "linha um linha dois")]
    public void Junta_linhas_e_desfaz_hifenizacao(string[] lines, string expected) =>
        Assert.Equal(expected, PdfToEpubConverter.JoinLines(lines));

    [Fact]
    public void Decodifica_ASCII85() =>
        Assert.Equal("Man is"u8.ToArray(), PdfToEpubConverter.Ascii85Decode("<~9jqo^Bla~>"u8.ToArray()));
}
