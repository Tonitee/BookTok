import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/backend_client.dart';
import '../../../core/ui/glass.dart';
import '../../account/account_controller.dart';
import '../../account/ui/account_screen.dart';
import '../../library/domain/book_format.dart';
import '../../library/domain/library_item.dart';
import '../../library/library_controller.dart';
import '../data/identify_api.dart';

/// Cadastro de um livro ou HQ que não está em nenhuma fonte, como no Skoob.
/// Vem preenchido com o que o arquivo já traz. Devolve true se cadastrou.
class SubmitBookScreen extends StatefulWidget {
  const SubmitBookScreen({super.key, required this.item});
  final LibraryItem item;

  @override
  State<SubmitBookScreen> createState() => _SubmitBookScreenState();
}

class _SubmitBookScreenState extends State<SubmitBookScreen> {
  late final SubmitBookForm _initial = SubmitBookForm.fromItem(widget.item);
  late final _title = TextEditingController(text: _initial.title);
  late final _authors = TextEditingController(text: _initial.authors);
  late final _isbn = TextEditingController(text: _initial.isbn);
  late final _publisher = TextEditingController(text: _initial.publisher);
  late final _year = TextEditingController(text: _initial.year);
  late final _pages = TextEditingController(text: _initial.pageCount);
  late final _number = TextEditingController(text: _initial.number);
  final _formKey = GlobalKey<FormState>();
  bool _busy = false;
  String? _error;

  bool get _comic => widget.item.kind == ContentKind.comic;

  @override
  void dispose() {
    for (final c in [_title, _authors, _isbn, _publisher, _year, _pages, _number]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final existed = await context.read<LibraryController>().submitBook(
        widget.item,
        SubmitBookForm(
          title: _title.text,
          authors: _authors.text,
          isbn: _isbn.text,
          publisher: _publisher.text,
          year: _year.text,
          pageCount: _pages.text,
          number: _number.text,
        ),
      );
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            existed
                ? 'Esse livro já estava no catálogo. Arquivo ligado a ele.'
                : 'Livro cadastrado no catálogo do Lido.',
          ),
        ),
      );
      navigator.pop(true);
    } on BackendException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final signedIn = context.watch<AccountController?>()?.signedIn ?? false;

    InputDecoration deco(String label, {String? helper}) =>
        InputDecoration(labelText: label, helperText: helper, border: const OutlineInputBorder());
    const gap = SizedBox(height: 12);

    return Scaffold(
      appBar: AppBar(title: Text(_comic ? 'Cadastrar quadrinho' : 'Cadastrar livro')),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              Text(
                'Não achou no catálogo?',
                style: theme.textTheme.headlineSmall?.copyWith(fontFamily: serifFamily, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                'Cadastre e ele passa a valer para todo mundo que tiver o mesmo livro. '
                'Confira os dados na capa ou na ficha catalográfica.',
                style: theme.textTheme.bodyMedium?.copyWith(color: muted),
              ),
              const SizedBox(height: 20),
              if (!signedIn) ...[
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.account_circle_outlined),
                    title: const Text('Entre na sua conta para cadastrar'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () =>
                        Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AccountScreen())),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              TextFormField(
                key: const Key('submit-title'),
                controller: _title,
                textCapitalization: TextCapitalization.sentences,
                decoration: deco(_comic ? 'Série' : 'Título'),
                validator: (v) => (v ?? '').trim().isEmpty ? 'Informe o título' : null,
              ),
              gap,
              if (_comic) ...[TextFormField(controller: _number, decoration: deco('Número da edição')), gap],
              TextFormField(
                key: const Key('submit-authors'),
                controller: _authors,
                textCapitalization: TextCapitalization.words,
                decoration: deco(_comic ? 'Roteiro e arte' : 'Autor', helper: 'Separe vários com vírgula'),
                validator: (v) => !_comic && (v ?? '').trim().isEmpty ? 'Informe o autor' : null,
              ),
              gap,
              TextFormField(
                controller: _isbn,
                keyboardType: TextInputType.number,
                decoration: deco('ISBN (opcional)', helper: 'Está na contracapa ou na ficha catalográfica'),
              ),
              gap,
              TextFormField(controller: _publisher, decoration: deco('Editora (opcional)')),
              gap,
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _year,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                      decoration: deco('Ano'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _pages,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)],
                      decoration: deco('Páginas'),
                    ),
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.error)),
              ],
              const SizedBox(height: 20),
              FilledButton(
                key: const Key('submit-save'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), shape: const StadiumBorder()),
                onPressed: _busy || !signedIn ? null : _submit,
                child: _busy
                    ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Cadastrar e ligar ao arquivo'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
