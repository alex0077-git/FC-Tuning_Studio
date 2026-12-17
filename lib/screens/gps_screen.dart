import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../link/mav_session.dart';
import '../logs/sd_flight_path.dart';
import '../maps/flight_path.dart';
import 'flight_path_3d_screen.dart';

/// GPS map from MAVLink GLOBAL_POSITION_INT + GPS_RAW_INT (not Live Log).
/// Street / satellite TileLayer settings match FC-Frontend [MapTileLayer].
/// Marker heading follows Live Log `H` (compass). Not ATTITUDE yaw.
/// Flight track records only while armed. Refresh clears the track.
/// Optional [sdReplay] draws an SD CSV flight on the satellite map;
/// the 3D ribbon stays available via the top-left button.
class GpsScreen extends StatefulWidget {
  const GpsScreen({
    super.key,
    required this.session,
    this.sdReplay,
    this.onSdReplayFinished,
  });

  final MavSession? session;
  final SdFlightReplayRequest? sdReplay;
  final VoidCallback? onSdReplayFinished;

  @override
  State<GpsScreen> createState() => _GpsScreenState();
}

class _GpsScreenState extends State<GpsScreen> {
  final _map = MapController();
  final FlightPathRecorder _path = FlightPathRecorder();
  LatLng? _lastMoved;
  bool _show3d = false;
  int? _appliedReplayId;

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
    _applySdReplayIfNeeded();
  }

  @override
  void didUpdateWidget(covariant GpsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session && !_path.sdReplayActive) {
      _path.bind(widget.session);
    }
    _applySdReplayIfNeeded();
  }

  @override
  void dispose() {
    _path.removeListener(_onPath);
    _path.dispose();
    _map.dispose();
    super.dispose();
  }

  void _applySdReplayIfNeeded() {
    final r = widget.sdReplay;
    if (r == null) return;
    if (r.requestId == _appliedReplayId) return;
    if (r.path.isEmpty) return;
    _appliedReplayId = r.requestId;
    _path.loadSdReplay(
      track: r.path.points,
      roll: r.path.rollDeg,
      pitch: r.path.pitchDeg,
      yaw: r.path.yawDeg,
    );
    // Satellite map first — 3D is optional via the ribbon button.
    setState(() {
      _satellite = true;
      _show3d = false;
      _lastMoved = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_path.sdReplayActive) return;
      _fitTrackToMap();
    });
  }

  void _close3d() {
    // Back from 3D keeps the SD path on the satellite map.
    setState(() => _show3d = false);
    if (_path.sdReplayActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_path.sdReplayActive) return;
        _fitTrackToMap();
      });
    }
  }

  void _exitSdReplay() {
    if (!_path.sdReplayActive) return;
    setState(() => _show3d = false);
    _path.exitSdReplay(widget.session);
    widget.onSdReplayFinished?.call();
  }

  void _fitTrackToMap() {
    final pts = _path.points;
    if (pts.isEmpty) return;
    try {
      if (pts.length == 1) {
        _map.move(pts.first.latLng, 17);
        return;
      }
      var minLat = pts.first.lat;
      var maxLat = pts.first.lat;
      var minLon = pts.first.lon;
      var maxLon = pts.first.lon;
      for (final p in pts) {
        if (p.lat < minLat) minLat = p.lat;
        if (p.lat > maxLat) maxLat = p.lat;
        if (p.lon < minLon) minLon = p.lon;
        if (p.lon > maxLon) maxLon = p.lon;
      }
      // Tiny pad so a near-stationary hover still frames.
      if ((maxLat - minLat).abs() < 1e-6) {
        minLat -= 0.00015;
        maxLat += 0.00015;
      }
      if ((maxLon - minLon).abs() < 1e-6) {
        minLon -= 0.00015;
        maxLon += 0.00015;
      }
      _map.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds(
            LatLng(minLat, minLon),
            LatLng(maxLat, maxLon),
          ),
          padding: const EdgeInsets.all(48),
          maxZoom: 18,
        ),
      );
    } catch (_) {}
  }

  void _onPath() {
    if (!mounted) return;
    setState(() {});
    // SD replay: keep the fitted overview — do not chase the end marker.
    if (_path.sdReplayActive) return;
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
        title: _path.sdReplayActive
            ? (widget.sdReplay?.label ?? 'SD flight path')
            : null,
        onBack: _close3d,
      );
    }

    final sdLabel = _path.sdReplayActive
        ? (widget.sdReplay?.label ?? 'SD flight path')
        : null;
    final startPt =
        trackPts.length >= 2 ? trackPts.first : null;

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
                    color: const Color(0x6600C853),
                    borderColor: const Color(0xFF00E676),
                    borderStrokeWidth: 4,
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
            MarkerLayer(
              markers: [
                if (startPt != null)
                  Marker(
                    point: startPt,
                    width: 14,
                    height: 14,
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFF66BB6A),
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                    ),
                  ),
                if (here != null)
                  Marker(
                    point: here,
                    width: 28,
                    height: 28,
                    child: Transform.rotate(
                      // Same as FC-Frontend: icon points north at 0°.
                      angle: yawRad,
                      child: const Icon(
                        Icons.navigation,
                        color: Colors.white,
                        size: 22,
                        shadows: [
                          Shadow(color: Color(0xCC000000), blurRadius: 4),
                        ],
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
        if (sdLabel != null)
          Positioned(
            left: 64,
            right: 64,
            top: 12,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0x99000000),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0x55FFFFFF)),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        sdLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _exitSdReplay,
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 28),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text('Close'),
                    ),
                  ],
                ),
              ),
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
        // Refresh / exit SD track — top right.
        Positioned(
          right: 12,
          top: 12,
          child: _overlayBtn(
            icon: Icons.refresh,
            tooltip: _path.sdReplayActive ? 'Exit SD path' : 'Clear track',
            onPressed: _path.sdReplayActive
                ? _exitSdReplay
                : (_path.points.isEmpty ? null : _path.clear),
          ),
        ),
      ],
    );
  }
}
