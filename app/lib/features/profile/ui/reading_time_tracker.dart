import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../library/domain/library_item.dart';
import '../domain/reading_session.dart';
import '../profile_controller.dart';

/// Avisa o [ReadingTimeTracker] que o leitor mostrou uma página. [page]
/// identifica a página (ex.: número no PDF, "capítulo:página" no EPUB).
class ReaderPageNotification extends Notification {
  const ReaderPageNotification(this.page);

  final Object page;
}

/// Conta o tempo de leitura enquanto [child] (um leitor) está aberto.
///
/// Só conta com o app em primeiro plano, e para de contar depois de
/// [idleTimeout] sem nenhum toque ou tecla (aparelho esquecido aberto). Os
/// trechos são entregues a [onSession] a cada [flushInterval], ao sair do app
/// e ao fechar o leitor, para não perder tempo se o app for encerrado.
class ReadingTimeTracker extends StatefulWidget {
  const ReadingTimeTracker({
    super.key,
    required this.item,
    required this.onSession,
    required this.child,
    this.clock,
    this.idleTimeout = const Duration(minutes: 5),
    this.flushInterval = const Duration(minutes: 1),
  });

  final LibraryItem item;
  final void Function(ReadingSession session) onSession;
  final Widget child;
  final Clock? clock;
  final Duration idleTimeout;
  final Duration flushInterval;

  @override
  State<ReadingTimeTracker> createState() => _ReadingTimeTrackerState();
}

class _ReadingTimeTrackerState extends State<ReadingTimeTracker> {
  late final AppLifecycleListener _lifecycle;
  Timer? _timer;
  DateTime? _segmentStart;
  late DateTime _lastActivity;

  /// Páginas já mostradas nesta abertura do leitor.
  final _seenPages = <Object>{};

  /// Páginas novas ainda não entregues numa sessão.
  int _pendingPages = 0;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _lastActivity = _now();
    final state = WidgetsBinding.instance.lifecycleState;
    if (state == null || state == AppLifecycleState.resumed) _segmentStart = _lastActivity;
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycle);
    HardwareKeyboard.instance.addHandler(_onKey);
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _tick());
  }

  Animation<double>? _routeAnimation;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animation = ModalRoute.of(context)?.animation;
    if (animation == _routeAnimation) return;
    _routeAnimation?.removeStatusListener(_onRouteStatus);
    _routeAnimation = animation?..addStatusListener(_onRouteStatus);
  }

  /// O leitor começou a fechar: entrega a sessão já, para o Início reordenar
  /// as capas antes de a capa do livro voltar para o lugar dela.
  void _onRouteStatus(AnimationStatus status) {
    if (status != AnimationStatus.reverse) return;
    _flush(_activeEnd());
    _segmentStart = null;
  }

  @override
  void dispose() {
    _routeAnimation?.removeStatusListener(_onRouteStatus);
    _flush(_activeEnd());
    _timer?.cancel();
    HardwareKeyboard.instance.removeHandler(_onKey);
    _lifecycle.dispose();
    super.dispose();
  }

  void _onLifecycle(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _lastActivity = _now();
      _segmentStart ??= _lastActivity;
    } else {
      _flush(_activeEnd());
      _segmentStart = null;
    }
  }

  bool _onKey(KeyEvent event) {
    _activity();
    return false;
  }

  void _activity() {
    final now = _now();
    if (_segmentStart != null && now.difference(_lastActivity) > widget.idleTimeout) {
      // Voltou depois de um tempo parado: o intervalo ocioso não conta.
      _flush(_activeEnd());
      _segmentStart = now;
    } else if (_segmentStart == null) {
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == null || state == AppLifecycleState.resumed) _segmentStart = now;
    }
    _lastActivity = now;
  }

  /// Até quando o trecho atual conta: agora, ou o fim da tolerância de
  /// inatividade.
  DateTime _activeEnd() {
    final now = _now();
    final idleEnd = _lastActivity.add(widget.idleTimeout);
    return now.isBefore(idleEnd) ? now : idleEnd;
  }

  void _tick() {
    final start = _segmentStart;
    if (start == null) return;
    final now = _now();
    if (now.difference(_lastActivity) > widget.idleTimeout) {
      // Parado há muito tempo: fecha o trecho no limite e espera um toque.
      _flush(_activeEnd());
      _segmentStart = null;
    } else if (now.difference(start) >= widget.flushInterval) {
      _flush(now);
      _segmentStart = now;
    }
  }

  void _flush(DateTime end) {
    final start = _segmentStart;
    if (start == null || !end.isAfter(start)) return;
    widget.onSession(
      ReadingSession(
        itemId: widget.item.id,
        title: widget.item.title,
        kind: widget.item.kind,
        start: start,
        end: end,
        pages: _pendingPages,
      ),
    );
    _pendingPages = 0;
    _segmentStart = end;
  }

  bool _onPage(ReaderPageNotification n) {
    if (_seenPages.add(n.page)) {
      _pendingPages++;
      _activity();
    }
    return true;
  }

  @override
  Widget build(BuildContext context) => NotificationListener<ReaderPageNotification>(
    onNotification: _onPage,
    child: Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _activity(),
      onPointerMove: (_) => _activity(),
      onPointerSignal: (_) => _activity(),
      child: widget.child,
    ),
  );
}
