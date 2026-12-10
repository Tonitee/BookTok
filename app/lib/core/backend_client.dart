import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'app_settings.dart';

class BackendException implements Exception {
  const BackendException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Cliente HTTP da API BookTok. O endereço vem das configurações.
class BackendClient {
  BackendClient(this.settings, {http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final AppSettings settings;
  final http.Client _http;

  Uri uri(String path, [Map<String, String>? query]) =>
      Uri.parse('${settings.backendUrl}$path').replace(queryParameters: query);

  Future<Map<String, Object?>> getJson(String path, [Map<String, String>? query]) async {
    final response = await _send(() => _http.get(uri(path, query), headers: {'Accept': 'application/json'}));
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
    final request = http.MultipartRequest('POST', uri(path))
      ..fields.addAll(fields)
      ..files.add(await http.MultipartFile.fromPath(field, file.path, filename: fileName ?? p.basename(file.path)));
    final response = await _send(() async => http.Response.fromStream(await _http.send(request)),
        timeout: const Duration(minutes: 5));
    return response.bodyBytes;
  }

  Future<http.Response> _send(Future<http.Response> Function() call,
      {Duration timeout = const Duration(seconds: 20)}) async {
    final http.Response response;
    try {
      response = await call().timeout(timeout);
    } on SocketException {
      throw BackendException('Não foi possível conectar ao servidor em ${settings.backendUrl}.');
    } on http.ClientException {
      throw BackendException('Não foi possível conectar ao servidor em ${settings.backendUrl}.');
    } on Exception catch (e) {
      throw BackendException('Erro de comunicação com o servidor: $e');
    }
    if (response.statusCode >= 400) {
      throw BackendException(_problemMessage(response) ?? 'O servidor respondeu com erro ${response.statusCode}.');
    }
    return response;
  }

  static String? _problemMessage(http.Response response) {
    try {
      final json = jsonDecode(utf8.decode(response.bodyBytes));
      if (json is Map) return (json['detail'] ?? json['title']) as String?;
    } catch (_) {}
    return null;
  }
}
