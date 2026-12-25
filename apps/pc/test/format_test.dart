import 'package:flutter_test/flutter_test.dart';
import 'package:personal_music_pc/audio_probe_page.dart';

void main() {
  test('formatPosition renders minutes, seconds and tenths', () {
    expect(formatPosition(0), '0:00.0');
    expect(formatPosition(999), '0:01.0');
    expect(formatPosition(1500), '0:01.5');
    expect(formatPosition(60000), '1:00.0');
    expect(formatPosition(90050), '1:30.1');
    expect(formatPosition(-1), '0:00.0');
    expect(formatPosition(double.nan), '0:00.0');
  });
}
