// WB FRB adapter integration test: real Rust/FRB calls for tagCapabilities,
// tagWriteTemp, readWrittenCover, tagReplace and tagRollback plus fs_ops
// helpers through FrbTagWritePlatform, and one TagWriteService end-to-end run.
// Uses real temporary files/directories under D:\ or the project build temp
// directory and cleans them up; repository fixtures and a real music library
// are never modified.
//
// Run from the subst drive, e.g.:
//   flutter test integration_test\tag_write_platform_frb_test.dart -d windows --no-pub

import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/pc_metadata_reader.dart';
import 'package:personal_music_pc/src/rust/api/fs_ops.dart' as frb_fs;
import 'package:personal_music_pc/src/rust/api/metadata.dart' as frb_meta;
import 'package:personal_music_pc/src/rust/api/tag_write.dart' as frb_tag;
import 'package:personal_music_pc/src/rust/frb_generated.dart';
import 'package:personal_music_pc/tag_write/tag_write_platform_frb.dart';
import 'package:personal_music_pc/upload/upload_platform_frb.dart';

/// SHA-256 of the ASCII bytes `abc`.
const String _abcSha256 =
    'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad';

/// Repository fixtures exercised by the adapter (manifest digests in
/// fixtures/audio/manifest.json).
const List<({String fixture, String format, String sha256})> _fiveFixtures = [
  (
    fixture: 'tone_44100_stereo.mp3',
    format: 'mp3',
    sha256: 'c362978e788e9bd621115a2e20d1807d41309c13adba12008a0e160e18cca2ab',
  ),
  (
    fixture: 'tone_44100_stereo.flac',
    format: 'flac',
    sha256: 'ca2def8721f9499f286813fa9732579d46dbbcdd60d53ba5ad0a1e440252aedf',
  ),
  (
    fixture: 'tone_44100_stereo.wav',
    format: 'wav',
    sha256: '656bfc5aa761a743d01ede1024ed696a7af90178d5d78504afd81d2a1787814c',
  ),
  (
    fixture: 'tone_44100_stereo.ape',
    format: 'ape',
    sha256: 'fc172a1f2837f6c2164025d108f7d6f5ca5a51db6f53598609cfb27398d71f6a',
  ),
  (
    fixture: 'tone_48000_stereo.opus',
    format: 'opus',
    sha256: '76d83de3f7d2c360598971309e6c5f81a6b31421517581d0e39e2b7973746be4',
  ),
];

