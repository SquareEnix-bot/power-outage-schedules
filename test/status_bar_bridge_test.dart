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
}
