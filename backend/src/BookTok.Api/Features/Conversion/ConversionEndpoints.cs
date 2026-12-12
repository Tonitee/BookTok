namespace BookTok.Api.Features.Conversion;

public static class ConversionEndpoints
{
    /// <summary>Limite de upload para conversões (1 GB).</summary>
    public const long MaxUploadBytes = 1L << 30;

    public static IServiceCollection AddConversion(this IServiceCollection services)
    {
        services.AddSingleton<ComicArchiveConverter>();
        services.AddSingleton<PdfToEpubConverter>();
        return services;
    }

    public static IEndpointRouteBuilder MapConversionEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/conversions").DisableAntiforgery()
            .RequireRateLimiting(Security.RateLimits.Conversions);

        group.MapPost("/cbr-to-cbz", ConvertComicToCbz)
            .WithName("ConvertComicToCbz")
            .WithSummary("Converte um CBR (ou CB7/CBT) em CBZ.")
            .Accepts<IFormFile>("multipart/form-data")
            .Produces(StatusCodes.Status200OK, contentType: "application/vnd.comicbook+zip")
            .ProducesProblem(StatusCodes.Status400BadRequest);

        group.MapPost("/pdf-to-epub", ConvertPdfToEpub)
            .WithName("ConvertPdfToEpub")
            .WithSummary("Converte um PDF com texto em EPUB refluível (campos opcionais: title, author, language).")
            .Accepts<IFormFile>("multipart/form-data")
            .Produces(StatusCodes.Status200OK, contentType: "application/epub+zip")
            .ProducesProblem(StatusCodes.Status400BadRequest)
            .ProducesProblem(StatusCodes.Status422UnprocessableEntity);

        return routes;
    }

    internal static async Task<IResult> ConvertPdfToEpub(
        IFormFile? file,
        [Microsoft.AspNetCore.Mvc.FromForm] string? title,
        [Microsoft.AspNetCore.Mvc.FromForm] string? author,
        [Microsoft.AspNetCore.Mvc.FromForm] string? language,
        PdfToEpubConverter converter,
        HttpContext http,
        CancellationToken ct)
    {
        if (file is null || file.Length == 0)
            return Results.Problem("Envie o PDF no campo 'file'.", statusCode: StatusCodes.Status400BadRequest);

        var outputPath = Path.GetTempFileName();
        PdfToEpubReport report;
        try
        {
            // PdfPig precisa de acesso aleatório: copia para memória/arquivo antes.
            await using var input = new MemoryStream();
            await file.CopyToAsync(input, ct);
            input.Position = 0;
            await using var output = File.Create(outputPath);
            report = await Task.Run(() => converter.Convert(input, output,
                new PdfToEpubOptions(title, author, language, file.FileName)), ct);
        }
        catch (ConversionException ex)
        {
            File.Delete(outputPath);
            var status = ex.Message.Contains("escaneado") ? StatusCodes.Status422UnprocessableEntity : StatusCodes.Status400BadRequest;
            return Results.Problem(ex.Message, statusCode: status);
        }
        catch
        {
            File.Delete(outputPath);
            throw;
        }

        http.Response.Headers["X-BookTok-Pages"] = report.Pages.ToString();
        http.Response.Headers["X-BookTok-Chapters"] = report.Chapters.ToString();
        http.Response.Headers["X-BookTok-Images"] = report.Images.ToString();
        var result = new FileStream(outputPath, FileMode.Open, FileAccess.Read, FileShare.None, 81920, FileOptions.DeleteOnClose);
        var downloadName = Path.ChangeExtension(Path.GetFileName(file.FileName), ".epub");
        return Results.File(result, "application/epub+zip", downloadName);
    }

    internal static async Task<IResult> ConvertComicToCbz(IFormFile? file, ComicArchiveConverter converter, CancellationToken ct)
    {
        if (file is null || file.Length == 0)
            return Results.Problem("Envie o arquivo no campo 'file'.", statusCode: StatusCodes.Status400BadRequest);

        var inputPath = Path.GetTempFileName();
        var outputPath = Path.GetTempFileName();
        try
        {
            await using (var input = File.Create(inputPath))
                await file.CopyToAsync(input, ct);

            await using (var output = File.Create(outputPath))
                converter.ConvertToCbz(inputPath, output);
        }
        catch (ConversionException ex)
        {
            File.Delete(outputPath);
            return Results.Problem(ex.Message, statusCode: StatusCodes.Status400BadRequest);
        }
        catch
        {
            File.Delete(outputPath);
            throw;
        }
        finally
        {
            File.Delete(inputPath);
        }

        var result = new FileStream(outputPath, FileMode.Open, FileAccess.Read, FileShare.None, 81920, FileOptions.DeleteOnClose);
        var downloadName = Path.ChangeExtension(Path.GetFileName(file.FileName), ".cbz");
        return Results.File(result, "application/vnd.comicbook+zip", downloadName);
    }
}
