using System.IO.Compression;
using System.Net;
using System.Net.Http.Headers;
using Microsoft.AspNetCore.Mvc.Testing;

namespace BookTok.Api.Tests;

public class ConversionEndpointTests(WebApplicationFactory<Program> factory)
    : IClassFixture<WebApplicationFactory<Program>>
{
    private static readonly byte[] TinyPng = Convert.FromBase64String(
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==");

    private static MultipartFormDataContent Upload(byte[] bytes, string name)
    {
        var content = new ByteArrayContent(bytes);
        content.Headers.ContentType = new MediaTypeHeaderValue("application/octet-stream");
        return new MultipartFormDataContent { { content, "file", name } };
    }

    private static List<string> EntriesOf(byte[] zip)
    {
        using var archive = new ZipArchive(new MemoryStream(zip));
        return archive.Entries.Select(e => e.FullName).Order().ToList();
    }

    [Fact]
    public async Task Converte_RAR5_para_CBZ_mantendo_imagens_e_ComicInfo()
    {
        var client = factory.CreateClient();
        var rar = await File.ReadAllBytesAsync(Path.Combine(AppContext.BaseDirectory, "Fixtures", "sample-rar5.cbr"));

        var response = await client.PostAsync("/api/conversions/cbr-to-cbz", Upload(rar, "Teste 1.cbr"));

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.Equal("application/vnd.comicbook+zip", response.Content.Headers.ContentType?.MediaType);
        Assert.Equal("Teste 1.cbz", response.Content.Headers.ContentDisposition?.FileNameStar ?? response.Content.Headers.ContentDisposition?.FileName?.Trim('"'));
        var entries = EntriesOf(await response.Content.ReadAsByteArrayAsync());
        Assert.Equal(["ComicInfo.xml", "pagina01.png", "pagina02.png", "pagina10.png"], entries);
    }

    [Fact]
    public async Task Aceita_CBR_que_na_verdade_e_ZIP()
    {
        var zip = new MemoryStream();
        using (var archive = new ZipArchive(zip, ZipArchiveMode.Create, leaveOpen: true))
        {
            foreach (var name in new[] { "01.png", "02.png", "Thumbs.db" })
            {
                await using var s = archive.CreateEntry(name).Open();
                await s.WriteAsync(TinyPng);
            }
        }

        var client = factory.CreateClient();
        var response = await client.PostAsync("/api/conversions/cbr-to-cbz", Upload(zip.ToArray(), "hq.cbr"));

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.Equal(["01.png", "02.png"], EntriesOf(await response.Content.ReadAsByteArrayAsync()));
    }

    [Fact]
    public async Task Arquivo_invalido_retorna_400()
    {
        var client = factory.CreateClient();
        var response = await client.PostAsync("/api/conversions/cbr-to-cbz", Upload("não é um arquivo"u8.ToArray(), "x.cbr"));
        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
    }

    [Fact]
    public async Task Sem_arquivo_retorna_400()
    {
        var client = factory.CreateClient();
        var response = await client.PostAsync("/api/conversions/cbr-to-cbz", new MultipartFormDataContent());
        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
    }
}
