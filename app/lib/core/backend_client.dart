import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'app_settings.dart';

class BackendException implements Exception {
  const BackendException(this.message, {this.unreachable = false, this.statusCode, this.sessionExpired = false});
  final String message;

  /// Código HTTP quando o servidor respondeu com erro.
  final int? statusCode;

  /// O token da conta expirou ou foi recusado.
  final bool sessionExpired;

  /// O servidor não respondeu (endereço errado, desligado, rede).
  final bool unreachable;

  @override
  String toString() => message;
}

/// Cliente HTTP da API BookTok. O endereço vem das configurações.
class BackendClient {
  BackendClient(this.settings, {http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final AppSettings settings;
  final http.Client _http;

  /// Token da conta (login). Quando presente vai como `Authorization: Bearer`.
  String? Function()? accessToken;

  /// Chamado quando o servidor diz que o token da conta não vale mais.
  void Function()? onSessionExpired;

  Uri uri(String path, [Map<String, String>? query]) =>
      Uri.parse('${settings.backendUrl}$path').replace(queryParameters: query);

  /// Cabeçalhos comuns: a chave de acesso, quando o servidor exige uma.
  Map<String, String> get _authHeaders {
    final key = settings.backendApiKey;
    final token = accessToken?.call();
    return {
      if (key.isNotEmpty) 'X-Api-Key': key,
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  static const _jsonHeaders = {'Accept': 'application/json', 'Content-Type': 'application/json'};

  /// POST/PUT/DELETE com JSON. Devolve o JSON da resposta (null se vier vazia).
  Future<Object?> sendJson(String method, String path, [Object? body]) async {
    final response = await _send(() {
      final request = http.Request(method, uri(path))
        ..headers.addAll({..._jsonHeaders, ..._authHeaders});
      if (body != null) request.body = jsonEncode(body);
      return _http.send(request).then(http.Response.fromStream);
    });
    if (response.bodyBytes.isEmpty) return null;
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  /// Envia bytes crus (ex.: foto do perfil em JPEG). Devolve o JSON da resposta (null se vier vazia).
  Future<Object?> sendBytes(String method, String path, List<int> bytes, {String contentType = 'application/octet-stream'}) async {
    final response = await _send(() {
      final request = http.Request(method, uri(path))
        ..headers.addAll({'Accept': 'application/json', 'Content-Type': contentType, ..._authHeaders})
        ..bodyBytes = bytes;
      return _http.send(request).then(http.Response.fromStream);
    });
    if (response.bodyBytes.isEmpty) return null;
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  /// Cabeçalhos para imagens servidas pela API (Image.network), como as fotos de perfil.
  Map<String, String> get imageHeaders => _authHeaders;

  Future<Map<String, Object?>> postJson(String path, Object body) async =>
      ((await sendJson('POST', path, body)) as Map).cast<String, Object?>();

  Future<List<Object?>> getList(String path) async {
    final response = await _send(() => _http.get(uri(path), headers: {'Accept': 'application/json', ..._authHeaders}));
    return (jsonDecode(utf8.decode(response.bodyBytes)) as List).cast<Object?>();
  }

  Future<Map<String, Object?>> getJson(String path, [Map<String, String>? query]) async {
    final response = await _send(() => _http.get(uri(path, query), headers: {'Accept': 'application/json', ..._authHeaders}));
    return (jsonDecode(utf8.decode(response.bodyBytes)) as Map).cast<String, Object?>();
  }

  /// Envia um arquivo e recebe outro de volta (conversões).
  Future<Uint8List> convertFile(
    String path,
    File file, {
    String field = 'file',
    String? fileName,
    Map<String, String> fields = const {},
  }) async {
    // Sem isso, um endereço inacessível (ex.: 10.0.2.2 num celular de
    // verdade) só falha quando o envio estoura o tempo, minutos depois.
    await ensureReachable();
    final request = http.MultipartRequest('POST', uri(path))
      ..headers.addAll(_authHeaders)
      ..fields.addAll(fields)
      ..files.add(await http.MultipartFile.fromPath(field, file.path, filename: fileName ?? p.basename(file.path)));
    final response = await _send(() async => http.Response.fromStream(await _http.send(request)),
        timeout: const Duration(minutes: 5));
    return response.bodyBytes;
  }

  /// Confere rapidamente se o servidor responde (GET /health).
  Future<void> ensureReachable({Duration? timeout}) async {
    try {
      await _send(() => _http.get(uri('/health')),
          timeout: timeout ?? (isRemote ? remoteTimeout : const Duration(seconds: 6)));
    } on BackendException catch (e) {
      if (e.unreachable) throw BackendException('${e.message}\n${unreachableHint()}', unreachable: true);
      rethrow;
    }
  }

  /// Dica para quando o servidor não responde.
  String unreachableHint() {
    final host = Uri.tryParse(settings.backendUrl)?.host ?? '';
    if (Platform.isAndroid && host == '10.0.2.2') {
      return '10.0.2.2 só funciona no emulador. No celular, coloque em Configurações '
          'o IP do computador na rede (ex.: http://192.168.0.10:5080).';
    }
    if ((Platform.isAndroid || Platform.isIOS) && (host == 'localhost' || host == '127.0.0.1')) {
      return 'No celular, "localhost" é o próprio celular. Use o IP do computador na rede.';
    }
    if (isRemote) {
      return 'O servidor grátis dorme quando fica sem uso e pode levar um minuto para acordar. '
          'Tente de novo daqui a pouco e confira o endereço e a chave em Configurações.';
    }
    return 'Confira se o backend está rodando e aceitando conexões da rede '
        '(dotnet run --launch-profile lan) e se o endereço em Configurações está certo.';
  }

  /// Servidor na internet (https), como o Render grátis, que dorme sem uso e
  /// leva cerca de um minuto para acordar no primeiro pedido.
  bool get isRemote => Uri.tryParse(settings.backendUrl)?.scheme == 'https';

  static const remoteTimeout = Duration(seconds: 90);

  Future<http.Response> _send(Future<http.Response> Function() call, {Duration? timeout}) async {
    timeout ??= isRemote ? remoteTimeout : const Duration(seconds: 20);
    final http.Response response;
    try {
      response = await call().timeout(timeout);
    } on SocketException {
      throw BackendException('Não foi possível conectar ao servidor em ${settings.backendUrl}.', unreachable: true);
    } on http.ClientException {
      throw BackendException('Não foi possível conectar ao servidor em ${settings.backendUrl}.', unreachable: true);
    } on TimeoutException {
      throw BackendException('O servidor em ${settings.backendUrl} não respondeu a tempo.', unreachable: true);
    } on Exception catch (e) {
      throw BackendException('Erro de comunicação com o servidor: $e');
    }
    if (response.statusCode == 401) {
      final message = _problemMessage(response);
      final title = _problemTitle(response);
      if (title == 'Sessão expirada') {
        onSessionExpired?.call();
        throw BackendException(message ?? 'Entre de novo na sua conta.', statusCode: 401, sessionExpired: true);
      }
      throw BackendException(message ?? 'O servidor pediu uma chave de acesso. Confira em Configurações.', statusCode: 401);
    }
    if (response.statusCode >= 400) {
      throw BackendException(_problemMessage(response) ?? 'O servidor respondeu com erro ${response.statusCode}.',
          statusCode: response.statusCode);
    }
    return response;
  }

  static String? _problemTitle(http.Response response) {
    try {
      final json = jsonDecode(utf8.decode(response.bodyBytes));
      if (json is Map) return json['title'] as String?;
    } catch (_) {}
    return null;
  }

  static String? _problemMessage(http.Response response) {
    try {
      final json = jsonDecode(utf8.decode(response.bodyBytes));
      if (json is Map) return (json['detail'] ?? json['title']) as String?;
    } catch (_) {}
    return null;
  }
}

