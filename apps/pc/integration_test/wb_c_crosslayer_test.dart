// WB-C cross-layer functional integration tests: real temporary library
// (SQLite + cover cache), real FrbTagWritePlatform (Rust/FRB) and real
// TagWriteService. Covers the five writable formats end-to-end, capability /
// DB / sort-key / search / cover-cache verification, 412, idempotency and
// requestId conflicts, same-track concurrency, external file changes, the
// .ogg and GBK read-only gates, cover stage TTL/cleanup, and scan/writeback
// mutual exclusion. Fixtures are copied read-only; no real music library is
// touched.
//
// Run from P:\\apps\\pc:
//   flutter test integration_test\\wb_c_crosslayer_test.dart -d windows --no-pub

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/pc_metadata_reader.dart';
import 'package:personal_music_pc/src/rust/frb_generated.dart';

import 'support/wb_c_support.dart';

String _trackAbsPath(WbCEnv env, LibraryTrack track) =>
    p.joinAll(<String>[env.libraryDir.path, ...track.relativePath.split('/')]);

List<String> _leftoverWritebackFiles(WbCEnv env) {
  final leftovers = <String>[];
  for (final entity in env.libraryDir.listSync(recursive: true)) {
    if (p.basename(entity.path).startsWith('.pm-writeback-')) {
      leftovers.add(entity.path);
    }
  }
  return leftovers;
}

/// normalizeSortKey zero-pads digit runs to 12 characters ('mp3' becomes
/// 'mp000000000003'); only the mp3 fixture name contains digits.
String _paddedFormat(String format) =>
    format == 'mp3' ? 'mp000000000003' : format;

void _expectWritableCapabilities(TagCapabilities caps, String format) {
  expect(caps.readable, isTrue);
  expect(caps.writable, isTrue);
  expect(caps.playable, isTrue);
  expect(caps.format, format);
  expect(caps.reason, isNull);
  expect(caps.encodingStatus, 'clean');
  expect(caps.encodingSuspiciousFrames, 0);
  expect(caps.coverWritable, isTrue);
  expect(caps.coverReason, isNull);
  expect(caps.fields, tagEditableFields);
}

