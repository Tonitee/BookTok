import 'package:material_ui/material_ui.dart';

import 'data/posts_repository.dart';
import 'domain/quote_post.dart';

/// Posts de trechos do usuário, do mais novo para o mais antigo.
class PostsController extends ChangeNotifier {
  PostsController(this.repository);

  final PostsRepository repository;

  List<QuotePost> _posts = const [];
  bool _loaded = false;

  bool get loaded => _loaded;

  /// Mais novos primeiro.
  List<QuotePost> get posts => _posts;

  Future<void> load() async {
    final all = await repository.loadAll();
    all.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    _posts = List.unmodifiable(all);
    _loaded = true;
    notifyListeners();
  }

  List<QuotePost> forItem(String itemId) => [
    for (final p in _posts)
      if (p.itemId == itemId) p,
  ];

  Future<QuotePost> add(QuotePost post) async {
    _posts = List.unmodifiable([post, ..._posts]);
    notifyListeners();
    await repository.saveAll(_posts);
    return post;
  }

  Future<void> updateComment(String id, String? comment) async {
    final c = comment?.trim();
    _posts = List.unmodifiable([
      for (final p in _posts)
        if (p.id == id) p.copyWith(comment: c, clearComment: c == null || c.isEmpty, updatedAt: DateTime.now()) else p,
    ]);
    notifyListeners();
    await repository.saveAll(_posts);
  }

  Future<void> delete(String id) async {
    _posts = List.unmodifiable(_posts.where((p) => p.id != id));
    notifyListeners();
    await repository.saveAll(_posts);
  }

  /// Desfaz um [delete], devolvendo o post ao lugar pela data.
  Future<void> restore(QuotePost post) async {
    final list = [..._posts.where((p) => p.id != post.id), post]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    _posts = List.unmodifiable(list);
    notifyListeners();
    await repository.saveAll(_posts);
  }
}
