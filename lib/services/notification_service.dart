import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../models/outage_row.dart';

/// Local macOS notifications: schedule updates + ~15 min before outage.
class NotificationService {
  NotificationService();

  static const _updateId = 1001;
  static const _reminderBaseId = 2000;
  static const lead = Duration(minutes: 15);

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  bool? _permissionGranted;

  Future<void> init() async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    try {
      tz.setLocalLocation(tz.getLocation('Europe/Kyiv'));
    } catch (_) {
      tz.setLocalLocation(tz.UTC);
    }

    const darwin = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
      defaultPresentAlert: true,
      defaultPresentBanner: true,
      defaultPresentSound: true,
      defaultPresentList: true,
    );
    const settings = InitializationSettings(macOS: darwin, iOS: darwin);

    await _plugin.initialize(settings: settings);
    _ready = true;
  }

  /// Request alert/sound once; safe to call repeatedly.
  Future<bool> ensurePermissions() async {
    await init();
    if (!Platform.isMacOS && !Platform.isIOS) return false;
    if (_permissionGranted == true) return true;

    final mac = _plugin.resolvePlatformSpecificImplementation<
        MacOSFlutterLocalNotificationsPlugin>();
    if (mac != null) {
      _permissionGranted = await mac.requestPermissions(
            alert: true,
            badge: false,
            sound: true,
          ) ??
          false;
      return _permissionGranted!;
    }

    final ios = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    if (ios != null) {
      _permissionGranted = await ios.requestPermissions(
            alert: true,
            badge: false,
            sound: true,
          ) ??
          false;
      return _permissionGranted!;
    }
    return false;
  }

  Future<void> notifyScheduleUpdated({
    required String day,
    String? street,
    String? house,
    String? queue,
    List<String> intervals = const [],
  }) async {
    if (!await ensurePermissions()) return;
    const details = NotificationDetails(
      macOS: DarwinNotificationDetails(
        presentAlert: true,
        presentBanner: true,
        presentSound: true,
        presentList: true,
      ),
    );
    final address = [
      if (street != null && street.isNotEmpty) street,
      if (house != null && house.isNotEmpty) 'буд. $house',
    ].join(', ');
    final intervalText =
        intervals.isEmpty ? 'без вікон' : intervals.join(', ');
    final queueText = (queue == null || queue.isEmpty) ? '—' : queue;
    await _plugin.show(
      id: _updateId,
      title: 'Графік оновився · $day',
      body: address.isEmpty
          ? 'Нові дані Волиньобленерго'
          : '$address · черга $queueText · $intervalText',
      notificationDetails: details,
    );
  }

  /// Cancel prior reminders and schedule ~15 min before each upcoming outage.
  Future<void> rescheduleOutageReminders(OutageRow? row) async {
    await init();
    await _cancelReminders();
    if (row == null) return;
    if (!await ensurePermissions()) return;

    final now = tz.TZDateTime.now(tz.local);
    var slot = 0;
    for (final raw in row.intervals) {
      final interval = TimeInterval.tryParse(raw);
      if (interval == null) continue;
      final start = _atMinutes(now, interval.startMinutes);
      final fireAt = start.subtract(lead);
      if (!fireAt.isAfter(now)) continue;

      const details = NotificationDetails(
        macOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBanner: true,
          presentSound: true,
          presentList: true,
        ),
      );
      final endLabel = _fmt(interval.endMinutes);
      final startLabel = _fmt(interval.startMinutes);
      await _plugin.zonedSchedule(
        id: _reminderBaseId + slot,
        title: 'Відключення за 15 хв',
        body: '${row.street}: $startLabel–$endLabel (черга ${row.queue})',
        scheduledDate: fireAt,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );
      slot += 1;
      if (slot >= 20) break;
    }
  }

  Future<void> _cancelReminders() async {
    for (var i = 0; i < 20; i++) {
      await _plugin.cancel(id: _reminderBaseId + i);
    }
  }

  tz.TZDateTime _atMinutes(tz.TZDateTime dayAnchor, int minutes) {
    final h = minutes ~/ 60;
    final m = minutes % 60;
    return tz.TZDateTime(
      tz.local,
      dayAnchor.year,
      dayAnchor.month,
      dayAnchor.day,
      h.clamp(0, 23),
      m.clamp(0, 59),
    );
  }

  static String _fmt(int minutes) {
    final h = (minutes ~/ 60).clamp(0, 24);
    final m = minutes % 60;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
  }
}
