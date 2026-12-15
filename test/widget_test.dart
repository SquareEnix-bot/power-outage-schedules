import 'package:flutter_test/flutter_test.dart';
import 'package:lutsk_outages/models/outage_row.dart';
import 'package:lutsk_outages/services/outage_repository.dart';

void main() {
  test('uniqueStreets and house match helpers', () {
    const rows = [
      OutageRow(
        district: 'Луцький',
        city: 'Луцьк',
        street: 'вул. А',
        houses: ['1', '2'],
        queue: '1.1',
        date: '2026-12-14',
        intervals: ['10:00 - 12:00'],
      ),
      OutageRow(
        district: 'Луцький',
        city: 'Луцьк',
        street: 'вул. Б',
        houses: ['5'],
        queue: '2.1',
        date: '2026-12-14',
        intervals: [],
      ),
    ];
    expect(OutageRepository.uniqueStreets(rows), ['вул. А', 'вул. Б']);
    expect(OutageRepository.housesForStreet(rows, 'вул. А'), ['1', '2']);
    expect(
      OutageRepository.matchBuilding(rows, 'вул. А', '2')?.queue,
      '1.1',
    );
    expect(
      OutageRepository.addressFingerprint(
        OutageRepository.matchBuilding(rows, 'вул. А', '2'),
      ),
      '1.1|10:00 - 12:00',
    );
    expect(OutageRepository.resolveStreet(rows, 'ВУЛ. а'), 'вул. А');
    expect(OutageRepository.matchQueue(rows, '2.1')?.street, 'вул. Б');
    expect(OutageRepository.matchQueue(rows, '9.9'), isNull);
  });

  test('TimeInterval parses 24:00 end and spaced ranges', () {
    final a = TimeInterval.tryParse('22:30-24:00');
    expect(a, isNotNull);
    expect(a!.startMinutes, 22 * 60 + 30);
    expect(a.endMinutes, 24 * 60);

    final b = TimeInterval.tryParse('08:30 - 12:00');
    expect(b?.startMinutes, 8 * 60 + 30);
    expect(b?.endMinutes, 12 * 60);
  });
}
