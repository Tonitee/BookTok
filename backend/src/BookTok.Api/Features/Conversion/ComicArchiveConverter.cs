using SharpCompress.Archives;
using SharpCompress.Common;
using SharpCompress.Readers;
using SharpCompress.Writers;
using SharpCompress.Writers.Zip;

namespace BookTok.Api.Features.Conversion;

public sealed class ConversionException(string message) : Exception(message);

/// <summary>
/// Converte arquivos de quadrinhos (CBR/RAR, CB7/7z, CBT/tar ou CBZ) para CBZ,
/// mantendo só as imagens e o ComicInfo.xml.
/// </summary>
public sealed class ComicArchiveConverter
{
    private static readonly HashSet<string> ImageExtensions =
        new(StringComparer.OrdinalIgnoreCase) { ".jpg", ".jpeg", ".png", ".webp", ".gif", ".bmp" };

    /// <summary>Lê o arquivo em <paramref name="inputPath"/> e escreve um CBZ em <paramref name="output"/>.</summary>
    /// <returns>Quantidade de páginas escritas.</returns>
    public int ConvertToCbz(string inputPath, Stream output)
    {
        IArchive archive;
        try
        {
            archive = ArchiveFactory.Open(inputPath, new ReaderOptions());
        }
        catch (Exception ex) when (ex is InvalidOperationException or ArchiveException or IOException)
        {
            throw new ConversionException("O arquivo enviado não é um arquivo compactado reconhecido (RAR, ZIP, 7z ou TAR).");
        }

        using (archive)
        {
            if (archive.Entries.Any(e => e.IsEncrypted))
                throw new ConversionException("Arquivos protegidos por senha não são suportados.");

            var pages = 0;
            using var writer = WriterFactory.Open(output, ArchiveType.Zip, new ZipWriterOptions(CompressionType.None));

            foreach (var (entry, open) in EnumerateEntries(archive))
            {
                if (entry.IsDirectory || entry.Key is null) continue;

                var name = entry.Key.Replace('\\', '/');
                var fileName = Path.GetFileName(name);
                if (name.StartsWith("__MACOSX/", StringComparison.Ordinal) || fileName.StartsWith('.')) continue;

                var isImage = ImageExtensions.Contains(Path.GetExtension(name));
                var isComicInfo = fileName.Equals("ComicInfo.xml", StringComparison.OrdinalIgnoreCase);
                if (!isImage && !isComicInfo) continue;

                using var entryStream = open();
                writer.Write(name, entryStream, entry.LastModifiedTime);
                if (isImage) pages++;
            }

            if (pages == 0) throw new ConversionException("Nenhuma imagem encontrada no arquivo.");
            return pages;
        }
    }

    /// <summary>
    /// Arquivos "sólidos" (RAR sólido, 7z) precisam ser lidos em sequência;
    /// os demais permitem acesso direto a cada entrada.
    /// </summary>
    private static IEnumerable<(IEntry Entry, Func<Stream> Open)> EnumerateEntries(IArchive archive)
    {
        if (archive.IsSolid || archive.Type == ArchiveType.SevenZip)
        {
            using var reader = archive.ExtractAllEntries();
            while (reader.MoveToNextEntry())
                yield return (reader.Entry, reader.OpenEntryStream);
        }
        else
        {
            foreach (var entry in archive.Entries)
                yield return (entry, entry.OpenEntryStream);
        }
    }
}
