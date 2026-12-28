import 'package:pc_core/pc_core.dart';
import 'package:test/test.dart';

import 'tag_write_test_utils.dart';

void main() {
  group('field validation', () {
    test('normalizes valid three-state fields in whitelist order', () {
      final result = normalizeTagFieldChanges(<String, String?>{
        'trackNumber': '12',
        'artist': 'Artist',
        'title': 'Title',
        'year': '2024',
        'genre': 'Pop',
        'album': null,
      });
      expect(result.keys.toList(), <String>[
        'title',
        'artist',
        'album',
        'genre',
        'year',
        'trackNumber',
      ]);
      expect(result['title'], 'Title');
      expect(result['album'], isNull);
      expect(result['year'], '2024');
      expect(result['trackNumber'], '12');
    });

    test(
      'accepts boundary values including 512 Unicode scalars and 4-digit numbers',
      () {
        final longTitle = '😀' * 512;
        expect(longTitle.length, 1024);
        final result = normalizeTagFieldChanges(<String, String?>{
          'title': longTitle,
          'artist': 'a' * 512,
          'album': 'b' * 512,
          'genre': 'g' * 255,
          'year': '1000',
          'trackNumber': '9999',
        });
        expect(result['title'], longTitle);
        expect(
          normalizeTagFieldChanges(<String, String?>{'year': '9999'})['year'],
          '9999',
        );
        expect(
          normalizeTagFieldChanges(<String, String?>{
            'trackNumber': '1',
          })['trackNumber'],
          '1',
        );
        expect(
          normalizeTagFieldChanges(<String, String?>{
            'trackNumber': '1000',
          })['trackNumber'],
          '1000',
        );
        expect(
          normalizeTagFieldChanges(<String, String?>{'title': null})['title'],
          isNull,
        );
      },
    );

    test(
      'rejects unknown fields, blanks, overlong text, control characters and bad numbers',
      () {
        final cases = <String, Map<String, String?>>{
          'unknown field': <String, String?>{'lyrics': 'x'},
          'empty title': <String, String?>{'title': ''},
          'whitespace title': <String, String?>{'title': '  \t '},
          'overlong title': <String, String?>{'title': 'a' * 513},
          'overlong artist': <String, String?>{'artist': 'a' * 513},
          'overlong album': <String, String?>{'album': 'a' * 513},
          'overlong genre': <String, String?>{'genre': 'g' * 256},
          'nul char': <String, String?>{'title': 'a\u0000b'},
          'newline': <String, String?>{'title': 'a\nb'},
          'del char': <String, String?>{'title': 'a\u007fb'},
          'c1 char': <String, String?>{'title': 'a\u0085b'},
          'year too small': <String, String?>{'year': '999'},
          'year leading zero': <String, String?>{'year': '0999'},
          'year too large': <String, String?>{'year': '10000'},
          'year non numeric': <String, String?>{'year': '20x4'},
          'year with space': <String, String?>{'year': ' 2024'},
          'track zero': <String, String?>{'trackNumber': '0'},
          'track leading zero': <String, String?>{'trackNumber': '01'},
          'track too large': <String, String?>{'trackNumber': '10000'},
          'track negative': <String, String?>{'trackNumber': '-1'},
          'track decimal': <String, String?>{'trackNumber': '1.5'},
        };
        for (final entry in cases.entries) {
          expect(
            () => normalizeTagFieldChanges(entry.value),
            throwsA(
              isA<TagWriteValidationException>().having(
                (e) => e.code,
                'code',
                TagWriteErrorCodes.invalidFields,
              ),
            ),
            reason: entry.key,
          );
        }
      },
    );
  });

  group('request ids, UUIDs and hashes', () {
    test('requestId accepts exactly 8..64 safe characters', () {
      expect(isValidTagRequestId('req-0001'), isTrue);
      expect(isValidTagRequestId('r' * 64), isTrue);
      expect(isValidTagRequestId('A_b-09xx'), isTrue);
      expect(isValidTagRequestId('short'), isFalse);
      expect(isValidTagRequestId('r' * 65), isFalse);
      expect(isValidTagRequestId('has space'), isFalse);
      expect(isValidTagRequestId('bad/slash'), isFalse);
      expect(isValidTagRequestId('bad.dot'), isFalse);
      expect(isValidTagRequestId('中文请求编号01'), isFalse);
    });

    test('job UUIDv4 validation and temp/backup naming', () {
      final id = testUuidV4();
      expect(isValidTagJobId(id), isTrue);
      expect(isValidTagJobId(id.toUpperCase()), isFalse);
      expect(isValidTagJobId('not-a-uuid'), isFalse);
      expect(tagTempNameForJob(id), '.pm-writeback-$id.tmp');
      expect(tagBackupNameForJob(id), '.pm-writeback-$id.bak');
    });

    test(
      'sha256 normalization accepts upper/lower hex and rejects malformed',
      () {
        final sha = 'A' * 64;
        expect(isTagSha256Hex(sha), isTrue);
        expect(normalizeTagSha256(sha), 'a' * 64);
        expect(normalizeTagSha256('a' * 63), isNull);
        expect(normalizeTagSha256('g' * 64), isNull);
        expect(normalizeTagSha256(null), isNull);
      },
    );
  });

  group('request fingerprint', () {
    Map<String, String?> fields(String title, [String? artist]) =>
        <String, String?>{'title': title, 'artist': ?artist};

    test(
      'is deterministic regardless of map order and sensitive to every input',
      () {
        final a = tagRequestFingerprint(
          trackId: 'track-1',
          baseVersion: 1,
          normalizedFields: <String, String?>{'artist': 'A', 'title': 'T'},
          coverAction: TagCoverAction.keep,
        );
        final b = tagRequestFingerprint(
          trackId: 'track-1',
          baseVersion: 1,
          normalizedFields: <String, String?>{'title': 'T', 'artist': 'A'},
          coverAction: TagCoverAction.keep,
        );
        expect(a, b);
        expect(a, hasLength(64));
        final variants = <String>[
          tagRequestFingerprint(
            trackId: 'track-2',
            baseVersion: 1,
            normalizedFields: fields('T', 'A'),
            coverAction: TagCoverAction.keep,
          ),
          tagRequestFingerprint(
            trackId: 'track-1',
            baseVersion: 2,
            normalizedFields: fields('T', 'A'),
            coverAction: TagCoverAction.keep,
          ),
          tagRequestFingerprint(
            trackId: 'track-1',
            baseVersion: 1,
            normalizedFields: fields('T2', 'A'),
            coverAction: TagCoverAction.keep,
          ),
          tagRequestFingerprint(
            trackId: 'track-1',
            baseVersion: 1,
            normalizedFields: <String, String?>{'title': 'T', 'artist': null},
            coverAction: TagCoverAction.keep,
          ),
          tagRequestFingerprint(
            trackId: 'track-1',
            baseVersion: 1,
            normalizedFields: <String, String?>{'title': 'T'},
            coverAction: TagCoverAction.keep,
          ),
          tagRequestFingerprint(
            trackId: 'track-1',
            baseVersion: 1,
            normalizedFields: fields('T', 'A'),
            coverAction: TagCoverAction.remove,
          ),
          tagRequestFingerprint(
            trackId: 'track-1',
            baseVersion: 1,
            normalizedFields: fields('T', 'A'),
            coverAction: TagCoverAction.set,
            coverStageId: 'stage-a',
          ),
          tagRequestFingerprint(
            trackId: 'track-1',
            baseVersion: 1,
            normalizedFields: fields('T', 'A'),
            coverAction: TagCoverAction.set,
            coverStageId: 'stage-b',
          ),
        ];
        for (final variant in variants) {
          expect(variant, isNot(a));
        }
      },
    );
  });

  group('fields JSON', () {
    test('encodes canonical key order and decodes valid objects', () {
      final json = encodeTagFieldsJson(<String, String?>{
        'trackNumber': '3',
        'title': 'T',
        'artist': null,
      });
      expect(json, '{"title":"T","artist":null,"trackNumber":"3"}');
      expect(encodeTagFieldsJson(const <String, String?>{}), '{}');
      final decoded = decodeTagFieldsJson(json);
      expect(decoded, <String, String?>{
        'title': 'T',
        'artist': null,
        'trackNumber': '3',
      });
      expect(decodeTagFieldsJson('{}'), isEmpty);
    });

    test('rejects malformed, non-object, unknown and non-string values', () {
      for (final raw in <String>[
        'not-json',
        '[]',
        '"title"',
        '{"lyrics":"x"}',
        '{"title":123}',
        '{"title":true}',
        '{"title":["x"]}',
        '{"title":{"a":1}}',
      ]) {
        expect(
          () => decodeTagFieldsJson(raw),
          throwsA(isA<FormatException>()),
          reason: raw,
        );
      }
    });
  });

  group('cover action helpers', () {
    test('wire names parse and reject unknown values', () {
      expect(tagCoverActionWire(TagCoverAction.keep), 'keep');
      expect(tagCoverActionWire(TagCoverAction.remove), 'remove');
      expect(tagCoverActionWire(TagCoverAction.set), 'set');
      expect(tagCoverActionFromWire('keep'), TagCoverAction.keep);
      expect(tagCoverActionFromWire('remove'), TagCoverAction.remove);
      expect(tagCoverActionFromWire('set'), TagCoverAction.set);
      expect(tagCoverActionFromWire('delete'), isNull);
      expect(tagCoverActionFromWire(''), isNull);
    });
  });
}
