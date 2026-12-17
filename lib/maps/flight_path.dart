import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../link/mav_session.dart';
import '../logs/live_log_assembler.dart';
import '../mavlink/mavlink_v2.dart';

/// One sample on the armed flight path (map + 3D ribbon).
class FlightPathPoint {
  const FlightPathPoint({
    required this.lat,
    required this.lon,
    required this.eastM,
    required this.northM,
    required this.upM,
    required this.at,
  });

  final double lat;
  final double lon;
  final double eastM;
  final double northM;
  final double upM;
  final DateTime at;

  LatLng get latLng => LatLng(lat, lon);
}

/// Shared armed-track store for the GPS map and the 3D path page.
///
/// Every armed GPS sample is kept (lat, lon, height). Speed on the HUD is
/// ground speed from successive GPS positions — not firmware vx/vy — so a
/// real FC that leaves those fields at 0 still matches the drawn path.
class FlightPathRecorder extends ChangeNotifier {
  FlightPathRecorder();

  static const _maxJumpM = 30.0;
  static const _maxPoints = 8000;
  static const _earthM = 6371000.0;
  static const _dupM = 0.02;
  static const _pairWindow = Duration(milliseconds: 80);

  final List<FlightPathPoint> points = <FlightPathPoint>[];

  /// Live AltHold mark — set while `AH act=1`, cleared when AltHold goes off.
  FlightPathPoint? altHoldMark;

  /// Live Position Hold mark — set while `PH act=1`, cleared when PH / POS OFF.
  FlightPathPoint? posHoldMark;

  LatLng? here;
  double? originLat;
  double? originLon;
  bool armed = false;
  bool paused = false;
  double rollDeg = 0;
  double pitchDeg = 0;
  /// Map / 3D-path heading from Live Log `H` (always on the line).
  /// Not ATTITUDE yaw.
  double yawDeg = 0;
  double? heightM;
  double speedMs = 0;
  bool altHoldOn = false;
  bool posHoldOn = false;
  double? ahTgtM;

  /// True while showing an SD CSV flight on the 3D path (not live track).
  bool sdReplayActive = false;

  /// Height for the GPS-map AltHold card: live-log `Z`, else GPS relative alt.
  double? get currentHeightM => _logZM ?? heightM;

  /// Current GPS position in metres east / north / up from the path origin.
  double get craftEastM =>
      here == null ? 0 : _eastM(here!.latitude, here!.longitude);
  double get craftNorthM => here == null ? 0 : _northM(here!.latitude);
  double get craftUpM => heightM ?? 0;

  StreamSubscription<FcGpsState>? _gpsSub;
  StreamSubscription<Heartbeat>? _hbSub;
  StreamSubscription<Attitude>? _attSub;
  StreamSubscription<String>? _liveSub;
  DateTime? _lastTrackAt;
  DateTime? _speedAt;
  double? _speedEastM;
  double? _speedNorthM;
  double? _logZM;

  void bind(MavSession? session) {
    _gpsSub?.cancel();
    _hbSub?.cancel();
    _attSub?.cancel();
    _liveSub?.cancel();
    _gpsSub = null;
    _hbSub = null;
    _attSub = null;
    _liveSub = null;
    if (session == null) {
      _resetAll();
      notifyListeners();
      return;
    }

    armed = session.armed;
    final att = session.lastAttitude;
    if (att != null) {
      rollDeg = att.rollDeg;
      pitchDeg = att.pitchDeg;
    }
    final lastLog = session.lastLiveLogLine;
    if (lastLog != null) _applyLiveLog(lastLog);
    _hbSub = session.heartbeats.listen(_onHeartbeat);
    _attSub = session.attitudes.listen(_onAttitude);
    _liveSub = session.liveLogLines.listen(_onLiveLog);
    final last = session.lastGps;
    if (last != null) _onGps(last);
    _gpsSub = session.gpsStates.listen(_onGps);
  }

  void setPaused(bool value) {
    if (paused == value) return;
    paused = value;
    notifyListeners();
  }

  /// Clears the ribbon. If still armed, keeps the current point as the start.
  /// In SD replay, only empties the loaded track (does not touch live GPS).
  void clear() {
    points.clear();
    _lastTrackAt = null;
    _speedAt = null;
    _speedEastM = null;
    _speedNorthM = null;
    if (sdReplayActive) {
      notifyListeners();
      return;
    }
    originLat = here?.latitude;
    originLon = here?.longitude;
    if (armed && here != null) {
      points.add(_pointAt(here!.latitude, here!.longitude, heightM ?? 0));
    }
    _relatchHoldMarks();
    notifyListeners();
  }

