import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Agenda o lembrete diário de leitura. Separado em interface para os testes
/// e para plataformas sem notificações agendadas (desktop).
abstract class ReadingReminders {
  /// Se a plataforma consegue agendar lembretes.
  bool get supported;

  /// Pede permissão para notificar. Devolve se foi concedida.
  Future<bool> requestPermission();

  /// Agenda um lembrete diário em [hour]:[minute]. Se [skipToday], o primeiro
  /// é só amanhã.
  Future<void> scheduleDaily({required int hour, required int minute, required bool skipToday, required String body});

  Future<void> cancel();

  /// Mostra uma notificação agora, para testar.
  Future<void> showNow(String body);
}

/// Implementação que não faz nada (testes e plataformas sem suporte).
class NoopReadingReminders implements ReadingReminders {
  const NoopReadingReminders();

  @override
  bool get supported => false;
  @override
  Future<bool> requestPermission() async => false;
  @override
  Future<void> scheduleDaily({
    required int hour,
    required int minute,
    required bool skipToday,
    required String body,
  }) async {}
  @override
  Future<void> cancel() async {}
  @override
  Future<void> showNow(String body) async {}
}

/// Notificações locais (Android e iOS) via flutter_local_notifications.
class LocalReadingReminders implements ReadingReminders {
  LocalReadingReminders._(this._plugin);

  static const _dailyId = 1;
  static const _testId = 2;
  static const _title = 'Hora de ler 📚';
  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'reading_reminders',
      'Lembretes de leitura',
      channelDescription: 'Lembrete diário para cumprir a meta de leitura',
    ),
    iOS: DarwinNotificationDetails(),
  );

  final FlutterLocalNotificationsPlugin _plugin;

  /// Inicializa as notificações. Em plataformas sem suporte devolve
  /// [NoopReadingReminders].
  static Future<ReadingReminders> create() async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return const NoopReadingReminders();
    try {
      tz_data.initializeTimeZones();
      final local = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(local.identifier));
    } catch (e) {
      // Fuso desconhecido: fica em UTC; o horário pode sair deslocado, mas o
      // app continua funcionando.
      debugPrint('Fuso horário não identificado: $e');
    }
    final plugin = FlutterLocalNotificationsPlugin();
    await plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    return LocalReadingReminders._(plugin);
  }

  @override
  bool get supported => true;

  @override
  Future<bool> requestPermission() async {
    if (Platform.isAndroid) {
      return await _plugin
              .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
              ?.requestNotificationsPermission() ??
          false;
    }
    return await _plugin
            .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
            ?.requestPermissions(alert: true, sound: true) ??
        false;
  }

  @override
  Future<void> scheduleDaily({
    required int hour,
    required int minute,
    required bool skipToday,
    required String body,
  }) async {
    final now = tz.TZDateTime.now(tz.local);
    var first = tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
    if (skipToday || !first.isAfter(now)) {
      first = tz.TZDateTime(tz.local, now.year, now.month, now.day + 1, hour, minute);
    }
    await _plugin.cancel(id: _dailyId);
    await _plugin.zonedSchedule(
      id: _dailyId,
      title: _title,
      body: body,
      scheduledDate: first,
      notificationDetails: _details,
      // Inexato: não exige a permissão de alarmes exatos do Android 14+.
      // Pode atrasar alguns minutos.
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time,
    );
  }

  @override
  Future<void> cancel() => _plugin.cancel(id: _dailyId);

  @override
  Future<void> showNow(String body) =>
      _plugin.show(id: _testId, title: _title, body: body, notificationDetails: _details);
}
