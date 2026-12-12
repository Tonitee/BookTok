import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/app_settings.dart';
import '../../core/backend_client.dart';
import '../account/account_controller.dart';
import 'data/social_api.dart';

/// Leva para o servidor o que aparece no perfil público: nome, metas diárias,
/// fuso (para saber onde começa o "hoje") e a foto. Só envia o que mudou.
class SocialProfileSync {
  SocialProfileSync({
    required this.account,
    required this.settings,
    required this.api,
    required this.prefs,
    required this.avatarFile,
    Listenable? avatarChanges,
    this.debounce = const Duration(seconds: 2),
  }) {
    account.addListener(schedule);
    settings.addListener(schedule);
    avatarChanges?.addListener(schedule);
    _avatarChanges = avatarChanges;
    schedule();
  }

  static const _kProfile = 'social.profileMark';
  static const _kAvatar = 'social.avatarMark';

  /// Tamanho da foto enviada (quadrada).
  static const avatarSize = 320;

  final AccountController account;
  final AppSettings settings;
  final SocialApi api;
  final SharedPreferences prefs;

  /// Onde o Perfil guarda a foto (pode não existir).
  final File Function() avatarFile;
  final Duration debounce;
  Listenable? _avatarChanges;
  Timer? _timer;
  bool _running = false;

  void schedule() {
    if (!account.signedIn) return;
    _timer?.cancel();
    _timer = Timer(debounce, () => unawaited(syncNow()));
  }

  @visibleForTesting
  Map<String, Object?> profilePayload() {
    final name = settings.profileName.trim();
    return {
      if (name.isNotEmpty) 'name': name,
      'goalMinutes': settings.dailyGoalMinutes,
      'goalPages': settings.dailyGoalPages,
      'utcOffsetMinutes': DateTime.now().timeZoneOffset.inMinutes,
    };
  }

  Future<void> syncNow() async {
    final user = account.user;
    if (!account.signedIn || user == null || _running) return;
    _running = true;
    try {
      final payload = profilePayload();
      final mark = '${user.id}|${jsonEncode(payload)}';
      if (prefs.getString(_kProfile) != mark) {
        await api.updateProfile(
          name: payload['name'] as String?,
          goalMinutes: payload['goalMinutes'] as int,
          goalPages: payload['goalPages'] as int,
          utcOffsetMinutes: payload['utcOffsetMinutes'] as int,
        );
        await prefs.setString(_kProfile, mark);
      }

      final file = avatarFile();
      final exists = file.existsSync();
      final avatarMark = exists ? '${user.id}|${file.lengthSync()}|${file.lastModifiedSync().millisecondsSinceEpoch}' : '${user.id}|none';
      final previous = prefs.getString(_kAvatar);
      if (previous != avatarMark) {
        if (exists) {
          final jpeg = await compute(shrinkAvatar, await file.readAsBytes());
          if (jpeg != null) await api.uploadAvatar(jpeg);
        } else if (previous != null && previous.startsWith('${user.id}|')) {
          // Só apaga no servidor se esta conta já tinha mandado uma foto daqui.
          await api.deleteAvatar();
        }
        await prefs.setString(_kAvatar, avatarMark);
      }
    } on BackendException {
      // Servidor dormindo ou sem rede: tenta de novo na próxima mudança/abertura.
    } finally {
      _running = false;
    }
  }

  void dispose() {
    _timer?.cancel();
    account.removeListener(schedule);
    settings.removeListener(schedule);
    _avatarChanges?.removeListener(schedule);
    _avatarChanges = null;
  }
}

/// Recorta o centro em quadrado, reduz para [SocialProfileSync.avatarSize] e
/// devolve em JPEG. Null se a imagem não abre.
Uint8List? shrinkAvatar(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  final image = img.bakeOrientation(decoded);
  final side = image.width < image.height ? image.width : image.height;
  final square = img.copyCrop(image, x: (image.width - side) ~/ 2, y: (image.height - side) ~/ 2, width: side, height: side);
  final size = side < SocialProfileSync.avatarSize ? side : SocialProfileSync.avatarSize;
  return img.encodeJpg(img.copyResize(square, width: size, height: size, interpolation: img.Interpolation.average), quality: 85);
}
