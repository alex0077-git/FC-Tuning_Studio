import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../link/mav_session.dart';
import '../maps/flight_path.dart';
import 'flight_path_3d_screen.dart';

/// GPS map from MAVLink GLOBAL_POSITION_INT + GPS_RAW_INT (not Live Log).
/// Street / satellite TileLayer settings match FC-Frontend [MapTileLayer].
/// Marker heading follows Live Log `H` (compass). Not ATTITUDE yaw.
/// Flight track records only while armed. Refresh clears the track.
class GpsScreen extends StatefulWidget {
  const GpsScreen({super.key, required this.session});

  final MavSession? session;

  @override
  State<GpsScreen> createState() => _GpsScreenState();
}

class _GpsScreenState extends State<GpsScreen> {
  final _map = MapController();
  final FlightPathRecorder _path = FlightPathRecorder();
  LatLng? _lastMoved;
  bool _show3d = false;

  /// Default Esri World Imagery — same satellite source as FC-Frontend.
  bool _satellite = true;

  /// Same URLs / UA as FC-Frontend [MapTileLayer] — network only, no cache.
  static const _streetUrl =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  static const _satelliteUrl =
      'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}';
  static const _userAgentPackage = 'fc_frontend';
  static const _fallbackCenter = LatLng(12.9716, 77.5946);

  @override
  void initState() {
    super.initState();
    _path.addListener(_onPath);
    _path.bind(widget.session);
  }

  @override
  void didUpdateWidget(covariant GpsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session) {
      _path.bind(widget.session);
    }
  }

  @override
  void dispose() {
    _path.removeListener(_onPath);
    _path.dispose();
    _map.dispose();
    super.dispose();
  }

  void _onPath() {
    if (!mounted) return;
    setState(() {});
    final here = _path.here;
    if (here == null) return;
    if (_lastMoved != null &&
        _lastMoved!.latitude == here.latitude &&
        _lastMoved!.longitude == here.longitude) {
      return;
    }
    _lastMoved = here;
    try {
      _map.move(here, _map.camera.zoom);
    } catch (_) {}
  }

  void _open3d() => setState(() => _show3d = true);

  Widget _overlayBtn({
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
  }) {
    return Material(
      color: Colors.transparent,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          foregroundColor: Colors.white,
          backgroundColor: const Color(0x66000000),
          disabledForegroundColor: Colors.white38,
          padding: const EdgeInsets.all(10),
        ),
        icon: Icon(icon, size: 22),
      ),
    );
  }

  Widget _heightCard() {
    String fmt(double? v) =>
        v == null ? '—' : v.toStringAsFixed(2);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0x99000000),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0x55FFFFFF)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 10, 6),
        child: DefaultTextStyle(
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w600,
            height: 1.25,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('TGT  ${fmt(_path.ahTgtM)} m'),
              Text('CUR  ${fmt(_path.currentHeightM)} m'),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final here = _path.here;
    final center = here ?? _fallbackCenter;
    final trackPts = [for (final p in _path.points) p.latLng];
    final yawRad = _path.yawDeg * 3.141592653589793 / 180;
    final holdPt = _path.posHoldMark?.latLng;

    if (_show3d) {
      return FlightPath3dScreen(
        path: _path,
        onBack: () => setState(() => _show3d = false),
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        FlutterMap(
          mapController: _map,
          options: MapOptions(
            initialCenter: center,
            initialZoom: 16,
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
            ),
            backgroundColor: const Color(0xFF1A1A1A),
          ),
          children: [
            if (_satellite)
              TileLayer(
                urlTemplate: _satelliteUrl,
                userAgentPackageName: _userAgentPackage,
              )
            else
              TileLayer(
                urlTemplate: _streetUrl,
                userAgentPackageName: _userAgentPackage,
              ),
            if (holdPt != null)
              CircleLayer(
                circles: [
                  CircleMarker(
                    point: holdPt,
                    radius: 2,
                    useRadiusInMeter: true,
                    color: const Color(0x3300C853),
                    borderColor: const Color(0xFF00C853),
                    borderStrokeWidth: 2,
                  ),
                ],
              ),
            if (trackPts.length >= 2)
              PolylineLayer(
                polylines: [
                  Polyline(
                    points: trackPts,
                    color: const Color(0xCC0A1628),
                    strokeWidth: 5.5,
                    borderStrokeWidth: 0,
                    strokeCap: StrokeCap.round,
                    strokeJoin: StrokeJoin.round,
                  ),
                  Polyline(
                    points: trackPts,
                    color: const Color(0xFFE8F4FF),
                    strokeWidth: 2.25,
                    borderStrokeWidth: 0,
                    strokeCap: StrokeCap.round,
                    strokeJoin: StrokeJoin.round,
                  ),
                ],
              ),
            if (here != null)
              MarkerLayer(
                markers: [
                  Marker(
                    point: here,
                    width: 40,
                    height: 40,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xE0E53935),
                        border: Border.all(
                          color: Colors.white,
                          width: 2.5,
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x66000000),
                            blurRadius: 4,
                            offset: Offset(0, 1),
                          ),
                        ],
                      ),
                      child: Transform.rotate(
                        // Same as FC-Frontend: icon points north at 0°.
                        angle: yawRad,
                        child: const Icon(
                          Icons.navigation,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
        // 3D path — top left. AltHold height sits under it.
        Positioned(
          left: 12,
          top: 12,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _overlayBtn(
                icon: Icons.threed_rotation,
                tooltip: '3D flight path',
                onPressed: _open3d,
              ),
              if (_path.altHoldOn) ...[
                const SizedBox(height: 8),
                _heightCard(),
              ],
            ],
          ),
        ),
        // Map style — bottom left (transparent over map).
        Positioned(
          left: 12,
          bottom: 12,
          child: _overlayBtn(
            icon: _satellite ? Icons.map : Icons.satellite_alt,
            tooltip: _satellite ? 'Street' : 'Satellite',
            onPressed: () => setState(() => _satellite = !_satellite),
          ),
        ),
        // Refresh track — top right (transparent over map).
        Positioned(
          right: 12,
          top: 12,
          child: _overlayBtn(
            icon: Icons.refresh,
            tooltip: 'Clear track',
            onPressed: _path.points.isEmpty ? null : _path.clear,
          ),
        ),
      ],
    );
  }
}
