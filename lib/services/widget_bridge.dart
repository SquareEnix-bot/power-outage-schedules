import 'dart:io' show Platform;

import 'package:flutter/services.dart';

import '../models/outage_row.dart';
import 'status_bar_bridge.dart';

/// Pushes a compact schedule snapshot to the iOS Today View / Home Screen widget.
class WidgetBridge {
  WidgetBridge();

  static const _channel = MethodChannel(
    'ua.energy.volyn.lutsk_outages/widget',
  );

  Future<void> updateFromSchedule({
    required OutageRow? match,
    OutageRow? tomorrow,
    String? street,
    String? house,
  }) async {
    if (!Platform.isIOS) return;

    final status = StatusBarBridge.statusFor(match);
    final countdown = StatusBarBridge.countdownFor(
      match,
      tomorrow: tomorrow,
    );
    final raw = switch (status) {
      PowerTrayStatus.outage => 'outage',
      PowerTrayStatus.powerOn => 'powerOn',
      PowerTrayStatus.unknown => 'unknown',
    };

    try {
      await _channel.invokeMethod<void>('updateSnapshot', {
        'street': street ?? match?.street ?? '',
        'house': house ?? '',
        'queue': match?.queue ?? '',
        'status': raw,
        'countdownLine': countdown?.line ?? '',
        'inOutage': countdown?.inOutage ?? false,
        'intervals': match?.intervals ?? const <String>[],
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      });
    } on MissingPluginException {
      // Non-iOS / tests / widget target not linked yet.
    } on PlatformException {
      // Ignore transient native failures in MVP.
    }
  }
}
