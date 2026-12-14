import 'package:lutsk_outages/services/outage_api.dart';

Future<void> main() async {
  final api = OutageApi();
  final now = DateTime.now();
  final d =
      '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  final rows = await api.fetchLutsk(day: d);
  final cities = rows.map((r) => r.city).toSet();
  print('OK rows=${rows.length} cities=$cities');
  if (rows.isNotEmpty) {
    print(
      'sample=${rows.first.street} q=${rows.first.queue} ${rows.first.intervals}',
    );
  }
  final falsePositives = rows.where((r) => r.city.contains('Прилуць')).length;
  print('prylutske_false_positives=$falsePositives');
  api.dispose();
}
