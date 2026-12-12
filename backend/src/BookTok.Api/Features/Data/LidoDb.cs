using BookTok.Api.Features.Catalog;
using Microsoft.EntityFrameworkCore;

namespace BookTok.Api.Features.Data;

/// <summary>
/// Banco do Lido (Postgres; Neon em produção): contas, o catálogo próprio
/// (obras e edições, preenchido sob demanda pelas fontes externas) e a estante
/// de cada usuário. Os arquivos dos livros nunca vêm para cá.
/// </summary>
public sealed class LidoDb(DbContextOptions<LidoDb> options) : DbContext(options)
{
    public DbSet<User> Users => Set<User>();
    public DbSet<Work> Works => Set<Work>();
    public DbSet<Edition> Editions => Set<Edition>();
    public DbSet<ExternalId> ExternalIds => Set<ExternalId>();
    public DbSet<UserBook> UserBooks => Set<UserBook>();
    public DbSet<ReadingSessionRecord> ReadingSessions => Set<ReadingSessionRecord>();
    public DbSet<Post> Posts => Set<Post>();
    public DbSet<PostComment> Comments => Set<PostComment>();
    public DbSet<Report> Reports => Set<Report>();
    public DbSet<UserAvatar> Avatars => Set<UserAvatar>();

    protected override void OnModelCreating(ModelBuilder b)
    {
        b.Entity<User>(e =>
        {
            e.ToTable("users");
            e.HasIndex(u => u.Email).IsUnique();
            e.HasIndex(u => u.GoogleSubject).IsUnique();
            e.Property(u => u.Email).HasMaxLength(254);
            e.Property(u => u.DisplayName).HasMaxLength(80);
        });

        b.Entity<Work>(e =>
        {
            e.ToTable("works");
            e.Property(w => w.Kind).HasConversion<string>().HasMaxLength(10);
            e.Property(w => w.Title).HasMaxLength(500);
            e.Property(w => w.MatchKey).HasMaxLength(300);
            e.HasIndex(w => new { w.Kind, w.MatchKey });
            e.HasOne<User>().WithMany().HasForeignKey(w => w.CreatedByUserId).OnDelete(DeleteBehavior.SetNull);
        });

        b.Entity<Edition>(e =>
        {
            e.ToTable("editions");
            e.HasOne(x => x.Work).WithMany(w => w.Editions).HasForeignKey(x => x.WorkId).OnDelete(DeleteBehavior.Cascade);
            e.HasIndex(x => x.Isbn13).IsUnique();
            e.HasIndex(x => new { x.WorkId, x.IssueNumber });
            e.Property(x => x.Isbn13).HasMaxLength(13);
            e.Property(x => x.Title).HasMaxLength(500);
            e.Property(x => x.IssueNumber).HasMaxLength(20);
            e.HasOne<User>().WithMany().HasForeignKey(x => x.CreatedByUserId).OnDelete(DeleteBehavior.SetNull);
        });

        b.Entity<ExternalId>(e =>
        {
            e.ToTable("external_ids");
            e.HasIndex(x => new { x.Source, x.Value }).IsUnique();
            e.Property(x => x.Source).HasMaxLength(30);
            e.Property(x => x.Value).HasMaxLength(100);
            e.HasOne<Work>().WithMany().HasForeignKey(x => x.WorkId).OnDelete(DeleteBehavior.Cascade);
            e.HasOne<Edition>().WithMany().HasForeignKey(x => x.EditionId).OnDelete(DeleteBehavior.Cascade);
        });

        b.Entity<UserBook>(e =>
        {
            e.ToTable("user_books");
            e.HasKey(x => new { x.UserId, x.EditionId });
            e.Property(x => x.Status).HasConversion<string>().HasMaxLength(15);
            e.HasOne<User>().WithMany().HasForeignKey(x => x.UserId).OnDelete(DeleteBehavior.Cascade);
            e.HasOne(x => x.Edition).WithMany().HasForeignKey(x => x.EditionId).OnDelete(DeleteBehavior.Cascade);
        });

        b.Entity<ReadingSessionRecord>(e =>
        {
            e.ToTable("reading_sessions");
            e.HasKey(x => new { x.UserId, x.ClientId });
            e.Property(x => x.ClientId).HasMaxLength(100);
            e.HasIndex(x => new { x.UserId, x.Start });
            e.HasOne<User>().WithMany().HasForeignKey(x => x.UserId).OnDelete(DeleteBehavior.Cascade);
            e.HasOne<Edition>().WithMany().HasForeignKey(x => x.EditionId).OnDelete(DeleteBehavior.SetNull);
        });

        SocialModel.Configure(b);
    }
}

