using BookTok.Api.Features.Catalog;
using Microsoft.EntityFrameworkCore;

namespace BookTok.Api.Features.Data;

/// <summary>
/// Post público do feed: um item da biblioteca do autor, com comentário e, se quiser,
/// uma citação e um comentário sobre ela. O livro vai como texto (título/autor) porque
/// nem todo arquivo está identificado no catálogo; <see cref="EditionId"/> liga quando está.
/// </summary>
public sealed class Post
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid UserId { get; set; }
    public User User { get; set; } = null!;

    /// <summary>Id gerado no celular: reenviar o mesmo post não duplica.</summary>
    public string ClientId { get; set; } = "";

    public Guid? EditionId { get; set; }
    public Edition? Edition { get; set; }
    public CatalogKind BookKind { get; set; }
    public string BookTitle { get; set; } = "";
    public string? BookAuthor { get; set; }

    public string? Text { get; set; }
    public string? Quote { get; set; }
    public string? QuoteNote { get; set; }

    /// <summary>Onde a citação está no livro ("pág. 57", "Cap. 3 · 42%").</summary>
    public string? QuoteLocation { get; set; }

    public int CommentCount { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;

    /// <summary>Escondido por denúncias (some do feed e do perfil).</summary>
    public DateTime? HiddenAt { get; set; }
}

/// <summary>Comentário num post. <see cref="ParentId"/> aponta para o comentário respondido (threads).</summary>
public sealed class PostComment
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid PostId { get; set; }
    public Guid UserId { get; set; }
    public User User { get; set; } = null!;
    public Guid? ParentId { get; set; }
    public string Text { get; set; } = "";
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;

    /// <summary>Apagado pelo autor: some o texto, mas as respostas continuam no lugar.</summary>
    public DateTime? DeletedAt { get; set; }

    public DateTime? HiddenAt { get; set; }
}

public enum ReportTarget
{
    Post,
    Comment,
    User,
}

/// <summary>Denúncia de um post, comentário ou perfil. Uma por pessoa e alvo.</summary>
public sealed class Report
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid ReporterId { get; set; }
    public ReportTarget TargetType { get; set; }
    public Guid TargetId { get; set; }
    public string? Reason { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
}

/// <summary>Foto do perfil (JPEG pequeno, já reduzido no celular).</summary>
public sealed class UserAvatar
{
    public Guid UserId { get; set; }
    public byte[] Jpeg { get; set; } = [];
    public DateTime UpdatedAt { get; set; } = DateTime.UtcNow;
}

internal static class SocialModel
{
    public static void Configure(ModelBuilder b)
    {
        b.Entity<Post>(e =>
        {
            e.ToTable("posts");
            e.HasOne(p => p.User).WithMany().HasForeignKey(p => p.UserId).OnDelete(DeleteBehavior.Cascade);
            e.HasOne(p => p.Edition).WithMany().HasForeignKey(p => p.EditionId).OnDelete(DeleteBehavior.SetNull);
            e.HasIndex(p => new { p.UserId, p.ClientId }).IsUnique();
            e.HasIndex(p => p.CreatedAt);
            e.HasIndex(p => new { p.UserId, p.CreatedAt });
            e.Property(p => p.ClientId).HasMaxLength(100);
            e.Property(p => p.BookKind).HasConversion<string>().HasMaxLength(10);
            e.Property(p => p.BookTitle).HasMaxLength(500);
            e.Property(p => p.BookAuthor).HasMaxLength(300);
            e.Property(p => p.Text).HasMaxLength(Social.SocialLimits.Text);
            e.Property(p => p.Quote).HasMaxLength(Social.SocialLimits.Quote);
            e.Property(p => p.QuoteNote).HasMaxLength(Social.SocialLimits.Text);
            e.Property(p => p.QuoteLocation).HasMaxLength(100);
        });

        b.Entity<PostComment>(e =>
        {
            e.ToTable("post_comments");
            e.HasOne<Post>().WithMany().HasForeignKey(c => c.PostId).OnDelete(DeleteBehavior.Cascade);
            e.HasOne(c => c.User).WithMany().HasForeignKey(c => c.UserId).OnDelete(DeleteBehavior.Cascade);
            e.HasOne<PostComment>().WithMany().HasForeignKey(c => c.ParentId).OnDelete(DeleteBehavior.Cascade);
            e.HasIndex(c => new { c.PostId, c.CreatedAt });
            e.Property(c => c.Text).HasMaxLength(Social.SocialLimits.Comment);
        });

        b.Entity<Report>(e =>
        {
            e.ToTable("reports");
            e.HasOne<User>().WithMany().HasForeignKey(r => r.ReporterId).OnDelete(DeleteBehavior.Cascade);
            e.HasIndex(r => new { r.ReporterId, r.TargetType, r.TargetId }).IsUnique();
            e.HasIndex(r => new { r.TargetType, r.TargetId });
            e.Property(r => r.TargetType).HasConversion<string>().HasMaxLength(10);
            e.Property(r => r.Reason).HasMaxLength(500);
        });

        b.Entity<UserAvatar>(e =>
        {
            e.ToTable("user_avatars");
            e.HasKey(a => a.UserId);
            e.HasOne<User>().WithOne().HasForeignKey<UserAvatar>(a => a.UserId).OnDelete(DeleteBehavior.Cascade);
        });
    }
}
