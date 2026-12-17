import 'dart:math' as math;

import '../maps/flight_path.dart';

/// One-shot request from Logs → GPS 3D (shell increments [requestId]).
class SdFlightReplayRequest {
  const SdFlightReplayRequest({
    required this.requestId,
    required this.label,
    required this.path,
  });

  final int requestId;
  final String label;
  final SdFlightPath path;
}

/// One SD CSV flight turned into map/3D path samples.
class SdFlightPath {
  const SdFlightPath({
    required this.points,
    this.rollDeg = 0,
    this.pitchDeg = 0,
    this.yawDeg = 0,
  });

  final List<FlightPathPoint> points;
  final double rollDeg;
  final double pitchDeg;
  final double yawDeg;

  bool get isEmpty => points.isEmpty;
}

/// Builds an ENU ribbon from an SD flight CSV (`lat_e7` / `lon_e7` / height).
class SdFlightPathParser {
  static const _earthM = 6371000.0;
  static const _maxPoints = 8000;

  /// Header columns from Fuselage SD dump (`kSdCsvHeader`).
  static const _lat = 'lat_e7';
  static const _lon = 'lon_e7';
  static const _altMm = 'alt_mm';
  static const _zM = 'z_m';
  static const _gpsFix = 'gps_fix';
  static const _roll = 'roll';
  static const _pitch = 'pitch';
  static const _yaw = 'yaw';
  static const _tMs = 't_ms';

  /// Returns an empty path when there are no usable GPS rows.
  static SdFlightPath parse(String csvBody) {
    final lines = csvBody
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.isEmpty) return const SdFlightPath(points: []);

    var start = 0;
    Map<String, int>? cols;
    final headerLow = lines.first.toLowerCase();
    if (headerLow.contains('lat_e7') && headerLow.contains('lon_e7')) {
      cols = _indexHeader(lines.first);
      start = 1;
    } else {
      // Firmware sometimes omits the header — use the known column order.
      cols = _indexHeader(
        't_ms,seq,armed,roll,pitch,yaw,gx,gy,gz,bp_pa,z_m,z_raw,ah_en,ah_act,'
        'tgt,err,dU,i_us,base_us,ch_roll,ch_pitch,ch_thr,ch_yaw,ch_arm,ch_alt,'
        'gps_fix,lat_e7,lon_e7,alt_mm,vn_cms,ve_cms,vd_cms,sats,m1,m2,m3,m4',
      );
    }

    final iLat = cols[_lat];
    final iLon = cols[_lon];
    if (iLat == null || iLon == null) {
      return const SdFlightPath(points: []);
    }
    final iAlt = cols[_altMm];
    final iZ = cols[_zM];
    final iFix = cols[_gpsFix];
    final iRoll = cols[_roll];
    final iPitch = cols[_pitch];
    final iYaw = cols[_yaw];
    final iT = cols[_tMs];

    double? oLat;
    double? oLon;
    final out = <FlightPathPoint>[];
    double lastRoll = 0;
    double lastPitch = 0;
    double lastYaw = 0;

    for (var i = start; i < lines.length; i++) {
      final parts = _splitCsv(lines[i]);
      if (parts.length <= iLat || parts.length <= iLon) continue;

      if (iFix != null && iFix < parts.length) {
        final fix = int.tryParse(parts[iFix]);
        if (fix != null && fix <= 0) continue;
      }

      final latE7 = int.tryParse(parts[iLat]) ?? double.tryParse(parts[iLat]);
      final lonE7 = int.tryParse(parts[iLon]) ?? double.tryParse(parts[iLon]);
      if (latE7 == null || lonE7 == null) continue;
      if (latE7 == 0 && lonE7 == 0) continue;

      final lat = latE7 / 1e7;
      final lon = lonE7 / 1e7;
      if (lat.abs() > 90 || lon.abs() > 180) continue;

      oLat ??= lat;
      oLon ??= lon;

      double up = 0;
      if (iZ != null && iZ < parts.length) {
        up = double.tryParse(parts[iZ]) ?? 0;
      } else if (iAlt != null && iAlt < parts.length) {
        final mm = double.tryParse(parts[iAlt]);
        if (mm != null) up = mm / 1000.0;
      }

      var at = DateTime.fromMillisecondsSinceEpoch(0);
      if (iT != null && iT < parts.length) {
        final ms = int.tryParse(parts[iT]);
        if (ms != null) {
          at = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
        }
      }

      if (iRoll != null && iRoll < parts.length) {
        lastRoll = double.tryParse(parts[iRoll]) ?? lastRoll;
      }
      if (iPitch != null && iPitch < parts.length) {
        lastPitch = double.tryParse(parts[iPitch]) ?? lastPitch;
      }
      if (iYaw != null && iYaw < parts.length) {
        lastYaw = double.tryParse(parts[iYaw]) ?? lastYaw;
      }

      final east = _eastM(lat, lon, oLat, oLon);
      final north = _northM(lat, oLat);
      out.add(
        FlightPathPoint(
          lat: lat,
          lon: lon,
          eastM: east,
          northM: north,
          upM: up,
          at: at,
        ),
      );
    }

    if (out.length > _maxPoints) {
      // Keep endpoints; thin the middle evenly.
      final step = out.length / _maxPoints;
      final thin = <FlightPathPoint>[];
      for (var i = 0; i < _maxPoints - 1; i++) {
        thin.add(out[(i * step).floor()]);
      }
      thin.add(out.last);
      return SdFlightPath(
        points: thin,
        rollDeg: lastRoll,
        pitchDeg: lastPitch,
        yawDeg: lastYaw,
      );
    }

    return SdFlightPath(
      points: out,
      rollDeg: lastRoll,
      pitchDeg: lastPitch,
      yawDeg: lastYaw,
    );
  }

  static Map<String, int> _indexHeader(String header) {
    final parts = _splitCsv(header);
    final map = <String, int>{};
    for (var i = 0; i < parts.length; i++) {
      map[parts[i].trim().toLowerCase()] = i;
    }
    return map;
  }

  static List<String> _splitCsv(String line) => line.split(',');

  static double _eastM(double lat, double lon, double oLat, double oLon) {
    final dLon = (lon - oLon) * math.pi / 180;
    return dLon * _earthM * math.cos(oLat * math.pi / 180);
  }

  static double _northM(double lat, double oLat) {
    return (lat - oLat) * math.pi / 180 * _earthM;
  }
}