public sealed class User
{
    public Guid Id { get; set; } = Guid.NewGuid();

    /// <summary>Sempre em minúsculas.</summary>
    public string? Email { get; set; }

    /// <summary>Null em contas criadas só pelo Google.</summary>
    public string? PasswordHash { get; set; }

    /// <summary>Campo <c>sub</c> do token do Google.</summary>
    public string? GoogleSubject { get; set; }

    public string DisplayName { get; set; } = "";
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;

    /// <summary>Metas diárias que o app envia (a ofensiva e o anel do perfil público saem delas).</summary>
    public int GoalMinutes { get; set; } = 20;
    public int GoalPages { get; set; } = 20;

    /// <summary>Fuso do celular em minutos (Brasília = -180), para saber onde começa o "hoje" do usuário.</summary>
    public int UtcOffsetMinutes { get; set; } = -180;
}

/// <summary>A obra (ex.: "Harry Potter e a Pedra Filosofal"), igual em toda edição e idioma. Em HQs, a série.</summary>
public sealed class Work
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public CatalogKind Kind { get; set; }
    public string Title { get; set; } = "";
    public List<string> Authors { get; set; } = [];
    public int? Year { get; set; }
    public string? Publisher { get; set; }
    public string? CoverUrl { get; set; }

    /// <summary>Quem cadastrou à mão (null = veio de uma fonte externa).</summary>
    public Guid? CreatedByUserId { get; set; }

    /// <summary>Título + primeiro autor normalizados, para achar a obra sem chamar fonte externa.</summary>
    public string MatchKey { get; set; } = "";

    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    public List<Edition> Editions { get; set; } = [];
}

/// <summary>Uma edição da obra (ISBN próprio, editora, idioma). Em HQs, a edição/número da série.</summary>
public sealed class Edition
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid WorkId { get; set; }
    public Work Work { get; set; } = null!;
    public string? Isbn13 { get; set; }
    public string Title { get; set; } = "";
    public string? IssueNumber { get; set; }
    public string? Publisher { get; set; }
    public string? Language { get; set; }
    public int? Year { get; set; }
    public int? PageCount { get; set; }
    public string? CoverUrl { get; set; }

    /// <summary>Quem cadastrou à mão (null = veio de uma fonte externa).</summary>
    public Guid? CreatedByUserId { get; set; }

    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
}

/// <summary>Id da obra ou edição numa fonte externa (ex.: <c>ol-work</c> = <c>OL82563W</c>).</summary>
public sealed class ExternalId
{
    public int Id { get; set; }
    public string Source { get; set; } = "";
    public string Value { get; set; } = "";
    public Guid? WorkId { get; set; }
    public Guid? EditionId { get; set; }
}

public enum ShelfStatus
{
    WantToRead,
    Reading,
    Read,
    Abandoned,
}

/// <summary>Um livro na estante de um usuário: status e quanto já leu.</summary>
public sealed class UserBook
{
    public Guid UserId { get; set; }
    public Guid EditionId { get; set; }
    public Edition Edition { get; set; } = null!;
    public ShelfStatus Status { get; set; }

    /// <summary>De 0 a 1.</summary>
    public double Progress { get; set; }

    public DateTime? StartedAt { get; set; }
    public DateTime? FinishedAt { get; set; }

    /// <summary>Hora da mudança no celular: a mais nova vence.</summary>
    public DateTime UpdatedAt { get; set; }
}

/// <summary>Um trecho de leitura enviado pelo app. <see cref="ClientId"/> vem do celular e torna o envio idempotente.</summary>
public sealed class ReadingSessionRecord
{
    public Guid UserId { get; set; }
    public string ClientId { get; set; } = "";
    public Guid? EditionId { get; set; }
    public DateTime Start { get; set; }
    public DateTime End { get; set; }
    public int Pages { get; set; }
}
