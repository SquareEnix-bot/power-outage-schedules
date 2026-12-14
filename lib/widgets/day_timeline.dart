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

  static const _labelWidth = 34.0;
  static const _minGapPx = 38.0;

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
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final placements = _placements(outages, width);
            final needsBelow = placements.any((p) => !p.above);
            final topPad = 14.0;
            final bottomPad = needsBelow ? 14.0 : 0.0;

            return SizedBox(
              height: topPad + height + bottomPad,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    top: topPad,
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
                  for (final p in placements)
                    Positioned(
                      left: p.left,
                      top: p.above ? 0 : topPad + height + 1,
                      width: _labelWidth,
                      child: Text(
                        p.text,
                        textAlign: p.above ? TextAlign.left : TextAlign.right,
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          color: p.color,
                          height: 1,
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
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

  /// Place start above; if end would collide, put end below the bar.
  /// Extremely tight windows collapse to a single "start→end" label above.
  List<_LabelPlacement> _placements(List<TimeInterval> outages, double width) {
    final day = 24 * 60;
    final out = <_LabelPlacement>[];
    for (final o in outages) {
      final startX = (o.startMinutes / day) * width;
      final endX = (o.endMinutes / day) * width;
      final span = endX - startX;
      final startText = _fmt(o.startMinutes);
      final endText = _fmt(o.endMinutes);

      if (span < _minGapPx * 0.55) {
        final combined = '$startText→$endText';
        final left = (startX).clamp(0.0, (width - 72).clamp(0.0, width));
        out.add(
          _LabelPlacement(
            left: left,
            text: combined,
            color: const Color(0xFFD64545),
            above: true,
          ),
        );
        continue;
      }

      final startLeft = (startX - 2).clamp(0.0, width - _labelWidth);
      out.add(
        _LabelPlacement(
          left: startLeft,
          text: startText,
          color: const Color(0xFFD64545),
          above: true,
        ),
      );

      final endLeft = (endX - _labelWidth + 2).clamp(0.0, width - _labelWidth);
      final overlaps = (endLeft - startLeft).abs() < _minGapPx;
      out.add(
        _LabelPlacement(
          left: endLeft,
          text: endText,
          color: const Color(0xFF2F9E64),
          above: !overlaps,
        ),
      );
    }
    return out;
  }

  static String _fmt(int minutes) {
    final h = (minutes ~/ 60).clamp(0, 24);
    final m = minutes % 60;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
  }
}

class _LabelPlacement {
  const _LabelPlacement({
    required this.left,
    required this.text,
    required this.color,
    required this.above,
  });

  final double left;
  final String text;
  final Color color;
  final bool above;
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final muted =
        Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7);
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
