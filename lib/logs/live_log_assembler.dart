/// Reassembles FC chunked STATUSTEXT live-log lines (`+` continue / `=` end).
class LiveLogAssembler {
  String _acc = '';

  /// Returns a complete log line when a final `=` chunk arrives; otherwise null.
  String? pushChunk(String text) {
    if (text.isEmpty) return null;
    final mark = text.codeUnitAt(0);
    final body = text.length > 1 ? text.substring(1) : '';
    if (mark == 0x2B) {
      // '+'
      _acc += body;
      return null;
    }
    if (mark == 0x3D) {
      // '='
      _acc += body;
      final line = _acc.trim();
      _acc = '';
      return line.isEmpty ? null : line;
    }
    // Ignore non-live-log STATUSTEXT.
    return null;
  }

  void reset() => _acc = '';
}

/// Parsed fields from one reassembled VCP-style status line.
class LiveLogFields {
  const LiveLogFields({
    this.mode,
    this.seq,
    this.armed,
    this.gx,
    this.gy,
    this.gz,
    this.roll,
    this.pitch,
    this.yaw,
    this.bpPa,
    this.tempC,
    this.zM,
    this.zRaw,
    this.ahEn,
    this.ahAct,
    this.tgt,
    this.err,
    this.dU,
    this.iUs,
    this.m1,
    this.m2,
    this.m3,
    this.m4,
    this.gpsFix,
    this.sats,
    this.latDeg,
    this.lonDeg,
    this.headingDeg,
    this.phEn,
    this.phAct,
    this.phNorthM,
    this.phEastM,
    this.posOff = false,
    this.magOn,
    this.magGood,
    this.magFused,
  });

  final String? mode;
  final int? seq;
  final bool? armed;
  final double? gx;
  final double? gy;
  final double? gz;
  final double? roll;
  final double? pitch;
  final double? yaw;
  final double? bpPa;
  final double? tempC;
  final double? zM;
  final double? zRaw;
  final int? ahEn;
  final int? ahAct;
  final double? tgt;
  final double? err;
  final double? dU;
  final double? iUs;
  final int? m1;
  final int? m2;
  final int? m3;
  final int? m4;
  final int? gpsFix;
  final int? sats;

  /// Decimal degrees from Live Log `lat=` / `lon=` (null until FC sends them).
  final double? latDeg;
  final double? lonDeg;

  /// Compass heading from Live Log `H` (degrees). Always on a full line.
  /// Not `Y`, not `h0`/`h1`. Null only if this string failed to parse.
  final double? headingDeg;

  /// Position hold from `PH en= act=` (optional `n=` `e=` metres).
  final int? phEn;
  final int? phAct;
  final double? phNorthM;
  final double? phEastM;

  /// True on `POS OFF — gps lost` / `heading lost`.
  final bool posOff;

  /// Mag switch on TX: true for `h0`/`h1`, false for `lsm`.
  final bool? magOn;

  /// Mag readings look good this sample (`h1`). False on `h0` / `lsm`.
  /// Status bar: yellow light. Not the same as fusion.
  final bool? magGood;

  /// Attitude fused mag this sample (`f1`). False on `f0` / `lsm`.
  /// Status bar: green light (wins over yellow).
  final bool? magFused;

  bool get hasLatLon => latDeg != null && lonDeg != null;

  static final _mode = RegExp(r'\[(DMA|poll)\]');
  static final _seq = RegExp(r'\bs(\d+)\b');
  static final _arm = RegExp(r'\b(ARM|DIS)\b');
  static final _gyro = RegExp(
    r'G\s+(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)\s+dps',
  );
  static final _att = RegExp(
    r'R\s+(-?\d+(?:\.\d+)?)\s+P\s+(-?\d+(?:\.\d+)?)\s+Y\s+(-?\d+(?:\.\d+)?)',
  );
  static final _baro = RegExp(
    r'BP\s+(-?\d+(?:\.\d+)?)\s+Pa\s+T\s+(-?\d+(?:\.\d+)?)\s+C',
  );
  static final _z = RegExp(
    r'Z\s+(-?\d+(?:\.\d+)?)\s+raw\s+(-?\d+(?:\.\d+)?)',
  );
  static final _ah = RegExp(
    r'AH\s+en=(\d+)\s+act=(\d+)\s+tgt\s+(-?\d+(?:\.\d+)?)\s+err\s+(-?\d+(?:\.\d+)?)'
    r'(?:\s+dU\s+(-?\d+(?:\.\d+)?)\s+i\s+(-?\d+(?:\.\d+)?))?',
  );
  static final _ahShort = RegExp(r'AH\s+en=(\d+)\s+act=(\d+)');
  static final _ph = RegExp(
    r'PH\s+en=(\d+)\s+act=(\d+)'
    r'(?:\s+n=(-?\d+(?:\.\d+)?)\s+e=(-?\d+(?:\.\d+)?))?',
  );
  static final _posOff = RegExp(r'POS OFF');
  static final _motors = RegExp(
    r'M\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+us',
  );
  // GPS 3 sats=12   optional: lat=… lon=…
  static final _gps = RegExp(
    r'GPS\s+(\d+)\s+sats=(\d+)'
    r'(?:\s+lat=(-?\d+(?:\.\d+)?)\s+lon=(-?\d+(?:\.\d+)?))?',
  );
  // Uppercase `H -109.67` — must not match `h0`/`h1` or `AH`.
  static final _heading = RegExp(r'\bH\s+(-?\d+(?:\.\d+)?)');
  // Mag quality: `h0` on / not good, `h1` values good. Not fusion.
  static final _magH = RegExp(r'\bh([01])\b');
  // Mag fusion: `f0` not fused, `f1` fused. Separate from `h0`/`h1`.
  static final _magF = RegExp(r'\bf([01])\b');
  static final _lsmOnly = RegExp(r'\blsm\b');

