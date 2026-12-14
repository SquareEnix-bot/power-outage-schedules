import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/outage_row.dart';
import '../services/notification_service.dart';
import '../services/outage_api.dart';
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
  /// Background poll aligned with cache TTL (~30–45 min).
  static const _watchInterval = Duration(minutes: 30);

  bool _loading = true;
  bool _refreshing = false;
  OutageFetchException? _error;
  List<OutageRow> _today = const [];
  List<OutageRow> _tomorrow = const [];
  DateTime _fetchedHint = DateTime.now();

  String? _street;
  String? _house;
  bool _editingAddress = true;
  final _streetController = TextEditingController();
  Timer? _statusTick;
  Timer? _watchTick;

  @override
  void initState() {
    super.initState();
    _bootstrap();
    _statusTick =
        Timer.periodic(const Duration(minutes: 1), (_) => _pushTrayStatus());
    _watchTick = Timer.periodic(_watchInterval, (_) {
      unawaited(_load(force: true, quiet: true, fromWatch: true));
    });
  }

  Future<void> _bootstrap() async {
    final saved = await widget.prefs.loadAddress();
    if (!mounted) return;
    if (saved.street != null) {
      setState(() {
        _street = saved.street;
        _streetController.text = saved.street!;
        _house = saved.house;
        _editingAddress = saved.house == null || saved.house!.isEmpty;
      });
    }
    await _load();
  }

  @override
  void dispose() {
    _statusTick?.cancel();
    _watchTick?.cancel();
    _streetController.dispose();
    super.dispose();
  }

  String _fmt(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _load({
    bool force = false,
    bool quiet = false,
    bool fromWatch = false,
  }) async {
    if (_refreshing) return;
    _refreshing = true;
    if (!quiet && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final now = DateTime.now();
      final today = _fmt(now);
      final tomorrow = _fmt(now.add(const Duration(days: 1)));
      final previousAddressFp = await widget.prefs.loadAddressFingerprint();

      final todayRows =
          await widget.repository.loadDay(today, forceRefresh: force);
      List<OutageRow> tomorrowRows = const [];
      try {
        tomorrowRows =
            await widget.repository.loadDay(tomorrow, forceRefresh: force);
      } catch (_) {}
      if (!mounted) return;

      final resolvedStreet =
          OutageRepository.resolveStreet(todayRows, _street) ?? _street;
      final resolvedHouse = _house;

      setState(() {
        _today = todayRows;
        _tomorrow = tomorrowRows;
        _fetchedHint = DateTime.now();
        _loading = false;
        _error = null;
        if (resolvedStreet != null) {
          _street = resolvedStreet;
          if (_streetController.text.trim() != resolvedStreet) {
            _streetController.text = resolvedStreet;
          }
        }
        _house = resolvedHouse;
      });

      await _persistAddress();
      _pushTrayStatus();
      await widget.notifications.rescheduleOutageReminders(_match);

      final match = _match;
      final nextAddressFp = OutageRepository.addressFingerprint(match);
      final addressChanged = previousAddressFp != null &&
          previousAddressFp.isNotEmpty &&
          nextAddressFp.isNotEmpty &&
          previousAddressFp != nextAddressFp;

      // Notify only when the saved address queue/intervals actually change.
      if (addressChanged && match != null) {
        await widget.notifications.notifyScheduleUpdated(
          day: today,
          street: match.street,
          house: _house,
          queue: match.queue,
          intervals: match.intervals,
        );
      }

      if (_street != null && _house != null) {
        await widget.prefs.saveAddressFingerprint(nextAddressFp);
      }
    } catch (e) {
      if (!mounted) return;
      if (!quiet) {
        setState(() {
          _loading = false;
          _error = e is OutageFetchException
              ? e
              : OutageFetchException(
                  kind: OutageFetchKind.unknown,
                  title: 'Щось пішло не так',
                  message: e.toString(),
                );
        });
      }
      if (!fromWatch) {
        await widget.statusBar.setPowerStatus(PowerTrayStatus.unknown);
      }
    } finally {
      _refreshing = false;
    }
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
    final scheme = Theme.of(context).colorScheme;
    final err = _error!;
    final muted = scheme.onSurface.withValues(alpha: 0.62);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          CustomPaint(
            size: const Size(88, 72),
            painter: _ErrorIllustrationPainter(
              accent: scheme.primary,
              muted: scheme.onSurface.withValues(alpha: 0.22),
              kind: err.kind,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            err.title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            err.message,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, height: 1.4, color: muted),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: _loading ? null : () => _load(force: true),
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('Спробувати знову'),
          ),
          const SizedBox(height: 8),
          Text(
            'Джерело: energy.volyn.ua',
            style: TextStyle(
              fontSize: 10.5,
              color: scheme.onSurface.withValues(alpha: 0.42),
            ),
          ),
        ],
      ),
    );
  }

  Widget _selectors(ColorScheme scheme) {
    final addressLocked =
        !_editingAddress && _street != null && _house != null && _house!.isNotEmpty;

    if (addressLocked) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Text(
              '$_street, $_house',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: scheme.onSurface,
              ),
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            onPressed: () {
              setState(() => _editingAddress = true);
            },
            child: const Text('Змінити адресу', style: TextStyle(fontSize: 12)),
          ),
        ],
      );
    }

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
                        _editingAddress = true;
                      });
                      await _persistAddress();
                      await widget.prefs.saveAddressFingerprint(null);
                      _pushTrayStatus();
                      await widget.notifications
                          .rescheduleOutageReminders(null);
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
                      _editingAddress = true;
                    });
                    await _persistAddress();
                    await widget.prefs.saveAddressFingerprint(null);
                    _pushTrayStatus();
                    await widget.notifications
                        .rescheduleOutageReminders(null);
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
              border:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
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
              setState(() {
                _house = v;
                if (v != null && v.isNotEmpty) {
                  _editingAddress = false;
                }
              });
              await _persistAddress();
              _pushTrayStatus();
              await widget.notifications.rescheduleOutageReminders(_match);
              final fp = OutageRepository.addressFingerprint(_match);
              await widget.prefs.saveAddressFingerprint(fp);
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
            'Черга ${row.queue.isEmpty ? '—' : row.queue}'
            '${row.district.isEmpty ? '' : ' · ${row.district}'}',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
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
            '${_fetchedHint.minute.toString().padLeft(2, '0')}'
            ' · автооновлення ~30 хв',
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

