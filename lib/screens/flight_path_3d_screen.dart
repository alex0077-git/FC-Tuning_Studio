import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';

import '../layout/g20_metrics.dart';
import '../maps/flight_path.dart';
import 'flight_path_3d_host.dart';

/// Instagram-logo gradient used on the 3D ribbon and the side instruments.
const _igYellow = Color(0xFFFCAF45);
const _igOrange = Color(0xFFF77737);
const _igPink = Color(0xFFE1306C);
const _igMagenta = Color(0xFFC13584);
const _igPurple = Color(0xFF833AB4);
const _igBlue = Color(0xFF5851DB);

const _igSweep = [
  _igYellow,
  _igOrange,
  _igPink,
  _igMagenta,
  _igPurple,
  _igBlue,
  _igYellow,
];

/// 3D path opened from the GPS map. Same recorder as the map track.
class FlightPath3dScreen extends StatefulWidget {
  const FlightPath3dScreen({
    super.key,
    required this.path,
    required this.onBack,
    this.title,
  });

  final FlightPathRecorder path;
  final VoidCallback onBack;

  /// Optional banner (e.g. SD flight name). Null = live path.
  final String? title;

  @override
  State<FlightPath3dScreen> createState() => _FlightPath3dScreenState();
}

class _FlightPath3dScreenState extends State<FlightPath3dScreen> {
  final _hostKey = GlobalKey<FlightPath3dHostState>();
  final List<_Sample> _chart = <_Sample>[];
  static const _chartMax = 80;

  @override
  void initState() {
    super.initState();
    widget.path.addListener(_onPath);
    _sample();
  }

  @override
  void dispose() {
    widget.path.removeListener(_onPath);
    super.dispose();
  }

  void _onPath() {
    if (!mounted) return;
    _sample();
    setState(() {});
  }

  void _sample() {
    final p = widget.path;
    _chart.add(
      _Sample(roll: p.rollDeg, pitch: p.pitchDeg, height: p.heightM ?? 0),
    );
    if (_chart.length > _chartMax) {
      _chart.removeRange(0, _chart.length - _chartMax);
    }
  }

  double get _tiltDeg {
    final r = widget.path.rollDeg;
    final p = widget.path.pitchDeg;
    final mag = math.sqrt(r * r + p * p);
    return p < 0 ? -mag : mag;
  }

  List<List<double>> get _jsPoints {
    return [
      for (final p in widget.path.points) [p.eastM, p.northM, p.upM],
    ];
  }