  static double? _d(String? s) => s == null ? null : double.tryParse(s);
  static int? _i(String? s) => s == null ? null : int.tryParse(s);

  /// Standalone STATUSTEXT that is not a `+`/`=` live-log chunk.
  static bool isHoldEventText(String text) {
    final t = text.trim();
    if (t.isEmpty) return false;
    return t.contains('POS OFF') ||
        t.contains('PH en=') ||
        t.contains('wait — no ekf') ||
        t.contains('wait — no heading') ||
        t.contains('wait — tilt');
  }

  static LiveLogFields parse(String line) {
    final mode = _mode.firstMatch(line)?.group(1);
    final seq = _i(_seq.firstMatch(line)?.group(1));
    final armTok = _arm.firstMatch(line)?.group(1);
    final g = _gyro.firstMatch(line);
    final a = _att.firstMatch(line);
    final b = _baro.firstMatch(line);
    final z = _z.firstMatch(line);
    final ah = _ah.firstMatch(line);
    final ahShort = ah == null ? _ahShort.firstMatch(line) : null;
    final ph = _ph.firstMatch(line);
    final m = _motors.firstMatch(line);
    final gps = _gps.firstMatch(line);
    final heading = _heading.firstMatch(line);
    final magH = _magH.firstMatch(line);
    final magF = _magF.firstMatch(line);
    final lsmOnly = _lsmOnly.hasMatch(line);

    bool? magOn;
    bool? magGood;
    bool? magFused;
    if (magH != null) {
      magOn = true;
      magGood = magH.group(1) == '1';
    } else if (lsmOnly) {
      magOn = false;
      magGood = false;
    }
    if (magF != null) {
      magFused = magF.group(1) == '1';
    } else if (lsmOnly) {
      magFused = false;
    }

    return LiveLogFields(
      mode: mode,
      seq: seq,
      armed: armTok == null ? null : armTok == 'ARM',
      gx: _d(g?.group(1)),
      gy: _d(g?.group(2)),
      gz: _d(g?.group(3)),
      roll: _d(a?.group(1)),
      pitch: _d(a?.group(2)),
      yaw: _d(a?.group(3)),
      bpPa: _d(b?.group(1)),
      tempC: _d(b?.group(2)),
      zM: _d(z?.group(1)),
      zRaw: _d(z?.group(2)),
      ahEn: _i(ah?.group(1) ?? ahShort?.group(1)),
      ahAct: _i(ah?.group(2) ?? ahShort?.group(2)),
      tgt: _d(ah?.group(3)),
      err: _d(ah?.group(4)),
      dU: _d(ah?.group(5)),
      iUs: _d(ah?.group(6)),
      phEn: _i(ph?.group(1)),
      phAct: _i(ph?.group(2)),
      phNorthM: _d(ph?.group(3)),
      phEastM: _d(ph?.group(4)),
      posOff: _posOff.hasMatch(line),
      m1: _i(m?.group(1)),
      m2: _i(m?.group(2)),
      m3: _i(m?.group(3)),
      m4: _i(m?.group(4)),
      gpsFix: _i(gps?.group(1)),
      sats: _i(gps?.group(2)),
      latDeg: _d(gps?.group(3)),
      lonDeg: _d(gps?.group(4)),
      headingDeg: _d(heading?.group(1)),
      magOn: magOn,
      magGood: magGood,
      magFused: magFused,
    );
  }
}