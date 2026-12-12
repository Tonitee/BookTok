import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/backend_client.dart';
import '../library/domain/library_item.dart';
import '../library/library_controller.dart';
import '../profile/data/sessions_repository.dart';
import '../profile/domain/reading_session.dart';
import 'account_controller.dart';

/// Envia para a conta o que muda no aparelho: status e % de cada livro
/// identificado, e as sessões de leitura. Tudo continua funcionando offline;
/// o envio acontece quando dá (debounce de alguns segundos após mudanças).
class ShelfSync extends ChangeNotifier {
  ShelfSync({
    required this.account,
    required this.library,
    required this.sessions,
    required this.prefs,
    this.debounce = const Duration(seconds: 5),
  }) {
    account.addListener(_onAccountChanged);
    library.addListener(schedule);
    _wasSignedIn = account.signedIn;
    if (account.signedIn) schedule();
  }

  final AccountController account;
  final LibraryController library;
  final SessionsRepository sessions;
  final SharedPreferences prefs;
  final Duration debounce;

  static const _kBooks = 'sync.books';
  static const _kSessions = 'sync.sessions';
  static const _kLast = 'sync.lastAt';

  /// Margem para reenviar sessões que ainda podem ter crescido (juntadas no aparelho).
  static const _sessionOverlap = Duration(minutes: 10);

  Timer? _timer;
  bool _running = false;
  bool _again = false;
  bool _wasSignedIn = false;
  String? _lastError;

  DateTime? get lastSyncedAt => DateTime.tryParse(prefs.getString(_kLast) ?? '');
  String? get lastError => _lastError;
  bool get syncing => _running;

  void _onAccountChanged() {
    final signedIn = account.signedIn;
    if (signedIn && !_wasSignedIn) {
      // Conta nova ou outra conta: manda tudo de novo.
      unawaited(_resetMarks().then((_) => syncNow()));
    }
    _wasSignedIn = signedIn;
  }

  /// Chamado a cada mudança da biblioteca e quando uma sessão é salva.
  void schedule() {
    if (!account.signedIn) return;
    _timer?.cancel();
    _timer = Timer(debounce, () => unawaited(syncNow()));
  }

  Future<void> syncNow() async {
    if (!account.signedIn) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    notifyListeners();
    try {
      await _pushBooks();
      await _pushSessions();
      _lastError = null;
      await prefs.setString(_kLast, DateTime.now().toIso8601String());
    } on BackendException catch (e) {
      _lastError = e.message;
    } finally {
      _running = false;
      notifyListeners();
    }
    if (_again) {
      _again = false;
      schedule();
    }
  }

  Map<String, String> _bookMarks() {
    try {
      return (jsonDecode(prefs.getString(_kBooks) ?? '{}') as Map).cast<String, String>();
    } on FormatException {
      return {};
    }
  }

  Future<void> _pushBooks() async {
    final marks = _bookMarks();
    for (final item in library.items) {
      final update = shelfUpdateFor(item);
      if (update == null) continue;
      final mark = '${item.editionId}|${update['updatedAt']}|${update['status']}';
      if (marks[item.id] == mark) continue;
      await account.client.sendJson('PUT', '/api/me/books/${item.editionId}', update);
      marks[item.id] = mark;
      await prefs.setString(_kBooks, jsonEncode(marks));
    }
  }

  /// O que vai para a estante: só itens identificados e já abertos.
  @visibleForTesting
  static Map<String, Object?>? shelfUpdateFor(LibraryItem item) {
    final editionId = item.editionId;
    final progress = item.progress;
    if (editionId == null || progress == null) return null;
    final finished = progress.finished || progress.fraction >= 0.99;
    return {
      'status': finished ? 'read' : 'reading',
      'progress': finished ? 1.0 : progress.fraction,
      'updatedAt': progress.updatedAt.toUtc().toIso8601String(),
      if (finished) 'finishedAt': progress.updatedAt.toUtc().toIso8601String(),
    };
  }

  Future<void> _pushSessions() async {
    final since = DateTime.tryParse(prefs.getString(_kSessions) ?? '');
    final all = await sessions.loadAll();
    final pending = all.where((s) => since == null || s.end.isAfter(since.subtract(_sessionOverlap))).toList();
    if (pending.isEmpty) return;
    final editions = {for (final i in library.items) i.id: i.editionId};
    for (var i = 0; i < pending.length; i += 500) {
      final batch = pending.skip(i).take(500);
      await account.client.sendJson('POST', '/api/me/sessions', {
        'sessions': [for (final s in batch) sessionJson(s, editions[s.itemId])],
      });
    }
    final newest = pending.map((s) => s.end).reduce((a, b) => a.isAfter(b) ? a : b);
    await prefs.setString(_kSessions, newest.toUtc().toIso8601String());
  }

  @visibleForTesting
  static Map<String, Object?> sessionJson(ReadingSession s, String? editionId) => {
    // O início identifica a sessão: se ela crescer no aparelho, o servidor atualiza a mesma.
    'clientId': '${s.itemId}|${s.start.toUtc().toIso8601String()}',
    'editionId': ?editionId,
    'start': s.start.toUtc().toIso8601String(),
    'end': s.end.toUtc().toIso8601String(),
    'pages': s.pages,
  };

  Future<void> _resetMarks() async {
    await prefs.remove(_kBooks);
    await prefs.remove(_kSessions);
    await prefs.remove(_kLast);
  }

  @override
  void dispose() {
    _timer?.cancel();
    account.removeListener(_onAccountChanged);
    library.removeListener(schedule);
    super.dispose();
  }
}
