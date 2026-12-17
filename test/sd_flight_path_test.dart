import 'package:fc_tuning_studio/logs/sd_flight_path.dart';
import 'package:fc_tuning_studio/logs/sd_log_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parse SD CSV lat/lon into ENU path', () {
    final csv = '$kSdCsvHeader\n'
        '0,1,1,1.0,2.0,90.0,0,0,0,0,1.50,1.50,0,0,0,0,0,0,0,0,0,0,0,0,0,'
        '3,129716000,775946000,1500,0,0,0,8,1000,1000,1000,1000\n'
        '1000,2,1,1.5,2.5,95.0,0,0,0,0,2.00,2.00,0,0,0,0,0,0,0,0,0,0,0,0,0,'
        '3,129717000,775947000,2000,0,0,0,8,1000,1000,1000,1000\n';
    final path = SdFlightPathParser.parse(csv);
    expect(path.points.length, 2);
    expect(path.points.first.eastM, 0);
    expect(path.points.first.northM, 0);
    expect(path.points.first.upM, 1.50);
    expect(path.points.last.upM, 2.00);
    expect(path.points.last.eastM, isNot(0));
    expect(path.yawDeg, 95.0);
    expect(path.rollDeg, 1.5);
    expect(path.pitchDeg, 2.5);
  });

  test('skip zero lat/lon and no-fix rows', () {
    final csv = '$kSdCsvHeader\n'
        '0,1,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,'
        '0,0,0,0,0,0,0,0,1000,1000,1000,1000\n'
        '1000,2,1,0,0,0,0,0,0,0,0.5,0.5,0,0,0,0,0,0,0,0,0,0,0,0,0,'
        '3,129716000,775946000,500,0,0,0,8,1000,1000,1000,1000\n';
    final path = SdFlightPathParser.parse(csv);
    expect(path.points.length, 1);
    expect(path.points.single.upM, 0.5);
  });

  test('empty body yields empty path', () {
    expect(SdFlightPathParser.parse('').isEmpty, isTrue);
  });
}
