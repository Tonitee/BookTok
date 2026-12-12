import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_settings.dart';
import '../../core/backend_client.dart';
import '../account/account_controller.dart';
import '../account/ui/account_screen.dart';
import 'app_icon_picker.dart';

/// Configurações do app (conta e leitura), mostradas no fim do perfil.
class SettingsSection extends StatelessWidget {
  const SettingsSection({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<AppSettings>();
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
        // O APK de release sempre usa o servidor definido no build.
        if (AppSettings.canEditBackendUrl) const _DevServerSettings(),
      ],
    );
  }
}

/// Endereço do backend, só em builds de desenvolvimento (ex.: API rodando no PC).
class _DevServerSettings extends StatefulWidget {
  const _DevServerSettings();

  @override
  State<_DevServerSettings> createState() => _DevServerSettingsState();
}

class _DevServerSettingsState extends State<_DevServerSettings> {
  late final TextEditingController _url;
  String? _testResult;
  bool _testing = false;

  @override
  void initState() {
    super.initState();
    _url = TextEditingController(text: context.read<AppSettings>().backendUrl);
  }

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final settings = context.read<AppSettings>();
    await settings.setBackendUrl(_url.text);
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
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ListTile(
          leading: Icon(Icons.dns_outlined),
          title: Text('Servidor (desenvolvimento)'),
          subtitle: Text('Só aparece em builds de debug. O APK de release usa sempre o servidor oficial.'),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: TextField(
            key: const Key('settings-backend-url'),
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