  /// Load a downloaded SD flight into the 3D/map ribbon. Live samples pause.
  void loadSdReplay({
    required List<FlightPathPoint> track,
    double roll = 0,
    double pitch = 0,
    double yaw = 0,
  }) {
    sdReplayActive = true;
    paused = true;
    points
      ..clear()
      ..addAll(track);
    _clearHoldMarks();
    _lastTrackAt = null;
    _speedAt = null;
    _speedEastM = null;
    _speedNorthM = null;
    speedMs = 0;
    _logZM = null;
    ahTgtM = null;
    rollDeg = roll;
    pitchDeg = pitch;
    yawDeg = yaw;
    if (track.isEmpty) {
      here = null;
      originLat = null;
      originLon = null;
      heightM = null;
    } else {
      originLat = track.first.lat;
      originLon = track.first.lon;
      here = track.last.latLng;
      heightM = track.last.upM;
    }
    notifyListeners();
  }

  /// Leave SD replay and resume the live GPS track from [session].
  void exitSdReplay(MavSession? session) {
    if (!sdReplayActive) return;
    sdReplayActive = false;
    paused = false;
    _resetAll();
    bind(session);
  }

  @override
  void dispose() {
    _gpsSub?.cancel();
    _hbSub?.cancel();
    _attSub?.cancel();
    _liveSub?.cancel();
    super.dispose();
  }

  void _resetAll() {
    points.clear();
    _clearHoldMarks();
    here = null;
    originLat = null;
    originLon = null;
    armed = false;
    paused = false;
    sdReplayActive = false;
    rollDeg = 0;
    pitchDeg = 0;
    yawDeg = 0;
    heightM = null;
    speedMs = 0;
    altHoldOn = false;
    posHoldOn = false;
    ahTgtM = null;
    _lastTrackAt = null;
    _speedAt = null;
    _speedEastM = null;
    _speedNorthM = null;
    _logZM = null;
  }

  void _onHeartbeat(Heartbeat hb) {
    if (sdReplayActive) {
      armed = hb.armed;
      notifyListeners();
      return;
    }
    final wasArmed = armed;
    armed = hb.armed;
    if (!wasArmed && hb.armed) {
      points.clear();
      _clearHoldMarks();
      _lastTrackAt = null;
      _speedAt = null;
      _speedEastM = null;
      _speedNorthM = null;
      speedMs = 0;
      paused = false;
      originLat = here?.latitude;
      originLon = here?.longitude;
      if (here != null) {
        points.add(_pointAt(here!.latitude, here!.longitude, heightM ?? 0));
      }
    }
    notifyListeners();
  }

  void _onAttitude(Attitude a) {
    if (sdReplayActive) return;
    rollDeg = a.rollDeg;
    pitchDeg = a.pitchDeg;
    notifyListeners();
  }

  void _onLiveLog(String line) {
    if (sdReplayActive) return;
    if (_applyLiveLog(line)) notifyListeners();
  }

  /// Live Log height, sticky AH/PH, compass `H`.
  /// Returns true when something the map/3D views should redraw.
  bool _applyLiveLog(String line) {
    final f = LiveLogFields.parse(line);
    var changed = false;
    if (f.zM != null) {
      _logZM = f.zM;
      changed = true;
    }
    if (f.headingDeg != null) {
      yawDeg = f.headingDeg!;
      changed = true;
    }
    if (f.tgt != null) {
      ahTgtM = f.tgt;
      changed = true;
    }

    if (f.ahAct != null) {
      changed = _setAltHold(f.ahAct != 0) || changed;
    }
    if (f.posOff) {
      changed = _setPosHold(false) || changed;
    } else if (f.phAct != null) {
      changed = _setPosHold(f.phAct != 0) || changed;
    }
    return changed;
  }

  void _clearHoldMarks() {
    altHoldMark = null;
    posHoldMark = null;
    altHoldOn = false;
    posHoldOn = false;
  }

  bool _setAltHold(bool on) {
    if (on == altHoldOn && (on ? altHoldMark != null : altHoldMark == null)) {
      return false;
    }
    altHoldOn = on;
    if (!on) {
      altHoldMark = null;
      return true;
    }
    altHoldMark ??= _markHere();
    return true;
  }

