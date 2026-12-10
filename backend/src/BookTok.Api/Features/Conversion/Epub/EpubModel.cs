namespace BookTok.Api.Features.Conversion.Epub;

/// <summary>Conteúdo de um livro pronto para virar EPUB.</summary>
public sealed record EpubBook(
    string Title,
    string? Author,
    string Language,
    IReadOnlyList<EpubChapter> Chapters,
    EpubImage? Cover = null);

public sealed record EpubChapter(string Title, IReadOnlyList<EpubBlock> Blocks);

public abstract record EpubBlock;

/// <summary>Título de seção. Nível 1 = capítulo, 2 = subseção.</summary>
public sealed record EpubHeading(string Text, int Level) : EpubBlock;

public sealed record EpubParagraph(string Text) : EpubBlock;

public sealed record EpubImageBlock(EpubImage Image) : EpubBlock;

public sealed record EpubImage(byte[] Bytes, string MediaType)
{
    public string Extension => MediaType switch
    {
        "image/png" => "png",
        "image/gif" => "gif",
        _ => "jpg",
    };
}
