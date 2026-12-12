import 'package:flutter/foundation.dart';

import '../../core/backend_client.dart';
import 'data/social_api.dart';
import 'data/social_models.dart';

/// Posts do feed público, com paginação e as mudanças feitas neste aparelho
/// (post novo no topo, post apagado some, contagem de comentários).
class FeedController extends ChangeNotifier {
  FeedController(this.api);

  final SocialApi api;

  List<SocialPost> _posts = const [];
  String? _next;
  bool _loading = false;
  bool _loaded = false;
  String? _error;

  List<SocialPost> get posts => _posts;
  bool get loading => _loading;
  bool get loaded => _loaded;
  bool get hasMore => _next != null;

  /// Mensagem do último erro ao carregar (servidor dormindo, sem rede...).
  String? get error => _error;

  Future<void> refresh() async {
    if (_loading) return;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final page = await api.feed();
      _posts = List.unmodifiable(page.posts);
      _next = page.nextBefore;
      _loaded = true;
    } on BackendException catch (e) {
      _error = e.message;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> loadMore() async {
    final next = _next;
    if (_loading || next == null) return;
    _loading = true;
    notifyListeners();
    try {
      final page = await api.feed(before: next);
      final known = {for (final p in _posts) p.id};
      _posts = List.unmodifiable([..._posts, ...page.posts.where((p) => !known.contains(p.id))]);
      _next = page.nextBefore;
    } on BackendException catch (e) {
      _error = e.message;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<SocialPost> publish(PostDraft draft) async {
    final post = await api.createPost(draft);
    _posts = List.unmodifiable([post, ..._posts.where((p) => p.id != post.id)]);
    notifyListeners();
    return post;
  }

  Future<void> delete(String postId) async {
    await api.deletePost(postId);
    removeLocally(postId);
  }

  /// Tira o post da lista (apagado ou denunciado).
  void removeLocally(String postId) {
    _posts = List.unmodifiable(_posts.where((p) => p.id != postId));
    notifyListeners();
  }

  /// Atualiza um post com o que veio ao abrir a thread (contagem de comentários).
  void updatePost(SocialPost post) {
    if (!_posts.any((p) => p.id == post.id)) return;
    _posts = List.unmodifiable([for (final p in _posts) p.id == post.id ? post : p]);
    notifyListeners();
  }
}