  bool _setPosHold(bool on) {
    if (on == posHoldOn && (on ? posHoldMark != null : posHoldMark == null)) {
      return false;
    }
    posHoldOn = on;
    if (!on) {
      posHoldMark = null;
      return true;
    }
    posHoldMark ??= _markHere();
    return true;
  }

  FlightPathPoint? _markHere() {
    if (here == null) return null;
    return _pointAt(here!.latitude, here!.longitude, heightM ?? 0);
  }

  void _relatchHoldMarks() {
    final ah = altHoldMark;
    if (ah != null) {
      altHoldMark = _pointAt(ah.lat, ah.lon, ah.upM);
    }
    final ph = posHoldMark;
    if (ph != null) {
      posHoldMark = _pointAt(ph.lat, ph.lon, ph.upM);
    }
  }

  void _onGps(FcGpsState g) {
    if (sdReplayActive) return;
    if (!g.hasValidLatLon) return;
    final lat = g.latDeg!;
    final lon = g.lonDeg!;
    here = LatLng(lat, lon);
    if (g.relativeAltM != null) {
      heightM = g.relativeAltM;
    } else if (_logZM != null) {
      heightM = _logZM;
    }

    originLat ??= lat;
    originLon ??= lon;
    if (altHoldOn && altHoldMark == null) altHoldMark = _markHere();
    if (posHoldOn && posHoldMark == null) posHoldMark = _markHere();
    final now = DateTime.now();
    _updateSpeedFromGps(lat, lon, now);

    if (!armed || paused) {
      notifyListeners();
      return;
    }

    final up = heightM ?? 0;
    final next = _pointAt(lat, lon, up);
    final last = points.isEmpty ? null : points.last;
    if (last != null) {
      final d = _distM(last, next);
      if (d > _maxJumpM) {
        notifyListeners();
        return;
      }
      // RAW then GLOBAL often arrive as a pair. Keep one sample: replace
      // with the later message so height from GLOBAL is the one we draw.
      if (_lastTrackAt != null &&
          now.difference(_lastTrackAt!) < _pairWindow) {
        points[points.length - 1] = next;
        _lastTrackAt = now;
        notifyListeners();
        return;
      }
      if (d < _dupM) {
        if ((next.upM - last.upM).abs() >= 0.01) {
          points[points.length - 1] = next;
        }
        notifyListeners();
        return;
      }
    }

    _lastTrackAt = now;
    points.add(next);
    if (points.length > _maxPoints) {
      points.removeRange(0, points.length - _maxPoints);
    }
    notifyListeners();
  }

  void _updateSpeedFromGps(double lat, double lon, DateTime now) {
    final east = _eastM(lat, lon);
    final north = _northM(lat);
    final prevAt = _speedAt;
    final prevE = _speedEastM;
    final prevN = _speedNorthM;
    if (prevAt != null && prevE != null && prevN != null) {
      final dt = now.difference(prevAt).inMilliseconds / 1000.0;
      if (dt >= 0.05) {
        final de = east - prevE;
        final dn = north - prevN;
        final inst = math.sqrt(de * de + dn * dn) / dt;
        final clipped = inst.clamp(0.0, 40.0);
        speedMs = speedMs * 0.65 + clipped * 0.35;
      }
    }
    _speedAt = now;
    _speedEastM = east;
    _speedNorthM = north;
  }

  FlightPathPoint _pointAt(double lat, double lon, double upM) {
    return FlightPathPoint(
      lat: lat,
      lon: lon,
      eastM: _eastM(lat, lon),
      northM: _northM(lat),
      upM: upM,
      at: DateTime.now(),
    );
  }

  double _eastM(double lat, double lon) {
    final oLat = originLat ?? lat;
    final oLon = originLon ?? lon;
    final dLon = (lon - oLon) * math.pi / 180;
    return dLon * _earthM * math.cos(oLat * math.pi / 180);
  }

  double _northM(double lat) {
    final oLat = originLat ?? lat;
    return (lat - oLat) * math.pi / 180 * _earthM;
  }

  static double _distM(FlightPathPoint a, FlightPathPoint b) {
    final de = b.eastM - a.eastM;
    final dn = b.northM - a.northM;
    final du = b.upM - a.upM;
    return math.sqrt(de * de + dn * dn + du * du);
  }
}
