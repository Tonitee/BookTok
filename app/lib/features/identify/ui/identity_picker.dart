import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/backend_client.dart';
import '../../../core/ui/glass.dart';
import '../../catalog/data/catalog_api.dart';
import '../../catalog/data/catalog_models.dart';
import '../../library/domain/book_format.dart';
import '../../library/domain/library_item.dart';
import '../../library/library_controller.dart';
import '../domain/book_identity.dart';
import 'submit_book_screen.dart';

/// Folha para escolher a que livro do catálogo o arquivo corresponde:
/// palpites do servidor, busca manual e "não é nenhum destes".
Future<void> showIdentityPicker(BuildContext context, LibraryItem item) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  elevation: 0,
  builder: (_) => MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: context.read<LibraryController>()),
      Provider.value(value: context.read<BackendClient>()),
    ],
    child: IdentityPicker(item: item),
  ),
);

/// Uma opção da lista, venha dos palpites ou da busca.
class _Option {
  const _Option(this.id, this.title, this.authors, this.year, this.publisher, this.coverUrl);
  final String id;
  final String title;
  final List<String> authors;
  final int? year;
  final String? publisher;
  final String? coverUrl;
}

class IdentityPicker extends StatefulWidget {
  const IdentityPicker({super.key, required this.item});
  final LibraryItem item;

  @override
  State<IdentityPicker> createState() => _IdentityPickerState();
}

class _IdentityPickerState extends State<IdentityPicker> {
  late final TextEditingController _query = TextEditingController(text: widget.item.title);
  List<_Option>? _results;
  bool _searching = false;
  String? _busyId;
  String? _error;

  CatalogKind get _kind => widget.item.kind == ContentKind.comic ? CatalogKind.comic : CatalogKind.book;

  @override
  void initState() {
    super.initState();
    // Sem palpites: já abre buscando pelo título do arquivo.
    if (widget.item.identity?.candidates.isEmpty ?? true) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_search());
      });
    }
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _query.text.trim();
    if (q.length < 2) return;
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      // Livros: só Open Library, cujos dados podemos guardar no nosso catálogo.
      final result = await CatalogApi(context.read<BackendClient>())
          .search(q, _kind, source: _kind == CatalogKind.book ? 'ol' : null);
      _results = [
        for (final r in result.items)
          _Option(r.id, r.title, r.authors, r.year, r.publisher, r.thumbnailUrl ?? r.coverUrl),
      ];
    } on BackendException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _searching = false);
  }

  Future<void> _choose(_Option option) async {
    setState(() {
      _busyId = option.id;
      _error = null;
    });
    try {
      await context.read<LibraryController>().confirmIdentity(widget.item, option.id);
      if (mounted) Navigator.pop(context);
    } on BackendException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _register() async {
    final navigator = Navigator.of(context);
    final done = await navigator.push<bool>(MaterialPageRoute(builder: (_) => SubmitBookScreen(item: widget.item)));
    if (done == true && mounted) navigator.pop();
  }

  Future<void> _reject() async {
    await context.read<LibraryController>().rejectIdentity(widget.item);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final identity = widget.item.identity;
    final suggestions = [
      for (final c in identity?.candidates ?? const <IdentityCandidate>[])
        _Option(c.id, c.title, c.authors, c.year, c.publisher, c.coverUrl),
    ];
    final options = _results ?? suggestions;
    final matched = identity?.isMatched == true ? identity!.match : null;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(left: 8, right: 8, top: 8, bottom: 8 + MediaQuery.viewInsetsOf(context).bottom),
        child: GlassSurface(
          borderRadius: BorderRadius.circular(32),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Qual é este livro?',
                    style: theme.textTheme.titleLarge?.copyWith(fontFamily: serifFamily, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    matched != null
                        ? 'Hoje ligado a "${matched.workTitle}". Escolha outro se estiver errado.'
                        : 'Ligar o arquivo a um livro do catálogo guarda seu progresso e os livros lidos na sua conta.',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                  const SizedBox(height: 12),
                  PillSearchField(controller: _query, hint: 'Buscar título ou autor', onSubmitted: (_) => _search()),
                  if (_searching) const LinearProgressIndicator(minHeight: 2),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_error!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
                    ),
                  const SizedBox(height: 8),
                  Flexible(
                    child: options.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.symmetric(vertical: 24),
                            child: Text(
                              _results == null
                                  ? 'Busque pelo título para achar o livro.'
                                  : 'Nada encontrado. Tente outro título ou cadastre o livro.',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                            ),
                          )
                        : Material(
                            type: MaterialType.transparency,
                            child: ListView.builder(
                              shrinkWrap: true,
                              itemCount: options.length,
                              itemBuilder: (context, i) {
                                final o = options[i];
                                return ListTile(
                                  key: Key('identity-option-${o.id}'),
                                  contentPadding: EdgeInsets.zero,
                                  leading: ClipRRect(
                                    borderRadius: BorderRadius.circular(4),
                                    child: SizedBox(
                                      width: 40,
                                      height: 60,
                                      child: _Thumb(url: o.coverUrl, comic: _kind == CatalogKind.comic),
                                    ),
                                  ),
                                  title: Text(o.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                                  subtitle: Text(
                                    [
                                      if (o.authors.isNotEmpty) o.authors.take(2).join(', '),
                                      ?o.year?.toString(),
                                      ?o.publisher,
                                    ].join(' · '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing: _busyId == o.id
                                      ? const SizedBox.square(
                                          dimension: 20,
                                          child: CircularProgressIndicator(strokeWidth: 2),
                                        )
                                      : const Icon(Icons.chevron_right),
                                  onTap: _busyId == null ? () => _choose(o) : null,
                                );
                              },
                            ),
                          ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      TextButton(onPressed: _busyId == null ? _search : null, child: const Text('Buscar')),
                      TextButton(
                        key: const Key('identity-register'),
                        onPressed: _busyId == null ? _register : null,
                        child: const Text('Cadastrar livro'),
                      ),
                      if (identity?.status != IdentityStatus.notFound || matched != null)
                        TextButton(
                          onPressed: _busyId == null ? _reject : null,
                          child: Text(matched != null ? 'Desligar do catálogo' : 'Não é nenhum destes'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Capa pequena da lista; ícone quando não há capa.
class _Thumb extends StatelessWidget {
  const _Thumb({required this.url, required this.comic});
  final String? url;
  final bool comic;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: comic ? scheme.tertiaryContainer : scheme.primaryContainer,
      child: Center(child: Icon(comic ? Icons.auto_stories : Icons.menu_book, size: 20)),
    );
    if (url == null) return placeholder;
    return Image.network(url!, fit: BoxFit.cover, errorBuilder: (_, _, _) => placeholder);
  }
}
