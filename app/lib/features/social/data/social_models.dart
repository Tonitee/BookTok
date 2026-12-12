/// Leitura de hoje e ofensiva de alguém, como o servidor calcula a partir das
/// sessões sincronizadas (mesmas regras do celular).
class ReadingToday {
  const ReadingToday({this.minutes = 0, this.pages = 0, this.goalMinutes = 0, this.goalPages = 0, this.streak = 0});

  final int minutes;
  final int pages;
  final int goalMinutes;
  final int goalPages;
  final int streak;

  /// Fração da meta de tempo (0 a 1). Sem meta, cheio se leu algo.
  double get timeFraction => goalMinutes <= 0 ? (minutes > 0 ? 1 : 0) : (minutes / goalMinutes).clamp(0.0, 1.0);

  /// Fração da meta de páginas, ou null se não há meta de páginas (anel único).
  double? get pagesFraction => goalPages <= 0 ? null : (pages / goalPages).clamp(0.0, 1.0);

  static ReadingToday fromJson(Object? raw) {
    if (raw is! Map) return const ReadingToday();
    int n(String k) => (raw[k] as num?)?.toInt() ?? 0;
    return ReadingToday(
      minutes: n('minutes'),
      pages: n('pages'),
      goalMinutes: n('goalMinutes'),
      goalPages: n('goalPages'),
      streak: n('streak'),
    );
  }
}

/// Quem escreveu um post ou comentário.
class SocialAuthor {
  const SocialAuthor({required this.id, required this.name, this.avatarVersion, this.reading = const ReadingToday()});

  final String id;
  final String name;

  /// Null se não tem foto. Muda quando a foto muda (vai na URL, para o cache).
  final int? avatarVersion;
  final ReadingToday reading;

  static SocialAuthor fromJson(Object? raw) {
    final json = raw is Map ? raw : const {};
    return SocialAuthor(
      id: json['id'] as String? ?? '',
      name: (json['name'] as String?)?.trim().isNotEmpty == true ? json['name'] as String : 'Leitor',
      avatarVersion: (json['avatarVersion'] as num?)?.toInt(),
      reading: ReadingToday.fromJson(json['reading']),
    );
  }
}

/// Livro de um post. Quando identificado no catálogo tem [editionId] e às vezes capa.
class SocialBook {
  const SocialBook({required this.title, this.author, this.editionId, this.coverUrl, this.comic = false});

  final String title;
  final String? author;
  final String? editionId;
  final String? coverUrl;
  final bool comic;

  static SocialBook fromJson(Object? raw) {
    final json = raw is Map ? raw : const {};
    return SocialBook(
      title: json['title'] as String? ?? '',
      author: json['author'] as String?,
      editionId: json['editionId'] as String?,
      coverUrl: json['coverUrl'] as String?,
      comic: json['kind'] == 'comic',
    );
  }
}

class SocialPost {
  const SocialPost({
    required this.id,
    required this.clientId,
    required this.author,
    required this.book,
    required this.createdAt,
    this.text,
    this.quote,
    this.quoteNote,
    this.quoteLocation,
    this.commentCount = 0,
    this.mine = false,
  });

  final String id;
  final String clientId;
  final SocialAuthor author;
  final SocialBook book;
  final String? text;
  final String? quote;
  final String? quoteNote;
  final String? quoteLocation;
  final int commentCount;
  final DateTime createdAt;
  final bool mine;

  SocialPost copyWith({int? commentCount}) => SocialPost(
    id: id,
    clientId: clientId,
    author: author,
    book: book,
    createdAt: createdAt,
    text: text,
    quote: quote,
    quoteNote: quoteNote,
    quoteLocation: quoteLocation,
    commentCount: commentCount ?? this.commentCount,
    mine: mine,
  );

  static SocialPost fromJson(Object? raw) {
    final json = raw is Map ? raw : const {};
    return SocialPost(
      id: json['id'] as String? ?? '',
      clientId: json['clientId'] as String? ?? '',
      author: SocialAuthor.fromJson(json['author']),
      book: SocialBook.fromJson(json['book']),
      text: json['text'] as String?,
      quote: json['quote'] as String?,
      quoteNote: json['quoteNote'] as String?,
      quoteLocation: json['quoteLocation'] as String?,
      commentCount: (json['commentCount'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '')?.toLocal() ?? DateTime.now(),
      mine: json['mine'] == true,
    );
  }
}

class SocialComment {
  const SocialComment({
    required this.id,
    required this.createdAt,
    this.parentId,
    this.author,
    this.text,
    this.deleted = false,
    this.mine = false,
  });

  final String id;
  final String? parentId;

  /// Null quando apagado ou escondido.
  final SocialAuthor? author;
  final String? text;
  final DateTime createdAt;
  final bool deleted;
  final bool mine;

  static SocialComment fromJson(Object? raw) {
    final json = raw is Map ? raw : const {};
    return SocialComment(
      id: json['id'] as String? ?? '',
      parentId: json['parentId'] as String?,
      author: json['author'] == null ? null : SocialAuthor.fromJson(json['author']),
      text: json['text'] as String?,
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '')?.toLocal() ?? DateTime.now(),
      deleted: json['deleted'] == true,
      mine: json['mine'] == true,
    );
  }
}

