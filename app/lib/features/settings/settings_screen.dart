import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_settings.dart';
import '../../core/backend_client.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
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
    return Scaffold(
      appBar: AppBar(title: const Text('Configurações')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Servidor', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text('Usado para o catálogo, a conversão de PDF para EPUB e para abrir arquivos CBR.'),
          const SizedBox(height: 12),
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
              labelText: 'Endereço do backend',
              helperText: 'Padrão: ${AppSettings.defaultBackendUrl}',
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: 12),
          TextField(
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
          const SizedBox(height: 12),
          Row(
            children: [
              FilledButton(onPressed: _testing ? null : _test, child: const Text('Salvar e testar')),
              const SizedBox(width: 12),
              if (_testing) const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
              if (_testResult != null) Expanded(child: Text(_testResult!)),
            ],
          ),
          const Divider(height: 40),
          Text('Leitura', style: Theme.of(context).textTheme.titleMedium),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Quadrinhos da direita para a esquerda'),
            subtitle: const Text('Para mangás'),
            value: settings.comicRightToLeft,
            onChanged: settings.setComicRightToLeft,
          ),
        ],
      ),
    );
  }
}
