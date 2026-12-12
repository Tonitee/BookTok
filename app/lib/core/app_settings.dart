import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Tema de leitura do EPUB.
enum ReaderTheme { light, sepia, dark }

/// Preferências do usuário, salvas no aparelho.
class AppSettings extends ChangeNotifier {
  AppSettings._(this._prefs);

  static Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    // Versões antigas guardavam uma chave de acesso digitada à mão; o servidor não usa mais.
    if (prefs.containsKey(_kLegacyBackendApiKey)) await prefs.remove(_kLegacyBackendApiKey);
    return AppSettings._(prefs);
  }

  final SharedPreferences _prefs;

  static const _kBackendUrl = 'backendUrl';
  static const _kLegacyBackendApiKey = 'backendApiKey';
  static const _kFontScale = 'reader.fontScale';
  static const _kReaderTheme = 'reader.theme';
  static const _kComicRtl = 'comic.rightToLeft';
  static const _kGuidedBalloons = 'comic.guidedBalloons';
  static const _kGuidedStyle = 'comic.guidedStyle';
  static const _kGuidedSpots = 'comic.guidedSpots.';
  static const _kDailyGoal = 'profile.dailyGoalMinutes';
  static const _kDailyPages = 'profile.dailyGoalPages';
  static const _kReminders = 'profile.reminders';
  static const _kReminderMinutes = 'profile.reminderMinutes';
  static const _kReminderSkip = 'profile.reminderSkipIfGoalMet';
  static const _kSeenAchievements = 'profile.seenAchievements';
  static const _kProfileName = 'profile.name';

  /// Endereço do servidor de produção, definido no build:
  /// `flutter build apk --dart-define=BACKEND_URL=https://api.seudominio.com`.
  static const productionBackendUrl = String.fromEnvironment('BACKEND_URL');

  /// Endereço padrão do backend: o de produção, se o build tiver um; senão o de
  /// desenvolvimento. No emulador Android, `10.0.2.2` aponta para o computador.
  static String get defaultBackendUrl => productionBackendUrl.isNotEmpty
      ? productionBackendUrl
      : !kIsWeb && Platform.isAndroid
          ? 'http://10.0.2.2:5080'
          : 'http://localhost:5080';

  /// No APK de release o endereço é sempre o do build (não há tela para trocar).
  /// Em debug dá para apontar para outro servidor em Configurações > Servidor.
  String get backendUrl =>
      (canEditBackendUrl ? _prefs.getString(_kBackendUrl) : null) ?? defaultBackendUrl;

  /// Só builds de desenvolvimento mostram e usam o endereço digitado à mão.
  static const canEditBackendUrl = !kReleaseMode;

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

  /// Estilo da leitura guiada: 'popup' (texto ampliado por cima da página),
  /// 'balloons' (quadros e textos) ou 'panels' (só quadros).
  /// Último texto (ou quadro) visto em cada página de um quadrinho na leitura
  /// guiada: número da página -> posição (1 = primeiro alvo). Fica guardado
  /// mesmo saindo da leitura guiada ou fechando o quadrinho.
  Map<int, int> guidedSpots(String itemId) {
    final raw = _prefs.getString('$_kGuidedSpots$itemId');
    if (raw == null) return {};
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return {for (final e in map.entries) int.parse(e.key): (e.value as num).toInt()};
    } catch (_) {
      return {};
    }
  }

  /// Guarda (ou, com [step] null, esquece) o último alvo visto na página [page].
  /// Não avisa os ouvintes: é estado do leitor, não uma preferência da tela.
  Future<void> setGuidedSpot(String itemId, int page, int? step) async {
    final spots = guidedSpots(itemId);
    if (step == null) {
      if (spots.remove(page) == null) return;
    } else {
      if (spots[page] == step) return;
      spots[page] = step;
    }
    final key = '$_kGuidedSpots$itemId';
    if (spots.isEmpty) {
      await _prefs.remove(key);
    } else {
      await _prefs.setString(key, jsonEncode({for (final e in spots.entries) '${e.key}': e.value}));
    }
  }

  String get guidedStyle {
    final style = _prefs.getString(_kGuidedStyle);
    if (style != null) return style;
    // Quem desligou os balões na versão antiga continua só com quadros.
    return _prefs.getBool(_kGuidedBalloons) == false ? 'panels' : 'popup';
  }

  Future<void> setGuidedStyle(String value) async {
    await _prefs.setString(_kGuidedStyle, value);
    notifyListeners();
  }

  /// Meta diária de leitura, em minutos (0 = sem meta).
  int get dailyGoalMinutes => _prefs.getInt(_kDailyGoal) ?? 20;

  Future<void> setDailyGoalMinutes(int value) async {
    await _prefs.setInt(_kDailyGoal, value.clamp(0, 600));
    notifyListeners();
  }

  /// Nome mostrado no cartão do Perfil (vazio = ainda não escolhido).
  String get profileName => _prefs.getString(_kProfileName) ?? '';

  Future<void> setProfileName(String value) async {
    await _prefs.setString(_kProfileName, value.trim());
    notifyListeners();
  }

  /// Meta diária de páginas (0 = sem meta de páginas).
  int get dailyGoalPages => _prefs.getInt(_kDailyPages) ?? 20;

  Future<void> setDailyGoalPages(int value) async {
    await _prefs.setInt(_kDailyPages, value.clamp(0, 1000));
    notifyListeners();
  }

  /// Lembrete diário de leitura ligado.
  bool get remindersEnabled => _prefs.getBool(_kReminders) ?? false;

  Future<void> setRemindersEnabled(bool value) async {
    await _prefs.setBool(_kReminders, value);
    notifyListeners();
  }

  /// Horário do lembrete, em minutos desde a meia-noite (padrão 20:00).
  int get reminderMinutes => _prefs.getInt(_kReminderMinutes) ?? 20 * 60;

  Future<void> setReminderMinutes(int value) async {
    await _prefs.setInt(_kReminderMinutes, value.clamp(0, 24 * 60 - 1));
    notifyListeners();
  }

  /// Não lembrar no dia em que a meta já foi cumprida.
  bool get reminderSkipIfGoalMet => _prefs.getBool(_kReminderSkip) ?? true;

  Future<void> setReminderSkipIfGoalMet(bool value) async {
    await _prefs.setBool(_kReminderSkip, value);
    notifyListeners();
  }

  /// Conquistas já anunciadas ao usuário.
  Set<String> get seenAchievements => (_prefs.getStringList(_kSeenAchievements) ?? const []).toSet();

  Future<void> setSeenAchievements(Set<String> ids) async {
    await _prefs.setStringList(_kSeenAchievements, ids.toList()..sort());
  }
}
