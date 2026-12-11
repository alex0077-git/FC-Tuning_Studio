import 'package:flutter/material.dart';

/// Placeholder when WebView is not available.
class FlightPath3dHost extends StatefulWidget {
  const FlightPath3dHost({
    super.key,
    required this.points,
    required this.eastM,
    required this.northM,
    required this.upM,
    required this.yawDeg,
    required this.speedMs,
    this.altHoldMarks = const [],
    this.posHoldMarks = const [],
  });

  final List<List<double>> points;
  final double eastM;
  final double northM;
  final double upM;
  final double yawDeg;
  final double speedMs;
  final List<List<double>> altHoldMarks;
  final List<List<double>> posHoldMarks;

  @override
  State<FlightPath3dHost> createState() => FlightPath3dHostState();
}

class FlightPath3dHostState extends State<FlightPath3dHost> {
  void resetCamera() {}

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
          color: Color(0xFF141414),
      child: Center(
        child: Text(
          '3D flight path runs on Windows / Android.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Color(0xFFE8EEF2)),
        ),
      ),
    );
  }
}
