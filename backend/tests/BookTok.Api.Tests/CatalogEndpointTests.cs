using System.Net;
using System.Net.Http.Json;
using System.Text;
using System.Text.Json;
using BookTok.Api.Features.Catalog;
using BookTok.Api.Features.Catalog.Providers;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace BookTok.Api.Tests;

/// <summary>Responde às chamadas externas com JSON fixo, sem rede.</summary>
internal sealed class FakeApiHandler : HttpMessageHandler
{
    private readonly Dictionary<string, (HttpStatusCode Status, string Body)> _routes = new();
    public List<Uri> Requests { get; } = [];

    public FakeApiHandler On(string pathPrefix, string json, HttpStatusCode status = HttpStatusCode.OK)
    {
        _routes[pathPrefix] = (status, json);
        return this;
    }

    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct)
    {
        Requests.Add(request.RequestUri!);
        var path = request.RequestUri!.AbsolutePath;
        var match = _routes.Where(r => path.StartsWith(r.Key, StringComparison.Ordinal)).OrderByDescending(r => r.Key.Length).FirstOrDefault();
        var (status, body) = match.Key is null ? (HttpStatusCode.NotFound, "{}") : match.Value;
        return Task.FromResult(new HttpResponseMessage(status) { Content = new StringContent(body, Encoding.UTF8, "application/json") });
    }
}

