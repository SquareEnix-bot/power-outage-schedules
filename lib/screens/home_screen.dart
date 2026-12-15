import 'dart:async';
import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';

import '../models/outage_row.dart';
import '../services/notification_service.dart';
import '../services/outage_api.dart';
import '../services/outage_repository.dart';
import '../services/prefs_store.dart';
import '../services/status_bar_bridge.dart';
import '../services/widget_bridge.dart';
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
  /// Background poll aligned with cache TTL.
  static const _watchInterval = Duration(minutes: 15);
  static const _popoverWidth = 400.0;
  /// Ceiling only — normal days must fit well below this.
  static const _popoverMaxHeight = 560.0;
  /// Tiny ceil slack so fractional fonts don’t clip the last line.
  static const _popoverHeightPad = 2.0;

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
  final _contentKey = GlobalKey();
  final _scrollController = ScrollController();
  double? _lastPopoverHeight;
  double? _measuredContentHeight;
  int _popoverResizeGen = 0;
  bool _popoverResizeScheduled = false;
  Timer? _statusTick;
  Timer? _watchTick;
  final _widgetBridge = WidgetBridge();

  @override
  void initState() {
    super.initState();
    widget.statusBar.onPopoverDidShow = _onPopoverDidShow;
    _bootstrap();
    _statusTick =
        Timer.periodic(const Duration(minutes: 1), (_) => _pushTrayStatus());
    _watchTick = Timer.periodic(_watchInterval, (_) {
      unawaited(_load(force: true, quiet: true, fromWatch: true));
    });
    // Prime fitted size after first layout so the first open is not stuck on
    // the native starter height.
    _schedulePopoverResize(force: true);
  }

  /// Left-click opened the NSPopover — remasure after layout settles.
  /// Keep the last good height until a new measure succeeds (avoids flashing
  /// the tall starter / empty cavern when a mid-layout measure fails).
  void _onPopoverDidShow() {
    if (!mounted) return;
    _pinScrollToTop();
    _schedulePopoverResize(force: true);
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
    if (widget.statusBar.onPopoverDidShow == _onPopoverDidShow) {
      widget.statusBar.onPopoverDidShow = null;
    }
    _statusTick?.cancel();
    _watchTick?.cancel();
    _streetController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  String _fmt(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  bool get _hasCachedSchedule => _today.isNotEmpty;

  Future<void> _load({
    bool force = false,
    bool quiet = false,
    bool fromWatch = false,
  }) async {
    if (_refreshing) return;
    _refreshing = true;
    // Full-page spinner only on cold start with nothing to show.
    // Refresh / watch must keep the last schedule visible (inline progress).
    final blankBody = !_hasCachedSchedule;
    if (!quiet && mounted) {
      setState(() {
        if (blankBody) _loading = true;
        _error = null;
      });
    } else if (mounted) {
      // Quiet watch still needs the refresh affordance to spin/disable.
      setState(() {});
    }
    try {
      final now = DateTime.now();
      final today = _fmt(now);
      final tomorrow = _fmt(now.add(const Duration(days: 1)));
      final previousAddressFp = await widget.prefs.loadAddressFingerprint();

      final todayRows =
          await widget.repository.loadDay(today, forceRefresh: force);
      // Keep prior tomorrow rows if the live/stale fetch fails entirely.
      var tomorrowRows = _tomorrow;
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
        // Force native remasure after loading → content (avoid stale cavern).
        _lastPopoverHeight = null;
        _measuredContentHeight = null;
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
              : OutageFetchException.unknown;
          _lastPopoverHeight = null;
          _measuredContentHeight = null;
        });
      }
      // Keep tray from prior cache when we still have rows; only unknown if empty.
      if (!fromWatch && !_hasCachedSchedule) {
        await widget.statusBar.setPowerStatus(PowerTrayStatus.unknown);
      }
    } finally {
      _refreshing = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _persistAddress() async {
    await widget.prefs.saveAddress(street: _street, house: _house);
  }

  void _pushTrayStatus() {
    unawaited(
      widget.statusBar.setPowerStatus(
        StatusBarBridge.statusFor(_match),
      ),
    );
    unawaited(
      _widgetBridge.updateFromSchedule(
        match: _match,
        tomorrow: _matchTomorrow,
        street: _street,
        house: _house,
      ),
    );
    // Refresh countdown line each minute.
    if (mounted) setState(() {});
  }

  /// Full-screen iPhone shell (vs macOS NSPopover).
  bool get _isPhoneShell => Platform.isIOS;

  /// Wait for layout to settle, then hug NSPopover to intrinsic content height.
  /// [force] ignores the last-height short-circuit (used on open / content swap).
  void _schedulePopoverResize({bool force = false}) {
    if (_isPhoneShell) return;
    if (_popoverResizeScheduled && !force) return;
    _popoverResizeScheduled = true;
    final gen = ++_popoverResizeGen;
    unawaited(_runSettledPopoverResize(gen: gen, force: force));
  }

  Future<void> _runSettledPopoverResize({
    required int gen,
    required bool force,
  }) async {
    try {
      // Two frames: build → layout → stable intrinsic metrics.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || gen != _popoverResizeGen) return;
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || gen != _popoverResizeGen) return;
      await _reportPopoverSize(force: force, gen: gen, remasurePass: false);
    } finally {
      if (gen == _popoverResizeGen) {
        _popoverResizeScheduled = false;
      }
    }
  }

  void _pinScrollToTop() {
    if (_scrollController.hasClients && _scrollController.offset != 0) {
      _scrollController.jumpTo(0);
    }
  }

  Future<void> _reportPopoverSize({
    required bool force,
    required int gen,
    required bool remasurePass,
  }) async {
    if (_isPhoneShell || !mounted || gen != _popoverResizeGen) return;
    final box = _contentKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) {
      // Layout not ready — retry once on the next frame instead of applying a
      // bad height (which caused intermittent clip / cavern).
      if (!remasurePass) {
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted || gen != _popoverResizeGen) return;
        await _reportPopoverSize(
          force: force,
          gen: gen,
          remasurePass: true,
        );
      }
      return;
    }

    // Prefer intrinsic height so a tight viewport cannot report itself as
    // “content” (that feedback loop caused clip + stuck scroll).
    final width = box.size.width > 0 ? box.size.width : _popoverWidth;
    var contentH = box.getMaxIntrinsicHeight(width);
    if (!contentH.isFinite || contentH <= 0) {
      contentH = box.size.height;
    }
    if (!contentH.isFinite || contentH <= 0) return;
    contentH = contentH.ceilToDouble();

    final prevNeedsScroll = _needsPopoverScroll;
    _measuredContentHeight = contentH;
    if (prevNeedsScroll != _needsPopoverScroll) {
      setState(() {});
      // Scroll ↔ hug layout swap needs another settled pass.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || gen != _popoverResizeGen) return;
      await _reportPopoverSize(
        force: true,
        gen: gen,
        remasurePass: true,
      );
      return;
    }
    // Tight hug: measured intrinsic height + small ceil slack (no empty cavern).
    final height =
        (contentH + _popoverHeightPad).clamp(120.0, _popoverMaxHeight);
    _pinScrollToTop();
    if (!force &&
        _lastPopoverHeight != null &&
        (height - _lastPopoverHeight!).abs() < 0.5) {
      return;
    }
    _lastPopoverHeight = height;
    // Await native apply so the follow-up remasure sees the new constraints.
    await widget.statusBar.setPopoverContentSize(
      width: _popoverWidth,
      height: height,
    );
    if (!mounted || gen != _popoverResizeGen) return;
    if (remasurePass) return;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || gen != _popoverResizeGen) return;
    await _reportPopoverSize(force: false, gen: gen, remasurePass: true);
  }

  /// Scroll only when content cannot fit even at `_popoverMaxHeight`.
  bool get _needsPopoverScroll {
    final measured = _measuredContentHeight;
    if (measured == null) return false;
    return measured + _popoverHeightPad > _popoverMaxHeight + 1.0;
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

  OutageRow? get _matchTomorrow {
    if (_street == null || _house == null) return null;
    final byBuilding =
        OutageRepository.matchBuilding(_tomorrow, _street!, _house!);
    if (byBuilding != null) return byBuilding;
    // Same queue often carries tomorrow's windows when address rows differ.
    final queue = _match?.queue;
    if (queue == null || queue.isEmpty) return null;
    return OutageRepository.matchQueue(_tomorrow, queue);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    _schedulePopoverResize();

    // Cold start only: never blank a surface that already has schedule rows.
    final Widget body;
    if (_loading && !_hasCachedSchedule) {
      body = const Padding(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    } else if (_error != null && !_hasCachedSchedule) {
      body = _errorPane();
    } else {
      body = Padding(
        padding: EdgeInsets.fromLTRB(
          _isPhoneShell ? 16 : 10,
          2,
          _isPhoneShell ? 16 : 10,
          _isPhoneShell ? 16 : 8,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_error != null) ...[
              _errorBanner(scheme),
              const SizedBox(height: 8),
            ],
            _selectors(scheme),
            if (_match != null) ...[
              const SizedBox(height: 8),
              _resultPane(scheme),
            ] else if (_street != null && _house != null) ...[
              const SizedBox(height: 8),
              Text(
                'Для цієї адреси сьогодні записів немає.',
                style: TextStyle(
                  fontSize: _isPhoneShell ? 14 : 12,
                  color: scheme.onSurface.withValues(alpha: 0.65),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              'Фактичний час може відрізнятися на 20–30 хв.\n'
              'Джерело: Волиньобленерго.',
              style: TextStyle(
                fontSize: _isPhoneShell ? 12 : 10.5,
                height: 1.3,
                color: scheme.onSurface.withValues(alpha: 0.5),
              ),
            ),
          ],
        ),
      );
    }

    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _chrome(scheme),
        body,
      ],
    );

    if (_isPhoneShell) {
      return Scaffold(
        backgroundColor: scheme.surface,
        body: SafeArea(
          child: SingleChildScrollView(
            controller: _scrollController,
            physics: const ClampingScrollPhysics(),
            child: column,
          ),
        ),
      );
    }

    // Hug layout: measure an intrinsically sized column (not the viewport).
    // UnconstrainedBox gives unbounded height so Column reports true content
    // height; Align+ClipRect keeps the header pinned while NSPopover catches up.
    // ScrollView only if content exceeds `_popoverMaxHeight` (rare).
    final needsScroll = _needsPopoverScroll;
    final measured = KeyedSubtree(
      key: _contentKey,
      child: SizedBox(
        width: _popoverWidth,
        child: column,
      ),
    );

    final Widget bodyChild;
    if (needsScroll) {
      bodyChild = ScrollConfiguration(
        behavior:
            ScrollConfiguration.of(context).copyWith(scrollbars: true),
        child: SingleChildScrollView(
          controller: _scrollController,
          primary: false,
          physics: const ClampingScrollPhysics(),
          child: measured,
        ),
      );
    } else {
      bodyChild = ClipRect(
        child: Align(
          alignment: Alignment.topCenter,
          child: UnconstrainedBox(
            constrainedAxis: Axis.horizontal,
            alignment: Alignment.topCenter,
            clipBehavior: Clip.none,
            child: measured,
          ),
        ),
      );
    }

    // Avoid Scaffold here — its tight body constraints fought content hugging
    // and interacted badly with leftover scroll offsets.
    return Material(
      color: scheme.surface,
      child: MediaQuery.removePadding(
        context: context,
        removeTop: true,
        removeBottom: true,
        child: bodyChild,
      ),
    );
  }

  Widget _chrome(ColorScheme scheme) {
    return Padding(
      // Extra top inset so “Луцьк” ascenders aren’t clipped by NSPopover chrome.
      padding: EdgeInsets.fromLTRB(
        _isPhoneShell ? 16 : 12,
        _isPhoneShell ? 12 : 14,
        _isPhoneShell ? 10 : 6,
        4,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Луцьк',
                  style: TextStyle(
                    fontSize: _isPhoneShell ? 28 : 18,
                    fontWeight: FontWeight.w700,
                    height: 1.1,
                    color: scheme.onSurface,
                  ),
                ),
                Text(
                  _isPhoneShell
                      ? 'Графік відключень · ${_fmt(DateTime.now())}'
                      : _fmt(DateTime.now()),
                  style: TextStyle(
                    fontSize: _isPhoneShell ? 13 : 11,
                    height: 1.2,
                    color: scheme.onSurface.withValues(alpha: 0.55),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: widget.isDark ? 'Світла тема' : 'Темна тема',
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            onPressed: () => widget.onThemeChanged(!widget.isDark),
            icon: Icon(
              widget.isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
              size: 18,
            ),
          ),
          IconButton(
            tooltip: 'Оновити',
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            onPressed: (_loading || _refreshing)
                ? null
                : () => _load(force: true),
            icon: _refreshing
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: scheme.primary,
                    ),
                  )
                : const Icon(Icons.refresh, size: 18),
          ),
          if (!_isPhoneShell)
            IconButton(
              tooltip: 'Вийти',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              onPressed: widget.statusBar.quit,
              icon: const Icon(Icons.power_settings_new, size: 18),
            ),
        ],
      ),
    );
  }

  /// Compact notice when a refresh failed but cached rows are still shown.
  Widget _errorBanner(ColorScheme scheme) {
    final err = _error!;
    return Material(
      color: scheme.errorContainer.withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
        child: Row(
          children: [
            Icon(Icons.error_outline, size: 16, color: scheme.onErrorContainer),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${err.title}. Показано збережений графік.',
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.25,
                  color: scheme.onErrorContainer,
                ),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                foregroundColor: scheme.onErrorContainer,
              ),
              onPressed: (_loading || _refreshing)
                  ? null
                  : () => _load(force: true),
              child: const Text('Ще раз', style: TextStyle(fontSize: 11.5)),
            ),
          ],
        ),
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
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.lightbulb_outline,
            size: 56,
            color: scheme.primary.withValues(alpha: 0.85),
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
            onPressed: (_loading || _refreshing)
                ? null
                : () => _load(force: true),
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('Спробувати знову'),
          ),
          const SizedBox(height: 8),
          Text(
            'Джерело: Волиньобленерго',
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

  static bool _hasOutages(List<String> intervals) {
    for (final raw in intervals) {
      if (TimeInterval.tryParse(raw) != null) return true;
    }
    return false;
  }

  Widget _resultPane(ColorScheme scheme) {
    final row = _match!;
    final tomorrow = _matchTomorrow;
    final tray = StatusBarBridge.statusFor(row);
    final countdown = StatusBarBridge.countdownFor(
      row,
      tomorrow: tomorrow,
    );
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
    final countdownColor = countdown == null
        ? statusColor
        : (countdown.inOutage
            ? const Color(0xFFD64545)
            : scheme.onSurface.withValues(alpha: 0.85));

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Черга ${row.queue.isEmpty ? '—' : row.queue}',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            statusLabel,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: statusColor,
            ),
          ),
          if (countdown != null) ...[
            const SizedBox(height: 3),
            Text(
              countdown.line,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                height: 1.2,
                color: countdownColor,
              ),
            ),
          ],
          const SizedBox(height: 10),
          if (_hasOutages(row.intervals))
            DayTimeline(intervals: row.intervals)
          else
            Text(
              'Відключень нема',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface.withValues(alpha: 0.72),
              ),
            ),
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
            const SizedBox(height: 5),
            if (_hasOutages(tomorrow.intervals))
              DayTimeline(intervals: tomorrow.intervals, showNowMarker: false)
            else
              Text(
                'Відключень нема',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface.withValues(alpha: 0.72),
                ),
              ),
          ],
          const SizedBox(height: 8),
          Text(
            'Оновлено ${_fetchedHint.hour.toString().padLeft(2, '0')}:'
            '${_fetchedHint.minute.toString().padLeft(2, '0')}',
            style: TextStyle(
              fontSize: 10,
              height: 1.2,
              color: scheme.onSurface.withValues(alpha: 0.4),
            ),
          ),
        ],
      ),
    );
  }
}
