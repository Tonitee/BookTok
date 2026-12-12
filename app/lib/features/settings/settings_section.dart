import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_settings.dart';
import '../../core/backend_client.dart';
import '../account/account_controller.dart';
import '../account/ui/account_screen.dart';
import 'app_icon_picker.dart';

/// Configurações do app (servidor e leitura), mostradas no fim do perfil.
class SettingsSection extends StatefulWidget {
  const SettingsSection({super.key});

  @override
  State<SettingsSection> createState() => _SettingsSectionState();
}

class _SettingsSectionState extends State<SettingsSection> {
  late final TextEditingController _url;
  late final TextEditingController _apiKey;
  bool _showKey = false;
  String? _testResult;
  bool _testing = false;

  @override
  void initState() {
    super.initState();
    final settings = context.read<AppSettings>();
    _url = TextEditingController(text: settings.backendUrl);
    _apiKey = TextEditingController(text: settings.backendApiKey);
  }

  @override
  void dispose() {
    _url.dispose();
    _apiKey.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final settings = context.read<AppSettings>();
    await settings.setBackendUrl(_url.text);
    await settings.setBackendApiKey(_apiKey.text);
    _url.text = settings.backendUrl;
  }

  Future<void> _test() async {
    setState(() {
      _testing = true;
      _testResult = null;
    });
    await _save();
    if (!mounted) return;
    final client = context.read<BackendClient>();
    try {
      final status = await client.getJson('/api/status');
      _testResult = 'Conectado: ${status['name']} ${status['version']}';
    } on BackendException catch (e) {
      _testResult = e.unreachable ? '${e.message}\n${client.unreachableHint()}' : e.message;
    }
    if (mounted) setState(() => _testing = false);
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<AppSettings>();
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _AccountTile(),
        const AppIconPicker(),
        SwitchListTile(
          secondary: const Icon(Icons.swap_horiz),
          title: const Text('Quadrinhos da direita para a esquerda'),
          subtitle: const Text('Para mangás'),
          value: settings.comicRightToLeft,
          onChanged: settings.setComicRightToLeft,
        ),
        const ListTile(
          leading: Icon(Icons.dns_outlined),
          title: Text('Servidor'),
          subtitle: Text('Usado para o catálogo, a conversão de PDF para EPUB e para abrir arquivos CBR.'),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
              labelText: 'Endereço do backend',
              helperText: 'Padrão: ${AppSettings.defaultBackendUrl}',
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (_) => _save(),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: TextField(
            controller: _apiKey,
            obscureText: !_showKey,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: 'Chave de acesso',
              helperText: 'Só para o servidor na internet. Deixe vazio no computador de casa.',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: _showKey ? 'Esconder' : 'Mostrar',
                icon: Icon(_showKey ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _showKey = !_showKey),
              ),
            ),
            onSubmitted: (_) => _save(),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Row(
            children: [
              FilledButton.tonal(onPressed: _testing ? null : _test, child: const Text('Salvar e testar')),
              const SizedBox(width: 12),
              if (_testing) const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
              if (_testResult != null) Expanded(child: Text(_testResult!, style: theme.textTheme.bodySmall)),
            ],
          ),
        ),
      ],
    );
  }
}

/// Conta: entrar/criar ou ver a conta e a sincronização.
class _AccountTile extends StatelessWidget {
  const _AccountTile();

  @override
  Widget build(BuildContext context) {
    final account = context.watch<AccountController?>();
    if (account == null) return const SizedBox.shrink();
    final user = account.user;
    return ListTile(
      key: const Key('settings-account'),
      leading: Icon(account.signedIn ? Icons.account_circle : Icons.account_circle_outlined),
      title: Text(account.signedIn ? user!.name : 'Entrar ou criar conta'),
      subtitle: Text(account.signedIn
          ? '${user!.email ?? 'Conta Google'} · progresso sincronizado'
          : 'Guarde na nuvem quanto leu e os livros que terminou'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AccountScreen())),
    );
  }
}
