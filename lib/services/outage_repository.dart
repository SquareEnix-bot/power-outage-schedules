import '../models/outage_row.dart';
import 'outage_api.dart';
import 'outage_cache.dart';

class OutageRepository {
  OutageRepository({
    OutageApi? api,
    OutageCache? cache,
  })  : _api = api ?? OutageApi(),
        _cache = cache ?? OutageCache();

  final OutageApi _api;
  final OutageCache _cache;

  Future<List<OutageRow>> loadDay(
    String day, {
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh) {
      final cached = await _cache.read(day);
      if (cached != null && cached.isFresh(ttl: OutageCache.ttl)) {
        return cached.rows;
      }
    }
    try {
      final rows = await _api.fetchLutsk(day: day);
      await _cache.write(day, rows);
      return rows;
    } catch (_) {
      // Prefer stale schedule over a hard failure when live fetch fails.
      final stale = await _cache.read(day);
      if (stale != null) return stale.rows;
      rethrow;
    }
  }

  static List<String> uniqueStreets(List<OutageRow> rows) {
    final set = <String>{};
    for (final r in rows) {
      if (r.street.trim().isNotEmpty) set.add(r.street.trim());
    }
    final list = set.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return list;
  }

  static List<String> housesForStreet(List<OutageRow> rows, String street) {
    final set = <String>{};
    for (final r in rows) {
      if (r.street != street) continue;
      set.addAll(r.houses);
    }
    final list = set.toList()
      ..sort((a, b) {
        final ai = int.tryParse(RegExp(r'\d+').firstMatch(a)?.group(0) ?? '');
        final bi = int.tryParse(RegExp(r'\d+').firstMatch(b)?.group(0) ?? '');
        if (ai != null && bi != null && ai != bi) return ai.compareTo(bi);
        return a.compareTo(b);
      });
    return list;
  }

  static OutageRow? matchBuilding(
    List<OutageRow> rows,
    String street,
    String house,
  ) {
    final streetKey = street.trim().toLowerCase();
    final houseKey = house.trim().toLowerCase();
    for (final r in rows) {
      if (r.street.trim().toLowerCase() != streetKey) continue;
      if (r.houses.any((h) => h.trim().toLowerCase() == houseKey)) return r;
    }
    for (final r in rows) {
      if (r.street.trim().toLowerCase() != streetKey) continue;
      if (r.houses.any((h) => h.trim().toLowerCase().contains(houseKey))) {
        return r;
      }
    }
    return null;
  }

  /// First row for [queue] (used when tomorrow address rows differ).
  static OutageRow? matchQueue(List<OutageRow> rows, String queue) {
    final key = queue.trim();
    if (key.isEmpty) return null;
    for (final r in rows) {
      if (r.queue.trim() == key) return r;
    }
    return null;
  }

  /// Canonical street name from dataset (case-insensitive), if present.
  static String? resolveStreet(List<OutageRow> rows, String? street) {
    if (street == null || street.trim().isEmpty) return null;
    final key = street.trim().toLowerCase();
    for (final s in uniqueStreets(rows)) {
      if (s.toLowerCase() == key) return s;
    }
    for (final s in uniqueStreets(rows)) {
      if (s.toLowerCase().contains(key) || key.contains(s.toLowerCase())) {
        return s;
      }
    }
    return street.trim();
  }

  /// Fingerprint of queue + intervals for one saved address.
  static String addressFingerprint(OutageRow? row) {
    if (row == null) return '';
    final intervals = List<String>.from(row.intervals)..sort();
    return '${row.queue}|${intervals.join(',')}';
  }

  void dispose() => _api.dispose();
}
