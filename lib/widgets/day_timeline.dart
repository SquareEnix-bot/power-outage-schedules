import 'package:material_ui/material_ui.dart';

import '../models/outage_row.dart';

class DayTimeline extends StatelessWidget {
  const DayTimeline({
    super.key,
    required this.intervals,
    this.height = 28,
    this.showNowMarker = true,
  });

  final List<String> intervals;
  final double height;
  final bool showNowMarker;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final outages = intervals
        .map(TimeInterval.tryParse)
        .whereType<TimeInterval>()
        .toList();
    final muted = scheme.onSurface.withValues(alpha: 0.55);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: height + 18,
          child: LayoutBuilder(
            builder: (context, constraints) {
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 14,
                    height: height,
                    child: CustomPaint(
                      painter: _TimelinePainter(
                        outages: outages,
                        powerColor: const Color(0xFF2F9E64),
                        outageColor: const Color(0xFFD64545),
                        gridColor: scheme.onSurface.withValues(alpha: 0.18),
                        borderColor: scheme.onSurface.withValues(alpha: 0.28),
                        nowMinutes: showNowMarker
                            ? DateTime.now().hour * 60 + DateTime.now().minute
                            : null,
                        nowColor: scheme.primary,
                      ),
                    ),
                  ),
                  ..._edgeLabels(outages, constraints.maxWidth, muted),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('00', style: TextStyle(fontSize: 10, color: muted)),
            Text('06', style: TextStyle(fontSize: 10, color: muted)),
            Text('12', style: TextStyle(fontSize: 10, color: muted)),
            Text('18', style: TextStyle(fontSize: 10, color: muted)),
            Text('24', style: TextStyle(fontSize: 10, color: muted)),
          ],
        ),
        if (outages.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final o in outages)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFD64545).withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: const Color(0xFFD64545).withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    '${_fmt(o.startMinutes)} → ${_fmt(o.endMinutes)}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 6),
        Row(
          children: [
            _LegendDot(color: const Color(0xFF2F9E64), label: 'Є світло'),
            const SizedBox(width: 12),
            _LegendDot(
              color: const Color(0xFFD64545),
              label: 'Відключення',
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> _edgeLabels(
    List<TimeInterval> outages,
    double width,
    Color muted,
  ) {
    final widgets = <Widget>[];
    for (final o in outages) {
      widgets.add(
        _MarkerLabel(
          minutes: o.startMinutes,
          width: width,
          text: _fmt(o.startMinutes),
          color: const Color(0xFFD64545),
          alignStart: true,
        ),
      );
      widgets.add(
        _MarkerLabel(
          minutes: o.endMinutes,
          width: width,
          text: _fmt(o.endMinutes),
          color: const Color(0xFF2F9E64),
          alignStart: false,
        ),
      );
    }
    return widgets;
  }

  static String _fmt(int minutes) {
    final h = (minutes ~/ 60).clamp(0, 24);
    final m = minutes % 60;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
  }
}

class _MarkerLabel extends StatelessWidget {
  const _MarkerLabel({
    required this.minutes,
    required this.width,
    required this.text,
    required this.color,
    required this.alignStart,
  });

  final int minutes;
  final double width;
  final String text;
  final Color color;
  final bool alignStart;

  @override
  Widget build(BuildContext context) {
    final x = (minutes / (24 * 60)) * width;
    return Positioned(
      left: alignStart ? (x - 2).clamp(0, width - 36) : null,
      right: alignStart ? null : (width - x - 2).clamp(0, width - 36),
      top: 0,
      child: Text(
        text,
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w700,
          color: color,
          height: 1,
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 5),
        Text(label, style: TextStyle(fontSize: 11, color: muted)),
      ],
    );
  }
}

class _TimelinePainter extends CustomPainter {
  _TimelinePainter({
    required this.outages,
    required this.powerColor,
    required this.outageColor,
    required this.gridColor,
    required this.borderColor,
    required this.nowMinutes,
    required this.nowColor,
  });

  final List<TimeInterval> outages;
  final Color powerColor;
  final Color outageColor;
  final Color gridColor;
  final Color borderColor;
  final int? nowMinutes;
  final Color nowColor;

  static const dayMinutes = 24 * 60;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(6),
    );
    canvas.drawRRect(rrect, Paint()..color = powerColor);

    for (final o in outages) {
      final left = (o.startMinutes / dayMinutes) * size.width;
      final right = (o.endMinutes / dayMinutes) * size.width;
      canvas.drawRect(
        Rect.fromLTRB(left, 0, right, size.height),
        Paint()..color = outageColor,
      );

      // Tick marks at outage edges.
      final tick = Paint()
        ..color = Colors.white.withValues(alpha: 0.9)
        ..strokeWidth = 1.5;
      canvas.drawLine(Offset(left, -2), Offset(left, size.height + 2), tick);
      canvas.drawLine(Offset(right, -2), Offset(right, size.height + 2), tick);
    }

    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var h = 6; h < 24; h += 6) {
      final x = (h * 60 / dayMinutes) * size.width;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }

    if (nowMinutes != null) {
      final x = (nowMinutes!.clamp(0, dayMinutes) / dayMinutes) * size.width;
      final nowPaint = Paint()
        ..color = nowColor
        ..strokeWidth = 1.5;
      canvas.drawLine(Offset(x, -3), Offset(x, size.height + 3), nowPaint);
    }

    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = borderColor
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(covariant _TimelinePainter oldDelegate) {
    return oldDelegate.outages != outages ||
        oldDelegate.nowMinutes != nowMinutes ||
        oldDelegate.powerColor != powerColor ||
        oldDelegate.outageColor != outageColor;
  }
}