Directory _findRepoRoot() {
  var dir = Directory.current;
  for (var i = 0; i < 10; i++) {
    final marker = File(p.join(dir.path, 'fixtures', 'audio', 'manifest.json'));
    final crate = Directory(p.join(dir.path, 'native', 'rust_core'));
    if (marker.existsSync() && crate.existsSync()) return dir;
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  throw StateError('repo root with fixtures/audio not found');
}

/// Creates a unique temporary directory, preferring D:\ (task requirement),
/// then falling back to the project build temp dir. Override the first base
/// with PM_WB_FRB_TEST_TMP.
Future<Directory> _createTempDir(String prefix) async {
  final override = Platform.environment['PM_WB_FRB_TEST_TMP']?.trim();
  final bases = <String>[
    if (override != null && override.isNotEmpty) override,
    r'D:\toolchains\cache\pm9-frb-test-tmp',
    r'D:\pc9-frb-test-tmp',
    p.join(Directory.current.path, 'build', 'pm-test-tmp'),
  ];
  for (final base in bases) {
    try {
      final baseDir = Directory(base);
      if (!baseDir.existsSync()) await baseDir.create(recursive: true);
      return await baseDir.createTemp(prefix);
    } on FileSystemException {
      // Not writable from this process (for example a sandboxed test app).
    }
  }
  throw StateError('no writable temp base among: ${bases.join(', ')}');
}

Future<File> _copyFixture(
  Directory fixtures,
  Directory base,
  String fixture, {
  String? asName,
}) async {
  final destination = File(p.join(base.path, asName ?? fixture));
  await File(p.join(fixtures.path, fixture)).copy(destination.path);
  return destination;
}

String _sha256Bytes(List<int> bytes) => sha256.convert(bytes).toString();

Future<TagWritePlatformException> _expectPlatformException(
  Future<Object?> Function() action, {
  String? code,
}) async {
  try {
    await action();
  } on TagWritePlatformException catch (error) {
    if (code != null) {
      expect(error.code, code, reason: error.toString());
    }
    return error;
  } catch (error) {
    fail(
      'expected TagWritePlatformException, got ${error.runtimeType}: $error',
    );
  }
  fail('expected TagWritePlatformException');
}

Future<StaleVersionException> _expectStaleVersion(
  Future<Object?> Function() action,
) async {
  try {
    await action();
  } on StaleVersionException catch (error) {
    return error;
  } catch (error) {
    fail('expected StaleVersionException, got ${error.runtimeType}: $error');
  }
  fail('expected StaleVersionException');
}

Future<UploadPlatformException> _expectUploadException(
  Future<Object?> Function() action, {
  UploadPlatformError? error,
}) async {
  try {
    await action();
  } on UploadPlatformException catch (caught) {
    if (error != null) expect(caught.error, error);
    return caught;
  } catch (caught) {
    fail(
      'expected UploadPlatformException, got ${caught.runtimeType}: $caught',
    );
  }
  fail('expected UploadPlatformException');
}

/// Adapter messages must never leak a full path, a drive prefix or a NUL.
void _expectSafeMessage(
  TagWritePlatformException error,
  Iterable<String> paths,
) {
  final message = error.message;
  if (message == null) return;
  expect(error.toString().contains('\u0000'), isFalse);
  expect(message.contains('\u0000'), isFalse, reason: 'NUL in message');
  expect(
    message.contains('/'),
    isFalse,
    reason: 'forward slash in message: $message',
  );
  expect(
    message.contains('\\'),
    isFalse,
    reason: 'backslash in message: $message',
  );
  expect(
    RegExp(r'[A-Za-z]:[\\/]').hasMatch(message),
    isFalse,
    reason: 'drive prefix in message: $message',
  );
  for (final path in paths) {
    expect(
      message.contains(path),
      isFalse,
      reason: 'full path leaked into message: $message',
    );
  }
}

Future<Uint8List> _readEmbeddedCover(String path) async {
  final result = await frb_tag.readWrittenCover(path: path);
  expect(
    result.error,
    isNull,
    reason: 'native readWrittenCover failed for $path',
  );
  final bytes = result.bytes;
  expect(bytes, isNotNull, reason: 'no embedded cover for $path');
  return bytes!;
}

/// JPEG cover bytes from the read-only native fixture (SHA-256
/// 3592dac0e5e319251a54bda6b6c1c6e698da8782dee93344b5eb300618b40e42).
Future<Uint8List> _fixtureCoverJpeg(Directory repo) async {
  final bytes = await _readEmbeddedCover(
    p.join(
      repo.path,
      'native',
      'rust_core',
      'tests',
      'fixtures',
      'tagged_cover.flac',
    ),
  );
  expect(bytes.sublist(0, 3), <int>[0xFF, 0xD8, 0xFF]);
  expect(bytes.sublist(bytes.length - 2), <int>[0xFF, 0xD9]);
  return bytes;
}

/// PNG cover bytes from the read-only native fixture.
Future<Uint8List> _fixtureCoverPng(Directory repo) async {
  final bytes = await _readEmbeddedCover(
    p.join(
      repo.path,
      'native',
      'rust_core',
      'tests',
      'fixtures',
      'tagged_cover.mp3',
    ),
  );
  expect(bytes.sublist(0, 8), <int>[
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
  ]);
  return bytes;
}

Uint8List _syncSafe(int value) => Uint8List.fromList(<int>[
  (value >> 21) & 0x7F,
  (value >> 14) & 0x7F,
  (value >> 7) & 0x7F,
  value & 0x7F,
]);

/// ID3v2.3 tag with one ISO-8859-1 TIT2 frame holding GBK bytes for 中文
/// (D6 D0 CE C4), mirroring native/rust_core/tests/tag_writeback.rs.
Uint8List _buildGbkId3v23Tag() {
  final payload = <int>[0x00, 0xD6, 0xD0, 0xCE, 0xC4];
  final body = <int>[];
  body.addAll('TIT2'.codeUnits);
  body.addAll(<int>[
    (payload.length >> 24) & 0xFF,
    (payload.length >> 16) & 0xFF,
    (payload.length >> 8) & 0xFF,
    payload.length & 0xFF,
  ]);
  body.addAll(<int>[0, 0]);
  body.addAll(payload);
  final tag = <int>[];
  tag.addAll('ID3'.codeUnits);
  tag.addAll(<int>[3, 0, 0]);
  tag.addAll(_syncSafe(body.length));
  tag.addAll(body);
  return Uint8List.fromList(tag);
}

Uint8List _stripId3v2(Uint8List bytes) {
  if (bytes.length >= 10 &&
      bytes[0] == 0x49 &&
      bytes[1] == 0x44 &&
      bytes[2] == 0x33) {
    final size =
        ((bytes[6] & 0x7F) << 21) |
        ((bytes[7] & 0x7F) << 14) |
        ((bytes[8] & 0x7F) << 7) |
        (bytes[9] & 0x7F);
    final footer = (bytes[3] == 4 && (bytes[5] & 0x10) != 0) ? 10 : 0;
    final start = 10 + size + footer;
    if (start <= bytes.length) {
      return Uint8List.fromList(bytes.sublist(start));
    }
  }
  return bytes;
}

Uint8List _buildGbkSuspiciousMp3(Uint8List fixtureBytes) {
  final out = BytesBuilder(copy: false);
  out.add(_buildGbkId3v23Tag());
  out.add(_stripId3v2(fixtureBytes));
  return out.toBytes();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await RustLib.init();
    final d = Directory(r'D:\').existsSync();
    final e = Directory(r'E:\').existsSync();
    // ignore: avoid_print
    print('WB_FRB_TEST_DRIVES=D:$d E:$e');
  });

  testWidgets('FRB capabilities: five writable formats and unsupported .ogg', (
    WidgetTester tester,
  ) async {
    const platform = FrbTagWritePlatform();
    final repo = _findRepoRoot();
    final fixtures = Directory(p.join(repo.path, 'fixtures', 'audio'));
    final base = await _createTempDir('pm-wb-frb-caps-');
    addTearDown(() async {
      if (base.existsSync()) await base.delete(recursive: true);
    });
    // ignore: avoid_print
    print('WB_FRB_TEST_TMP_ROOT=${base.path}');

    for (final entry in _fiveFixtures) {
      final copy = await _copyFixture(fixtures, base, entry.fixture);
      final caps = await platform.capabilities(copy.path);
      expect(caps.readable, isTrue, reason: entry.fixture);
      expect(caps.writable, isTrue, reason: entry.fixture);
      expect(caps.playable, isTrue, reason: entry.fixture);
      expect(caps.format, entry.format, reason: entry.fixture);
      expect(caps.reason, isNull, reason: entry.fixture);
      expect(caps.encodingStatus, 'clean', reason: entry.fixture);
      expect(caps.encodingSuspiciousFrames, 0, reason: entry.fixture);
      expect(caps.coverWritable, isTrue, reason: entry.fixture);
      expect(caps.coverReason, isNull, reason: entry.fixture);
      expect(caps.fields, tagEditableFields, reason: entry.fixture);
      // Raw DTO parity and manifest digest of the copied fixture.
      final raw = await frb_tag.tagCapabilities(path: copy.path);
      expect(raw.error, isNull, reason: entry.fixture);
      final dto = raw.value!;
      expect(dto.readable, caps.readable);
      expect(dto.writable, caps.writable);
      expect(dto.playable, caps.playable);
      expect(dto.format, entry.format);
      expect(dto.reason, isNull);
      expect(dto.encodingStatus, 'clean');
      expect(dto.encodingSuspiciousFrames, 0);
      expect(dto.coverWritable, isTrue);
      expect(dto.coverReason, isNull);
      expect(dto.fields, tagEditableFields);
      expect(await platform.sha256File(copy.path), entry.sha256);
    }

    // Opus bytes behind .ogg: readable but read-only / not playable.
    final ogg = await _copyFixture(
      fixtures,
      base,
      'tone_48000_stereo.opus',
      asName: 'track.ogg',
    );
    final oggCaps = await platform.capabilities(ogg.path);
    expect(oggCaps.readable, isTrue);
    expect(oggCaps.writable, isFalse);
    expect(oggCaps.playable, isFalse);
    expect(oggCaps.format, 'opus');
    expect(oggCaps.reason, TagWriteErrorCodes.unsupportedFormat);
    expect(oggCaps.encodingStatus, 'clean');
    expect(oggCaps.coverWritable, isFalse);
    expect(oggCaps.coverReason, TagWriteErrorCodes.unsupportedFormat);
    expect(oggCaps.fields, isEmpty);
    final oggRaw = await frb_tag.tagCapabilities(path: ogg.path);
    expect(oggRaw.error, isNull);
    expect(oggRaw.value!.reason, TagWriteErrorCodes.unsupportedFormat);
  });

  testWidgets(
    'FRB capabilities: missing path mapping and GBK-suspected MP3 read-only gate',
    (WidgetTester tester) async {
      const platform = FrbTagWritePlatform();
      final repo = _findRepoRoot();
      final fixtures = Directory(p.join(repo.path, 'fixtures', 'audio'));
      final base = await _createTempDir('pm-wb-frb-gbk-');
      addTearDown(() async {
        if (base.existsSync()) await base.delete(recursive: true);
      });

      // Missing path -> TRACK_MISSING (structured, no path in message).
      final missing = p.join(base.path, 'missing.mp3');
      final missingError = await _expectPlatformException(
        () => platform.capabilities(missing),
        code: TagWriteErrorCodes.trackMissing,
      );
      _expectSafeMessage(missingError, <String>[base.path, missing]);
      expect(missingError.osCode, anyOf(isNull, 2, 3));
      final rawMissing = await frb_tag.tagCapabilities(path: missing);
      expect(rawMissing.value, isNull);
      expect(rawMissing.error!.code, TagWriteErrorCodes.trackMissing);
      expect(missingError.message, rawMissing.error!.message);
      expect(missingError.osCode, rawMissing.error!.osCode);

      // A directory is not a regular track file -> TRACK_MISSING.
      final dirError = await _expectPlatformException(
        () => platform.capabilities(base.path),
        code: TagWriteErrorCodes.trackMissing,
      );
      _expectSafeMessage(dirError, <String>[base.path]);

      // Construct a GBK-suspected MP3 from the read-only fixture.
      final fixtureBytes = await File(
        p.join(fixtures.path, 'tone_44100_stereo.mp3'),
      ).readAsBytes();
      final gbk = File(p.join(base.path, 'gbk_suspicious.mp3'))
        ..writeAsBytesSync(_buildGbkSuspiciousMp3(fixtureBytes), flush: true);
      final gbkCaps = await platform.capabilities(gbk.path);
      expect(gbkCaps.readable, isTrue);
      expect(gbkCaps.playable, isTrue);
      expect(gbkCaps.writable, isFalse);
      expect(gbkCaps.format, 'mp3');
      expect(gbkCaps.reason, TagWriteErrorCodes.encodingSuspected);
      expect(gbkCaps.encodingStatus, 'suspected_gbk');
      expect(gbkCaps.encodingSuspiciousFrames, greaterThanOrEqualTo(1));
      expect(gbkCaps.coverWritable, isFalse);
      expect(gbkCaps.coverReason, TagWriteErrorCodes.encodingSuspected);
      expect(gbkCaps.fields, isEmpty);
      final gbkRaw = await frb_tag.tagCapabilities(path: gbk.path);
      expect(gbkRaw.error, isNull);
      expect(gbkRaw.value!.encodingStatus, 'suspected_gbk');
      expect(gbkRaw.value!.reason, TagWriteErrorCodes.encodingSuspected);

      // Even an empty/keep write is rejected; no temp, source untouched.
      final gbkSha = await platform.sha256File(gbk.path);
      final temp = p.join(base.path, 'gbk-reject.tmp');
      final emptyError = await _expectPlatformException(
        () => platform.writeTemp(
          gbk.path,
          temp,
          const TagFieldChanges(),
          const TagCoverWrite.keep(),
        ),
        code: TagWriteErrorCodes.encodingSuspected,
      );
      _expectSafeMessage(emptyError, <String>[base.path, gbk.path]);
      expect(File(temp).existsSync(), isFalse);
      expect(await platform.sha256File(gbk.path), gbkSha);

      // A cover write is rejected by the encoding gate as well.
      final coverJpeg = await _fixtureCoverJpeg(repo);
      final coverPath = p.join(base.path, 'cover.jpg');
      await File(coverPath).writeAsBytes(coverJpeg, flush: true);
      final coverError = await _expectPlatformException(
        () => platform.writeTemp(
          gbk.path,
          temp,
          const TagFieldChanges(),
          TagCoverWrite.set(coverPath),
        ),
        code: TagWriteErrorCodes.encodingSuspected,
      );
      _expectSafeMessage(coverError, <String>[base.path, gbk.path, coverPath]);
      expect(File(temp).existsSync(), isFalse);
      expect(await platform.sha256File(gbk.path), gbkSha);
    },
  );

  testWidgets(
    'FRB writeTemp: Chinese text, clear and preserved fields across five formats',
    (WidgetTester tester) async {
      const platform = FrbTagWritePlatform();
      final repo = _findRepoRoot();
      final fixtures = Directory(p.join(repo.path, 'fixtures', 'audio'));
      final base = await _createTempDir('pm-wb-frb-write-');
      addTearDown(() async {
        if (base.existsSync()) await base.delete(recursive: true);
      });

      for (final entry in _fiveFixtures) {
        final source = await _copyFixture(fixtures, base, entry.fixture);
        // Temp sources must keep an allowlisted audio extension when a second
        // write reads the first temp file; the adapter itself never names
        // files (TagWriteService uses .pm-writeback-<jobId>.tmp).
        final temp1 = p.join(
          base.path,
          '${entry.format}-first.${entry.format}',
        );
        final temp2 = p.join(
          base.path,
          '${entry.format}-second.${entry.format}',
        );
        final firstChanges = <String, String?>{
          'trackNumber': '7',
          'year': '2024',
          'genre': '民谣',
          'album': '专辑名称',
          'artist': '中文艺术家',
          'title': '中文标题 🎵',
        };
        final first = await platform.writeTemp(
          source.path,
          temp1,
          TagFieldChanges(firstChanges),
          const TagCoverWrite.keep(),
        );
        expect(first.format, entry.format, reason: entry.fixture);
        expect(first.changedFields, tagEditableFields, reason: entry.fixture);
        expect(first.coverAction, 'keep');
        expect(first.sizeBytes, greaterThan(0));
        expect(first.sizeBytes, File(temp1).lengthSync());
        expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(first.writtenSha256), isTrue);
        expect(first.writtenSha256, await platform.sha256File(temp1));
        // Source fixture copy and temp file are distinct; source is untouched.
        expect(await platform.sha256File(source.path), entry.sha256);
        expect(await platform.readWrittenCover(temp1), isNull);
        final firstMeta = await frb_meta.audioReadMetadata(
          path: temp1,
          includeCover: true,
        );
        expect(firstMeta.title, '中文标题 🎵', reason: entry.fixture);
        expect(firstMeta.artist, '中文艺术家', reason: entry.fixture);
        expect(firstMeta.album, '专辑名称', reason: entry.fixture);
        expect(firstMeta.genre, '民谣', reason: entry.fixture);
        expect(firstMeta.year, 2024, reason: entry.fixture);
        expect(firstMeta.trackNumber, 7, reason: entry.fixture);
        expect(firstMeta.coverBytes, isNull, reason: entry.fixture);

        // Second write: set title, clear artist, leave the other fields alone.
        final firstWrittenSha = first.writtenSha256;
        final second = await platform.writeTemp(
          temp1,
          temp2,
          const TagFieldChanges(<String, String?>{
            'artist': null,
            'title': '第二版标题',
          }),
          const TagCoverWrite.keep(),
        );
        expect(second.format, entry.format, reason: entry.fixture);
        expect(second.changedFields, <String>['title', 'artist']);
        expect(second.coverAction, 'keep');
        expect(second.sizeBytes, File(temp2).lengthSync());
        expect(second.writtenSha256, await platform.sha256File(temp2));
        expect(await platform.sha256File(temp1), firstWrittenSha);
        final secondMeta = await frb_meta.audioReadMetadata(
          path: temp2,
          includeCover: true,
        );
        expect(secondMeta.title, '第二版标题', reason: entry.fixture);
        expect(secondMeta.artist, isNull, reason: entry.fixture);
        expect(secondMeta.album, '专辑名称', reason: entry.fixture);
        expect(secondMeta.genre, '民谣', reason: entry.fixture);
        expect(secondMeta.year, 2024, reason: entry.fixture);
        expect(secondMeta.trackNumber, 7, reason: entry.fixture);
        expect(secondMeta.coverBytes, isNull, reason: entry.fixture);
      }
    },
  );

  testWidgets(
    'FRB writeTemp: cover keep/set/remove, readWrittenCover and error mapping',
    (WidgetTester tester) async {
      const platform = FrbTagWritePlatform();
      final repo = _findRepoRoot();
      final fixtures = Directory(p.join(repo.path, 'fixtures', 'audio'));
      final base = await _createTempDir('pm-wb-frb-cover-');
      addTearDown(() async {
        if (base.existsSync()) await base.delete(recursive: true);
      });

      final coverJpeg = await _fixtureCoverJpeg(repo);
      final coverSha = _sha256Bytes(coverJpeg);
      final jpegPath = p.join(base.path, 'cover.jpg');
      await File(jpegPath).writeAsBytes(coverJpeg, flush: true);
      final pngBytes = await _fixtureCoverPng(repo);
      final pngPath = p.join(base.path, 'cover.png');
      await File(pngPath).writeAsBytes(pngBytes, flush: true);

      final source = await _copyFixture(
        fixtures,
        base,
        'tone_44100_stereo.mp3',
      );
      final sourceSha = await platform.sha256File(source.path);

      // Set cover on an untagged fixture copy.
      final setTemp = p.join(base.path, 'cover-set.mp3');
      final setResult = await platform.writeTemp(
        source.path,
        setTemp,
        const TagFieldChanges(<String, String?>{'title': '封面测试'}),
        TagCoverWrite.set(jpegPath),
      );
      expect(setResult.format, 'mp3');
      expect(setResult.changedFields, <String>['title']);
      expect(setResult.coverAction, 'set');
      expect(setResult.sizeBytes, File(setTemp).lengthSync());
      expect(setResult.writtenSha256, await platform.sha256File(setTemp));
      expect(await platform.sha256File(source.path), sourceSha);
      final writtenCover = await platform.readWrittenCover(setTemp);
      expect(writtenCover, isNotNull);
      expect(_sha256Bytes(writtenCover!), coverSha);
      expect(writtenCover, coverJpeg);
      final rawCover = await frb_tag.readWrittenCover(path: setTemp);
      expect(rawCover.error, isNull);
      expect(rawCover.bytes, coverJpeg);
      final setMeta = await frb_meta.audioReadMetadata(
        path: setTemp,
        includeCover: true,
      );
      expect(setMeta.title, '封面测试');
      expect(setMeta.coverBytes, isNotNull);
      expect(_sha256Bytes(setMeta.coverBytes!), coverSha);
      expect(setMeta.coverMime, 'image/jpeg');

      // Keep the cover through another text write.
      final keepTemp = p.join(base.path, 'cover-keep.mp3');
      final keepResult = await platform.writeTemp(
        setTemp,
        keepTemp,
        const TagFieldChanges(<String, String?>{'artist': '保留封面'}),
        const TagCoverWrite.keep(),
      );
      expect(keepResult.coverAction, 'keep');
      expect(keepResult.changedFields, <String>['artist']);
      final keptCover = await platform.readWrittenCover(keepTemp);
      expect(keptCover, isNotNull);
      expect(_sha256Bytes(keptCover!), coverSha);
      final keepMeta = await frb_meta.audioReadMetadata(
        path: keepTemp,
        includeCover: true,
      );
      expect(keepMeta.artist, '保留封面');
      expect(_sha256Bytes(keepMeta.coverBytes!), coverSha);

      // Remove the cover with no text changes.
      final removeTemp = p.join(base.path, 'cover-remove.mp3');
      final removeResult = await platform.writeTemp(
        keepTemp,
        removeTemp,
        const TagFieldChanges(),
        const TagCoverWrite.remove(),
      );
      expect(removeResult.coverAction, 'remove');
      expect(removeResult.changedFields, isEmpty);
      expect(removeResult.sizeBytes, File(removeTemp).lengthSync());
      expect(removeResult.writtenSha256, await platform.sha256File(removeTemp));
      expect(await platform.readWrittenCover(removeTemp), isNull);
      final rawRemove = await frb_tag.readWrittenCover(path: removeTemp);
      expect(rawRemove.error, isNull);
      expect(rawRemove.bytes, isNull);
      final removeMeta = await frb_meta.audioReadMetadata(
        path: removeTemp,
        includeCover: true,
      );
      expect(removeMeta.coverBytes, isNull);
      expect(removeMeta.title, '封面测试');
      expect(removeMeta.artist, '保留封面');

      // Error mapping on a fresh copy (all failures are structured).
      final errorSource = await _copyFixture(
        fixtures,
        base,
        'tone_44100_stereo.mp3',
        asName: 'errors.mp3',
      );
      final errorSha = await platform.sha256File(errorSource.path);

      // Unknown field: adapter and raw FRB report the same code/message.
      final rawUnknown = await frb_tag.tagWriteTemp(
        source: errorSource.path,
        temp: p.join(base.path, 'raw-unknown.tmp'),
        changes: const frb_tag.TagChangesInput(
          changedFields: <String>['lyrics'],
        ),
        cover: const frb_tag.CoverInput(action: 'keep'),
      );
      expect(rawUnknown.error, isNotNull);
      expect(rawUnknown.error!.code, TagWriteErrorCodes.invalidFields);
      expect(File(p.join(base.path, 'raw-unknown.tmp')).existsSync(), isFalse);
      final unknownError = await _expectPlatformException(
        () => platform.writeTemp(
          errorSource.path,
          p.join(base.path, 'unknown.tmp'),
          const TagFieldChanges(<String, String?>{'lyrics': 'x'}),
          const TagCoverWrite.keep(),
        ),
        code: TagWriteErrorCodes.invalidFields,
      );
      expect(unknownError.message, rawUnknown.error!.message);
      _expectSafeMessage(unknownError, <String>[base.path, errorSource.path]);
      expect(File(p.join(base.path, 'unknown.tmp')).existsSync(), isFalse);

      // Blank title -> INVALID_FIELDS before any file is touched.
      final blankError = await _expectPlatformException(
        () => platform.writeTemp(
          errorSource.path,
          p.join(base.path, 'blank.tmp'),
          const TagFieldChanges(<String, String?>{'title': '   '}),
          const TagCoverWrite.keep(),
        ),
        code: TagWriteErrorCodes.invalidFields,
      );
      _expectSafeMessage(blankError, <String>[base.path, errorSource.path]);
      expect(File(p.join(base.path, 'blank.tmp')).existsSync(), isFalse);

      // Existing temp path -> ALREADY_EXISTS, existing content untouched.
      final existingTemp = p.join(base.path, 'existing.tmp');
      await File(existingTemp).writeAsString('sentinel', flush: true);
      final existsError = await _expectPlatformException(
        () => platform.writeTemp(
          errorSource.path,
          existingTemp,
          const TagFieldChanges(<String, String?>{'title': 'x'}),
          const TagCoverWrite.keep(),
        ),
        code: TagWriteErrorCodes.alreadyExists,
      );
      _expectSafeMessage(existsError, <String>[base.path, existingTemp]);
      expect(await File(existingTemp).readAsString(), 'sentinel');

      // Missing source -> TRACK_MISSING, no temp.
      final missingSource = p.join(base.path, 'missing-source.mp3');
      final missingError = await _expectPlatformException(
        () => platform.writeTemp(
          missingSource,
          p.join(base.path, 'missing.tmp'),
          const TagFieldChanges(<String, String?>{'title': 'x'}),
          const TagCoverWrite.keep(),
        ),
        code: TagWriteErrorCodes.trackMissing,
      );
      _expectSafeMessage(missingError, <String>[base.path, missingSource]);
      expect(File(p.join(base.path, 'missing.tmp')).existsSync(), isFalse);

      // Missing cover path and a PNG cover are rejected by native validation.
      final missingCover = p.join(base.path, 'missing.jpg');
      final coverMissingError = await _expectPlatformException(
        () => platform.writeTemp(
          errorSource.path,
          p.join(base.path, 'cover-missing.tmp'),
          const TagFieldChanges(<String, String?>{'title': 'x'}),
          TagCoverWrite.set(missingCover),
        ),
        code: TagWriteErrorCodes.coverInvalid,
      );
      _expectSafeMessage(coverMissingError, <String>[
        base.path,
        errorSource.path,
        missingCover,
      ]);
      expect(
        File(p.join(base.path, 'cover-missing.tmp')).existsSync(),
        isFalse,
      );
      final pngError = await _expectPlatformException(
        () => platform.writeTemp(
          errorSource.path,
          p.join(base.path, 'cover-png.tmp'),
          const TagFieldChanges(<String, String?>{'title': 'x'}),
          TagCoverWrite.set(pngPath),
        ),
        code: TagWriteErrorCodes.unsupportedCover,
      );
      _expectSafeMessage(pngError, <String>[
        base.path,
        errorSource.path,
        pngPath,
      ]);
      expect(File(p.join(base.path, 'cover-png.tmp')).existsSync(), isFalse);
      expect(await platform.sha256File(errorSource.path), errorSha);
    },
  );

  testWidgets(
    'FRB replaceTarget and rollback: diagnostics, backup hashes, failure mapping',
    (WidgetTester tester) async {
      const platform = FrbTagWritePlatform();
      final repo = _findRepoRoot();
      final fixtures = Directory(p.join(repo.path, 'fixtures', 'audio'));
      final base = await _createTempDir('pm-wb-frb-replace-');
      addTearDown(() async {
        if (base.existsSync()) await base.delete(recursive: true);
      });

      final target = await _copyFixture(
        fixtures,
        base,
        'tone_44100_stereo.mp3',
        asName: 'target.mp3',
      );
      final originalBytes = await target.readAsBytes();
      final originalSha = _sha256Bytes(originalBytes);
      final originalIdentity = await platform.fileIdentity(target.path);
      expect(originalIdentity, isNotNull);
      expect(originalIdentity!.isWellFormed, isTrue);

      final temp = p.join(base.path, 'target-write.tmp');
      final backup = p.join(base.path, 'target-write.bak');
      final written = await platform.writeTemp(
        target.path,
        temp,
        const TagFieldChanges(<String, String?>{'title': '替换后标题'}),
        const TagCoverWrite.keep(),
      );
      expect(written.writtenSha256, await platform.sha256File(temp));

      final outcome = await platform.replaceTarget(target.path, temp, backup);
      expect(outcome.succeeded, isTrue);
      expect(outcome.win32Code, isNull);
      expect(outcome.hresult, isNull);
      expect(target.existsSync(), isTrue);
      expect(File(temp).existsSync(), isFalse);
      expect(File(backup).existsSync(), isTrue);
      expect(await platform.sha256File(target.path), written.writtenSha256);
      expect(await platform.sha256File(backup), originalSha);
      expect(await platform.fileIdentity(backup), originalIdentity);
      final replacedMeta = await frb_meta.audioReadMetadata(
        path: target.path,
        includeCover: false,
      );
      expect(replacedMeta.title, '替换后标题');

      // Rollback moves the original backup back over the replaced target.
      final rolledBack = await platform.rollback(backup, target.path);
      expect(rolledBack, isTrue);
      expect(File(backup).existsSync(), isFalse);
      expect(await platform.sha256File(target.path), originalSha);
      expect(await platform.fileIdentity(target.path), originalIdentity);
      expect(await target.readAsBytes(), originalBytes);
      final restoredMeta = await frb_meta.audioReadMetadata(
        path: target.path,
        includeCover: false,
      );
      expect(restoredMeta.title, isNull);

      // A failed ReplaceFileW is a structured outcome, not an exception.
      final replacement2 = File(p.join(base.path, 'replacement2.tmp'))
        ..writeAsBytesSync(<int>[1, 2, 3, 4]);
      final missingTarget = p.join(base.path, 'missing-target.mp3');
      final backup2 = p.join(base.path, 'missing-target.bak');
      final failedOutcome = await platform.replaceTarget(
        missingTarget,
        replacement2.path,
        backup2,
      );
      expect(failedOutcome.succeeded, isFalse);
      expect(failedOutcome.win32Code, anyOf(2, 3));
      expect(failedOutcome.hresult, isNotNull);
      expect(failedOutcome.hresult!.startsWith('0x'), isTrue);
      expect(File(missingTarget).existsSync(), isFalse);
      expect(replacement2.existsSync(), isTrue);
      expect(File(backup2).existsSync(), isFalse);
      final rawFailed = await frb_tag.tagReplace(
        target: missingTarget,
        temp: replacement2.path,
        backup: backup2,
      );
      expect(rawFailed.error, isNull);
      expect(rawFailed.outcome!.succeeded, isFalse);
      expect(rawFailed.outcome!.win32Code, failedOutcome.win32Code);
      expect(rawFailed.outcome!.hresult, failedOutcome.hresult);

      // Missing backup -> TagWritePlatformException with the native code.
      final targetShaBefore = await platform.sha256File(target.path);
      final missingBackup = p.join(base.path, 'missing.bak');
      final rawRollback = await frb_tag.tagRollback(
        backup: missingBackup,
        target: target.path,
      );
      expect(rawRollback.ok, isFalse);
      expect(rawRollback.error, isNotNull);
      final rollbackError = await _expectPlatformException(
        () => platform.rollback(missingBackup, target.path),
        code: rawRollback.error!.code,
      );
      expect(rollbackError.osCode, rawRollback.error!.osCode);
      expect(rollbackError.message, rawRollback.error!.message);
      _expectSafeMessage(rollbackError, <String>[
        base.path,
        target.path,
        missingBackup,
      ]);
      expect(await platform.sha256File(target.path), targetShaBefore);
      expect(File(missingBackup).existsSync(), isFalse);
    },
  );

  testWidgets(
    'FRB fs helpers: sha256File, fileIdentity, freeBytes and probeDirectory parity',
    (WidgetTester tester) async {
      const platform = FrbTagWritePlatform();
      const upload = FrbUploadPlatform();
      final repo = _findRepoRoot();
      final fixtures = Directory(p.join(repo.path, 'fixtures', 'audio'));
      final base = await _createTempDir('pm-wb-frb-fs-');
      addTearDown(() async {
        if (base.existsSync()) await base.delete(recursive: true);
      });

      final abc = File(p.join(base.path, 'abc.txt'))..writeAsStringSync('abc');
      expect(await platform.sha256File(abc.path), _abcSha256);
      expect(await upload.sha256File(abc.path), _abcSha256);
      final rawHash = await frb_fs.sha256File(path: abc.path);
      expect(rawHash.error, isNull);
      expect(rawHash.sha256, _abcSha256);

      final flac = await _copyFixture(fixtures, base, 'tone_44100_stereo.flac');
      expect(await platform.sha256File(flac.path), _fiveFixtures[1].sha256);
      expect(await upload.sha256File(flac.path), _fiveFixtures[1].sha256);

      // Missing path: identity null, hash throws the mapped platform error.
      final missing = p.join(base.path, 'missing.bin');
      expect(await platform.fileIdentity(missing), isNull);
      expect(await upload.fileIdentity(missing), isNull);
      final hashError = await _expectPlatformException(
        () => platform.sha256File(missing),
        code: TagWriteErrorCodes.trackMissing,
      );
      expect(hashError.osCode, anyOf(2, 3));
      _expectSafeMessage(hashError, <String>[base.path, missing]);
      final uploadHashError = await _expectUploadException(
        () => upload.sha256File(missing),
        error: UploadPlatformError.notFound,
      );
      expect(uploadHashError.osErrorCode, anyOf(2, 3));

      // 128-bit identity: lowercase 16/32 hex, well-formed and identical to
      // the existing UploadPlatform adapter for files and directories.
      final fileIdentity = await platform.fileIdentity(flac.path);
      expect(fileIdentity, isNotNull);
      expect(fileIdentity!.isWellFormed, isTrue);
      expect(
        RegExp(r'^[0-9a-f]{16}$').hasMatch(fileIdentity.volumeSerialHex),
        isTrue,
      );
      expect(
        RegExp(r'^[0-9a-f]{32}$').hasMatch(fileIdentity.fileIdHex),
        isTrue,
      );
      expect(await upload.fileIdentity(flac.path), fileIdentity);
      final dirIdentity = await platform.fileIdentity(base.path);
      expect(dirIdentity, isNotNull);
      expect(dirIdentity!.isWellFormed, isTrue);
      expect(await upload.fileIdentity(base.path), dirIdentity);

      // Free space: existing directory and not-yet-created descendants walk up
      // like FrbUploadPlatform; NUL inputs are rejected before Win32.
      final freeDir = await platform.freeBytes(base.path);
      final uploadFreeDir = await upload.freeBytes(base.path);
      expect(freeDir, greaterThan(0));
      expect((freeDir - uploadFreeDir).abs(), lessThan(64 * 1024 * 1024));
      final notCreated = p.join(base.path, 'not-created', 'deeper');
      final freeDescendant = await platform.freeBytes(notCreated);
      final uploadFreeDescendant = await upload.freeBytes(notCreated);
      expect(freeDescendant, greaterThan(0));
      expect(
        (freeDescendant - uploadFreeDescendant).abs(),
        lessThan(64 * 1024 * 1024),
      );
      final freeNul = await _expectPlatformException(
        () => platform.freeBytes('${base.path}\u0000x'),
        code: TagWriteErrorCodes.invalidPath,
      );
      expect(freeNul.osCode, isNull);
      _expectSafeMessage(freeNul, <String>[base.path]);
      final uploadFreeNul = await _expectUploadException(
        () => upload.freeBytes('${base.path}\u0000x'),
        error: UploadPlatformError.invalidPath,
      );
      expect(uploadFreeNul.osErrorCode, isNull);

      // probeDirectory parity + mapped errors.
      final probe = await platform.probeDirectory(base.path);
      final uploadProbe = await upload.probeDirectory(base.path);
      expect(probe.canonicalPath, uploadProbe.canonicalPath);
      expect(p.isAbsolute(probe.canonicalPath), isTrue);
      expect(probe.driveKind, UploadDriveKind.fixed);
      expect(uploadProbe.driveKind, probe.driveKind);
      expect(probe.freeBytes, greaterThan(0));
      expect(probe.isReparsePoint, isFalse);
      expect(probe.isReparsePoint, uploadProbe.isReparsePoint);
      final rawProbe = await frb_fs.probeDirectory(path: base.path);
      expect(rawProbe.error, isNull);
      expect(rawProbe.probe!.canonicalPath, probe.canonicalPath);
      expect(rawProbe.probe!.driveKind, 'fixed');

      final missingDir = p.join(base.path, 'missing-dir');
      final probeMissing = await _expectPlatformException(
        () => platform.probeDirectory(missingDir),
        code: TagWriteErrorCodes.trackMissing,
      );
      expect(probeMissing.osCode, anyOf(2, 3));
      _expectSafeMessage(probeMissing, <String>[base.path, missingDir]);
      final probeFile = await _expectPlatformException(
        () => platform.probeDirectory(abc.path),
        code: TagWriteErrorCodes.invalidPath,
      );
      expect(probeFile.osCode, 267);
      _expectSafeMessage(probeFile, <String>[base.path, abc.path]);
      final probeNul = await _expectPlatformException(
        () => platform.probeDirectory('${base.path}\u0000bad'),
        code: TagWriteErrorCodes.invalidPath,
      );
      expect(probeNul.osCode, isNull);
      _expectSafeMessage(probeNul, <String>[base.path]);
    },
  );

  testWidgets(
    'TagWriteService end-to-end with FrbTagWritePlatform: snapshot, apply, replay, 412, recover',
    (WidgetTester tester) async {
      const platform = FrbTagWritePlatform();
      final repo = _findRepoRoot();
      final fixtures = Directory(p.join(repo.path, 'fixtures', 'audio'));
      final base = await _createTempDir('pm-wb-frb-service-');
      LibraryStore? store;
      addTearDown(() async {
        await store?.close();
        if (base.existsSync()) await base.delete(recursive: true);
      });
      try {
        final libraryDir = Directory(p.join(base.path, 'library'));
        final albumDir = Directory(p.join(libraryDir.path, 'album'));
        await albumDir.create(recursive: true);
        final targetFile = File(p.join(albumDir.path, 'song.mp3'));
        await File(p.join(fixtures.path, 'tone_44100_stereo.mp3'))
            .copy(targetFile.path);
        final otherFile = File(p.join(libraryDir.path, 'aaa.flac'));
        await File(p.join(fixtures.path, 'tone_44100_stereo.flac'))
            .copy(otherFile.path);
        final coversDir = Directory(p.join(base.path, 'covers'));
        await coversDir.create(recursive: true);
        final stageDir = Directory(p.join(base.path, 'cover_stage'));

        store = await LibraryStore.open(
          databasePath: p.join(base.path, 'library.sqlite'),
          coverCacheDir: coversDir.path,
          uploadPlatform: const FrbUploadPlatform(),
        );
        final root = await store.addRoot(libraryDir.path);
        final scan = await store.rescanRoot(root.id, readAudioMetadataWithFrb);
        expect(scan.added, 2);
        expect(scan.errors, 0);
        final tracks = await store.listTracks();
        expect(tracks.length, 2);
        final targetTrack = tracks.firstWhere(
          (track) => track.fileName == 'song.mp3',
        );
        final otherTrack = tracks.firstWhere(
          (track) => track.fileName == 'aaa.flac',
        );
        expect(targetTrack.title, 'song');
        expect(otherTrack.title, 'aaa');
        final initial = (await store.getTrackFileState(targetTrack.id))!;
        expect(initial.metadataVersion, 1);

        final service = TagWriteService(
          store: store,
          platform: platform,
          coverStageDir: stageDir.path,
        );
        await service.recover();

        final before = await service.editSnapshot(targetTrack.id);
        expect(before.metadataVersion, 1);
        expect(before.fields['title'], 'song');
        expect(before.fields['artist'], isNull);
        expect(before.coverSha256, isNull);
        expect(before.capabilities.readable, isTrue);
        expect(before.capabilities.writable, isTrue);
        expect(before.capabilities.playable, isTrue);
        expect(before.capabilities.format, 'mp3');
        expect(before.capabilities.fields, tagEditableFields);

        final initialSorted = await store.queryTracks(
          query: const TrackQuery(
            sort: TrackSort(
              field: TrackSortField.title,
              direction: SortDirection.asc,
            ),
          ),
          limit: 50,
        );
        expect(
          initialSorted.tracks.map((track) => track.title).toList(),
          <String>['aaa', 'song'],
        );

        // stageCover normalizes the PNG fixture cover to JPEG q85.
        final pngBytes = await _fixtureCoverPng(repo);
        final stage = await service.stageCover(pngBytes, 'image/png');
        expect(stage.mime, 'image/jpeg');
        expect(stage.sizeBytes, greaterThan(0));
        final stagedFile = File(p.join(stageDir.path, '${stage.stageId}.jpg'));
        expect(stagedFile.existsSync(), isTrue);
        final stagedBytes = await stagedFile.readAsBytes();
        expect(_sha256Bytes(stagedBytes), stage.sha256);
        expect(stagedBytes.sublist(0, 3), <int>[0xFF, 0xD8, 0xFF]);
        expect(stagedBytes.sublist(stagedBytes.length - 2), <int>[0xFF, 0xD9]);

        final request = TagWriteRequest(
          requestId: 'wb-frb-e2e-0001',
          trackId: targetTrack.id,
          baseVersion: before.metadataVersion,
          fields: const <String, String?>{
            'title': '中文标题 🎵',
            'artist': '中文艺术家',
            'album': '端到端专辑',
            'genre': '民谣',
            'year': '2024',
            'trackNumber': '7',
          },
          coverAction: TagCoverAction.set,
          coverStageId: stage.stageId,
        );
        final applied = await service.apply(request);
        expect(applied.replayed, isFalse);
        final after = applied.snapshot;
        expect(after.trackId, targetTrack.id);
        expect(after.metadataVersion, 2);
        expect(after.fields['title'], '中文标题 🎵');
        expect(after.fields['artist'], '中文艺术家');
        expect(after.fields['album'], '端到端专辑');
        expect(after.fields['genre'], '民谣');
        expect(after.fields['year'], 2024);
        expect(after.fields['trackNumber'], 7);
        expect(after.coverSha256, stage.sha256);
        expect(after.capabilities.readable, isTrue);
        expect(after.capabilities.writable, isTrue);
        expect(after.capabilities.format, 'mp3');

        // Independent file readback (text + cover).
        final fileMeta = await readAudioMetadataWithFrb(
          targetFile.path,
          includeCover: true,
        );
        expect(fileMeta.title, '中文标题 🎵');
        expect(fileMeta.artist, '中文艺术家');
        expect(fileMeta.album, '端到端专辑');
        expect(fileMeta.genre, '民谣');
        expect(fileMeta.year, 2024);
        expect(fileMeta.trackNumber, 7);
        expect(fileMeta.coverBytes, isNotNull);
        expect(_sha256Bytes(fileMeta.coverBytes!), stage.sha256);
        expect(fileMeta.coverMime, 'image/jpeg');

        // DB state: version, content hash, identity, fields, cover cache.
        final targetSha = await platform.sha256File(targetFile.path);
        expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(targetSha), isTrue);
        final state = (await store.getTrackFileState(targetTrack.id))!;
        expect(state.metadataVersion, 2);
        expect(state.contentSha256, targetSha);
        final identity = await platform.fileIdentity(targetFile.path);
        expect(identity, isNotNull);
        expect(identity!.isWellFormed, isTrue);
        expect(state.volumeSerialHex, identity.volumeSerialHex);
        expect(state.fileIdHex, identity.fileIdHex);
        final trackRow = (await store.getTrack(targetTrack.id))!;
        expect(trackRow.title, '中文标题 🎵');
        expect(trackRow.artist, '中文艺术家');
        expect(trackRow.album, '端到端专辑');
        expect(trackRow.genre, '民谣');
        expect(trackRow.year, 2024);
        expect(trackRow.trackNumber, 7);
        expect(trackRow.coverRelPath, '${stage.sha256}.jpg');
        expect(trackRow.coverMime, 'image/jpeg');
        expect(trackRow.coverSha256, stage.sha256);
        expect(trackRow.fileSize, targetFile.lengthSync());
        expect(trackRow.isMissing, isFalse);
        final cachedCoverPath = store.coverFilePath(trackRow);
        expect(cachedCoverPath, isNotNull);
        final cachedCover = File(cachedCoverPath!);
        expect(cachedCover.existsSync(), isTrue);
        expect(_sha256Bytes(await cachedCover.readAsBytes()), stage.sha256);

        // Sort and search keys now reflect the new values.
        final sorted = await store.queryTracks(
          query: const TrackQuery(
            sort: TrackSort(
              field: TrackSortField.title,
              direction: SortDirection.asc,
            ),
          ),
          limit: 50,
        );
        expect(sorted.tracks.map((track) => track.title).toList(), <String>[
          'aaa',
          '中文标题 🎵',
        ]);
        for (final search in <String>['中文标题', '中文艺术家', '端到端专辑']) {
          final page = await store.queryTracks(
            query: TrackQuery(search: search),
            limit: 50,
          );
          expect(page.tracks.map((track) => track.id).toList(), <String>[
            targetTrack.id,
          ], reason: 'search_text should match $search');
        }

        // Idempotent replay of the completed request: no new version/file write.
        final replay = await service.apply(request);
        expect(replay.replayed, isTrue);
        expect(replay.snapshot.metadataVersion, 2);
        expect(replay.snapshot.fields['title'], '中文标题 🎵');
        expect(replay.snapshot.coverSha256, stage.sha256);
        expect(await platform.sha256File(targetFile.path), targetSha);
        expect(
          (await store.getTrackFileState(targetTrack.id))!.metadataVersion,
          2,
        );

        // Stale baseVersion -> 412 semantics; file and DB stay untouched.
        final stale = await _expectStaleVersion(
          () => service.apply(
            TagWriteRequest(
              requestId: 'wb-frb-e2e-0002',
              trackId: targetTrack.id,
              baseVersion: 1,
              fields: const <String, String?>{'title': '不会写入'},
            ),
          ),
        );
        expect(stale.current.metadataVersion, 2);
        expect(stale.current.fields['title'], '中文标题 🎵');
        expect(stale.current.coverSha256, stage.sha256);
        expect(await platform.sha256File(targetFile.path), targetSha);
        expect(
          (await store.getTrackFileState(targetTrack.id))!.metadataVersion,
          2,
        );

        // Second edit: clear title/artist/genre and keep the cover. The file has
        // no TITLE tag; the DB falls back to the file stem 'song'.
        final cleared = await service.apply(
          TagWriteRequest(
            requestId: 'wb-frb-e2e-0003',
            trackId: targetTrack.id,
            baseVersion: 2,
            fields: const <String, String?>{
              'title': null,
              'artist': null,
              'genre': null,
            },
            coverAction: TagCoverAction.keep,
          ),
        );
        expect(cleared.replayed, isFalse);
        expect(cleared.snapshot.metadataVersion, 3);
        expect(cleared.snapshot.fields['title'], 'song');
        expect(cleared.snapshot.fields['artist'], isNull);
        expect(cleared.snapshot.fields['genre'], isNull);
        expect(cleared.snapshot.fields['album'], '端到端专辑');
        expect(cleared.snapshot.fields['year'], 2024);
        expect(cleared.snapshot.fields['trackNumber'], 7);
        expect(cleared.snapshot.coverSha256, stage.sha256);
        final clearedMeta = await readAudioMetadataWithFrb(
          targetFile.path,
          includeCover: true,
        );
        expect(clearedMeta.title, isNull);
        expect(clearedMeta.artist, isNull);
        expect(clearedMeta.album, '端到端专辑');
        expect(clearedMeta.genre, isNull);
        expect(clearedMeta.year, 2024);
        expect(clearedMeta.trackNumber, 7);
        expect(clearedMeta.coverBytes, isNotNull);
        expect(_sha256Bytes(clearedMeta.coverBytes!), stage.sha256);

        final clearedSha = await platform.sha256File(targetFile.path);
        expect(clearedSha, isNot(targetSha));
        final clearedState = (await store.getTrackFileState(targetTrack.id))!;
        expect(clearedState.metadataVersion, 3);
        expect(clearedState.contentSha256, clearedSha);
        final clearedIdentity = await platform.fileIdentity(targetFile.path);
        expect(clearedIdentity, isNotNull);
        expect(clearedState.volumeSerialHex, clearedIdentity!.volumeSerialHex);
        expect(clearedState.fileIdHex, clearedIdentity.fileIdHex);
        final clearedRow = (await store.getTrack(targetTrack.id))!;
        expect(clearedRow.title, 'song');
        expect(clearedRow.artist, isNull);
        expect(clearedRow.genre, isNull);
        expect(clearedRow.album, '端到端专辑');
        expect(clearedRow.coverSha256, stage.sha256);
        expect(clearedRow.coverRelPath, '${stage.sha256}.jpg');
        final clearedSorted = await store.queryTracks(
          query: const TrackQuery(
            sort: TrackSort(
              field: TrackSortField.title,
              direction: SortDirection.asc,
            ),
          ),
          limit: 50,
        );
        expect(
          clearedSorted.tracks.map((track) => track.title).toList(),
          <String>['aaa', 'song'],
        );
        final oldArtistSearch = await store.queryTracks(
          query: const TrackQuery(search: '中文艺术家'),
          limit: 50,
        );
        expect(oldArtistSearch.tracks, isEmpty);
        final albumSearch = await store.queryTracks(
          query: const TrackQuery(search: '端到端专辑'),
          limit: 50,
        );
        expect(albumSearch.tracks.map((track) => track.id).toList(), <String>[
          targetTrack.id,
        ]);
        final cachedCoverAfter = store.coverFilePath(clearedRow);
        expect(cachedCoverAfter, isNotNull);
        expect(
          _sha256Bytes(await File(cachedCoverAfter!).readAsBytes()),
          stage.sha256,
        );

        // recover is idempotent after commit; jobs are terminal and stages gone.
        await service.recover();
        expect(
          (await store.getTrackFileState(targetTrack.id))!.metadataVersion,
          3,
        );
        expect(await platform.sha256File(targetFile.path), clearedSha);
        final jobs = await store.runExclusive((tx) => tx.listAllJobs());
        expect(jobs, isNotEmpty);
        expect(
          jobs.every((job) => tagTerminalJobStates.contains(job.state)),
          isTrue,
        );
        final stages = await store.runExclusive((tx) => tx.listCoverStages());
        expect(stages, isEmpty);
      } finally {
        await store?.close();
        store = null;
      }
    },
  );
}
