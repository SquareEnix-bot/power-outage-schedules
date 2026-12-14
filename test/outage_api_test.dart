import 'package:flutter_test/flutter_test.dart';
import 'package:lutsk_outages/services/outage_api.dart';

void main() {
  test('OutageFetchException carries short Ukrainian UI copy', () {
    const err = OutageFetchException.blocked;
    expect(err.kind, OutageFetchKind.blocked);
    expect(err.title, 'Сайт тимчасово недоступний');
    expect(err.message, 'Спробуйте трохи пізніше.');
    expect(err.message.toLowerCase(), isNot(contains('cloudflare')));
    expect(err.message.toLowerCase(), isNot(contains('http')));
  });

  test('parseRows keeps only Луцьк and extracts intervals', () {
    const html = '''
<table>
<tr><th>Район</th><th>Місто</th><th>Вулиця</th><th>Будинки</th><th>Черга</th><th>Дата</th><th>Години</th></tr>
<tr><td>Луцький</td><td>Луцьк</td><td>вул. Ковельська</td><td>1, 2а, 3</td><td>1.2</td><td>14.12.2026</td><td>10:00 - 12:30, 18:00-20:00</td></tr>
<tr><td>Луцький</td><td>Прилуцьке</td><td>вул. Центральна</td><td>5</td><td>2.1</td><td>14.12.2026</td><td>09:00 - 11:00</td></tr>
</table>
''';
    final rows = OutageApi.parseRows(html, day: '2026-12-14');
    expect(rows.length, 1);
    expect(rows.first.city, 'Луцьк');
    expect(rows.first.street, 'вул. Ковельська');
    expect(rows.first.houses, ['1', '2а', '3']);
    expect(rows.first.queue, '1.2');
    expect(rows.first.intervals, ['10:00 - 12:30', '18:00-20:00']);
  });
}
