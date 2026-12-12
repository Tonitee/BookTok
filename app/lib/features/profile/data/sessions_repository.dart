import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../domain/reading_session.dart';

/// Guarda as sessões de leitura num JSON ao lado da biblioteca:
/// `<suporte do app>/profile/sessions.json`.
class SessionsRepository {
  SessionsRepository(this.root);

  static Future<SessionsRepository> openDefault() async {
    final support = await getApplicationSupportDirectory();
    return SessionsRepository(Directory(p.join(support.path, 'profile')));
  }

  final Directory root;

  /// Sessões mais curtas que isso são descartadas (abriu e fechou).
  static const minimumSession = Duration(seconds: 5);

  /// Uma sessão nova do mesmo item que começa até esse tempo depois do fim
  /// da anterior é juntada a ela (ex.: app foi para segundo plano e voltou).
  static const mergeGap = Duration(minutes: 2);

  List<ReadingSession>? _sessions;
  Future<void> _writeQueue = Future.value();

  File get _file => File(p.join(root.path, 'sessions.json'));

  Future<List<ReadingSession>> loadAll() async {
    if (_sessions != null) return List.unmodifiable(_sessions!);
    final list = <ReadingSession>[];
    if (await _file.exists()) {
      try {
        final raw = jsonDecode(await _file.readAsString()) as Map<String, Object?>;
        for (final entry in (raw['sessions'] as List? ?? const [])) {
          final s = ReadingSession.fromJson(entry);
          if (s != null) list.add(s);
        }
      } on FormatException {
        // Arquivo corrompido: começa vazio em vez de travar o app.
      }
    }
    _sessions = list;
    return List.unmodifiable(list);
  }

  /// Registra uma sessão. Devolve a lista atualizada.
  Future<List<ReadingSession>> add(ReadingSession session) async {
    final list = _sessions ?? [...await loadAll()];
    _sessions = list;
    final last = list.lastWhereOrNull((s) => s.itemId == session.itemId);
    if (last != null && !session.start.isBefore(last.start) && session.start.difference(last.end) <= mergeGap) {
      list[list.lastIndexOf(last)] = last.copyWith(
        title: session.title,
        end: session.end.isAfter(last.end) ? session.end : last.end,
        pages: last.pages + session.pages,
      );
    } else if (session.duration >= minimumSession || session.pages > 0) {
      list.add(session);
    } else {
      return List.unmodifiable(list);
    }
    await _persist();
    return List.unmodifiable(list);
  }

  Future<void> clear() async {
    _sessions = [];
    await _persist();
  }

  Future<void> _persist() {
    final snapshot = jsonEncode({
      'version': 1,
      'sessions': [for (final s in _sessions!) s.toJson()],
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

extension<T> on List<T> {
  T? lastWhereOrNull(bool Function(T) test) {
    for (var i = length - 1; i >= 0; i--) {
      if (test(this[i])) return this[i];
    }
    return null;
  }
}
