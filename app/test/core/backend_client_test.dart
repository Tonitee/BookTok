import 'dart:async';
import 'dart:io';

import 'package:booktok/core/app_settings.dart';
import 'package:booktok/core/backend_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AppSettings settings;
  late File file;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    settings = await AppSettings.load();
    final dir = Directory.systemTemp.createTempSync('booktok_bc_');
    addTearDown(() => dir.deleteSync(recursive: true));
    file = File('${dir.path}/livro.pdf')..writeAsBytesSync([1, 2, 3]);
  });

  test('conversão falha rápido e com dica quando o servidor não responde', () async {
    var posts = 0;
    final client = BackendClient(settings, httpClient: MockClient((request) async {
      if (request.method == 'POST') posts++;
      throw http.ClientException('Connection refused');
    }));

    await expectLater(
      client.convertFile('/api/conversions/pdf-to-epub', file),
      throwsA(isA<BackendException>()
          .having((e) => e.unreachable, 'unreachable', isTrue)
          .having((e) => e.message, 'message', contains('Configurações'))),
    );
    expect(posts, 0, reason: 'não deve enviar o arquivo se o servidor não responde');
  });

  test('servidor que não responde estoura o tempo do teste de conexão', () async {
    final client = BackendClient(settings,
        httpClient: MockClient((request) => Completer<http.Response>().future));
    await expectLater(
      client.ensureReachable(timeout: const Duration(milliseconds: 50)),
      throwsA(isA<BackendException>()
          .having((e) => e.message, 'message', contains('não respondeu a tempo'))),
    );
  });

  test('com o servidor no ar, envia o arquivo e devolve a resposta', () async {
    final client = BackendClient(settings, httpClient: MockClient((request) async {
      if (request.url.path == '/health') return http.Response('Healthy', 200);
      return http.Response.bytes([9, 9], 200);
    }));
    expect(await client.convertFile('/api/conversions/pdf-to-epub', file), [9, 9]);
  });
}