  void _restore() {
    widget.path.clear();
    _chart.clear();
    _hostKey.currentState?.resetCamera();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final path = widget.path;
    final east = path.craftEastM;
    final north = path.craftNorthM;
    final up = path.craftUpM;
    final h = path.heightM ?? up;
    final here = path.here;
    final paused = path.paused;
    final pad = MediaQuery.paddingOf(context);
    final g20 = G20Metrics.of(context);
    final gyro = 60.0;
    final graphW = g20.compactChrome ? 148.0 : 168.0;
    final graphH = g20.compactChrome ? 64.0 : 80.0;

    return Scaffold(
      backgroundColor: const Color(0xFF141414),
      body: Stack(
        fit: StackFit.expand,
        children: [
          FlightPath3dHost(
            key: _hostKey,
            points: _jsPoints,
            eastM: east,
            northM: north,
            upM: up,
            yawDeg: path.yawDeg,
            speedMs: path.speedMs,
            altHoldMarks: [
              if (path.altHoldMark != null)
                [
                  path.altHoldMark!.eastM,
                  path.altHoldMark!.northM,
                  path.altHoldMark!.upM,
                ],
            ],
            posHoldMarks: [
              if (path.posHoldMark != null)
                [
                  path.posHoldMark!.eastM,
                  path.posHoldMark!.northM,
                  path.posHoldMark!.upM,
                ],
            ],
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: Container(
              padding: EdgeInsets.fromLTRB(8, pad.top + 6, 12, 8),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x99000000), Color(0x00000000)],
                ),
              ),
              child: Row(
                children: [
                  _backBtn(onPressed: widget.onBack),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DefaultTextStyle(
                      style: const TextStyle(
                        color: Color(0xFFF4F7FA),
                        fontSize: 13,
                        fontFamily: 'Consolas',
                        height: 1.3,
                        shadows: [
                          Shadow(color: Color(0xAA000000), blurRadius: 6),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (widget.title != null &&
                              widget.title!.trim().isNotEmpty)
                            Text(
                              widget.title!,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                          if (here != null)
                            Text(
                              '${here.latitude.toStringAsFixed(6)}, '
                              '${here.longitude.toStringAsFixed(6)}',
                            ),
                          Text(
                            '${h.toStringAsFixed(2)} m   '
                            'speed ${path.speedMs.toStringAsFixed(2)} m/s   '
                            'tilt ${_tiltDeg >= 0 ? '+' : ''}${_tiltDeg.toStringAsFixed(1)}°',
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            right: 10,
            top: pad.top + 48,
            child: Column(
              children: [
                _panel(
                  width: gyro,
                  height: gyro,
                  child: CustomPaint(
                    painter: _HorizonPainter(
                      rollDeg: path.rollDeg,
                      pitchDeg: path.pitchDeg,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                _panel(
                  width: graphW,
                  height: graphH,
                  child: CustomPaint(
                    painter: _StripPainter(samples: List<_Sample>.from(_chart)),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 10,
            bottom: pad.bottom + 10,
            child: Row(
              children: [
                _miniBtn(
                  icon: paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                  tooltip: paused ? 'Resume' : 'Pause',
                  emphasized: paused,
                  onPressed: () => path.setPaused(!paused),
                ),
                const SizedBox(width: 8),
                _miniBtn(
                  icon: Icons.refresh_rounded,
                  tooltip: 'Restore',
                  onPressed: _restore,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _panel({
    required double width,
    required double height,
    required Widget child,
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: const Color(0x99101820),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0x55FFFFFF)),
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _backBtn({required VoidCallback onPressed}) {
    return Tooltip(
      message: 'Back',
      child: _glassHit(
        onTap: onPressed,
        radius: 22,
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Icon(Icons.chevron_left_rounded, color: Colors.white, size: 28),
        ),
      ),
    );
  }

  Widget _miniBtn({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
    bool emphasized = false,
  }) {
    return Material(
      color: Colors.transparent,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          foregroundColor: emphasized ? const Color(0xFF151515) : Colors.white,
          backgroundColor:
              emphasized ? Colors.white : const Color(0x99000000),
          padding: const EdgeInsets.all(8),
          minimumSize: const Size(40, 40),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: const CircleBorder(
            side: BorderSide(color: Color(0x55FFFFFF)),
          ),
        ),
        icon: Icon(icon, size: 20),
      ),
    );
  }

  Widget _glassHit({
    required Widget child,
    required double radius,
    VoidCallback? onTap,
  }) {
    final body = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xB014181E),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: const Color(0x55FFFFFF)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x66000000),
                blurRadius: 16,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: child,
        ),
      ),
    );
    if (onTap == null) return body;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        child: body,
      ),
    );
  }
}

class _Sample {
  const _Sample({
    required this.roll,
    required this.pitch,
    required this.height,
  });
  final double roll;
  final double pitch;
  final double height;
}

class _HorizonPainter extends CustomPainter {
  _HorizonPainter({required this.rollDeg, required this.pitchDeg});

  final double rollDeg;
  final double pitchDeg;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = math.min(size.width, size.height) / 2 - 8;

    final ring = Paint()
      ..shader = SweepGradient(colors: _igSweep).createShader(
        Rect.fromCircle(center: c, radius: r + 6),
      )
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4;
    canvas.drawCircle(c, r + 4, ring);

    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: c, radius: r)));
    canvas.translate(c.dx, c.dy);
    canvas.rotate(-rollDeg * math.pi / 180);
    final pitchPx = (pitchDeg.clamp(-45.0, 45.0) / 45.0) * r * 0.85;
    canvas.translate(0, pitchPx);

    canvas.drawRect(
      Rect.fromLTWH(-r * 3, -r * 3, r * 6, r * 3),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF4F8FD6), Color(0xFF7EC4E8)],
        ).createShader(Rect.fromLTWH(-r * 3, -r * 3, r * 6, r * 3)),
    );
    canvas.drawRect(
      Rect.fromLTWH(-r * 3, 0, r * 6, r * 3),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFC48A3A), Color(0xFF6B4A1E)],
        ).createShader(Rect.fromLTWH(-r * 3, 0, r * 6, r * 3)),
    );