public class CatalogEndpointTests(WebApplicationFactory<Program> factory) : IClassFixture<WebApplicationFactory<Program>>
{
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web)
    {
        Converters = { new System.Text.Json.Serialization.JsonStringEnumConverter(JsonNamingPolicy.CamelCase) },
    };

    private const string OpenLibrarySearch = """
    {"numFound":2,"start":0,"docs":[
      {"key":"/works/OL1W","title":"Dom Casmurro","author_name":["Machado de Assis"],"first_publish_year":1899,"cover_i":123,"publisher":["Garnier"],"number_of_pages_median":256,"language":["por"],"isbn":["8535910719","9788535910711"]},
      {"key":"/works/OL2W","title":"Memórias Póstumas de Brás Cubas","author_name":["Machado de Assis"],"first_publish_year":1881}
    ]}
    """;

    private const string GoogleSearch = """
    {"kind":"books#volumes","totalItems":2,"items":[
      {"id":"gb1","volumeInfo":{"title":"Dom Casmurro","authors":["Machado de Assis"],"publishedDate":"2016-05-01","imageLinks":{"thumbnail":"http://books.google.com/books/content?id=gb1&printsec=frontcover&img=1&zoom=1&edge=curl"}}},
      {"id":"gb2","volumeInfo":{"title":"Quincas Borba","authors":["Machado de Assis"],"publishedDate":"1891","pageCount":300,"categories":["Fiction"],"industryIdentifiers":[{"type":"ISBN_10","identifier":"123"},{"type":"ISBN_13","identifier":"9781234567897"}]}}
    ]}
    """;

    private const string ComicVineSearch = """
    {"error":"OK","limit":20,"offset":0,"number_of_page_results":1,"number_of_total_results":1,"status_code":1,"results":[
      {"id":4050,"name":"Watchmen","start_year":"1986","publisher":{"id":10,"name":"DC Comics"},"count_of_issues":12,
       "deck":"Who watches the watchmen?","image":{"thumb_url":"https://cv/thumb.jpg","medium_url":"https://cv/medium.jpg","super_url":"https://cv/super.jpg"},
       "site_detail_url":"https://comicvine.gamespot.com/watchmen/4050-4050/","resource_type":"volume"}
    ]}
    """;

    private (HttpClient Client, FakeApiHandler OpenLibrary, FakeApiHandler Google, FakeApiHandler ComicVine) Create(string? comicVineKey = null)
    {
        var ol = new FakeApiHandler().On("/search.json", OpenLibrarySearch);
        var gb = new FakeApiHandler().On("/books/v1/volumes", GoogleSearch);
        var cv = new FakeApiHandler().On("/api/search/", ComicVineSearch);

        var client = factory.WithWebHostBuilder(b => b.ConfigureTestServices(s =>
        {
            s.AddHttpClient(OpenLibraryProvider.HttpClientName).ConfigurePrimaryHttpMessageHandler(() => ol);
            s.AddHttpClient(GoogleBooksProvider.HttpClientName).ConfigurePrimaryHttpMessageHandler(() => gb);
            s.AddHttpClient(ComicVineProvider.HttpClientName).ConfigurePrimaryHttpMessageHandler(() => cv);
            s.Configure<CatalogOptions>(o => o.ComicVine.ApiKey = comicVineKey);
        })).CreateClient();
        return (client, ol, gb, cv);
    }

    [Fact]
    public async Task Busca_livros_junta_Open_Library_e_Google_Books_sem_duplicar()
    {
        var (client, _, _, cv) = Create();
        var result = await client.GetFromJsonAsync<CatalogSearchResponse>("/api/catalog/search?q=machado", Json);

        Assert.NotNull(result);
        Assert.Equal(CatalogKind.Book, result.Kind);
        Assert.All(result.Sources, s => Assert.True(s.Ok));
        Assert.Equal(["Open Library", "Google Books"], result.Sources.Select(s => s.Source));
        Assert.Empty(cv.Requests);

        // "Dom Casmurro" aparece nas duas fontes: fica só um.
        Assert.Equal(["Dom Casmurro", "Memórias Póstumas de Brás Cubas", "Quincas Borba"], result.Items.Select(i => i.Title));

        var dom = result.Items[0];
        Assert.Equal("ol:OL1W", dom.Id);
        Assert.Equal("https://covers.openlibrary.org/b/id/123-L.jpg", dom.CoverUrl);
        Assert.Equal("9788535910711", dom.Isbn);
        Assert.Equal(1899, dom.Year);

        var quincas = result.Items[2];
        Assert.Equal("gb:gb2", quincas.Id);
        Assert.Equal("9781234567897", quincas.Isbn);
        Assert.Equal(300, quincas.PageCount);
    }

    [Fact]
    public async Task Capa_do_Google_Books_usa_https()
    {
        var (client, _, _, _) = Create();
        var result = await client.GetFromJsonAsync<CatalogSearchResponse>("/api/catalog/search?q=machado&source=gb", Json);
        var item = result!.Items.First();
        Assert.StartsWith("https://", item.ThumbnailUrl);
        Assert.DoesNotContain("edge=curl", item.ThumbnailUrl);
    }

    [Fact]
    public async Task Quadrinhos_sem_chave_da_Comic_Vine_avisam_e_seguem_com_as_outras_fontes()
    {
        var (client, ol, _, cv) = Create(comicVineKey: null);
        var result = await client.GetFromJsonAsync<CatalogSearchResponse>("/api/catalog/search?q=watchmen&kind=comic", Json);

        var cvStatus = result!.Sources.Single(s => s.Source == "Comic Vine");
        Assert.False(cvStatus.Ok);
        Assert.Contains("chave", cvStatus.Message);
        Assert.Empty(cv.Requests);
        Assert.Contains("subject", Uri.UnescapeDataString(ol.Requests.Single().Query));
    }

    [Fact]
    public async Task Quadrinhos_com_chave_trazem_volumes_da_Comic_Vine()
    {
        var (client, _, _, cv) = Create(comicVineKey: "chave-teste");
        var result = await client.GetFromJsonAsync<CatalogSearchResponse>("/api/catalog/search?q=watchmen&kind=comic&source=cv", Json);

        var item = Assert.Single(result!.Items);
        Assert.Equal("cv:volume:4050", item.Id);
        Assert.Equal(CatalogKind.Comic, item.Kind);
        Assert.Equal("DC Comics", item.Publisher);
        Assert.Equal(12, item.IssueCount);
        Assert.Equal("https://cv/super.jpg", item.CoverUrl);
        Assert.Contains("api_key=chave-teste", cv.Requests.Single().Query);
    }

    [Fact]
    public async Task Fonte_com_limite_estourado_nao_derruba_a_busca()
    {
        var (client, _, gb, _) = Create();
        gb.On("/books/v1/volumes", """{"error":{"code":429}}""", HttpStatusCode.TooManyRequests);

        var result = await client.GetFromJsonAsync<CatalogSearchResponse>("/api/catalog/search?q=assis", Json);
        var google = result!.Sources.Single(s => s.Source == "Google Books");
        Assert.False(google.Ok);
        Assert.Contains("limite", google.Message);
        Assert.Equal(2, result.Items.Count);
    }

    [Fact]
    public async Task Detalhe_da_Open_Library_traz_descricao_e_autores()
    {
        var (client, ol, _, _) = Create();
        ol.On("/works/OL1W.json", """
            {"title":"Dom Casmurro","covers":[-1,555],"first_publish_date":"1899",
             "description":{"type":"/type/text","value":"Bentinho e Capitu."},
             "subjects":["Brazilian fiction"],"authors":[{"author":{"key":"/authors/OL9A"}}]}
            """)
          .On("/authors/OL9A.json", """{"name":"Machado de Assis"}""");

        var item = await client.GetFromJsonAsync<CatalogItem>("/api/catalog/items/ol:OL1W", Json);
        Assert.Equal("Bentinho e Capitu.", item!.Description);
        Assert.Equal(["Machado de Assis"], item.Authors);
        Assert.Equal("https://covers.openlibrary.org/b/id/555-L.jpg", item.CoverUrl);
        Assert.Equal(1899, item.Year);
    }

    [Fact]
    public async Task Detalhe_do_Google_Books_limpa_HTML_da_descricao()
    {
        var (client, _, gb, _) = Create();
        gb.On("/books/v1/volumes/gb2", """
            {"id":"gb2","volumeInfo":{"title":"Quincas Borba","description":"<p>Ao vencedor,<br>as batatas!</p><p>Fim &amp; tal</p>"}}
            """);

        var item = await client.GetFromJsonAsync<CatalogItem>("/api/catalog/items/gb:gb2", Json);
        Assert.Equal("Ao vencedor,\nas batatas!\n\nFim & tal", item!.Description);
    }

    [Theory]
    [InlineData("/api/catalog/search?q=a", HttpStatusCode.BadRequest)]
    [InlineData("/api/catalog/items/xx:1", HttpStatusCode.NotFound)]
    [InlineData("/api/catalog/items/ol:nao-existe", HttpStatusCode.NotFound)]
    public async Task Entradas_invalidas(string url, HttpStatusCode expected)
    {
        var (client, _, _, _) = Create();
        var response = await client.GetAsync(url);
        Assert.Equal(expected, response.StatusCode);
    }

    [Fact]
    public void Deduplicacao_ignora_acentos_e_prefere_item_com_capa()
    {
        var semCapa = new CatalogItem { Id = "a", Source = "x", Kind = CatalogKind.Book, Title = "Memórias Póstumas", Authors = ["Machado"] };
        var comCapa = semCapa with { Id = "b", Title = "Memorias postumas", CoverUrl = "https://capa" };
        var result = CatalogService.Deduplicate([semCapa, comCapa]);
        Assert.Equal("b", Assert.Single(result).Id);
    }
}
