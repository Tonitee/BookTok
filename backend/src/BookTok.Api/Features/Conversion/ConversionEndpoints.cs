namespace BookTok.Api.Features.Conversion;

public static class ConversionEndpoints
{
    /// <summary>Limite de upload para conversões (1 GB).</summary>
    public const long MaxUploadBytes = 1L << 30;

    public static IServiceCollection AddConversion(this IServiceCollection services)
    {
        services.AddSingleton<ComicArchiveConverter>();
        return services;
    }

    public static IEndpointRouteBuilder MapConversionEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/conversions").DisableAntiforgery();

        group.MapPost("/cbr-to-cbz", ConvertComicToCbz)
            .WithName("ConvertComicToCbz")
            .WithSummary("Converte um CBR (ou CB7/CBT) em CBZ.")
            .Accepts<IFormFile>("multipart/form-data")
            .Produces(StatusCodes.Status200OK, contentType: "application/vnd.comicbook+zip")
            .ProducesProblem(StatusCodes.Status400BadRequest);

        return routes;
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
