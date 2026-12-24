import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized || kIsWeb) return;
    tz.initializeTimeZones();

    const androidSettings =
        AndroidInitializationSettings('ic_stat_edit_attributes');
    const darwinSettings = DarwinInitializationSettings();
    const settings = InitializationSettings(
      android: androidSettings,
      iOS: darwinSettings,
      macOS: darwinSettings,
    );

    await _plugin.initialize(settings);

    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.requestNotificationsPermission();

    _initialized = true;
  }

  int _idFromNoteId(String noteId) {
    return noteId.hashCode & 0x7FFFFFFF;
  }

  Future<void> scheduleNoteReminder({
    required String noteId,
    required String title,
    required String body,
    required DateTime scheduledTime,
  }) async {
    if (kIsWeb) return;
    if (!_initialized) await init();

    final now = DateTime.now();
    if (!scheduledTime.isAfter(now)) return;

    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.requestNotificationsPermission();
    final canExact =
        await androidPlugin?.canScheduleExactNotifications() ?? false;
    if (!canExact) {
      await androidPlugin?.requestExactAlarmsPermission();
    }
    final useExact =
        await androidPlugin?.canScheduleExactNotifications() ?? false;

    final notifId = _idFromNoteId(noteId);
    final delay = scheduledTime.difference(now);
    final tzDate = tz.TZDateTime.now(tz.local).add(delay);

    const androidDetails = AndroidNotificationDetails(
      'note_reminders',
      'Note Reminders',
      channelDescription: 'Reminders for your saved notes',
      importance: Importance.max,
      priority: Priority.high,
      icon: 'ic_stat_edit_attributes',
    );
    const details = NotificationDetails(
      android: androidDetails,
      iOS: DarwinNotificationDetails(),
    );

    await _plugin.zonedSchedule(
      notifId,
      title.isEmpty ? 'Note Reminder' : title,
      body.isEmpty ? 'Tap to view your note' : body,
      tzDate,
      details,
      androidScheduleMode: useExact
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  Future<void> cancelNoteReminder(String noteId) async {
    if (kIsWeb) return;
    if (!_initialized) await init();
    await _plugin.cancel(_idFromNoteId(noteId));
  }
}