Future<bool> _probeWritableDrive(String path) async {
  try {
    final dir = Directory(path);
    if (!dir.existsSync()) await dir.create(recursive: true);
    final probe = File(p.join(dir.path, 'probe.txt'));
    await probe.writeAsString('ok', flush: true);
    await probe.delete();
    await dir.delete();
    return true;
  } on FileSystemException {
    return false;
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await RustLib.init();
    final d = Directory(r'D:\').existsSync();
    final e = Directory(r'E:\').existsSync();
    // ignore: avoid_print
    print('WB_C_TEST_DRIVES=D:$d E:$e');
  });

  for (final spec in wbCFiveFixtures) {
    testWidgets(
      'WB-C five formats: ${spec.format} text+cover set/keep/remove/clear, readback, DB keys, rescan unchanged',
      (WidgetTester tester) async {
        final env = await WbCEnv.create(
          label: 'five-${spec.format}',
          formats: <String>[spec.format],
        );
        addTearDown(env.dispose);
        final track = env.trackFor(spec.format);
        final targetFile = File(_trackAbsPath(env, track));
        expect(targetFile.existsSync(), isTrue);
        // The copied fixture is the read-only repository fixture (digest per
        // fixtures/audio/manifest.json); the fixture itself is never modified.
        expect(
          await env.platform.inner.sha256File(targetFile.path),
          spec.sha256,
        );
        final repoFixtureSha = await env.platform.inner.sha256File(
          p.join(env.repoRoot.path, 'fixtures', 'audio', spec.fixture),
        );
        expect(repoFixtureSha, spec.sha256);

        // --- editSnapshot: version 1 + writable capabilities (cover too).
        final before = await env.service.editSnapshot(track.id);
        expect(before.trackId, track.id);
        expect(before.metadataVersion, 1);
        expect(before.fields, <String, Object?>{
          'title': 'wb_${spec.format}',
          'artist': null,
          'album': null,
          'genre': null,
          'year': null,
          'trackNumber': null,
        });
        expect(before.coverSha256, isNull);
        _expectWritableCapabilities(before.capabilities, spec.format);
        expect(track.title, 'wb_${spec.format}');

        // --- stageCover with real fixture cover bytes (PNG or JPEG input).
        final bool pngInput =
            spec.format == 'mp3' ||
            spec.format == 'wav' ||
            spec.format == 'ape';
        final Uint8List coverInput = pngInput
            ? await env.coverPng()
            : await env.coverJpeg();
        final stage = await env.service.stageCover(
          coverInput,
          pngInput ? 'image/png' : 'image/jpeg',
        );
        expect(stage.mime, 'image/jpeg');
        expect(stage.sizeBytes, greaterThan(0));
        expect(
          stage.expiresAt.toUtc(),
          env.clock.now.add(tagCoverStageTtl).toUtc(),
        );
        final stagePath = p.join(env.stageDir.path, '${stage.stageId}.jpg');
        final stagedFile = File(stagePath);
        expect(stagedFile.existsSync(), isTrue);
        final stagedBytes = await stagedFile.readAsBytes();
        expect(wbCSha256(stagedBytes), stage.sha256);
        expect(stagedBytes.sublist(0, 3), <int>[0xFF, 0xD8, 0xFF]);
        expect(stagedBytes.sublist(stagedBytes.length - 2), <int>[0xFF, 0xD9]);

        // --- apply #1: all six fields (English + Chinese genre) + cover set.
        final title1 = 'WB-C Title ${spec.format}';
        final request1 = TagWriteRequest(
          requestId: 'wb-c-${spec.format}-set-0001',
          trackId: track.id,
          baseVersion: 1,
          fields: <String, String?>{
            'title': title1,
            'artist': 'WB-C Artist',
            'album': 'WB-C Album',
            'genre': '民谣 Folk',
            'year': '2024',
            'trackNumber': '7',
          },
          coverAction: TagCoverAction.set,
          coverStageId: stage.stageId,
        );
        final applied1 = await env.service.apply(request1);
        expect(applied1.replayed, isFalse);
        final snap1 = applied1.snapshot;
        expect(snap1.metadataVersion, 2);
        expect(snap1.fields['title'], title1);
        expect(snap1.fields['artist'], 'WB-C Artist');
        expect(snap1.fields['album'], 'WB-C Album');
        expect(snap1.fields['genre'], '民谣 Folk');
        expect(snap1.fields['year'], 2024);
        expect(snap1.fields['trackNumber'], 7);
        expect(snap1.coverSha256, stage.sha256);
        _expectWritableCapabilities(snap1.capabilities, spec.format);

        // File readback through the independent FRB metadata API.
        final meta1 = await readAudioMetadataWithFrb(
          targetFile.path,
          includeCover: true,
        );
        expect(meta1.title, title1);
        expect(meta1.artist, 'WB-C Artist');
        expect(meta1.album, 'WB-C Album');
        expect(meta1.genre, '民谣 Folk');
        expect(meta1.year, 2024);
        expect(meta1.trackNumber, 7);
        expect(meta1.coverBytes, isNotNull);
        expect(wbCSha256(meta1.coverBytes!), stage.sha256);
        expect(meta1.coverMime, 'image/jpeg');
        final rawCover = await env.platform.inner.readWrittenCover(
          targetFile.path,
        );
        expect(rawCover, isNotNull);
        expect(wbCSha256(rawCover!), stage.sha256);

        // DB raw row: version, content SHA, identity, sort/search keys, cover.
        final targetSha1 = await env.platform.inner.sha256File(targetFile.path);
        expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(targetSha1), isTrue);
        final identity1 = await env.platform.inner.fileIdentity(
          targetFile.path,
        );
        expect(identity1, isNotNull);
        expect(identity1!.isWellFormed, isTrue);
        final raw1 = await env.rawTrack(track.id);
        expect(raw1['metadata_version'], 2);
        expect(raw1['title'], title1);
        expect(raw1['artist'], 'WB-C Artist');
        expect(raw1['album'], 'WB-C Album');
        expect(raw1['genre'], '民谣 Folk');
        expect(raw1['year'], 2024);
        expect(raw1['track_number'], 7);
        expect(raw1['content_sha256'], targetSha1);
        expect(raw1['file_size'], targetFile.lengthSync());
        expect(
          raw1['file_mtime_ns'],
          targetFile.statSync().modified.microsecondsSinceEpoch * 1000,
        );
        expect(raw1['volume_serial_hex'], identity1.volumeSerialHex);
        expect(raw1['file_id_hex'], identity1.fileIdHex);
        expect(raw1['sort_title'], 'wb-c title ${_paddedFormat(spec.format)}');
        expect(raw1['sort_artist'], 'wb-c artist');
        expect(raw1['sort_album'], 'wb-c album');
        expect(
          raw1['search_text'],
          'wb-c title ${spec.format} wb-c artist wb-c album',
        );
        expect(raw1['cover_rel_path'], '${stage.sha256}.jpg');
        expect(raw1['cover_mime'], 'image/jpeg');
        expect(raw1['cover_sha256'], stage.sha256);
        final state1 = (await env.store.getTrackFileState(track.id))!;
        expect(state1.metadataVersion, 2);
        expect(state1.contentSha256, targetSha1);
        expect(state1.volumeSerialHex, identity1.volumeSerialHex);
        expect(state1.fileIdHex, identity1.fileIdHex);

        // Cover cache original + 128/256/512 variants.
        final row1 = (await env.store.getTrack(track.id))!;
        expect(row1.coverRelPath, '${stage.sha256}.jpg');
        expect(row1.coverMime, 'image/jpeg');
        expect(row1.coverSha256, stage.sha256);
        expect(row1.fileSize, targetFile.lengthSync());
        expect(row1.isMissing, isFalse);
        final cachedPath = env.store.coverFilePath(row1);
        expect(cachedPath, isNotNull);
        final cachedFile = File(cachedPath!);
        expect(cachedFile.existsSync(), isTrue);
        expect(await cachedFile.readAsBytes(), stagedBytes);
        for (final size in coverVariantSizes) {
          final variant = File(
            p.join(
              env.coverDir.path,
              CoverCache.variantRelativePath(stage.sha256, size),
            ),
          );
          expect(variant.existsSync(), isTrue, reason: 'cover variant $size');
        }
        // Stage was consumed (row + file gone) after the successful apply.
        expect(await env.stages(), isEmpty);
        expect(stagedFile.existsSync(), isFalse);
        expect(await env.jobs(), hasLength(1));
        expect((await env.jobs()).single.state, 'completed');
        expect(
          (await env.store.queryTracks(
            query: const TrackQuery(search: 'wb-c artist'),
            limit: 10,
          )).tracks.map((LibraryTrack t) => t.id),
          <String>[track.id],
        );

        // --- apply #2: Chinese title/emoji, clear artist+genre, keep cover,
        // preserve album/year/trackNumber.
        final title2 = '中文标题 🎵 ${spec.format}';
        final applied2 = await env.service.apply(
          TagWriteRequest(
            requestId: 'wb-c-${spec.format}-clear-0002',
            trackId: track.id,
            baseVersion: 2,
            fields: <String, String?>{
              'title': title2,
              'artist': null,
              'genre': null,
            },
          ),
        );
        expect(applied2.replayed, isFalse);
        expect(applied2.snapshot.metadataVersion, 3);
        expect(applied2.snapshot.fields['title'], title2);
        expect(applied2.snapshot.fields['artist'], isNull);
        expect(applied2.snapshot.fields['album'], 'WB-C Album');
        expect(applied2.snapshot.fields['genre'], isNull);
        expect(applied2.snapshot.fields['year'], 2024);
        expect(applied2.snapshot.fields['trackNumber'], 7);
        expect(applied2.snapshot.coverSha256, stage.sha256);
        final meta2 = await readAudioMetadataWithFrb(
          targetFile.path,
          includeCover: true,
        );
        expect(meta2.title, title2);
        expect(meta2.artist, isNull);
        expect(meta2.album, 'WB-C Album');
        expect(meta2.genre, isNull);
        expect(meta2.year, 2024);
        expect(meta2.trackNumber, 7);
        expect(wbCSha256(meta2.coverBytes!), stage.sha256);
        final raw2 = await env.rawTrack(track.id);
        expect(raw2['metadata_version'], 3);
        expect(raw2['title'], title2);
        expect(raw2['artist'], isNull);
        expect(raw2['genre'], isNull);
        expect(raw2['sort_artist'], '');
        expect(raw2['sort_album'], 'wb-c album');
        expect(raw2['sort_title'], startsWith('zhongwenbiaoti 🎵'));
        expect(raw2['sort_title'], contains('🎵'));
        expect(raw2['sort_title'], endsWith(_paddedFormat(spec.format)));
        expect(raw2['search_text'], '中文标题 🎵 ${spec.format} wb-c album');
        final targetSha2 = await env.platform.inner.sha256File(targetFile.path);
        expect(raw2['content_sha256'], targetSha2);
        expect(targetSha2, isNot(targetSha1));
        expect(
          (await env.store.queryTracks(
            query: const TrackQuery(search: '中文标题'),
            limit: 10,
          )).tracks.map((LibraryTrack t) => t.id),
          <String>[track.id],
        );
        expect(
          (await env.store.queryTracks(
            query: const TrackQuery(search: 'wb-c artist'),
            limit: 10,
          )).tracks,
          isEmpty,
        );
        final row2 = (await env.store.getTrack(track.id))!;
        expect(
          await File(env.store.coverFilePath(row2)!).readAsBytes(),
          stagedBytes,
        );

        // --- apply #3: clear title (DB fallback to file stem), clear
        // trackNumber, remove cover. Other fields keep their values.
        final applied3 = await env.service.apply(
          TagWriteRequest(
            requestId: 'wb-c-${spec.format}-remove-0003',
            trackId: track.id,
            baseVersion: 3,
            fields: const <String, String?>{'title': null, 'trackNumber': null},
            coverAction: TagCoverAction.remove,
          ),
        );
        expect(applied3.replayed, isFalse);
        expect(applied3.snapshot.metadataVersion, 4);
        expect(applied3.snapshot.fields['title'], 'wb_${spec.format}');
        expect(applied3.snapshot.fields['trackNumber'], isNull);
        expect(applied3.snapshot.fields['album'], 'WB-C Album');
        expect(applied3.snapshot.fields['year'], 2024);
        expect(applied3.snapshot.coverSha256, isNull);
        final meta3 = await readAudioMetadataWithFrb(
          targetFile.path,
          includeCover: true,
        );
        expect(meta3.title, isNull);
        expect(meta3.trackNumber, isNull);
        expect(meta3.album, 'WB-C Album');
        expect(meta3.year, 2024);
        expect(meta3.coverBytes, isNull);
        expect(
          await env.platform.inner.readWrittenCover(targetFile.path),
          isNull,
        );
        final raw3 = await env.rawTrack(track.id);
        expect(raw3['metadata_version'], 4);
        expect(raw3['title'], 'wb_${spec.format}');
        expect(raw3['track_number'], isNull);
        expect(raw3['sort_title'], 'wb_${_paddedFormat(spec.format)}');
        expect(raw3['search_text'], 'wb_${spec.format} wb-c album');
        expect(raw3['cover_rel_path'], isNull);
        expect(raw3['cover_mime'], isNull);
        expect(raw3['cover_sha256'], isNull);
        final row3 = (await env.store.getTrack(track.id))!;
        expect(row3.coverRelPath, isNull);
        expect(row3.coverSha256, isNull);
        expect(env.store.coverFilePath(row3), isNull);
        // The unreferenced cover and its variants are pruned after apply.
        expect(
          File(p.join(env.coverDir.path, '${stage.sha256}.jpg')).existsSync(),
          isFalse,
        );
        for (final size in coverVariantSizes) {
          expect(
            File(
              p.join(
                env.coverDir.path,
                CoverCache.variantRelativePath(stage.sha256, size),
              ),
            ).existsSync(),
            isFalse,
            reason: 'pruned variant $size',
          );
        }

        // --- apply #4: keep cover (already absent) with a text-only change.
        final applied4 = await env.service.apply(
          TagWriteRequest(
            requestId: 'wb-c-${spec.format}-keep-0004',
            trackId: track.id,
            baseVersion: 4,
            fields: const <String, String?>{'album': 'WB-C Album Keep'},
          ),
        );
        expect(applied4.replayed, isFalse);
        expect(applied4.snapshot.metadataVersion, 5);
        expect(applied4.snapshot.coverSha256, isNull);
        expect(applied4.snapshot.fields['album'], 'WB-C Album Keep');
        final meta4 = await readAudioMetadataWithFrb(
          targetFile.path,
          includeCover: true,
        );
        expect(meta4.album, 'WB-C Album Keep');
        expect(meta4.coverBytes, isNull);
        final raw4 = await env.rawTrack(track.id);
        expect(raw4['cover_rel_path'], isNull);
        expect(raw4['search_text'], 'wb_${spec.format} wb-c album keep');
        expect(env.platform.replaceCalls, 4);
        expect(_leftoverWritebackFiles(env), isEmpty);

        // --- rescan after all writes: unchanged, same version, same count.
        final summary = await env.scan();
        expect(summary.added, 0);
        expect(summary.updated, 0);
        expect(summary.unchanged, 1);
        expect(summary.missing, 0);
        expect(summary.errors, 0);
        expect(
          (await env.store.getTrackFileState(track.id))!.metadataVersion,
          5,
        );
        final tracksAfter = await env.store.listTracks();
        expect(tracksAfter, hasLength(1));
        expect(tracksAfter.single.id, track.id);
        expect(tracksAfter.single.title, 'wb_${spec.format}');
        // Repository fixture unchanged after the whole run.
        expect(
          await env.platform.inner.sha256File(
            p.join(env.repoRoot.path, 'fixtures', 'audio', spec.fixture),
          ),
          spec.sha256,
        );
      },
    );
  }

  testWidgets(
    'WB-C 412 stale version has no side effects; completed replay and requestId conflict',
    (WidgetTester tester) async {
      final env = await WbCEnv.create(label: 'idem', formats: <String>['mp3']);
      addTearDown(env.dispose);
      final track = env.trackFor('mp3');
      final targetFile = File(_trackAbsPath(env, track));
      final stage = await env.service.stageCover(
        await env.coverPng(),
        'image/png',
      );
      const requestId = 'wb-c-idem-0001';
      final request = TagWriteRequest(
        requestId: requestId,
        trackId: track.id,
        baseVersion: 1,
        fields: const <String, String?>{'title': '第一版', 'artist': '艺术家'},
        coverAction: TagCoverAction.set,
        coverStageId: stage.stageId,
      );
      final first = await env.service.apply(request);
      expect(first.replayed, isFalse);
      expect(first.snapshot.metadataVersion, 2);
      expect(first.snapshot.fields['title'], '第一版');
      expect(first.snapshot.coverSha256, stage.sha256);
      final shaAfterFirst = await env.platform.inner.sha256File(
        targetFile.path,
      );
      expect(await env.jobs(), hasLength(1));
      expect((await env.jobs()).single.state, 'completed');
      expect(await env.stages(), isEmpty);

      // Completed replay: returns the current snapshot and never bumps again.
      final replay = await env.service.apply(request);
      expect(replay.replayed, isTrue);
      expect(replay.snapshot.metadataVersion, 2);
      expect(replay.snapshot.fields['title'], '第一版');
      expect(replay.snapshot.coverSha256, stage.sha256);
      expect(
        await env.platform.inner.sha256File(targetFile.path),
        shaAfterFirst,
      );
      expect(await env.jobs(), hasLength(1));
      expect(env.platform.replaceCalls, 1);

      // Same requestId, different payload -> 409 REQUEST_ID_CONFLICT.
      final conflict = await wbCExpectConflict(
        () => env.service.apply(
          TagWriteRequest(
            requestId: requestId,
            trackId: track.id,
            baseVersion: 1,
            fields: const <String, String?>{'title': '不同负载'},
          ),
        ),
        code: TagWriteErrorCodes.requestIdConflict,
      );
      expect(conflict.code, TagWriteErrorCodes.requestIdConflict);
      expect(
        await env.platform.inner.sha256File(targetFile.path),
        shaAfterFirst,
      );
      expect((await env.store.getTrackFileState(track.id))!.metadataVersion, 2);
      expect(await env.jobs(), hasLength(1));
      expect(await env.jobByRequestId(requestId), isNotNull);

      // Stale baseVersion -> 412 (StaleVersionException) with the current
      // snapshot; fresh stage is neither claimed nor deleted, no job created.
      final stage2 = await env.service.stageCover(
        await env.coverJpeg(),
        'image/jpeg',
      );
      final stage2File = File(
        p.join(env.stageDir.path, '${stage2.stageId}.jpg'),
      );
      expect(stage2File.existsSync(), isTrue);
      final stale = await wbCExpectStale(
        () => env.service.apply(
          TagWriteRequest(
            requestId: 'wb-c-idem-stale-0002',
            trackId: track.id,
            baseVersion: 1,
            fields: const <String, String?>{'title': '不会写入'},
            coverAction: TagCoverAction.set,
            coverStageId: stage2.stageId,
          ),
        ),
      );
      expect(stale.current.metadataVersion, 2);
      expect(stale.current.fields['title'], '第一版');
      expect(stale.current.fields['artist'], '艺术家');
      expect(stale.current.coverSha256, stage.sha256);
      expect(stale.current.capabilities.writable, isTrue);
      expect(stale.current.capabilities.coverWritable, isTrue);
      expect(
        await env.platform.inner.sha256File(targetFile.path),
        shaAfterFirst,
      );
      expect((await env.store.getTrackFileState(track.id))!.metadataVersion, 2);
      expect(await env.jobs(), hasLength(1));
      expect(await env.jobByRequestId('wb-c-idem-stale-0002'), isNull);
      expect((await env.jobs()).single.requestId, requestId);
      final stage2Row = await env.stage(stage2.stageId);
      expect(stage2Row, isNotNull);
      expect(stage2Row!.claimedByJobId, isNull);
      expect(stage2File.existsSync(), isTrue);
      expect(await env.rawCount('tag_write_jobs'), 1);

      // The unconsumed stage remains usable after the 412.
      final second = await env.service.apply(
        TagWriteRequest(
          requestId: 'wb-c-idem-0003',
          trackId: track.id,
          baseVersion: 2,
          fields: const <String, String?>{'title': '第二版'},
          coverAction: TagCoverAction.set,
          coverStageId: stage2.stageId,
        ),
      );
      expect(second.replayed, isFalse);
      expect(second.snapshot.metadataVersion, 3);
      expect(second.snapshot.fields['title'], '第二版');
      expect(second.snapshot.coverSha256, stage2.sha256);
      expect(await env.stage(stage2.stageId), isNull);
      expect(stage2File.existsSync(), isFalse);
      expect(await env.rawCount('tag_write_jobs'), 2);
      expect(_leftoverWritebackFiles(env), isEmpty);
    },
  );

  testWidgets(
    'WB-C same-track concurrent applies: one succeeds, the other gets 412, single write',
    (WidgetTester tester) async {
      final env = await WbCEnv.create(label: 'race', formats: <String>['mp3']);
      addTearDown(env.dispose);
      final track = env.trackFor('mp3');
      final targetFile = File(_trackAbsPath(env, track));
      final requestA = TagWriteRequest(
        requestId: 'wb-c-race-0001',
        trackId: track.id,
        baseVersion: 1,
        fields: const <String, String?>{'title': '并发 A'},
      );
      final requestB = TagWriteRequest(
        requestId: 'wb-c-race-0002',
        trackId: track.id,
        baseVersion: 1,
        fields: const <String, String?>{'title': '并发 B'},
      );
      final results = await Future.wait<Object>(<Future<Object>>[
        env.service
            .apply(requestA)
            .then<Object>(
              (TagWriteResult value) => value,
              onError: (Object error) => error,
            ),
        env.service
            .apply(requestB)
            .then<Object>(
              (TagWriteResult value) => value,
              onError: (Object error) => error,
            ),
      ]);
      final successes = results.whereType<TagWriteResult>().toList();
      final stales = results.whereType<StaleVersionException>().toList();
      expect(successes, hasLength(1));
      expect(stales, hasLength(1));
      expect(successes.single.replayed, isFalse);
      expect(successes.single.snapshot.metadataVersion, 2);
      expect(stales.single.current.metadataVersion, 2);
      expect(
        stales.single.current.fields['title'],
        successes.single.snapshot.fields['title'],
      );
      // Exactly one real write: one temp, one replace, one completed job.
      expect(env.platform.writeTempCalls, 1);
      expect(env.platform.replaceCalls, 1);
      final jobs = await env.jobs();
      expect(jobs, hasLength(1));
      expect(jobs.single.state, 'completed');
      expect(jobs.single.requestId, 'wb-c-race-0001');
      // Final file and DB agree with the winner; no double version bump.
      final state = (await env.store.getTrackFileState(track.id))!;
      expect(state.metadataVersion, 2);
      final raw = await env.rawTrack(track.id);
      final meta = await readAudioMetadataWithFrb(
        targetFile.path,
        includeCover: false,
      );
      expect(raw['title'], successes.single.snapshot.fields['title']);
      expect(meta.title, raw['title']);
      expect(
        raw['content_sha256'],
        await env.platform.inner.sha256File(targetFile.path),
      );
      expect(_leftoverWritebackFiles(env), isEmpty);
    },
  );

  testWidgets(
    'WB-C external file change -> 409 TRACK_CHANGED_EXTERNALLY (size/mtime and FILE_ID_INFO), rescan heals version',
    (WidgetTester tester) async {
      final env = await WbCEnv.create(label: 'ext', formats: <String>['mp3']);
      addTearDown(env.dispose);
      final track = env.trackFor('mp3');
      final targetFile = File(_trackAbsPath(env, track));

      // (a) DB has no identity after the initial scan: size/mtime mismatch.
      final externalBytes = await env.fixtureBytes(wbCExternalMp3Fixture);
      await targetFile.writeAsBytes(externalBytes, flush: true);
      await wbCExpectConflict(
        () => env.service.apply(
          TagWriteRequest(
            requestId: 'wb-c-ext-0001',
            trackId: track.id,
            baseVersion: 1,
            fields: const <String, String?>{'title': '不会写入'},
          ),
        ),
        code: TagWriteErrorCodes.trackChangedExternally,
      );
      expect(
        await env.platform.inner.sha256File(targetFile.path),
        wbCExternalMp3Sha256,
      );
      expect((await env.store.getTrackFileState(track.id))!.metadataVersion, 1);
      expect(await env.jobs(), isEmpty);
      expect(await env.jobByRequestId('wb-c-ext-0001'), isNull);
      expect(_leftoverWritebackFiles(env), isEmpty);

      // Rescan adopts the external change: version+1, stale hash/identity
      // cleared; the old draft version is now stale (412).
      final scan = await env.scan();
      expect(scan.added, 0);
      expect(scan.updated, 1);
      expect(scan.unchanged, 0);
      expect(scan.errors, 0);
      final scanned = (await env.store.getTrackFileState(track.id))!;
      expect(scanned.metadataVersion, 2);
      expect(scanned.contentSha256, isNull);
      expect(scanned.volumeSerialHex, isNull);
      expect(scanned.fileIdHex, isNull);
      final stale = await wbCExpectStale(
        () => env.service.apply(
          TagWriteRequest(
            requestId: 'wb-c-ext-0002',
            trackId: track.id,
            baseVersion: 1,
            fields: const <String, String?>{'title': '旧版本'},
          ),
        ),
      );
      expect(stale.current.metadataVersion, 2);

      // Apply at the scanned version succeeds and records content SHA +
      // real FileID identity.
      final applied = await env.service.apply(
        TagWriteRequest(
          requestId: 'wb-c-ext-0003',
          trackId: track.id,
          baseVersion: 2,
          fields: const <String, String?>{'title': '外部改动后写入'},
        ),
      );
      expect(applied.snapshot.metadataVersion, 3);
      final meta = await readAudioMetadataWithFrb(
        targetFile.path,
        includeCover: false,
      );
      expect(meta.title, '外部改动后写入');
      final beforeIdentity = await env.platform.inner.fileIdentity(
        targetFile.path,
      );
      expect(beforeIdentity, isNotNull);
      final stateBefore = (await env.store.getTrackFileState(track.id))!;
      expect(stateBefore.metadataVersion, 3);
      expect(stateBefore.volumeSerialHex, beforeIdentity!.volumeSerialHex);
      expect(stateBefore.fileIdHex, beforeIdentity.fileIdHex);
      expect(
        stateBefore.contentSha256,
        await env.platform.inner.sha256File(targetFile.path),
      );

      // (b) DB identity exists: external replacement changes FILE_ID_INFO and
      // must be rejected before any capability/temp work.
      final replacement = File(p.join(env.libraryDir.path, 'external.mp3'));
      await File(
        p.join(env.repoRoot.path, 'fixtures', 'audio', wbCExternalMp3Fixture),
      ).copy(replacement.path);
      await targetFile.delete();
      await replacement.rename(targetFile.path);
      final afterIdentity = await env.platform.inner.fileIdentity(
        targetFile.path,
      );
      expect(afterIdentity, isNot(beforeIdentity));
      expect(
        await env.platform.inner.sha256File(targetFile.path),
        wbCExternalMp3Sha256,
      );
      await wbCExpectConflict(
        () => env.service.apply(
          TagWriteRequest(
            requestId: 'wb-c-ext-0004',
            trackId: track.id,
            baseVersion: 3,
            fields: const <String, String?>{'title': '身份不符'},
          ),
        ),
        code: TagWriteErrorCodes.trackChangedExternally,
      );
      expect(
        await env.platform.inner.sha256File(targetFile.path),
        wbCExternalMp3Sha256,
      );
      expect((await env.store.getTrackFileState(track.id))!.metadataVersion, 3);
      expect(await env.jobs(), hasLength(1));
      expect((await env.jobs()).single.state, 'completed');
      expect(_leftoverWritebackFiles(env), isEmpty);
    },
  );

  testWidgets(
    'WB-C .ogg is read-only: NOT_WRITABLE/UNSUPPORTED_FORMAT, file and DB untouched',
    (WidgetTester tester) async {
      final env = await WbCEnv.create(label: 'ogg', formats: <String>['opus']);
      addTearDown(env.dispose);
      final opusTrack = env.trackFor('opus');
      final opusFile = File(_trackAbsPath(env, opusTrack));
      final oggFile = File(p.join(env.libraryDir.path, 'wb_ogg.ogg'));
      await opusFile.rename(oggFile.path);
      await env.rawExecute(
        'UPDATE tracks SET relative_path = ?, file_name = ? WHERE id = ?',
        <Object?>['wb_ogg.ogg', 'wb_ogg.ogg', opusTrack.id],
      );
      final refreshed = (await env.store.getTrack(opusTrack.id))!;
      expect(refreshed.relativePath, 'wb_ogg.ogg');
      final beforeSha = await env.platform.inner.sha256File(oggFile.path);

      final snapshot = await env.service.editSnapshot(opusTrack.id);
      expect(snapshot.metadataVersion, 1);
      expect(snapshot.capabilities.readable, isTrue);
      expect(snapshot.capabilities.writable, isFalse);
      expect(snapshot.capabilities.playable, isFalse);
      expect(snapshot.capabilities.format, 'opus');
      expect(
        snapshot.capabilities.reason,
        TagWriteErrorCodes.unsupportedFormat,
      );
      expect(snapshot.capabilities.coverWritable, isFalse);
      expect(
        snapshot.capabilities.coverReason,
        TagWriteErrorCodes.unsupportedFormat,
      );
      expect(snapshot.capabilities.fields, isEmpty);

      await wbCExpectConflict(
        () => env.service.apply(
          TagWriteRequest(
            requestId: 'wb-c-ogg-0001',
            trackId: opusTrack.id,
            baseVersion: 1,
            fields: const <String, String?>{'title': '不会写入'},
          ),
        ),
        code: TagWriteErrorCodes.notWritable,
        // The service's root-relative path gate rejects the unsupported .ogg
        // extension (409 NOT_WRITABLE/INVALID_PATH) before the capability
        // check; the capability itself reports reason UNSUPPORTED_FORMAT.
        reason: TagWriteErrorCodes.invalidPath,
      );
      expect(await env.platform.inner.sha256File(oggFile.path), beforeSha);
      expect(await env.jobs(), isEmpty);
      expect(
        (await env.store.getTrackFileState(opusTrack.id))!.metadataVersion,
        1,
      );
      expect(_leftoverWritebackFiles(env), isEmpty);

      // Cover writes are rejected by the same capability gate; the stage is
      // validated but never claimed.
      final stage = await env.service.stageCover(
        await env.coverPng(),
        'image/png',
      );
      final stageFile = File(p.join(env.stageDir.path, '${stage.stageId}.jpg'));
      await wbCExpectConflict(
        () => env.service.apply(
          TagWriteRequest(
            requestId: 'wb-c-ogg-0002',
            trackId: opusTrack.id,
            baseVersion: 1,
            coverAction: TagCoverAction.set,
            coverStageId: stage.stageId,
          ),
        ),
        code: TagWriteErrorCodes.notWritable,
        reason: TagWriteErrorCodes.invalidPath,
      );
      final stageRow = await env.stage(stage.stageId);
      expect(stageRow, isNotNull);
      expect(stageRow!.claimedByJobId, isNull);
      expect(stageFile.existsSync(), isTrue);
      expect(await env.jobs(), isEmpty);
      expect(await env.platform.inner.sha256File(oggFile.path), beforeSha);
    },
  );

  testWidgets(
    'WB-C GBK-suspicious MP3 is read-only: ENCODING_SUSPECTED gate blocks text and cover writes',
    (WidgetTester tester) async {
      final env = await WbCEnv.create(
        label: 'gbk',
        formats: const <String>[],
        beforeScan: (WbCEnv env) async {
          final fixture = await env.fixtureBytes('tone_44100_stereo.mp3');
          final bytes = wbCBuildGbkSuspiciousMp3(fixture);
          await File(p.join(env.libraryDir.path, 'wb_gbk.mp3'))
              .writeAsBytes(bytes, flush: true);
        },
      );
      addTearDown(env.dispose);
      expect(env.tracks, hasLength(1));
      final track = env.tracks.single;
      final targetFile = File(_trackAbsPath(env, track));
      final beforeSha = await env.platform.inner.sha256File(targetFile.path);

      final snapshot = await env.service.editSnapshot(track.id);
      expect(snapshot.metadataVersion, 1);
      expect(snapshot.capabilities.readable, isTrue);
      expect(snapshot.capabilities.playable, isTrue);
      expect(snapshot.capabilities.writable, isFalse);
      expect(snapshot.capabilities.format, 'mp3');
      expect(
        snapshot.capabilities.reason,
        TagWriteErrorCodes.encodingSuspected,
      );
      expect(snapshot.capabilities.encodingStatus, 'suspected_gbk');
      expect(
        snapshot.capabilities.encodingSuspiciousFrames,
        greaterThanOrEqualTo(1),
      );
      expect(snapshot.capabilities.coverWritable, isFalse);
      expect(
        snapshot.capabilities.coverReason,
        TagWriteErrorCodes.encodingSuspected,
      );
      expect(snapshot.capabilities.fields, isEmpty);

      await wbCExpectConflict(
        () => env.service.apply(
          TagWriteRequest(
            requestId: 'wb-c-gbk-0001',
            trackId: track.id,
            baseVersion: 1,
            fields: const <String, String?>{'title': '不会写入'},
          ),
        ),
        code: TagWriteErrorCodes.notWritable,
        reason: TagWriteErrorCodes.encodingSuspected,
      );
      final stage = await env.service.stageCover(
        await env.coverPng(),
        'image/png',
      );
      final stageFile = File(p.join(env.stageDir.path, '${stage.stageId}.jpg'));
      await wbCExpectConflict(
        () => env.service.apply(
          TagWriteRequest(
            requestId: 'wb-c-gbk-0002',
            trackId: track.id,
            baseVersion: 1,
            coverAction: TagCoverAction.set,
            coverStageId: stage.stageId,
          ),
        ),
        code: TagWriteErrorCodes.notWritable,
        reason: TagWriteErrorCodes.encodingSuspected,
      );
      expect(await env.platform.inner.sha256File(targetFile.path), beforeSha);
      expect((await env.store.getTrackFileState(track.id))!.metadataVersion, 1);
      expect(await env.jobs(), isEmpty);
      expect(_leftoverWritebackFiles(env), isEmpty);
      final stageRow = await env.stage(stage.stageId);
      expect(stageRow, isNotNull);
      expect(stageRow!.claimedByJobId, isNull);
      expect(stageFile.existsSync(), isTrue);
    },
  );

  testWidgets(
    'WB-C cover stage TTL with injected clock: valid before expiry, expired -> 410, recover cleans, new stage works',
    (WidgetTester tester) async {
      final env = await WbCEnv.create(
        label: 'ttl',
        formats: <String>['mp3'],
        now: DateTime.utc(2026, 12, 29, 8, 0, 0),
      );
      addTearDown(env.dispose);
      final track = env.trackFor('mp3');
      final targetFile = File(_trackAbsPath(env, track));
      final start = env.clock.now;

      final stage1 = await env.service.stageCover(
        await env.coverPng(),
        'image/png',
      );
      expect(stage1.expiresAt.toUtc(), start.add(tagCoverStageTtl).toUtc());
      // 1 second before expiry: still valid and consumed by apply.
      env.clock.advance(tagCoverStageTtl - const Duration(seconds: 1));
      final applied1 = await env.service.apply(
        TagWriteRequest(
          requestId: 'wb-c-ttl-0001',
          trackId: track.id,
          baseVersion: 1,
          fields: const <String, String?>{'title': '过期前写入'},
          coverAction: TagCoverAction.set,
          coverStageId: stage1.stageId,
        ),
      );
      expect(applied1.snapshot.metadataVersion, 2);
      expect(applied1.snapshot.coverSha256, stage1.sha256);
      final shaAfterValid = await env.platform.inner.sha256File(
        targetFile.path,
      );
      expect(await env.stage(stage1.stageId), isNull);
      expect(await env.jobs(), hasLength(1));
      expect((await env.jobs()).single.state, 'completed');

      // New stage expires exactly two hours later. At the boundary (now ==
      // expiresAt) the stage is expired -> 410, no job/temp/version change.
      final stage2 = await env.service.stageCover(
        await env.coverJpeg(),
        'image/jpeg',
      );
      expect(
        stage2.expiresAt.toUtc(),
        env.clock.now.add(tagCoverStageTtl).toUtc(),
      );
      env.clock.advance(tagCoverStageTtl);
      final stage2File = File(
        p.join(env.stageDir.path, '${stage2.stageId}.jpg'),
      );
      await wbCExpectStageExpired(
        () => env.service.apply(
          TagWriteRequest(
            requestId: 'wb-c-ttl-0002',
            trackId: track.id,
            baseVersion: 2,
            fields: const <String, String?>{'title': '过期后不会写入'},
            coverAction: TagCoverAction.set,
            coverStageId: stage2.stageId,
          ),
        ),
      );
      expect(
        await env.platform.inner.sha256File(targetFile.path),
        shaAfterValid,
      );
      expect((await env.store.getTrackFileState(track.id))!.metadataVersion, 2);
      expect(await env.jobs(), hasLength(1));
      expect(await env.jobByRequestId('wb-c-ttl-0002'), isNull);
      // Expired but not yet cleaned: row + file still exist until cleanup.
      final expiredRow = await env.stage(stage2.stageId);
      expect(expiredRow, isNotNull);
      expect(stage2File.existsSync(), isTrue);
      // recover() runs cleanupCoverStages: expired unclaimed stage disappears.
      await env.service.recover();
      expect(await env.stage(stage2.stageId), isNull);
      expect(stage2File.existsSync(), isFalse);
      expect((await env.store.getTrackFileState(track.id))!.metadataVersion, 2);
      expect(
        await env.platform.inner.sha256File(targetFile.path),
        shaAfterValid,
      );

      // A fresh stage at the new clock value works.
      final stage3 = await env.service.stageCover(
        await env.coverPng(),
        'image/png',
      );
      final applied3 = await env.service.apply(
        TagWriteRequest(
          requestId: 'wb-c-ttl-0003',
          trackId: track.id,
          baseVersion: 2,
          fields: const <String, String?>{'title': '新暂存写入'},
          coverAction: TagCoverAction.set,
          coverStageId: stage3.stageId,
        ),
      );
      expect(applied3.snapshot.metadataVersion, 3);
      expect(applied3.snapshot.coverSha256, stage3.sha256);
      final meta = await readAudioMetadataWithFrb(
        targetFile.path,
        includeCover: true,
      );
      expect(meta.title, '新暂存写入');
      expect(wbCSha256(meta.coverBytes!), stage3.sha256);
    },
  );

  testWidgets(
    'WB-C scan/writeback mutex: rescan queued during apply runs after it and sees the new file (unchanged=5)',
    (WidgetTester tester) async {
      final env = await WbCEnv.create(
        label: 'mutex-a',
        formats: <String>['mp3', 'flac', 'wav', 'ape', 'opus'],
      );
      addTearDown(env.dispose);
      final track = env.trackFor('mp3');
      final targetFile = File(_trackAbsPath(env, track));
      final entered = Completer<void>();
      final release = Completer<void>();
      env.platform.replaceOverride =
          (String target, String temp, String backup) async {
            if (!entered.isCompleted) entered.complete();
            await release.future;
            return env.platform.inner.replaceTarget(target, temp, backup);
          };
      final request = TagWriteRequest(
        requestId: 'wb-c-mutex-0001',
        trackId: track.id,
        baseVersion: 1,
        fields: const <String, String?>{'title': '互斥写回标题'},
      );
      final applyFuture = env.service.apply(request);
      await entered.future;
      // While the apply holds the store queue inside ReplaceFileW, queue a
      // rescan and give it time to (incorrectly) start early.
      var scanDone = false;
      final scanFuture = env.scan().then((ScanSummary summary) {
        scanDone = true;
        return summary;
      });
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(scanDone, isFalse);
      expect(await env.rawCount('scan_runs'), 1);
      // Still the pre-replace file/DB while ReplaceFileW is gated.
      expect((await env.store.getTrackFileState(track.id))!.metadataVersion, 1);
      expect(
        await env.platform.inner.sha256File(targetFile.path),
        wbCFiveFixtures.first.sha256,
      );

      release.complete();
      final applied = await applyFuture;
      final summary = await scanFuture;
      expect(scanDone, isTrue);
      expect(applied.snapshot.metadataVersion, 2);
      expect(summary.added, 0);
      expect(summary.updated, 0);
      expect(summary.unchanged, 5);
      expect(summary.missing, 0);
      expect(summary.errors, 0);
      expect(await env.rawCount('scan_runs'), 2);
      // Final consistency: DB, file and scan agree; the scan did not roll the
      // old tags back or bump the version again.
      final state = (await env.store.getTrackFileState(track.id))!;
      expect(state.metadataVersion, 2);
      expect(
        state.contentSha256,
        await env.platform.inner.sha256File(targetFile.path),
      );
      final raw = await env.rawTrack(track.id);
      expect(raw['title'], '互斥写回标题');
      final meta = await readAudioMetadataWithFrb(
        targetFile.path,
        includeCover: false,
      );
      expect(meta.title, '互斥写回标题');
      final allTracks = await env.store.listTracks();
      expect(allTracks, hasLength(5));
      for (final format in <String>['flac', 'wav', 'ape', 'opus']) {
        final other = env.trackFor(format);
        expect(
          (await env.store.getTrackFileState(other.id))!.metadataVersion,
          1,
          reason: 'untouched $format track',
        );
      }
      // Rescan again after the dust settles: still unchanged.
      final again = await env.scan();
      expect(again.added, 0);
      expect(again.updated, 0);
      expect(again.unchanged, 5);
      expect(again.errors, 0);
    },
  );

  testWidgets(
    'WB-C scan/writeback mutex: gated scan holds the queue, queued apply with old version gets 412, no stale write',
    (WidgetTester tester) async {
      final env = await WbCEnv.create(
        label: 'mutex-b',
        formats: <String>['mp3'],
      );
      addTearDown(env.dispose);
      final track = env.trackFor('mp3');
      final targetFile = File(_trackAbsPath(env, track));
      final externalBytes = await env.fixtureBytes(wbCExternalMp3Fixture);
      await targetFile.writeAsBytes(externalBytes, flush: true);

      final readerEntered = Completer<void>();
      final releaseReader = Completer<void>();
      Future<AudioMetadata> gatedReader(
        String absolutePath, {
        required bool includeCover,
      }) async {
        if (!readerEntered.isCompleted) readerEntered.complete();
        await releaseReader.future;
        return readAudioMetadataWithFrb(
          absolutePath,
          includeCover: includeCover,
        );
      }

      final scanFuture = env.store.rescanRoot(env.root.id, gatedReader);
      await readerEntered.future;
      // The scan holds the store queue; start an apply at the old version.
      Object? applyError;
      var applyFinished = false;
      final applyFuture = env.service
          .apply(
            TagWriteRequest(
              requestId: 'wb-c-mutex-b-0001',
              trackId: track.id,
              baseVersion: 1,
              fields: const <String, String?>{'title': '旧版本写入'},
            ),
          )
          .then<TagWriteResult?>(
            (TagWriteResult value) {
              applyFinished = true;
              return value;
            },
            onError: (Object error) {
              applyError = error;
              applyFinished = true;
              return null;
            },
          );
      await Future<void>.delayed(const Duration(milliseconds: 200));
      // The same-connection SQLite transaction belonging to the gated scan
      // blocks both the queued apply and direct DB reads; the apply has not
      // finished and the target file has not been touched.
      expect(applyFinished, isFalse, reason: 'apply waits behind the scan');
      expect(applyError, isNull, reason: 'apply waits behind the scan');
      expect(
        await env.platform.inner.sha256File(targetFile.path),
        wbCExternalMp3Sha256,
      );

      releaseReader.complete();
      final summary = await scanFuture;
      expect(summary.added, 0);
      expect(summary.updated, 1);
      expect(summary.unchanged, 0);
      expect(summary.errors, 0);
      final result = await applyFuture;
      expect(result, isNull);
      expect(applyError, isA<StaleVersionException>());
      final stale = applyError! as StaleVersionException;
      expect(stale.current.metadataVersion, 2);
      expect(stale.current.fields['title'], 'wb_mp3');
      // No write happened: file is still the externally changed fixture, DB
      // version reflects the scan only, no journal row/temp/backup.
      expect(
        await env.platform.inner.sha256File(targetFile.path),
        wbCExternalMp3Sha256,
      );
      final state = (await env.store.getTrackFileState(track.id))!;
      expect(state.metadataVersion, 2);
      expect(state.contentSha256, isNull);
      expect(await env.jobs(), isEmpty);
      expect(_leftoverWritebackFiles(env), isEmpty);
      final again = await env.scan();
      expect(again.added, 0);
      expect(again.updated, 0);
      expect(again.unchanged, 1);
    },
  );

  testWidgets(
    'WB-C limits: cross-volume, real process kill, real ACL and real disk-full are not_executed',
    (WidgetTester tester) async {
      final dWritable = await _probeWritableDrive(r'D:\pm-wb-c-probe');
      final eWritable = await _probeWritableDrive(r'E:\pm-wb-c-probe');
      // This test only reports the environment limits. It does not assert any
      // unverified behavior as covered; see the evidence document.
      final lines = <String>[
        'cross_volume=not_executed '
            'reason=no_second_library_volume_used_by_the_service '
            'D_writable=$dWritable E_writable=$eWritable',
        'real_process_terminate=not_executed '
            'reason=checkpoints_seeded_and_store_reopened_but_no_TerminateProcess '
            'substitute=replace_after_checkpoint_A_and_commit_before_cleanup_B',
        'real_acl_readonly=not_executed '
            'reason=no_readonly_ACL_or_sharing_violation_constructed',
        'real_disk_full=not_executed '
            'reason=freeBytes_small_is_injected_via_wrapper_not_a_filled_volume',
      ];
      for (final line in lines) {
        // ignore: avoid_print
        print('WB_C_NOT_EXECUTED $line');
      }
      expect(lines, hasLength(4));
    },
  );
}
