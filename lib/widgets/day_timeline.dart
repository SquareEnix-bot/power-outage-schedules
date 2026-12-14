import 'package:material_ui/material_ui.dart';

import '../models/outage_row.dart';

class DayTimeline extends StatelessWidget {
  const DayTimeline({
    super.key,
    required this.intervals,
    this.height = 8,
    this.showNowMarker = true,
  });

  final List<String> intervals;
  final double height;
  final bool showNowMarker;

  static const _labelWidth = 36.0;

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
            const topPad = 16.0;

            return SizedBox(
              height: topPad + height,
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
                        borderColor: scheme.onSurface.withValues(alpha: 0.28),
                        edgeColor: const Color(0xFFF5F7FA).withValues(alpha: 0.85),
                        nowMinutes: showNowMarker
                            ? DateTime.now().hour * 60 + DateTime.now().minute
                            : null,
                      ),
                    ),
                  ),
                  for (final p in placements)
                    Positioned(
                      left: p.left,
                      top: 0,
                      width: _labelWidth,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 3,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.surface.withValues(alpha: 0.92),
                            borderRadius: BorderRadius.circular(3),
                            border: Border.all(
                              color: p.color.withValues(alpha: 0.55),
                            ),
                          ),
                          child: Text(
                            p.text,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 8.5,
                              fontWeight: FontWeight.w700,
                              color: p.color,
                              height: 1.1,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 1),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('00', style: TextStyle(fontSize: 10, height: 1, color: muted)),
            Text('06', style: TextStyle(fontSize: 10, height: 1, color: muted)),
            Text('12', style: TextStyle(fontSize: 10, height: 1, color: muted)),
            Text('18', style: TextStyle(fontSize: 10, height: 1, color: muted)),
            Text('24', style: TextStyle(fontSize: 10, height: 1, color: muted)),
          ],
        ),
        if (outages.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final o in outages)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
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
                      height: 1.15,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 4),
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

  /// Start/end labels only above the bar, centered on each outage edge.
  List<_LabelPlacement> _placements(List<TimeInterval> outages, double width) {
    final day = 24 * 60;
    final out = <_LabelPlacement>[];
    for (final o in outages) {
      final startX = (o.startMinutes / day) * width;
      final endX = (o.endMinutes / day) * width;
      final startText = _fmt(o.startMinutes);
      final endText = _fmt(o.endMinutes);

      out.add(
        _LabelPlacement(
          left: (startX - _labelWidth / 2).clamp(0.0, width - _labelWidth),
          text: startText,
          color: const Color(0xFFD64545),
        ),
      );
      out.add(
        _LabelPlacement(
          left: (endX - _labelWidth / 2).clamp(0.0, width - _labelWidth),
          text: endText,
          color: const Color(0xFFD64545),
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
  });

  final double left;
  final String text;
  final Color color;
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
    required this.borderColor,
    required this.edgeColor,
    required this.nowMinutes,
  });

  final List<TimeInterval> outages;
  final Color powerColor;
  final Color outageColor;
  final Color borderColor;
  final Color edgeColor;
  final int? nowMinutes;

  static const dayMinutes = 24 * 60;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(3),
    );
    canvas.drawRRect(rrect, Paint()..color = powerColor);

    canvas.save();
    canvas.clipRRect(rrect);
    for (final o in outages) {
      final left = (o.startMinutes / dayMinutes) * size.width;
      final right = (o.endMinutes / dayMinutes) * size.width;
      canvas.drawRect(
        Rect.fromLTRB(left, 0, right, size.height),
        Paint()..color = outageColor,
      );
    }

    // Light white edge ticks on both sides of each outage sector.
    final edge = Paint()
      ..color = edgeColor
      ..strokeWidth = 1.25
      ..strokeCap = StrokeCap.round;
    for (final o in outages) {
      final left = (o.startMinutes / dayMinutes) * size.width;
      final right = (o.endMinutes / dayMinutes) * size.width;
      canvas.drawLine(Offset(left, 0), Offset(left, size.height), edge);
      canvas.drawLine(Offset(right, 0), Offset(right, size.height), edge);
    }
    canvas.restore();

    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = borderColor
        ..strokeWidth = 1,
    );

    // Clear “now” marker: bright line through the bar + small cap above.
    if (nowMinutes != null) {
      final x = (nowMinutes!.clamp(0, dayMinutes) / dayMinutes) * size.width;
      final marker = const Color(0xFFF5F7FA);
      final line = Paint()
        ..color = marker
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
      canvas.drawCircle(Offset(x, -1.5), 2.4, Paint()..color = marker);
      canvas.drawCircle(
        Offset(x, -1.5),
        2.4,
        Paint()
          ..color = const Color(0xFF1A1D21).withValues(alpha: 0.55)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TimelinePainter oldDelegate) {
    return oldDelegate.outages != outages ||
        oldDelegate.nowMinutes != nowMinutes ||
        oldDelegate.powerColor != powerColor ||
        oldDelegate.outageColor != outageColor ||
        oldDelegate.edgeColor != edgeColor;
  }
}
