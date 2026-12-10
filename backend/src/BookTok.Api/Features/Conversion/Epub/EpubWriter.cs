using System.IO.Compression;
using System.Security;
using System.Text;

namespace BookTok.Api.Features.Conversion.Epub;

/// <summary>
/// Gera um EPUB 3 (com toc.ncx para leitores antigos). Um arquivo XHTML por
/// capítulo, imagens em <c>images/</c> e um CSS simples.
/// </summary>
public static class EpubWriter
{
    private const string Css = """
        body { font-family: serif; line-height: 1.5; margin: 0 5%; }
        h1 { font-size: 1.6em; margin: 1.5em 0 1em; text-align: center; }
        h2 { font-size: 1.25em; margin: 1.2em 0 0.6em; }
        p { margin: 0 0 0.8em; text-indent: 1.2em; text-align: justify; }
        figure { margin: 1em 0; text-align: center; }
        img { max-width: 100%; height: auto; }
        """;

    public static void Write(EpubBook book, Stream output)
    {
        var id = $"urn:uuid:{Guid.NewGuid()}";
        using var zip = new ZipArchive(output, ZipArchiveMode.Create, leaveOpen: true);

        // "mimetype" precisa ser o primeiro arquivo e sem compressão.
        AddText(zip, "mimetype", "application/epub+zip", CompressionLevel.NoCompression);
        AddText(zip, "META-INF/container.xml", """
            <?xml version="1.0" encoding="UTF-8"?>
            <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
              <rootfiles>
                <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
              </rootfiles>
            </container>
            """);
        AddText(zip, "OEBPS/style.css", Css);

        var manifest = new StringBuilder();
        var spine = new StringBuilder();
        var images = 0;

        if (book.Cover is not null)
        {
            var coverName = $"images/cover.{book.Cover.Extension}";
            AddBytes(zip, $"OEBPS/{coverName}", book.Cover.Bytes);
            manifest.AppendLine($"""    <item id="cover-image" href="{coverName}" media-type="{book.Cover.MediaType}" properties="cover-image"/>""");
            AddText(zip, "OEBPS/cover.xhtml", Page(book.Language, "Capa",
                $"""<figure class="cover"><img src="{coverName}" alt="Capa"/></figure>"""));
            manifest.AppendLine("""    <item id="cover" href="cover.xhtml" media-type="application/xhtml+xml"/>""");
            spine.AppendLine("""    <itemref idref="cover" linear="no"/>""");
        }

        var chapterFiles = new List<(string File, string Title)>();
        for (var i = 0; i < book.Chapters.Count; i++)
        {
            var chapter = book.Chapters[i];
            var file = $"chapter{i + 1:D3}.xhtml";
            var body = new StringBuilder();
            foreach (var block in chapter.Blocks)
            {
                switch (block)
                {
                    case EpubHeading h:
                        var tag = h.Level <= 1 ? "h1" : "h2";
                        body.AppendLine($"<{tag}>{Escape(h.Text)}</{tag}>");
                        break;
                    case EpubParagraph p:
                        body.AppendLine($"<p>{Escape(p.Text)}</p>");
                        break;
                    case EpubImageBlock img:
                        images++;
                        var name = $"images/img{images:D4}.{img.Image.Extension}";
                        AddBytes(zip, $"OEBPS/{name}", img.Image.Bytes);
                        manifest.AppendLine($"""    <item id="img{images:D4}" href="{name}" media-type="{img.Image.MediaType}"/>""");
                        body.AppendLine($"""<figure><img src="{name}" alt=""/></figure>""");
                        break;
                }
            }

            AddText(zip, $"OEBPS/{file}", Page(book.Language, chapter.Title, body.ToString()));
            manifest.AppendLine($"""    <item id="c{i + 1}" href="{file}" media-type="application/xhtml+xml"/>""");
            spine.AppendLine($"""    <itemref idref="c{i + 1}"/>""");
            chapterFiles.Add((file, chapter.Title));
        }

        var navList = string.Join("\n", chapterFiles.Select(c => $"""      <li><a href="{c.File}">{Escape(c.Title)}</a></li>"""));
        AddText(zip, "OEBPS/nav.xhtml", $"""
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE html>
            <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="{Escape(book.Language)}" lang="{Escape(book.Language)}">
            <head><meta charset="UTF-8"/><title>Sumário</title></head>
            <body>
              <nav epub:type="toc" id="toc">
                <h1>Sumário</h1>
                <ol>
            {navList}
                </ol>
              </nav>
            </body>
            </html>
            """);

        var navPoints = string.Join("\n", chapterFiles.Select((c, i) => $"""
                <navPoint id="np{i + 1}" playOrder="{i + 1}">
                  <navLabel><text>{Escape(c.Title)}</text></navLabel>
                  <content src="{c.File}"/>
                </navPoint>
            """));
        AddText(zip, "OEBPS/toc.ncx", $"""
            <?xml version="1.0" encoding="UTF-8"?>
            <ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
              <head><meta name="dtb:uid" content="{id}"/></head>
              <docTitle><text>{Escape(book.Title)}</text></docTitle>
              <navMap>
            {navPoints}
              </navMap>
            </ncx>
            """);

        var modified = DateTime.UtcNow.ToString("yyyy-MM-ddTHH:mm:ssZ");
        var creator = string.IsNullOrWhiteSpace(book.Author) ? "" : $"\n    <dc:creator>{Escape(book.Author)}</dc:creator>";
        var coverMeta = book.Cover is null ? "" : "\n    <meta name=\"cover\" content=\"cover-image\"/>";
        AddText(zip, "OEBPS/content.opf", $"""
            <?xml version="1.0" encoding="UTF-8"?>
            <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="bookid" xml:lang="{Escape(book.Language)}">
              <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
                <dc:identifier id="bookid">{id}</dc:identifier>
                <dc:title>{Escape(book.Title)}</dc:title>{creator}
                <dc:language>{Escape(book.Language)}</dc:language>
                <meta property="dcterms:modified">{modified}</meta>{coverMeta}
              </metadata>
              <manifest>
                <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
                <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
                <item id="css" href="style.css" media-type="text/css"/>
            {manifest}  </manifest>
              <spine toc="ncx">
            {spine}  </spine>
            </package>
            """);
    }

    private static string Page(string lang, string title, string body) => $"""
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE html>
        <html xmlns="http://www.w3.org/1999/xhtml" xml:lang="{Escape(lang)}" lang="{Escape(lang)}">
        <head>
          <meta charset="UTF-8"/>
          <title>{Escape(title)}</title>
          <link rel="stylesheet" type="text/css" href="style.css"/>
        </head>
        <body>
        {body}
        </body>
        </html>
        """;

    /// <summary>Escapa texto para XML e remove caracteres de controle inválidos.</summary>
    internal static string Escape(string text)
    {
        var clean = new StringBuilder(text.Length);
        foreach (var c in text)
            if (c is '\t' or '\n' or '\r' || c >= 0x20 && c != 0xFFFE && c != 0xFFFF)
                clean.Append(c);
        return SecurityElement.Escape(clean.ToString());
    }

    private static void AddText(ZipArchive zip, string path, string text, CompressionLevel level = CompressionLevel.Optimal) =>
        AddBytes(zip, path, new UTF8Encoding(false).GetBytes(text), level);

    private static void AddBytes(ZipArchive zip, string path, byte[] bytes, CompressionLevel level = CompressionLevel.Optimal)
    {
        var entry = zip.CreateEntry(path, level);
        using var s = entry.Open();
        s.Write(bytes);
    }
}
