import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/outage_row.dart';

class CachedDay {
  const CachedDay({
    required this.day,
    required this.fetchedAt,
    required this.rows,
  });

  final String day;
  final DateTime fetchedAt;
  final List<OutageRow> rows;

  bool isFresh({Duration ttl = OutageCache.ttl}) {
    return DateTime.now().difference(fetchedAt) < ttl;
  }
}

class OutageCache {
  static const _prefix = 'lutsk_outages_v1_';
  /// Align with menu-bar background resync interval.
  static const ttl = Duration(minutes: 15);

  Future<CachedDay?> read(String day) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_prefix$day');
    if (raw == null) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final fetchedAt = DateTime.parse(map['fetchedAt'] as String);
      final rows = (map['rows'] as List<dynamic>)
          .map((e) => OutageRow.fromJson(e as Map<String, dynamic>))
          .toList();
      return CachedDay(day: day, fetchedAt: fetchedAt, rows: rows);
    } catch (_) {
      return null;
    }
  }

  Future<void> write(String day, List<OutageRow> rows) async {
    final prefs = await SharedPreferences.getInstance();
    final payload = jsonEncode({
      'fetchedAt': DateTime.now().toIso8601String(),
      'rows': rows.map((r) => r.toJson()).toList(),
    });
    await prefs.setString('$_prefix$day', payload);
  }
}
