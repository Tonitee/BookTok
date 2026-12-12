import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

/// Um dos ícones do Lido. O primeiro (A) é o da loja; os outros são opções internas.
class AppIconOption {
  const AppIconOption(this.key, this.name);

  final String key;
  final String name;

  String get preview => 'assets/app_icons/$key.png';
}

/// Troca o ícone do app na tela inicial (Android: activity-alias; iOS: ícones alternativos).
class AppIconService {
  AppIconService._();

  static const options = [
    AppIconOption('a', 'Balão'),
    AppIconOption('b', 'Balão roxo'),
    AppIconOption('c', 'Página'),
    AppIconOption('d', 'Noturno'),
  ];

  static const _channel = MethodChannel('lido/app_icon');

  /// Só no celular: no desktop e na web o ícone não muda.
  static bool get supported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  static Future<String> current() async {
    if (!supported) return 'a';
    try {
      return await _channel.invokeMethod<String>('get') ?? 'a';
    } on MissingPluginException {
      return 'a';
    }
  }

  static Future<void> set(String key) async {
    if (!supported) return;
    await _channel.invokeMethod<void>('set', key);
  }
}
