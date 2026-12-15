import 'package:flutter/services.dart';

import '../models/outage_row.dart';

enum PowerTrayStatus { unknown, powerOn, outage }

class StatusBarBridge {
  StatusBarBridge() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'popoverDidShow') {
        onPopoverDidShow?.call();
      }
    });
  }

  static const _channel = MethodChannel(
    'ua.energy.volyn.lutsk_outages/status_bar',
  );

  /// Native left-click opened the menu-bar popover — remasure/hug content.
  VoidCallback? onPopoverDidShow;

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

  /// Resize the macOS NSPopover to match Flutter content height.
  Future<void> setPopoverContentSize({
    required double width,
    required double height,
  }) async {
    try {
      await _channel.invokeMethod<void>('setPopoverContentSize', {
        'width': width,
        'height': height,
      });
    } on MissingPluginException {
      // Non-macOS / tests.
    } on PlatformException {
      // Ignore transient native failures.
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

  /// Minutes until next outage, or until restore if already in an outage window.
  static PowerCountdown? countdownFor(
    OutageRow? today, {
    OutageRow? tomorrow,
    DateTime? now,
  }) {
    if (today == null) return null;
    final n = now ?? DateTime.now();
    final minutes = n.hour * 60 + n.minute;

    for (final raw in today.intervals) {
      final i = TimeInterval.tryParse(raw);
      if (i == null) continue;
      if (minutes >= i.startMinutes && minutes < i.endMinutes) {
        final left = i.endMinutes - minutes;
        return PowerCountdown(
          inOutage: true,
          minutesLeft: left,
          untilLabel: _clock(i.endMinutes),
        );
      }
    }

    for (final raw in today.intervals) {
      final i = TimeInterval.tryParse(raw);
      if (i == null) continue;
      if (i.startMinutes > minutes) {
        return PowerCountdown(
          inOutage: false,
          minutesLeft: i.startMinutes - minutes,
          untilLabel: _clock(i.startMinutes),
        );
      }
    }

    if (tomorrow != null) {
      final intervals = tomorrow.intervals
          .map(TimeInterval.tryParse)
          .whereType<TimeInterval>()
          .toList()
        ..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));
      if (intervals.isNotEmpty) {
        final i = intervals.first;
        final left = (24 * 60 - minutes) + i.startMinutes;
        return PowerCountdown(
          inOutage: false,
          minutesLeft: left,
          untilLabel: _clock(i.startMinutes),
        );
      }
    }
    return null;
  }

  static String _clock(int minutes) {
    final h = (minutes ~/ 60).clamp(0, 24);
    final m = minutes % 60;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
  }
}

class PowerCountdown {
  const PowerCountdown({
    required this.inOutage,
    required this.minutesLeft,
    required this.untilLabel,
  });

  final bool inOutage;
  final int minutesLeft;
  final String untilLabel;

  /// Compact Ukrainian duration: "55 хв", "12 год", or "12 год 55 хв".
  static String formatDuration(int totalMinutes) {
    final m = totalMinutes < 0 ? 0 : totalMinutes;
    final hours = m ~/ 60;
    final minutes = m % 60;
    if (hours == 0) return '$minutes хв';
    if (minutes == 0) return '$hours год';
    return '$hours год $minutes хв';
  }

  String get line {
    if (inOutage) {
      return 'До світла: ${formatDuration(minutesLeft)}';
    }
    return 'До відключення: ${formatDuration(minutesLeft)}';
  }
}
