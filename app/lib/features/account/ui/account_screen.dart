import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/backend_client.dart';
import '../../../core/ui/glass.dart';
import '../account_controller.dart';
import '../shelf_sync.dart';

/// Entrar, criar conta ou ver a conta (sincronização, sair, apagar).
class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final account = context.watch<AccountController>();
    return Scaffold(
      appBar: AppBar(title: Text(account.signedIn ? 'Sua conta' : 'Entrar no Lido')),
      body: SafeArea(child: account.signedIn ? const _SignedIn() : const _SignInForm()),
    );
  }
}

class _SignInForm extends StatefulWidget {
  const _SignInForm();

  @override
  State<_SignInForm> createState() => _SignInFormState();
}

class _SignInFormState extends State<_SignInForm> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _creating = false;
  bool _busy = false;
  bool _showPassword = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final account = context.read<AccountController>();
    if (account.providers == null) account.loadProviders();
    if (account.sessionExpired) _error = 'Sua sessão expirou. Entre de novo.';
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    final backend = context.read<BackendClient>();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on BackendException catch (e) {
      _error = e.unreachable ? '${e.message}\n${backend.unreachableHint()}' : e.message;
    } catch (e) {
      _error = 'Não foi possível entrar: $e';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _submit() {
    final account = context.read<AccountController>();
    if (_creating) {
      if (_password.text.length < 8) {
        setState(() => _error = 'A senha precisa ter pelo menos 8 caracteres.');
        return Future.value();
      }
      return _run(() => account.register(email: _email.text, password: _password.text, name: _name.text));
    }
    return _run(() => account.signIn(email: _email.text, password: _password.text));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final google = context.watch<AccountController>().providers?.google == true;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        Text(
          'Sua estante na nuvem',
          style: theme.textTheme.headlineSmall?.copyWith(fontFamily: serifFamily, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          'Com uma conta, o Lido guarda quanto você leu de cada livro, os livros que terminou e seu tempo de leitura. '
          'Os arquivos continuam só no seu celular.',
          style: theme.textTheme.bodyMedium?.copyWith(color: muted),
        ),
        const SizedBox(height: 20),
        GlassSegmentedSelector<bool>(
          segments: const [
            GlassSegment(value: false, label: 'Entrar'),
            GlassSegment(value: true, label: 'Criar conta'),
          ],
          selected: _creating,
          onChanged: (creating) => setState(() {
            _creating = creating;
            _error = null;
          }),
        ),
        const SizedBox(height: 16),
        if (_creating) ...[
          TextField(
            key: const Key('account-name'),
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Seu nome', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
        ],
        TextField(
          key: const Key('account-email'),
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          autofillHints: const [AutofillHints.email],
          decoration: const InputDecoration(labelText: 'E-mail', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('account-password'),
          controller: _password,
          obscureText: !_showPassword,
          autocorrect: false,
          enableSuggestions: false,
          autofillHints: [_creating ? AutofillHints.newPassword : AutofillHints.password],
          decoration: InputDecoration(
            labelText: 'Senha',
            helperText: _creating ? 'Pelo menos 8 caracteres' : null,
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              tooltip: _showPassword ? 'Esconder' : 'Mostrar',
              icon: Icon(_showPassword ? Icons.visibility_off : Icons.visibility),
              onPressed: () => setState(() => _showPassword = !_showPassword),
            ),
          ),
          onSubmitted: (_) => _submit(),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.error)),
        ],
        const SizedBox(height: 20),
        FilledButton(
          key: const Key('account-submit'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), shape: const StadiumBorder()),
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(_creating ? 'Criar conta' : 'Entrar'),
        ),
        if (google) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const Key('account-google'),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52), shape: const StadiumBorder()),
            onPressed: _busy ? null : () => _run(() => context.read<AccountController>().signInWithGoogle()),
            icon: const Text('G', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
            label: const Text('Continuar com Google'),
          ),
        ],
      ],
    );
  }
}

class _SignedIn extends StatelessWidget {
  const _SignedIn();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final account = context.watch<AccountController>();
    final sync = context.watch<ShelfSync>();
    final user = account.user!;
    final last = sync.lastSyncedAt;

    return ListView(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 32),
      children: [
        ListTile(
          leading: CircleAvatar(child: Text(user.name.isEmpty ? '?' : user.name.characters.first.toUpperCase())),
          title: Text(user.name, style: theme.textTheme.titleMedium),
          subtitle: Text([?user.email, if (user.hasGoogle) 'Google'].join(' · ')),
        ),
        const Divider(),
        ListTile(
          leading: sync.syncing
              ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(sync.lastError == null ? Icons.cloud_done_outlined : Icons.cloud_off_outlined),
          title: const Text('Sincronização'),
          subtitle: Text(
            sync.lastError != null
                ? 'Não deu para enviar agora: ${sync.lastError}'
                : last == null
                ? 'Progresso e livros lidos ainda não enviados.'
                : 'Enviado em ${_formatTime(last)}. Só livros identificados no catálogo entram na estante.',
          ),
          trailing: TextButton(onPressed: sync.syncing ? null : sync.syncNow, child: const Text('Enviar agora')),
        ),
        ListTile(
          leading: const Icon(Icons.logout),
          title: const Text('Sair'),
          subtitle: Text('Seus livros e o progresso continuam no celular.', style: TextStyle(color: muted)),
          onTap: () => account.signOut(),
        ),
        ListTile(
          leading: Icon(Icons.delete_forever_outlined, color: theme.colorScheme.error),
          title: Text('Apagar conta', style: TextStyle(color: theme.colorScheme.error)),
          subtitle: const Text('Apaga do servidor a conta, a estante e as sessões.'),
          onTap: () => _confirmDelete(context, account),
        ),
      ],
    );
  }

  static String _formatTime(DateTime d) {
    final now = DateTime.now();
    final time = '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    if (d.year == now.year && d.month == now.month && d.day == now.day) return 'hoje às $time';
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')} às $time';
  }

  Future<void> _confirmDelete(BuildContext context, AccountController account) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Apagar sua conta?'),
        content: const Text(
          'A estante e as sessões guardadas no servidor serão apagadas. '
          'Os livros e o progresso no celular continuam.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Apagar')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await account.deleteAccount();
    } on BackendException catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }
}
