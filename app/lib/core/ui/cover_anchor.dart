import 'package:material_ui/material_ui.dart';

/// Marca onde a capa de um item está na tela (Início, Biblioteca, Perfil...).
///
/// A animação de abrir e fechar o livro procura a âncora do item a cada quadro,
/// então a capa sempre sai e volta para o lugar onde ela está *agora*, mesmo
/// que o carrossel tenha girado ou a grade tenha mudado de ordem enquanto o
/// leitor estava aberto. Enquanto o livro está "voando", a capa original some
/// (como um Hero), para não aparecer duas vezes.
class CoverAnchor extends StatefulWidget {
  const CoverAnchor({super.key, required this.itemId, required this.child});

  final String itemId;
  final Widget child;

  @override
  State<CoverAnchor> createState() => CoverAnchorState();
}

class CoverAnchorState extends State<CoverAnchor> {
  @override
  void initState() {
    super.initState();
    CoverAnchors._add(this);
  }

  @override
  void didUpdateWidget(CoverAnchor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.itemId != widget.itemId) {
      CoverAnchors._remove(oldWidget.itemId, this);
      CoverAnchors._add(this);
    }
  }

  @override
  void dispose() {
    CoverAnchors._remove(widget.itemId, this);
    super.dispose();
  }

  /// Retângulo da capa em coordenadas globais (o contorno, se estiver girada
  /// em perspectiva, como as capas dos lados do carrossel).
  Rect? get globalRect {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return null;
    return MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
  }

  /// Se a capa está de fato à mostra: na aba visível, numa tela que não está
  /// saindo, e com boa parte dentro da área de rolagem e da tela.
  bool get isShowing {
    if (!mounted || !TickerMode.valuesOf(context).enabled) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isActive) return false;
    final rect = globalRect;
    if (rect == null || rect.isEmpty) return false;
    var visible = rect;
    final view = View.of(context);
    final screen = Offset.zero & (view.physicalSize / view.devicePixelRatio);
    visible = visible.intersect(screen);
    final scrollable = Scrollable.maybeOf(context)?.context.findRenderObject() as RenderBox?;
    if (scrollable != null && scrollable.attached && scrollable.hasSize) {
      visible = visible.intersect(scrollable.localToGlobal(Offset.zero) & scrollable.size);
    }
    if (visible.width <= 0 || visible.height <= 0) return false;
    return visible.width * visible.height >= rect.width * rect.height * 0.25;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Set<String>>(
      valueListenable: CoverAnchors.flying,
      child: widget.child,
      builder: (context, flying, child) => Opacity(opacity: flying.contains(widget.itemId) ? 0 : 1, child: child),
    );
  }
}

/// Registro das [CoverAnchor] montadas, por item.
abstract final class CoverAnchors {
  static final _byItem = <String, Set<CoverAnchorState>>{};

  /// Itens cujo livro está aberto ou abrindo/fechando: a capa de origem fica escondida.
  static final flying = ValueNotifier<Set<String>>(const {});

  static void _add(CoverAnchorState anchor) => (_byItem[anchor.widget.itemId] ??= {}).add(anchor);

  static void _remove(String itemId, CoverAnchorState anchor) {
    final set = _byItem[itemId];
    set?.remove(anchor);
    if (set != null && set.isEmpty) _byItem.remove(itemId);
  }

  /// A âncora à mostra do item. Com [near], prefere a que está mais perto
  /// desse retângulo (a capa que foi tocada).
  static CoverAnchorState? find(String itemId, {Rect? near}) {
    final showing = [...?_byItem[itemId]?.where((a) => a.isShowing)];
    if (showing.isEmpty) return null;
    if (near == null || showing.length == 1) return showing.first;
    double dist(CoverAnchorState a) => (a.globalRect!.center - near.center).distanceSquared;
    showing.sort((a, b) => dist(a).compareTo(dist(b)));
    return showing.first;
  }

  static void takeOff(String itemId) => flying.value = {...flying.value, itemId};

  static void land(String itemId) => flying.value = {...flying.value}..remove(itemId);

  @visibleForTesting
  static void reset() {
    _byItem.clear();
    flying.value = const {};
  }
}

/// Acompanha a capa de um item durante a ida e a volta do leitor.
class CoverTracker {
  CoverTracker(this.itemId, {Rect? from}) : _last = from {
    _anchor = CoverAnchors.find(itemId, near: from);
    _last = _anchor?.globalRect ?? from;
  }

  final String itemId;
  CoverAnchorState? _anchor;
  Rect? _last;

  /// Onde a capa está agora, em coordenadas globais. Se a capa tocada sumiu
  /// (a tela rolou ou mudou), procura outra capa do mesmo item à mostra; se
  /// não houver nenhuma, null.
  Rect? current() {
    final anchor = _anchor;
    if (anchor == null || !anchor.isShowing) _anchor = CoverAnchors.find(itemId, near: _last);
    final rect = _anchor?.globalRect;
    if (rect != null) _last = rect;
    return rect;
  }
}
