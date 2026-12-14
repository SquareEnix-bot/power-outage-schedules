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
    final rows = await _api.fetchLutsk(day: day);
    await _cache.write(day, rows);
    return rows;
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
    for (final r in rows) {
      if (r.street != street) continue;
      if (r.houses.contains(house)) return r;
    }
    // Fallback: some rows list ranges loosely; try substring match.
    for (final r in rows) {
      if (r.street != street) continue;
      if (r.houses.any((h) => h == house || h.contains(house))) return r;
    }
    return null;
  }

  void dispose() => _api.dispose();
}
