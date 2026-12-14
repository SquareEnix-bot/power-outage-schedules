import 'package:flutter/services.dart';

import '../models/outage_row.dart';

enum PowerTrayStatus { unknown, powerOn, outage }

class StatusBarBridge {
  StatusBarBridge();

  static const _channel = MethodChannel(
    'ua.energy.volyn.lutsk_outages/status_bar',
  );

  Future<void> setPowerStatus(PowerTrayStatus status) async {
    final raw = switch (status) {
      PowerTrayStatus.powerOn => 'powerOn',
      PowerTrayStatus.outage => 'outage',
      PowerTrayStatus.unknown => 'unknown',
    };
    try {
      await _channel.invokeMethod<void>('setPowerStatus', raw);
    } on MissingPluginException {
      // Non-macOS / tests.
    } on PlatformException {
      // Ignore transient native failures in MVP.
    }
  }

  Future<void> quit() async {
    try {
      await _channel.invokeMethod<void>('quit');
    } on MissingPluginException {
      // ignore
    }
  }

  static PowerTrayStatus statusFor(OutageRow? row, {DateTime? now}) {
    if (row == null) return PowerTrayStatus.unknown;
    final n = now ?? DateTime.now();
    final minutes = n.hour * 60 + n.minute;
    for (final raw in row.intervals) {
      final i = TimeInterval.tryParse(raw);
      if (i == null) continue;
      if (minutes >= i.startMinutes && minutes < i.endMinutes) {
        return PowerTrayStatus.outage;
      }
    }
    return PowerTrayStatus.powerOn;
  }
}
