import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Tema de leitura do EPUB.
enum ReaderTheme { light, sepia, dark }

/// Preferências do usuário, salvas no aparelho.
class AppSettings extends ChangeNotifier {
  AppSettings._(this._prefs);

  static Future<AppSettings> load() async =>
      AppSettings._(await SharedPreferences.getInstance());

  final SharedPreferences _prefs;

  static const _kBackendUrl = 'backendUrl';
  static const _kFontScale = 'reader.fontScale';
  static const _kReaderTheme = 'reader.theme';
  static const _kComicRtl = 'comic.rightToLeft';
  static const _kGuided = 'comic.guided';
  static const _kGuidedBalloons = 'comic.guidedBalloons';

  /// Endereço padrão do backend em desenvolvimento. No emulador Android,
  /// `10.0.2.2` aponta para o computador.
  static String get defaultBackendUrl =>
      !kIsWeb && Platform.isAndroid ? 'http://10.0.2.2:5080' : 'http://localhost:5080';

  String get backendUrl => _prefs.getString(_kBackendUrl) ?? defaultBackendUrl;

  Future<void> setBackendUrl(String value) async {
    final cleaned = value.trim().replaceAll(RegExp(r'/+$'), '');
    if (cleaned.isEmpty) {
      await _prefs.remove(_kBackendUrl);
    } else {
      await _prefs.setString(_kBackendUrl, cleaned);
    }
    notifyListeners();
  }

  double get fontScale => _prefs.getDouble(_kFontScale) ?? 1.0;

  Future<void> setFontScale(double value) async {
    await _prefs.setDouble(_kFontScale, value.clamp(0.7, 2.0));
    notifyListeners();
  }

  ReaderTheme get readerTheme =>
      ReaderTheme.values.asNameMap()[_prefs.getString(_kReaderTheme)] ?? ReaderTheme.light;

  Future<void> setReaderTheme(ReaderTheme value) async {
    await _prefs.setString(_kReaderTheme, value.name);
    notifyListeners();
  }

  /// Leitura da direita para a esquerda (mangá).
  bool get comicRightToLeft => _prefs.getBool(_kComicRtl) ?? false;

  Future<void> setComicRightToLeft(bool value) async {
    await _prefs.setBool(_kComicRtl, value);
    notifyListeners();
  }

  /// Leitura guiada: aproxima quadro a quadro.
  bool get comicGuided => _prefs.getBool(_kGuided) ?? false;

  Future<void> setComicGuided(bool value) async {
    await _prefs.setBool(_kGuided, value);
    notifyListeners();
  }

  /// Na leitura guiada, também aproxima nos balões pequenos.
  bool get guidedBalloons => _prefs.getBool(_kGuidedBalloons) ?? true;

  Future<void> setGuidedBalloons(bool value) async {
    await _prefs.setBool(_kGuidedBalloons, value);
    notifyListeners();
  }
}
