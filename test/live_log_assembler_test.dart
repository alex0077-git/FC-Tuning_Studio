import 'dart:typed_data';

import 'package:fc_tuning_studio/logs/live_log_assembler.dart';
import 'package:fc_tuning_studio/mavlink/mavlink_v2.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('STATUSTEXT +/= reassembly', () {
    final a = LiveLogAssembler();
    expect(a.pushChunk('+[DMA] s1 DIS G 0 0 0 dps | R 1 P 2 Y 3 | BP '), isNull);
    expect(a.pushChunk('+100785 Pa T 29.5 C | Z 0.4 raw 0.5 | AH en=1 '), isNull);
    final line = a.pushChunk(
      '=act=1 tgt 0.4 err 0 dU 0 i 0 | M 1000 1000 1000 1000 us | GPS 0 sats=0',
    );
    expect(line, isNotNull);
    expect(line!.contains('[DMA]'), isTrue);
    expect(line.contains('BP 100785'), isTrue);
    expect(line.contains('GPS 0 sats=0'), isTrue);
    expect(line.contains('+'), isFalse);
    expect(line.startsWith('='), isFalse);
  });

  test('ignore non chunked STATUSTEXT', () {
    final a = LiveLogAssembler();
    expect(a.pushChunk('hello'), isNull);
  });

  test('decode STATUSTEXT payload + CRC extra registered', () {
    expect(crcExtraFor(msgStatustext), 83);
    final p = Uint8List(51);
    p[0] = mavSeverityInfo;
    const text = '+hello chunk';
    for (var i = 0; i < text.length; i++) {
      p[1 + i] = text.codeUnitAt(i);
    }
    final st = decodeStatusText(p);
    expect(st, isNotNull);
    expect(st!.text, text);
  });

  test('parse live log fields', () {
    const line =
        '[DMA] s13364 DIS G -0.00 -0.00 -0.00 dps | R -0.60 P 7.70 Y 0.01 | '
        'BP 100785 Pa T 29.53 C | Z 0.48 raw 0.50 | AH en=1 act=1 tgt 0.45 '
        'err -0.03 dU -3.00 i 0.00 | M 1000 1000 1000 1000 us | GPS 0 sats=0';
    final f = LiveLogFields.parse(line);
    expect(f.mode, 'DMA');
    expect(f.seq, 13364);
    expect(f.armed, isFalse);
    expect(f.bpPa, 100785);
    expect(f.tempC, 29.53);
    expect(f.zM, 0.48);
    expect(f.ahEn, 1);
    expect(f.ahAct, 1);
    expect(f.tgt, 0.45);
    expect(f.m1, 1000);
    expect(f.sats, 0);
  });

  test('parse compass H without confusing h1 or AH', () {
    const line =
        'R -4.75 P -5.92 Y 1.89 h1 B 234.73 H -109.67 AH en=1 act=1 tgt 0.4 err 0';
    final f = LiveLogFields.parse(line);
    expect(f.yaw, 1.89);
    expect(f.headingDeg, -109.67);
    expect(f.magOn, isTrue);
    expect(f.magGood, isTrue);
    expect(f.magFused, isNull); // no f0/f1 on this line
    expect(f.ahEn, 1);
  });

  test('parse mag h0/h1 and fusion f0/f1', () {
    final good = LiveLogFields.parse('h1 f0 H -10.0');
    expect(good.magOn, isTrue);
    expect(good.magGood, isTrue);
    expect(good.magFused, isFalse);
    expect(good.headingDeg, -10.0);

    final fused = LiveLogFields.parse('h1 f1 H 20');
    expect(fused.magGood, isTrue);
    expect(fused.magFused, isTrue);

    final notGood = LiveLogFields.parse('h0 f0');
    expect(notGood.magOn, isTrue);
    expect(notGood.magGood, isFalse);
    expect(notGood.magFused, isFalse);

    final lsm = LiveLogFields.parse('lsm R 1 P 2 Y 3');
    expect(lsm.magOn, isFalse);
    expect(lsm.magGood, isFalse);
    expect(lsm.magFused, isFalse);
  });

  test('omit H leaves heading null', () {
    const line = 'R 1 P 2 Y 3 AH en=0 act=0';
    final f = LiveLogFields.parse(line);
    expect(f.yaw, 3);
    expect(f.headingDeg, isNull);
  });

  test('parse PH act and n/e', () {
    const line = 'PH en=1 act=1 n=1.25 e=-0.40 AH en=1 act=1 tgt 1.50 err 0';
    final f = LiveLogFields.parse(line);
    expect(f.phEn, 1);
    expect(f.phAct, 1);
    expect(f.phNorthM, 1.25);
    expect(f.phEastM, -0.40);
    expect(f.ahAct, 1);
    expect(f.posOff, isFalse);
  });

  test('parse POS OFF clears as posOff', () {
    const line = 'POS OFF — gps lost';
    final f = LiveLogFields.parse(line);
    expect(f.posOff, isTrue);
    expect(f.phAct, isNull);
  });

  test('hold event detector for plain STATUSTEXT', () {
    expect(LiveLogFields.isHoldEventText('POS OFF — heading lost'), isTrue);
    expect(LiveLogFields.isHoldEventText('PH en=0 act=0'), isTrue);
    expect(LiveLogFields.isHoldEventText('RC CH7 POS wait — no ekf'), isTrue);
    expect(LiveLogFields.isHoldEventText('hello'), isFalse);
  });

  test('parse short mock AH without dU/i', () {
    const line = 'ARM Z 1.50 raw 1.50 AH en=1 act=1 tgt 1.50 err 0.00';
    final f = LiveLogFields.parse(line);
    expect(f.zM, 1.50);
    expect(f.ahEn, 1);
    expect(f.ahAct, 1);
    expect(f.tgt, 1.50);
    expect(f.err, 0.00);
    expect(f.dU, isNull);
    expect(f.iUs, isNull);
  });
}