/// Lightweight SVG-style illustration for the error pane (no asset dependency).
class _ErrorIllustrationPainter extends CustomPainter {
  _ErrorIllustrationPainter({
    required this.accent,
    required this.muted,
    required this.kind,
  });

  final Color accent;
  final Color muted;
  final OutageFetchKind kind;

  @override
  void paint(Canvas canvas, Size size) {
    final cloudPaint = Paint()
      ..color = muted
      ..style = PaintingStyle.fill;
    final stroke = Paint()
      ..color = accent.withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Soft cloud.
    final cloud = Path()
      ..moveTo(size.width * 0.22, size.height * 0.55)
      ..cubicTo(
        size.width * 0.18,
        size.height * 0.32,
        size.width * 0.42,
        size.height * 0.18,
        size.width * 0.52,
        size.height * 0.34,
      )
      ..cubicTo(
        size.width * 0.62,
        size.height * 0.16,
        size.width * 0.86,
        size.height * 0.28,
        size.width * 0.80,
        size.height * 0.55,
      )
      ..close();
    canvas.drawPath(cloud, cloudPaint);

    // Lightning bolt (power motif).
    final bolt = Path()
      ..moveTo(size.width * 0.58, size.height * 0.18)
      ..lineTo(size.width * 0.42, size.height * 0.48)
      ..lineTo(size.width * 0.52, size.height * 0.48)
      ..lineTo(size.width * 0.40, size.height * 0.82)
      ..lineTo(size.width * 0.62, size.height * 0.46)
      ..lineTo(size.width * 0.52, size.height * 0.46)
      ..close();
    canvas.drawPath(
      bolt,
      Paint()
        ..color = accent
        ..style = PaintingStyle.fill,
    );

    if (kind == OutageFetchKind.blocked || kind == OutageFetchKind.network) {
      // Small dashed arc = “blocked / unreachable”.
      final rect = Rect.fromCenter(
        center: Offset(size.width * 0.78, size.height * 0.72),
        width: size.width * 0.28,
        height: size.height * 0.28,
      );
      canvas.drawArc(rect, -math.pi * 0.15, math.pi * 1.1, false, stroke);
      canvas.drawLine(
        Offset(size.width * 0.70, size.height * 0.64),
        Offset(size.width * 0.86, size.height * 0.80),
        stroke,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ErrorIllustrationPainter oldDelegate) {
    return oldDelegate.accent != accent ||
        oldDelegate.muted != muted ||
        oldDelegate.kind != kind;
  }
}