    final ladder = Paint()
      ..color = Colors.white
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    for (var deg = -40; deg <= 40; deg += 10) {
      if (deg == 0) continue;
      final y = -(deg / 45.0) * r * 0.85;
      final w = deg.abs() % 20 == 0 ? r * 0.28 : r * 0.16;
      canvas.drawLine(Offset(-w, y), Offset(w, y), ladder);
    }
    canvas.drawLine(
      Offset(-r, 0),
      Offset(r, 0),
      Paint()
        ..color = Colors.white
        ..strokeWidth = 2,
    );
    canvas.restore();

    final bank = Paint()
      ..color = Colors.white
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    for (final deg in [-60, -30, 0, 30, 60]) {
      final a = -deg * math.pi / 180 - math.pi / 2;
      final inner = r - 2;
      final outer = r + (deg == 0 ? 7 : 5);
      canvas.drawLine(
        c + Offset(math.cos(a) * inner, math.sin(a) * inner),
        c + Offset(math.cos(a) * outer, math.sin(a) * outer),
        bank,
      );
    }

    final wing = Paint()
      ..color = _igPink
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(c.dx - r * 0.58, c.dy), Offset(c.dx - 7, c.dy), wing);
    canvas.drawLine(Offset(c.dx + 7, c.dy), Offset(c.dx + r * 0.58, c.dy), wing);
    canvas.drawCircle(c, 3.4, Paint()..color = Colors.white);
    canvas.drawLine(
      Offset(c.dx, c.dy),
      Offset(c.dx, c.dy + r * 0.18),
      wing,
    );
  }

  @override
  bool shouldRepaint(covariant _HorizonPainter old) =>
      old.rollDeg != rollDeg || old.pitchDeg != pitchDeg;
}

class _StripPainter extends CustomPainter {
  _StripPainter({required this.samples});

  final List<_Sample> samples;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = const Color(0xFF101820));

    final grid = Paint()
      ..color = const Color(0x22FFFFFF)
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(8, y), Offset(size.width - 8, y), grid);
    }

    const legend = TextStyle(color: Color(0xCCFFFFFF), fontSize: 8);
    final tp = TextPainter(textDirection: TextDirection.ltr);
    void tag(String s, Color c, double x) {
      canvas.drawCircle(Offset(x, 7), 2.4, Paint()..color = c);
      tp.text = TextSpan(text: ' $s', style: legend);
      tp.layout();
      tp.paint(canvas, Offset(x + 4, 2));
    }

    tag('R', _igOrange, 6);
    tag('P', _igPink, 32);
    tag('H', _igPurple, 56);

    if (samples.length < 2) return;
    _stroke(canvas, size, (s) => s.roll, _igOrange, 40, 1.2);
    _stroke(canvas, size, (s) => s.pitch, _igPink, 40, 1.2);
    _stroke(canvas, size, (s) => s.height, _igPurple, 6, 1.6);
  }

  void _stroke(
    Canvas canvas,
    Size size,
    double Function(_Sample) pick,
    Color color,
    double span,
    double width,
  ) {
    final path = Path();
    final n = samples.length;
    for (var i = 0; i < n; i++) {
      final x = 6 + (size.width - 12) * i / (n - 1);
      final v = pick(samples[i]).clamp(-span, span);
      final y = 14 + (size.height - 20) * (0.5 - v / (span * 2));
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _StripPainter old) => true;
}
