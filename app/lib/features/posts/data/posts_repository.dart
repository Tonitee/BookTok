import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../domain/quote_post.dart';

/// Guarda os posts num JSON junto do perfil: `<suporte do app>/profile/posts.json`.
class PostsRepository {
  PostsRepository(this.root);

  static Future<PostsRepository> openDefault() async {
    final support = await getApplicationSupportDirectory();
    return PostsRepository(Directory(p.join(support.path, 'profile')));
  }

  final Directory root;
  Future<void> _writeQueue = Future.value();

  File get _file => File(p.join(root.path, 'posts.json'));

  Future<List<QuotePost>> loadAll() async {
    if (!await _file.exists()) return [];
    try {
      final raw = jsonDecode(await _file.readAsString());
      final list = raw is Map ? raw['posts'] : null;
      return [for (final entry in (list is List ? list : const [])) ?QuotePost.fromJson(entry)];
    } on FormatException {
      // Arquivo corrompido: começa vazio em vez de travar o app.
      return [];
    }
  }

  Future<void> saveAll(List<QuotePost> posts) {
    final snapshot = jsonEncode({
      'version': 1,
      'posts': [for (final post in posts) post.toJson()],
    });
    _writeQueue = _writeQueue.then((_) async {
      await root.create(recursive: true);
      final tmp = File('${_file.path}.tmp');
      await tmp.writeAsString(snapshot, flush: true);
      await tmp.rename(_file.path);
    });
    return _writeQueue;
  }
}
