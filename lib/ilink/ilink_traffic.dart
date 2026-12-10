import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:luci_mobile/ilink/ilink_feature_api.dart';
import 'package:luci_mobile/ilink/ilink_feature_models.dart';
import 'package:luci_mobile/ilink/ilink_models.dart';
import 'package:luci_mobile/ilink/ilink_widgets.dart';
import 'package:prism_ui/prism_ui.dart' as p;

/// One plotted point: bytes per second down and up.
class TrafficPoint {
  const TrafficPoint(this.rx, this.tx);

  final double rx;
  final double tx;
}

/// Live WAN throughput: counters are sampled once per second while Dashboard is
/// visible and the app is foregrounded, rendered as smooth gradient curves.
class ILinkTrafficCard extends StatefulWidget {
  const ILinkTrafficCard({
    super.key,
    required this.service,
    this.samples = 60,
    this.activeTab,
  });

  final SystemInfoService service;
  final int samples;
  final ValueListenable<int>? activeTab;

  @override
  State<ILinkTrafficCard> createState() => _ILinkTrafficCardState();
}

class _ILinkTrafficCardState extends State<ILinkTrafficCard>
    with WidgetsBindingObserver {
  final List<TrafficPoint> _points = [];
  TrafficSample? _previous;
  Timer? _timer;
  String? _error;
  bool _polling = false;
  bool _foreground = true;
  int _revision = 0;

  bool get _shouldPoll =>
      _foreground && (widget.activeTab == null || widget.activeTab!.value == 0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.activeTab?.addListener(_syncPolling);
    _syncPolling();
  }

  @override
  void didUpdateWidget(ILinkTrafficCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeTab != widget.activeTab) {
      oldWidget.activeTab?.removeListener(_syncPolling);
      widget.activeTab?.addListener(_syncPolling);
      _syncPolling();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _syncPolling();
  }

  void _syncPolling() {
    if (_shouldPoll) {
      if (_timer == null) {
        unawaited(_poll());
        _timer = Timer.periodic(const Duration(seconds: 1), (_) => _poll());
      }
    } else {
      _timer?.cancel();
      _timer = null;
      _previous = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.activeTab?.removeListener(_syncPolling);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _poll() async {
    if (_polling || !_shouldPoll) return;
    _polling = true;
    try {
      final sample = await widget.service.traffic();
      if (!mounted) return;
      final previous = _previous;
      _previous = sample;
      if (previous == null || sample.at <= previous.at) return;
      final seconds = sample.at - previous.at;
      final rx = sample.rx >= previous.rx
          ? (sample.rx - previous.rx) / seconds
          : 0.0;
      final tx = sample.tx >= previous.tx
          ? (sample.tx - previous.tx) / seconds
          : 0.0;
      setState(() {
        _error = null;
        _revision++;
        _points.add(TrafficPoint(rx, tx));
        if (_points.length > widget.samples) _points.removeAt(0);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _revision++;
      });
    } finally {
      _polling = false;
    }
  }

  String get _peakLabel {
    if (_points.isEmpty) return 'WAN';
    var peak = 0.0;
    for (final point in _points) {
      if (point.rx > peak) peak = point.rx;
      if (point.tx > peak) peak = point.tx;
    }
    return '峰值 ${formatBytes(peak.round())}/s';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = p.Theme.of(context).colorScheme;
    final latest = _points.isEmpty ? null : _points.last;
    return ILinkCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('实时流量', style: p.AppTextStyle.headline.of(context)),
              ),
              Text(
                _peakLabel,
                style: p.AppTextStyle.caption1
                    .of(context)
                    .copyWith(
                      color: scheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _Rate(
                  label: '下行',
                  value: latest?.rx,
                  color: scheme.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _Rate(
                  label: '上行',
                  value: latest?.tx,
                  color: scheme.tertiary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 92,
            child: _error != null
                ? Center(
                    child: Text(
                      '流量暂不可用',
                      style: p.AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: scheme.error),
                    ),
                  )
                : CustomPaint(
                    size: Size.infinite,
                    painter: TrafficChartPainter(
                      points: List.of(_points),
                      capacity: widget.samples,
                      revision: _revision,
                      down: scheme.primary,
                      up: scheme.tertiary,
                      grid: scheme.outlineVariant.withValues(alpha: 0.3),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _Rate extends StatelessWidget {
  const _Rate({required this.label, required this.value, required this.color});

  final String label;
  final double? value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            '$label ${value == null ? '—' : '${formatBytes(value!.round())}/s'}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: p.AppTextStyle.subheadline
                .of(context)
                .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ),
      ],
    );
  }
}

class TrafficChartPainter extends CustomPainter {
  TrafficChartPainter({
    required this.points,
    required this.capacity,
    required this.revision,
    required this.down,
    required this.up,
    required this.grid,
  });

  final List<TrafficPoint> points;
  final int capacity;
  final int revision;
  final Color down;
  final Color up;
  final Color grid;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 0.8;
    for (var i = 1; i < 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    if (points.length < 2) return;

    var peak = 1.0;
    for (final point in points) {
      peak = math.max(peak, math.max(point.rx, point.tx));
    }
    final step = size.width / math.max(1, capacity - 1);
    final xOffset = size.width - (points.length - 1) * step;

    List<Offset> coords(double Function(TrafficPoint) select) => [
      for (var i = 0; i < points.length; i++)
        Offset(
          xOffset + i * step,
          size.height -
              (select(points[i]) / peak).clamp(0.0, 1.0) * (size.height - 6) -
              3,
        ),
    ];

    Path smoothPath(List<Offset> pts) {
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (var i = 0; i < pts.length - 1; i++) {
        final p0 = i > 0 ? pts[i - 1] : pts[i];
        final p1 = pts[i];
        final p2 = pts[i + 1];
        final p3 = i + 2 < pts.length ? pts[i + 2] : p2;
        final c1 = Offset(
          p1.dx + (p2.dx - p0.dx) / 6,
          (p1.dy + (p2.dy - p0.dy) / 6).clamp(2.0, size.height - 2),
        );
        final c2 = Offset(
          p2.dx - (p3.dx - p1.dx) / 6,
          (p2.dy - (p3.dy - p1.dy) / 6).clamp(2.0, size.height - 2),
        );
        path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
      }
      return path;
    }

    void drawSeries(double Function(TrafficPoint) select, Color color) {
      final pts = coords(select);
      final linePath = smoothPath(pts);
      final fillPath = Path.from(linePath)
        ..lineTo(pts.last.dx, size.height)
        ..lineTo(pts.first.dx, size.height)
        ..close();

      final fillPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.24), color.withValues(alpha: 0.0)],
        ).createShader(Offset.zero & size);
      canvas.drawPath(fillPath, fillPaint);

      final linePaint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(linePath, linePaint);

      final head = pts.last;
      canvas.drawCircle(
        head,
        4.5,
        Paint()..color = color.withValues(alpha: 0.25),
      );
      canvas.drawCircle(head, 2.3, Paint()..color = color);
    }

    drawSeries((p) => p.rx, down);
    drawSeries((p) => p.tx, up);
  }

  @override
  bool shouldRepaint(TrafficChartPainter oldDelegate) =>
      oldDelegate.revision != revision ||
      oldDelegate.points.length != points.length ||
      oldDelegate.down != down ||
      oldDelegate.up != up ||
      oldDelegate.grid != grid;
}
