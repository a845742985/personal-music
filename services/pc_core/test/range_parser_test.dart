import 'package:pc_core/pc_core.dart';
import 'package:test/test.dart';

void _expectRange(String header, int size, int start, int end) {
  final range = parseByteRange(header, size);
  expect(range, isNotNull, reason: 'header "$header" should be valid');
  expect(range!.start, start, reason: 'header "$header"');
  expect(range.end, end, reason: 'header "$header"');
  expect(range.length, end - start + 1, reason: 'header "$header"');
}

void main() {
  group('parseByteRange accepts single satisfiable byte ranges', () {
    test('closed ranges are inclusive', () {
      _expectRange('bytes=0-9', 100, 0, 9);
      _expectRange('bytes=10-19', 100, 10, 19);
      _expectRange('bytes=5-5', 100, 5, 5);
      _expectRange('bytes=000-005', 100, 0, 5);
      _expectRange('bytes=0-99', 100, 0, 99);
    });

    test('a closed range end beyond the file is clamped', () {
      _expectRange('bytes=90-200', 100, 90, 99);
      _expectRange('bytes=0-999999', 100, 0, 99);
    });

    test('open-ended ranges run to the last byte', () {
      _expectRange('bytes=10-', 100, 10, 99);
      _expectRange('bytes=0-', 100, 0, 99);
      _expectRange('bytes=99-', 100, 99, 99);
    });

    test('suffix ranges cover the final N bytes', () {
      _expectRange('bytes=-8', 100, 92, 99);
      _expectRange('bytes=-1', 100, 99, 99);
      _expectRange('bytes=-100', 100, 0, 99);
      _expectRange('bytes=-1000', 100, 0, 99);
    });

    test(
      'unit matching is case-insensitive and outer whitespace is ignored',
      () {
        _expectRange('Bytes=0-1', 100, 0, 1);
        _expectRange('BYTES=-2', 100, 98, 99);
        _expectRange('  bytes=0-1  ', 100, 0, 1);
      },
    );

    test('single-byte and empty-adjacent boundary sizes', () {
      _expectRange('bytes=0-0', 1, 0, 0);
      _expectRange('bytes=0-', 1, 0, 0);
      _expectRange('bytes=-1', 1, 0, 0);
      _expectRange('bytes=-5', 1, 0, 0);
    });

    test('a zero-byte or negative-size resource has no satisfiable range', () {
      for (final header in <String>['bytes=0-0', 'bytes=0-', 'bytes=-1']) {
        expect(parseByteRange(header, 0), isNull, reason: header);
        expect(parseByteRange(header, -1), isNull, reason: header);
      }
    });
  });

  group('parseByteRange rejects invalid ranges', () {
    const invalidHeaders = <String>[
      '',
      'bytes',
      'bytes=',
      'bytes=-',
      'bytes=abc',
      'bytes=0',
      'bytes=0-abc',
      'bytes=abc-1',
      'bytes=0-1-2',
      'bytes=--1',
      'bytes=5-4',
      'bytes=99-98',
      'bytes=100-',
      'bytes=100-100',
      'bytes=100-200',
      'bytes=0-1,2-3',
      'bytes=0-1,',
      'bytes=0-1, 2-3',
      'bytes= 0-1',
      'bytes =0-1',
      'bytes=0 - 1',
      'bytes=0-1 extra',
      'items=0-1',
      'bytes=-0',
      'bytes=- 1',
      'bytes=+0-1',
      'bytes=0-+1',
      'bytes=0-1x',
      'bytes=1--2',
      'bytes=9223372036854775808-',
      'bytes=0-9223372036854775808',
      'bytes=-9223372036854775808',
    ];

    for (final header in invalidHeaders) {
      test('rejects "$header"', () {
        expect(parseByteRange(header, 100), isNull);
      });
    }
  });
}
