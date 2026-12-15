import 'package:flutter_test/flutter_test.dart';
import 'package:lutsk_outages/models/outage_row.dart';
import 'package:lutsk_outages/services/status_bar_bridge.dart';

void main() {
  test('statusFor detects outage window', () {
    const row = OutageRow(
      district: 'Луцький',
      city: 'Луцьк',
      street: 'Бібліотечна',
      houses: ['1'],
      queue: '3.2',
      date: '2026-12-14',
      intervals: ['11:30-15:00'],
    );
    expect(
      StatusBarBridge.statusFor(
        row,
        now: DateTime(2026, 12, 14, 12, 0),
      ),
      PowerTrayStatus.outage,
    );
    expect(
      StatusBarBridge.statusFor(
        row,
        now: DateTime(2026, 12, 14, 10, 0),
      ),
      PowerTrayStatus.powerOn,
    );
    expect(
      StatusBarBridge.statusFor(null),
      PowerTrayStatus.unknown,
    );
  });

  test('countdownFor next outage and restore', () {
    const today = OutageRow(
      district: 'Луцький',
      city: 'Луцьк',
      street: 'Бібліотечна',
      houses: ['1'],
      queue: '3.2',
      date: '2026-12-14',
      intervals: ['11:30-15:00', '18:30-20:00'],
    );
    const tomorrow = OutageRow(
      district: 'Луцький',
      city: 'Луцьк',
      street: 'Бібліотечна',
      houses: ['1'],
      queue: '3.2',
      date: '2026-12-15',
      intervals: ['09:00-11:00'],
    );

    final before = StatusBarBridge.countdownFor(
      today,
      now: DateTime(2026, 12, 14, 10, 0),
    );
    expect(before?.inOutage, false);
    expect(before?.minutesLeft, 90);
    expect(before?.line, 'До відключення: 1 год 30 хв');

    final during = StatusBarBridge.countdownFor(
      today,
      now: DateTime(2026, 12, 14, 12, 0),
    );
    expect(during?.inOutage, true);
    expect(during?.minutesLeft, 180);
    expect(during?.line, 'До світла: 3 год');

    final evening = StatusBarBridge.countdownFor(
      today,
      tomorrow: tomorrow,
      now: DateTime(2026, 12, 14, 21, 0),
    );
    expect(evening?.inOutage, false);
    expect(evening?.minutesLeft, 12 * 60); // to 09:00 tomorrow
    expect(evening?.untilLabel, '09:00');
    expect(evening?.line, 'До відключення: 12 год');

    // After today's last window with no tomorrow → no countdown.
    expect(
      StatusBarBridge.countdownFor(
        today,
        now: DateTime(2026, 12, 14, 21, 0),
      ),
      isNull,
    );
  });

  test('formatDuration uses hours and minutes', () {
    expect(PowerCountdown.formatDuration(0), '0 хв');
    expect(PowerCountdown.formatDuration(55), '55 хв');
    expect(PowerCountdown.formatDuration(60), '1 год');
    expect(PowerCountdown.formatDuration(775), '12 год 55 хв');
  });
}
