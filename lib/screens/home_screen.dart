import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/outage_row.dart';
import '../services/notification_service.dart';
import '../services/outage_repository.dart';
import '../services/prefs_store.dart';
import '../services/status_bar_bridge.dart';
import '../widgets/day_timeline.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.repository,
    required this.prefs,
    required this.statusBar,
    required this.notifications,
    required this.isDark,
    required this.onThemeChanged,
  });

  final OutageRepository repository;
  final PrefsStore prefs;
  final StatusBarBridge statusBar;
  final NotificationService notifications;
  final bool isDark;
  final ValueChanged<bool> onThemeChanged;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _loading = true;
  String? _error;
  List<OutageRow> _today = const [];
  List<OutageRow> _tomorrow = const [];
  DateTime _fetchedHint = DateTime.now();

  String? _street;
  String? _house;
  final _streetController = TextEditingController();
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _bootstrap();
    _tick = Timer.periodic(const Duration(minutes: 1), (_) => _pushTrayStatus());
  }

  Future<void> _bootstrap() async {
    final saved = await widget.prefs.loadAddress();
    if (saved.street != null) {
      _street = saved.street;
      _streetController.text = saved.street!;
      _house = saved.house;
    }
    await _load();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _streetController.dispose();
    super.dispose();
  }

  String _fmt(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _load({bool force = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final now = DateTime.now();
      final today = _fmt(now);
      final tomorrow = _fmt(now.add(const Duration(days: 1)));
      final previousFingerprint = await widget.prefs.loadScheduleFingerprint();
      final todayRows =
          await widget.repository.loadDay(today, forceRefresh: force);
      List<OutageRow> tomorrowRows = const [];
      try {
        tomorrowRows =
            await widget.repository.loadDay(tomorrow, forceRefresh: force);
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _today = todayRows;
        _tomorrow = tomorrowRows;
        _fetchedHint = DateTime.now();
        _loading = false;
      });
      await _persistAddress();
      _pushTrayStatus();
      await widget.notifications.rescheduleOutageReminders(_match);

      final nextFingerprint = _fingerprint(todayRows);
      final changed =
          previousFingerprint != null && previousFingerprint != nextFingerprint;
      if (todayRows.isNotEmpty && (force || changed)) {
        await widget.notifications.notifyScheduleUpdated(
          day: today,
          rowCount: todayRows.length,
          forceRefresh: force,
        );
      }
      if (todayRows.isNotEmpty) {
        await widget.prefs.saveScheduleFingerprint(nextFingerprint);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
      await widget.statusBar.setPowerStatus(PowerTrayStatus.unknown);
    }
  }

  String _fingerprint(List<OutageRow> rows) {
    if (rows.isEmpty) return '';
    final sample = rows.take(40).map((r) {
      return '${r.street}|${r.queue}|${r.intervals.join(',')}|${r.houses.join(',')}';
    });
    return '${rows.length}:${sample.join(';')}';
  }

  Future<void> _persistAddress() async {
    await widget.prefs.saveAddress(street: _street, house: _house);
  }

  void _pushTrayStatus() {
    widget.statusBar.setPowerStatus(
      StatusBarBridge.statusFor(_match),
    );
  }

  List<String> get _streets => OutageRepository.uniqueStreets(_today);

  List<String> get _filteredStreets {
    final q = _streetController.text.trim().toLowerCase();
    if (q.isEmpty) return _streets.take(12).toList();
    return _streets.where((s) => s.toLowerCase().contains(q)).take(12).toList();
  }

  List<String> get _houses => _street == null
      ? const []
      : OutageRepository.housesForStreet(_today, _street!);

  OutageRow? get _match => (_street != null && _house != null)
      ? OutageRepository.matchBuilding(_today, _street!, _house!)
      : null;

  OutageRow? get _matchTomorrow => (_street != null && _house != null)
      ? OutageRepository.matchBuilding(_tomorrow, _street!, _house!)
      : null;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      child: Column(
        children: [
          _chrome(scheme),
          Expanded(
            child: _loading
                ? const Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : _error != null
                    ? _errorPane()
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                        children: [
                          _selectors(scheme),
                          if (_match != null) ...[
                            const SizedBox(height: 10),
                            _resultPane(scheme),
                          ] else if (_street != null && _house != null) ...[
                            const SizedBox(height: 10),
                            Text(
                              'Для цієї адреси сьогодні записів немає.',
                              style: TextStyle(
                                fontSize: 12,
                                color: scheme.onSurface.withValues(alpha: 0.65),
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          Text(
                            'Фактичний час може відрізнятися на 20–30 хв. '
                            'Джерело: Волиньобленерго.',
                            style: TextStyle(
                              fontSize: 10.5,
                              height: 1.35,
                              color: scheme.onSurface.withValues(alpha: 0.5),
                            ),
                          ),
                        ],
                      ),
          ),
        ],
      ),
    );
  }

  Widget _chrome(ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Луцьк',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
                Text(
                  _fmt(DateTime.now()),
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurface.withValues(alpha: 0.55),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: widget.isDark ? 'Світла тема' : 'Темна тема',
            visualDensity: VisualDensity.compact,
            onPressed: () => widget.onThemeChanged(!widget.isDark),
            icon: Icon(
              widget.isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
              size: 18,
            ),
          ),
          IconButton(
            tooltip: 'Оновити',
            visualDensity: VisualDensity.compact,
            onPressed: _loading ? null : () => _load(force: true),
            icon: const Icon(Icons.refresh, size: 18),
          ),
          IconButton(
            tooltip: 'Вийти',
            visualDensity: VisualDensity.compact,
            onPressed: widget.statusBar.quit,
            icon: const Icon(Icons.power_settings_new, size: 18),
          ),
        ],
      ),
    );
  }

  Widget _errorPane() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text(
            'Не вдалося завантажити',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text(_error!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => _load(force: true),
            child: const Text('Спробувати знову'),
          ),
        ],
      ),
    );
  }

  Widget _selectors(ColorScheme scheme) {
    final showList = _street == null ||
        _streetController.text.trim().toLowerCase() !=
            (_street?.toLowerCase() ?? '');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Вулиця',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: scheme.onSurface.withValues(alpha: 0.7),
          ),
        ),
        const SizedBox(height: 4),
        TextField(
          controller: _streetController,
          style: const TextStyle(fontSize: 13),
          decoration: InputDecoration(
            isDense: true,
            hintText: 'Пошук вулиці…',
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            suffixIcon: _streetController.text.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.clear, size: 16),
                    onPressed: () async {
                      setState(() {
                        _streetController.clear();
                        _street = null;
                        _house = null;
                      });
                      await _persistAddress();
                      _pushTrayStatus();
                    },
                  ),
          ),
          onChanged: (_) => setState(() {}),
        ),
        if (showList && _streetController.text.trim().isNotEmpty) ...[
          const SizedBox(height: 4),
          Container(
            constraints: const BoxConstraints(maxHeight: 140),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: _filteredStreets.length,
              itemBuilder: (context, i) {
                final s = _filteredStreets[i];
                return InkWell(
                  onTap: () async {
                    setState(() {
                      _street = s;
                      _streetController.text = s;
                      _house = null;
                    });
                    await _persistAddress();
                    _pushTrayStatus();
                  },
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    child: Text(s, style: const TextStyle(fontSize: 12.5)),
                  ),
                );
              },
            ),
          ),
        ],
        if (_street != null) ...[
          const SizedBox(height: 8),
          Text(
            'Будинок',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface.withValues(alpha: 0.7),
            ),
          ),
          const SizedBox(height: 4),
          DropdownButtonFormField<String>(
            // ignore: deprecated_member_use
            value: _houses.contains(_house) ? _house : null,
            isDense: true,
            decoration: InputDecoration(
              isDense: true,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            ),
            hint: const Text('Номер', style: TextStyle(fontSize: 13)),
            items: _houses
                .map(
                  (h) => DropdownMenuItem(
                    value: h,
                    child: Text(h, style: const TextStyle(fontSize: 13)),
                  ),
                )
                .toList(),
            onChanged: (v) async {
              setState(() => _house = v);
              await _persistAddress();
              _pushTrayStatus();
              await widget.notifications.rescheduleOutageReminders(_match);
            },
          ),
        ],
      ],
    );
  }

  Widget _resultPane(ColorScheme scheme) {
    final row = _match!;
    final tomorrow = _matchTomorrow;
    final tray = StatusBarBridge.statusFor(row);
    final statusLabel = switch (tray) {
      PowerTrayStatus.outage => 'Зараз: відключення',
      PowerTrayStatus.powerOn => 'Зараз: є світло',
      PowerTrayStatus.unknown => 'Статус невідомий',
    };
    final statusColor = switch (tray) {
      PowerTrayStatus.outage => const Color(0xFFD64545),
      PowerTrayStatus.powerOn => const Color(0xFF2F9E64),
      PowerTrayStatus.unknown => scheme.onSurface.withValues(alpha: 0.5),
    };

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${row.street}, $_house',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(
            'Черга ${row.queue.isEmpty ? '—' : row.queue}'
            '${row.district.isEmpty ? '' : ' · ${row.district}'}',
            style: TextStyle(
              fontSize: 11.5,
              color: scheme.onSurface.withValues(alpha: 0.65),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            statusLabel,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: statusColor,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Сьогодні',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface.withValues(alpha: 0.75),
            ),
          ),
          const SizedBox(height: 4),
          DayTimeline(intervals: row.intervals),
          if (tomorrow != null) ...[
            const SizedBox(height: 12),
            Text(
              'Завтра',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface.withValues(alpha: 0.75),
              ),
            ),
            const SizedBox(height: 4),
            DayTimeline(intervals: tomorrow.intervals, showNowMarker: false),
          ],
          const SizedBox(height: 8),
          Text(
            'Кеш ${_fetchedHint.hour.toString().padLeft(2, '0')}:'
            '${_fetchedHint.minute.toString().padLeft(2, '0')} · TTL ~45 хв',
            style: TextStyle(
              fontSize: 10,
              color: scheme.onSurface.withValues(alpha: 0.45),
            ),
          ),
        ],
      ),
    );
  }
}