/// Um comentário com as respostas dele, já em ordem.
class CommentNode {
  CommentNode(this.comment);

  final SocialComment comment;
  final List<CommentNode> replies = [];

  /// Quantos comentários há abaixo deste (todas as gerações).
  int get descendants => replies.fold(0, (sum, r) => sum + 1 + r.descendants);
}

/// Monta as threads a partir da lista plana do servidor (ordem de criação).
/// Respostas a um comentário que não veio na lista sobem para a raiz.
List<CommentNode> buildCommentTree(List<SocialComment> comments) {
  final nodes = {for (final c in comments) c.id: CommentNode(c)};
  final roots = <CommentNode>[];
  for (final c in comments) {
    final node = nodes[c.id]!;
    final parent = c.parentId == null ? null : nodes[c.parentId];
    if (parent == null || parent == node) {
      roots.add(node);
    } else {
      parent.replies.add(node);
    }
  }
  return roots;
}

class FeedPage {
  const FeedPage(this.posts, this.nextBefore);

  final List<SocialPost> posts;

  /// Cursor da próxima página; null quando acabou.
  final String? nextBefore;

  static FeedPage fromJson(Map<String, Object?> json) => FeedPage(
    [for (final p in (json['posts'] as List? ?? const [])) SocialPost.fromJson(p)],
    json['nextBefore'] as String?,
  );
}

class PostThread {
  const PostThread(this.post, this.comments);

  final SocialPost post;
  final List<SocialComment> comments;
}

class PublicProfile {
  const PublicProfile({
    required this.id,
    required this.name,
    required this.since,
    this.avatarVersion,
    this.reading = const ReadingToday(),
    this.booksRead = 0,
    this.comicsRead = 0,
    this.days = const [],
    this.totalMinutes = 0,
    this.postCount = 0,
    this.readingNow = const [],
    this.mine = false,
  });

  final String id;
  final String name;
  final int? avatarVersion;
  final DateTime since;
  final ReadingToday reading;
  final int booksRead;
  final int comicsRead;

  /// Leitura por dia (no fuso da pessoa), só dias com leitura, do último ano e pouco.
  final List<DayReading> days;
  final int totalMinutes;
  final int postCount;
  final List<SocialBook> readingNow;
  final bool mine;

  SocialAuthor get asAuthor => SocialAuthor(id: id, name: name, avatarVersion: avatarVersion, reading: reading);

  static PublicProfile fromJson(Map<String, Object?> json) => PublicProfile(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? 'Leitor',
    avatarVersion: (json['avatarVersion'] as num?)?.toInt(),
    since: DateTime.tryParse(json['since'] as String? ?? '')?.toLocal() ?? DateTime.now(),
    reading: ReadingToday.fromJson(json['reading']),
    booksRead: (json['booksRead'] as num?)?.toInt() ?? 0,
    comicsRead: (json['comicsRead'] as num?)?.toInt() ?? 0,
    days: [for (final d in (json['days'] as List? ?? const [])) ?DayReading.fromJson(d)],
    totalMinutes: (json['totalMinutes'] as num?)?.toInt() ?? 0,
    postCount: (json['postCount'] as num?)?.toInt() ?? 0,
    readingNow: [for (final b in (json['readingNow'] as List? ?? const [])) SocialBook.fromJson(b)],
    mine: json['mine'] == true,
  );
}

/// Tempo e páginas lidos num dia.
class DayReading {
  const DayReading(this.date, this.seconds, this.pages);

  final DateTime date;
  final int seconds;
  final int pages;

  /// `{"date": "2026-12-12", "seconds": 1800, "pages": 25}`; null se a data não abre.
  static DayReading? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final date = DateTime.tryParse(raw['date'] as String? ?? '');
    if (date == null) return null;
    return DayReading(
      DateTime(date.year, date.month, date.day),
      (raw['seconds'] as num?)?.toInt() ?? 0,
      (raw['pages'] as num?)?.toInt() ?? 0,
    );
  }
}

/// O que o usuário escreveu no editor de post.
class PostDraft {
  const PostDraft({
    required this.clientId,
    required this.bookTitle,
    this.bookAuthor,
    this.editionId,
    this.comic = false,
    this.text,
    this.quote,
    this.quoteNote,
    this.quoteLocation,
  });

  final String clientId;
  final String bookTitle;
  final String? bookAuthor;
  final String? editionId;
  final bool comic;
  final String? text;
  final String? quote;
  final String? quoteNote;
  final String? quoteLocation;

  Map<String, Object?> toJson() => {
    'clientId': clientId,
    'bookTitle': bookTitle,
    'bookAuthor': ?bookAuthor,
    'editionId': ?editionId,
    'bookKind': comic ? 'comic' : 'book',
    'text': ?text,
    'quote': ?quote,
    'quoteNote': ?quoteNote,
    'quoteLocation': ?quoteLocation,
  };
}
