import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:test/test.dart';

import 'tag_write_test_utils.dart';

Future<Object> _captureApply(
  TagWriteTestEnv env,
  TagWriteRequest request,
) async {
  try {
    return await env.service.apply(request);
  } catch (error) {
    return error;
  }
}

void main() {
  group('editSnapshot', () {
    test(
      'returns current DB fields, version, capabilities and does not write',
      () async {
        final env = await TagWriteTestEnv.create(withCover: true);
        final original = await env.targetFile.readAsBytes();
        final snap = await env.service.editSnapshot(env.trackId);
        expect(snap.trackId, env.trackId);
        expect(snap.metadataVersion, 1);
        expect(snap.fields['title'], 'Old Title');
        expect(snap.fields['artist'], 'Old Artist');
        expect(snap.fields['album'], 'Old Album');
        expect(snap.fields['genre'], 'Old Genre');
        expect(snap.fields['year'], 2001);
        expect(snap.fields['trackNumber'], 2);
        expect(snap.coverSha256, testSha256Bytes(env.metadata.coverBytes!));
        expect(snap.capabilities.readable, isTrue);
        expect(snap.capabilities.writable, isTrue);
        expect(snap.capabilities.coverWritable, isTrue);
        expect(snap.capabilities.fields, tagEditableFields);
        expect(env.platform.writeTempCalls, 0);
        expect(env.platform.replaceCalls, 0);
        expect(await env.targetFile.readAsBytes(), original);
        expect(await env.jobs(), isEmpty);
      },
    );

    test('unknown track throws TagWriteNotFoundException', () async {
      final env = await TagWriteTestEnv.create();
      await expectLater(
        env.service.editSnapshot('missing-track'),
        throwsA(isA<TagWriteNotFoundException>()),
      );
    });

    test(
      'surfaces unavailable capabilities without failing the snapshot',
      () async {
        final env = await TagWriteTestEnv.create();
        env.platform.globalCapabilitiesErrorCode =
            TagWriteErrorCodes.encodingSuspected;
        final snap = await env.service.editSnapshot(env.trackId);
        expect(snap.capabilities.readable, isFalse);
        expect(snap.capabilities.writable, isFalse);
        expect(snap.capabilities.reason, TagWriteErrorCodes.encodingSuspected);
        expect(snap.fields['title'], 'Old Title');
      },
    );
  });

  group('apply happy path', () {
    test(
      'text fields write-back, DB version +1, search index and rescan unchanged',
      () async {
        final env = await TagWriteTestEnv.create();
        final before = await env.targetFile.readAsBytes();
        final request = env.request(
          baseVersion: await env.version(),
          fields: <String, String?>{
            'title': '新标题',
            'artist': '新歌手',
            'album': '新专辑',
            'genre': '流行',
            'year': '2024',
            'trackNumber': '12',
          },
        );
        final result = await env.service.apply(request);
        expect(result.replayed, isFalse);
        expect(result.snapshot.metadataVersion, 2);
        expect(result.snapshot.fields['title'], '新标题');
        expect(result.snapshot.fields['artist'], '新歌手');
        expect(result.snapshot.fields['album'], '新专辑');
        expect(result.snapshot.fields['genre'], '流行');
        expect(result.snapshot.fields['year'], 2024);
        expect(result.snapshot.fields['trackNumber'], 12);
        expect(result.snapshot.capabilities.writable, isTrue);
        final track = await env.track();
        expect(track.title, '新标题');
        expect(track.artist, '新歌手');
        expect(track.album, '新专辑');
        expect(track.genre, '流行');
        expect(track.year, 2024);
        expect(track.trackNumber, 12);
        final after = await env.targetFile.readAsBytes();
        expect(after, isNot(equals(before)));
        expect(env.platform.replaceCalls, 1);
        final jobs = await env.jobs();
        expect(jobs, hasLength(1));
        expect(jobs.first.state, 'completed');
        expect(jobs.first.recovered, 0);
        expect(jobs.first.errorCode, isNull);
        expect(jobs.first.terminalAt, isNotNull);
        expect(File(jobs.first.tempName).existsSync(), isFalse);
        // Search text was rebuilt.
        final searchPage = await env.fixture.store.queryTracks(
          query: const TrackQuery(search: '新歌手'),
        );
        expect(searchPage.tracks.map((t) => t.id), contains(env.trackId));
        // Normal rescan sees identical size/mtime and stays unchanged.
        final scan = await env.fixture.store.rescanRoot(
          env.root.id,
          env.reader.call,
        );
        expect(scan.updated, 0);
        expect(scan.added, 0);
        expect(scan.unchanged, 1);
        expect(await env.version(), 2);
        final state = (await env.fixture.store.getTrackFileState(env.trackId))!;
        expect(state.contentSha256, testSha256Bytes(after));
      },
    );

    test('clearing fields and title falls back to the file stem', () async {
      final env = await TagWriteTestEnv.create();
      final request = env.request(
        baseVersion: await env.version(),
        fields: <String, String?>{
          'title': null,
          'artist': null,
          'album': null,
          'genre': null,
          'year': null,
          'trackNumber': null,
        },
      );
      final result = await env.service.apply(request);
      expect(result.snapshot.fields['title'], 'song');
      expect(result.snapshot.fields['artist'], isNull);
      expect(result.snapshot.fields['album'], isNull);
      expect(result.snapshot.fields['genre'], isNull);
      expect(result.snapshot.fields['year'], isNull);
      expect(result.snapshot.fields['trackNumber'], isNull);
      final track = await env.track();
      expect(track.title, 'song');
      expect(track.artist, isNull);
      final page = await env.fixture.store.queryTracks(
        query: const TrackQuery(search: 'song'),
      );
      expect(page.tracks.map((t) => t.id), contains(env.trackId));
    });

    test('requestId length boundaries 8 and 64 are accepted', () async {
      final env = await TagWriteTestEnv.create();
      final id8 = 'req-0001';
      final id64 = 'r' * 64;
      expect(id8.length, 8);
      expect(id64.length, 64);
      final first = await env.service.apply(
        env.request(
          requestId: id8,
          baseVersion: await env.version(),
          fields: const <String, String?>{'title': 'First'},
        ),
      );
      expect(first.snapshot.metadataVersion, 2);
      final second = await env.service.apply(
        env.request(
          requestId: id64,
          baseVersion: await env.version(),
          fields: const <String, String?>{'title': 'Second'},
        ),
      );
      expect(second.snapshot.fields['title'], 'Second');
      expect(second.snapshot.metadataVersion, 3);
    });

    test('sorts by normalized title and searches rebuilt text', () async {
      final env = await TagWriteTestEnv.create();
      final otherRel = 'album/other.mp3';
      env.reader.metadata[otherRel] = const AudioMetadata(
        title: 'Mmm Other',
        artist: 'Other Artist',
        album: 'Other Album',
      );
      await env.fixture.writeAudio(otherRel, length: 48, seed: 11);
      await env.fixture.store.rescanRoot(env.root.id, env.reader.call);
      final other = (await env.fixture.store.listTracks()).firstWhere(
        (t) => t.relativePath == otherRel,
      );
      final beforePage = await env.fixture.store.queryTracks(
        query: const TrackQuery(
          sort: TrackSort(
            field: TrackSortField.title,
            direction: SortDirection.asc,
          ),
        ),
      );
      expect(beforePage.tracks.map((t) => t.id).toList(), <String>[
        other.id,
        env.trackId,
      ]);
      await env.service.apply(
        env.request(
          baseVersion: await env.version(),
          fields: const <String, String?>{
            'title': 'Aaa Target',
            'artist': 'Fresh Artist',
          },
        ),
      );
      final afterPage = await env.fixture.store.queryTracks(
        query: const TrackQuery(
          sort: TrackSort(
            field: TrackSortField.title,
            direction: SortDirection.asc,
          ),
        ),
      );
      expect(afterPage.tracks.first.id, env.trackId);
      final search = await env.fixture.store.queryTracks(
        query: const TrackQuery(search: 'Fresh Artist'),
      );
      expect(search.tracks.map((t) => t.id).toList(), <String>[env.trackId]);
    });

    test(
      'a scan queued during writeback waits and then sees unchanged',
      () async {
        final env = await TagWriteTestEnv.create();
        Future<ScanSummary>? scanFuture;
        env.platform.afterWriteTempHook = () async {
          scanFuture = env.fixture.store.rescanRoot(
            env.root.id,
            env.reader.call,
          );
        };
        final result = await env.service.apply(
          env.request(
            baseVersion: await env.version(),
            fields: const <String, String?>{'title': 'Scan Queued'},
          ),
        );
        expect(result.snapshot.metadataVersion, 2);
        expect(scanFuture, isNotNull);
        final scan = await scanFuture!;
        expect(scan.added, 0);
        expect(scan.updated, 0);
        expect(scan.unchanged, 1);
        expect(await env.version(), 2);
        final tracks = await env.fixture.store.listTracks();
        expect(tracks, hasLength(1));
        expect(tracks.single.id, env.trackId);
        expect(tracks.single.title, 'Scan Queued');
      },
    );
  });

  group('cover actions', () {
    test(
      'cover-only set updates version, cache and DB; stage and old cover cleaned',
      () async {
        final env = await TagWriteTestEnv.create(withCover: true);
        final before = await env.track();
        final oldCoverPath = p.join(
          env.fixture.coverDir.path,
          before.coverRelPath!,
        );
        expect(File(oldCoverPath).existsSync(), isTrue);
        final stage = await env.makeStage(bytes: makeTestJpeg(seed: 21));
        final stageFile = File(
          p.join(env.stageDir.path, '${stage.stageId}.jpg'),
        );
        expect(stageFile.existsSync(), isTrue);
        final request = env.request(
          baseVersion: await env.version(),
          coverAction: TagCoverAction.set,
          stageId: stage.stageId,
        );
        final result = await env.service.apply(request);
        expect(result.snapshot.metadataVersion, 2);
        expect(result.snapshot.coverSha256, stage.sha256);
        expect(result.snapshot.fields['title'], 'Old Title');
        final track = await env.track();
        expect(track.coverSha256, stage.sha256);
        expect(track.coverRelPath, '${stage.sha256}.jpg');
        expect(track.coverMime, 'image/jpeg');
        expect(
          File(
            p.join(env.fixture.coverDir.path, '${stage.sha256}.jpg'),
          ).existsSync(),
          isTrue,
        );
        expect(File(oldCoverPath).existsSync(), isFalse);
        expect(env.platform.lastChanges, isEmpty);
        expect(env.platform.lastCoverWrite!.action, TagCoverAction.set);
        expect(stageFile.existsSync(), isFalse);
        expect(await env.stage(stage.stageId), isNull);
        final jobs = await env.jobs();
        expect(jobs.single.state, 'completed');
      },
    );

    test('mixed fields + cover keep preserves cover', () async {
      final env = await TagWriteTestEnv.create(withCover: true);
      final oldTrack = await env.track();
      final oldCoverPath = p.join(
        env.fixture.coverDir.path,
        oldTrack.coverRelPath!,
      );
      final result = await env.service.apply(
        env.request(
          baseVersion: await env.version(),
          fields: const <String, String?>{
            'title': 'Keep Cover',
            'year': '1999',
          },
        ),
      );
      expect(result.snapshot.metadataVersion, 2);
      expect(result.snapshot.coverSha256, oldTrack.coverSha256);
      expect(File(oldCoverPath).existsSync(), isTrue);
      expect(env.platform.lastCoverWrite!.action, TagCoverAction.keep);
    });

    test(
      'cover remove clears DB cover and prunes the old cache file',
      () async {
        final env = await TagWriteTestEnv.create(withCover: true);
        final oldTrack = await env.track();
        final oldCoverPath = p.join(
          env.fixture.coverDir.path,
          oldTrack.coverRelPath!,
        );
        final result = await env.service.apply(
          env.request(
            baseVersion: await env.version(),
            fields: const <String, String?>{'artist': 'No Cover'},
            coverAction: TagCoverAction.remove,
          ),
        );
        expect(result.snapshot.metadataVersion, 2);
        expect(result.snapshot.coverSha256, isNull);
        final track = await env.track();
        expect(track.coverRelPath, isNull);
        expect(track.coverMime, isNull);
        expect(track.coverSha256, isNull);
        expect(File(oldCoverPath).existsSync(), isFalse);
        expect(env.platform.lastCoverWrite!.action, TagCoverAction.remove);
      },
    );

    test('old cover shared with another track is not pruned', () async {
      final env = await TagWriteTestEnv.create(withCover: true);
      final coverBytes = env.metadata.coverBytes!;
      final secondRel = 'album/second.mp3';
      env.reader.metadata[secondRel] = AudioMetadata(
        title: 'Second',
        artist: 'Second Artist',
        coverBytes: coverBytes,
        coverMime: 'image/jpeg',
      );
      await env.fixture.writeAudio(secondRel, length: 36, seed: 17);
      await env.fixture.store.rescanRoot(env.root.id, env.reader.call);
      final second = (await env.fixture.store.listTracks()).firstWhere(
        (t) => t.relativePath == secondRel,
      );
      final oldCoverRel = (await env.track()).coverRelPath!;
      final oldCoverPath = p.join(env.fixture.coverDir.path, oldCoverRel);
      expect(File(oldCoverPath).existsSync(), isTrue);
      final stage = await env.makeStage(bytes: makeTestJpeg(seed: 61));
      await env.service.apply(
        env.request(
          baseVersion: await env.version(),
          coverAction: TagCoverAction.set,
          stageId: stage.stageId,
        ),
      );
      // Old cover is still referenced by the second track.
      expect(File(oldCoverPath).existsSync(), isTrue);
      expect((await env.track()).coverSha256, stage.sha256);
      expect(
        File(
          p.join(env.fixture.coverDir.path, '${stage.sha256}.jpg'),
        ).existsSync(),
        isTrue,
      );
      final secondAfter = (await env.fixture.store.getTrack(second.id))!;
      expect(secondAfter.coverSha256, testSha256Bytes(coverBytes));
    });

    test(
      'keep with coverWritable false still allows text-only edits',
      () async {
        final env = await TagWriteTestEnv.create(withCover: true);
        env.platform.coverWritable = false;
        env.platform.coverReason = TagWriteErrorCodes.formatNotWritable;
        final result = await env.service.apply(
          env.request(
            baseVersion: await env.version(),
            fields: const <String, String?>{'title': 'Text Only'},
          ),
        );
        expect(result.snapshot.fields['title'], 'Text Only');
      },
    );
  });

  group('validation and preconditions', () {
    test(
      'invalid request shapes/field values are rejected without side effects',
      () async {
        final env = await TagWriteTestEnv.create();
        final before = await env.targetFile.readAsBytes();
        final version = await env.version();
        final cases = <String, TagWriteRequest>{
          'short requestId': env.request(
            requestId: 'short',
            baseVersion: version,
            fields: const {'title': 'X'},
          ),
          'requestId bad chars': env.request(
            requestId: 'bad id!!',
            baseVersion: version,
            fields: const {'title': 'X'},
          ),
          'requestId too long': env.request(
            requestId: 'r' * 65,
            baseVersion: version,
            fields: const {'title': 'X'},
          ),
          'empty trackId': env.request(
            trackId: '',
            baseVersion: version,
            fields: const {'title': 'X'},
          ),
          'baseVersion zero': env.request(
            baseVersion: 0,
            fields: const {'title': 'X'},
          ),
          'unknown field': env.request(
            baseVersion: version,
            fields: const {'lyrics': 'X'},
          ),
          'empty title': env.request(
            baseVersion: version,
            fields: const {'title': ''},
          ),
          'whitespace title': env.request(
            baseVersion: version,
            fields: const {'title': '   '},
          ),
          'long title': env.request(
            baseVersion: version,
            fields: {'title': 'a' * 513},
          ),
          'long genre': env.request(
            baseVersion: version,
            fields: {'genre': 'g' * 256},
          ),
          'short year': env.request(
            baseVersion: version,
            fields: const {'year': '999'},
          ),
          'leading zero year': env.request(
            baseVersion: version,
            fields: const {'year': '0999'},
          ),
          'big year': env.request(
            baseVersion: version,
            fields: const {'year': '10000'},
          ),
          'non numeric year': env.request(
            baseVersion: version,
            fields: const {'year': '20x4'},
          ),
          'zero trackNumber': env.request(
            baseVersion: version,
            fields: const {'trackNumber': '0'},
          ),
          'leading zero trackNumber': env.request(
            baseVersion: version,
            fields: const {'trackNumber': '01'},
          ),
          'big trackNumber': env.request(
            baseVersion: version,
            fields: const {'trackNumber': '10000'},
          ),
          'control char': env.request(
            baseVersion: version,
            fields: const {'title': 'bad\u0007title'},
          ),
          'no changes': env.request(baseVersion: version),
          'set without stage': env.request(
            baseVersion: version,
            coverAction: TagCoverAction.set,
          ),
          'set with bad stage id': env.request(
            baseVersion: version,
            coverAction: TagCoverAction.set,
            stageId: 'not-a-uuid',
          ),
          'stage with keep': env.request(
            baseVersion: version,
            fields: const {'title': 'X'},
            stageId: testUuidV4(),
          ),
        };
        for (final entry in cases.entries) {
          await expectLater(
            env.service.apply(entry.value),
            throwsA(isA<TagWriteValidationException>()),
            reason: entry.key,
          );
        }
        expect(await env.jobs(), isEmpty);
        expect(env.platform.writeTempCalls, 0);
        expect(env.platform.replaceCalls, 0);
        expect(await env.targetFile.readAsBytes(), before);
        expect(await env.version(), version);
      },
    );

    test(
      'stale baseVersion returns 412 snapshot and leaves stage unclaimed',
      () async {
        final env = await TagWriteTestEnv.create();
        final before = await env.targetFile.readAsBytes();
        final stage = await env.makeStage();
        final stale = env.request(
          baseVersion: 99,
          fields: const <String, String?>{'title': 'Stale'},
          coverAction: TagCoverAction.set,
          stageId: stage.stageId,
        );
        late StaleVersionException error;
        try {
          await env.service.apply(stale);
          fail('expected StaleVersionException');
        } on StaleVersionException catch (e) {
          error = e;
        }
        expect(error.current.metadataVersion, 1);
        expect(error.current.fields['title'], 'Old Title');
        expect(error.current.capabilities.writable, isTrue);
        final stageRow = await env.stage(stage.stageId);
        expect(stageRow, isNotNull);
        expect(stageRow!.claimedByJobId, isNull);
        expect(
          File(p.join(env.stageDir.path, '${stage.stageId}.jpg')).existsSync(),
          isTrue,
        );
        expect(await env.jobs(), isEmpty);
        expect(env.platform.writeTempCalls, 0);
        expect(await env.targetFile.readAsBytes(), before);
      },
    );

    test('capability gates map to 409 NOT_WRITABLE', () async {
      final env = await TagWriteTestEnv.create();
      final before = await env.targetFile.readAsBytes();
      Future<void> expectNotWritable(String reason) async {
        await expectLater(
          env.service.apply(
            env.request(
              baseVersion: await env.version(),
              fields: const {'title': 'Nope'},
            ),
          ),
          throwsA(
            isA<TagWriteConflictException>()
                .having((e) => e.code, 'code', TagWriteErrorCodes.notWritable)
                .having((e) => e.reason, 'reason', reason),
          ),
        );
      }

      env.platform.writable = false;
      env.platform.capabilityReason = TagWriteErrorCodes.formatNotWritable;
      await expectNotWritable(TagWriteErrorCodes.formatNotWritable);
      env.platform.writable = true;
      env.platform.capabilityReason = null;
      env.platform.globalCapabilitiesErrorCode =
          TagWriteErrorCodes.encodingSuspected;
      await expectNotWritable(TagWriteErrorCodes.encodingSuspected);
      env.platform.globalCapabilitiesErrorCode = null;
      env.platform.fields = <String>['title'];
      await expectLater(
        env.service.apply(
          env.request(
            baseVersion: await env.version(),
            fields: const {'artist': 'Nope'},
          ),
        ),
        throwsA(
          isA<TagWriteConflictException>()
              .having((e) => e.code, 'code', TagWriteErrorCodes.notWritable)
              .having((e) => e.reason, 'reason', 'FIELD_NOT_WRITABLE:artist'),
        ),
      );
      env.platform.fields = List<String>.of(tagEditableFields);
      // cover remove with coverWritable false
      env.platform.coverWritable = false;
      env.platform.coverReason = 'COVER_NOT_WRITABLE';
      await expectLater(
        env.service.apply(
          env.request(
            baseVersion: await env.version(),
            coverAction: TagCoverAction.remove,
          ),
        ),
        throwsA(
          isA<TagWriteConflictException>()
              .having((e) => e.code, 'code', TagWriteErrorCodes.notWritable)
              .having((e) => e.reason, 'reason', 'COVER_NOT_WRITABLE'),
        ),
      );
      expect(await env.jobs(), isEmpty);
      expect(env.platform.writeTempCalls, 0);
      expect(await env.targetFile.readAsBytes(), before);
      expect(await env.version(), 1);
    });

    test(
      'track file missing or externally changed -> TRACK_CHANGED_EXTERNALLY',
      () async {
        final env = await TagWriteTestEnv.create();
        final before = await env.targetFile.readAsBytes();
        await env.platform.writeExternal(
          env.targetFile.path,
          Uint8List.fromList(<int>[...before, 1, 2, 3]),
          rotateIdentity: false,
        );
        await expectLater(
          env.service.apply(
            env.request(
              baseVersion: await env.version(),
              fields: const {'title': 'X'},
            ),
          ),
          throwsA(
            isA<TagWriteConflictException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.trackChangedExternally,
            ),
          ),
        );
        expect(await env.jobs(), isEmpty);
        expect(env.platform.writeTempCalls, 0);
        // Missing target file.
        final env2 = await TagWriteTestEnv.create();
        await env2.targetFile.delete();
        await expectLater(
          env2.service.apply(
            env2.request(
              baseVersion: await env2.version(),
              fields: const {'title': 'X'},
            ),
          ),
          throwsA(
            isA<TagWriteConflictException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.trackChangedExternally,
            ),
          ),
        );
        expect(await env2.jobs(), isEmpty);
      },
    );

    test(
      'preflight backup/temp existence and disk space are checked before a job',
      () async {
        final fixedId = testUuidV4();
        final env = await TagWriteTestEnv.create(jobIdGenerator: () => fixedId);
        final before = await env.targetFile.readAsBytes();
        final backupPath = p.join(
          env.parentDir(),
          tagBackupNameForJob(fixedId),
        );
        await File(backupPath).writeAsBytes(const <int>[9, 9, 9], flush: true);
        await expectLater(
          env.service.apply(
            env.request(
              baseVersion: await env.version(),
              fields: const {'title': 'X'},
            ),
          ),
          throwsA(
            isA<TagWriteIoException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.backupExists,
            ),
          ),
        );
        expect(File(backupPath).existsSync(), isTrue);
        expect(await env.targetFile.readAsBytes(), before);
        expect(await env.jobs(), isEmpty);

        final tempId = testUuidV4();
        final env2 = await TagWriteTestEnv.create(jobIdGenerator: () => tempId);
        final before2 = await env2.targetFile.readAsBytes();
        final tempPath = p.join(env2.parentDir(), tagTempNameForJob(tempId));
        await File(tempPath).writeAsBytes(const <int>[8, 8, 8], flush: true);
        await expectLater(
          env2.service.apply(
            env2.request(
              baseVersion: await env2.version(),
              fields: const {'title': 'X'},
            ),
          ),
          throwsA(
            isA<TagWriteIoException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.alreadyExists,
            ),
          ),
        );
        expect(File(tempPath).existsSync(), isTrue);
        expect(await env2.targetFile.readAsBytes(), before2);
        expect(await env2.jobs(), isEmpty);

        final env3 = await TagWriteTestEnv.create(fileLength: 64);
        final size = await env3.targetFile.length();
        env3.platform.freeBytesValue = size + tagMinFreeSpaceMarginBytes - 1;
        await expectLater(
          env3.service.apply(
            env3.request(
              baseVersion: await env3.version(),
              fields: const {'title': 'Full'},
            ),
          ),
          throwsA(
            isA<TagWriteIoException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.diskFull,
            ),
          ),
        );
        expect(await env3.jobs(), isEmpty);
        expect(env3.platform.writeTempCalls, 0);
        // Exactly the required free space succeeds.
        env3.platform.freeBytesValue = size + tagMinFreeSpaceMarginBytes;
        final ok = await env3.service.apply(
          env3.request(
            baseVersion: await env3.version(),
            fields: const {'title': 'Fits'},
          ),
        );
        expect(ok.snapshot.fields['title'], 'Fits');
      },
    );

    test('cross-volume target is rejected before job creation', () async {
      final env = await TagWriteTestEnv.create();
      final before = await env.targetFile.readAsBytes();
      env.platform.identities[testKey(
        env.targetFile.path,
      )] = const FileIdentity(
        volumeSerialHex: '2222222222222222',
        fileIdHex: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      );
      await expectLater(
        env.service.apply(
          env.request(
            baseVersion: await env.version(),
            fields: const {'title': 'X'},
          ),
        ),
        throwsA(
          isA<TagWriteIoException>().having(
            (e) => e.code,
            'code',
            TagWriteErrorCodes.crossVolume,
          ),
        ),
      );
      expect(await env.jobs(), isEmpty);
      expect(env.platform.writeTempCalls, 0);
      expect(await env.targetFile.readAsBytes(), before);
    });

    test(
      'external change after temp write aborts before replace and releases stage',
      () async {
        final env = await TagWriteTestEnv.create();
        final stage = await env.makeStage();
        final original = await env.targetFile.readAsBytes();
        env.platform.afterWriteTempHook = () async {
          await env.platform.writeExternal(
            env.targetFile.path,
            Uint8List.fromList(<int>[...original, 7, 7, 7]),
            rotateIdentity: true,
          );
        };
        await expectLater(
          env.service.apply(
            env.request(
              baseVersion: await env.version(),
              fields: const <String, String?>{'title': 'Changed Meanwhile'},
              coverAction: TagCoverAction.set,
              stageId: stage.stageId,
            ),
          ),
          throwsA(
            isA<TagWriteConflictException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.trackChangedExternally,
            ),
          ),
        );
        expect(await env.version(), 1);
        final jobs = await env.jobs();
        expect(jobs.single.state, 'failed');
        expect(
          jobs.single.errorCode,
          TagWriteErrorCodes.trackChangedExternally,
        );
        final job = jobs.single;
        expect(
          File(p.join(env.parentDir(), job.tempName)).existsSync(),
          isFalse,
        );
        expect(
          File(p.join(env.parentDir(), job.backupName)).existsSync(),
          isFalse,
        );
        final stageRow = await env.stage(stage.stageId);
        expect(stageRow, isNotNull);
        expect(stageRow!.claimedByJobId, isNull);
        expect(
          File(p.join(env.stageDir.path, '${stage.stageId}.jpg')).existsSync(),
          isTrue,
        );
        expect(await env.targetFile.readAsBytes(), isNot(equals(original)));
      },
    );

    test(
      'identity mismatch after a recorded writeback -> TRACK_CHANGED_EXTERNALLY',
      () async {
        final env = await TagWriteTestEnv.create();
        final first = await env.service.apply(
          env.request(
            baseVersion: await env.version(),
            fields: const {'title': 'One'},
          ),
        );
        expect(first.snapshot.metadataVersion, 2);
        final state = (await env.fixture.store.getTrackFileState(env.trackId))!;
        expect(state.volumeSerialHex, isNotNull);
        expect(state.fileIdHex, isNotNull);
        env.platform.rotateIdentity(env.targetFile.path);
        await expectLater(
          env.service.apply(
            env.request(
              baseVersion: await env.version(),
              fields: const {'title': 'Two'},
            ),
          ),
          throwsA(
            isA<TagWriteConflictException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.trackChangedExternally,
            ),
          ),
        );
        expect(await env.version(), 2);
        expect((await env.jobs()).length, 1);
        expect(env.platform.writeTempCalls, 1);
        env.platform.rotateIdentity(env.targetFile.path);
        env.platform.identityAvailable = false;
        await expectLater(
          env.service.apply(
            env.request(
              baseVersion: await env.version(),
              fields: const {'title': 'Three'},
            ),
          ),
          throwsA(isA<TagWriteConflictException>()),
        );
      },
    );
  });

  group('idempotency and concurrency', () {
    test(
      'completed replay returns the current snapshot without bumping version or writing',
      () async {
        final env = await TagWriteTestEnv.create(withCover: true);
        final stage = await env.makeStage();
        final request = env.request(
          baseVersion: await env.version(),
          fields: const <String, String?>{'title': 'Replay Me'},
          coverAction: TagCoverAction.set,
          stageId: stage.stageId,
        );
        final first = await env.service.apply(request);
        expect(first.replayed, isFalse);
        expect(first.snapshot.metadataVersion, 2);
        final bytesAfterFirst = await env.targetFile.readAsBytes();
        final writesAfterFirst = env.platform.writeTempCalls;
        final second = await env.service.apply(request);
        expect(second.replayed, isTrue);
        expect(second.snapshot.metadataVersion, 2);
        expect(second.snapshot.fields['title'], 'Replay Me');
        expect(await env.version(), 2);
        expect(env.platform.writeTempCalls, writesAfterFirst);
        expect((await env.jobs()).length, 1);
        expect(await env.targetFile.readAsBytes(), bytesAfterFirst);
        // Stage row is already gone but replay still succeeds.
        expect(await env.stage(stage.stageId), isNull);
      },
    );

    test(
      'same requestId with a different fingerprint -> REQUEST_ID_CONFLICT',
      () async {
        final env = await TagWriteTestEnv.create();
        final requestId = env.nextRequestId();
        final first = await env.service.apply(
          env.request(
            requestId: requestId,
            baseVersion: await env.version(),
            fields: const <String, String?>{'title': 'One'},
          ),
        );
        expect(first.snapshot.metadataVersion, 2);
        final bytesAfterFirst = await env.targetFile.readAsBytes();
        final writes = env.platform.writeTempCalls;
        await expectLater(
          env.service.apply(
            env.request(
              requestId: requestId,
              baseVersion: await env.version(),
              fields: const <String, String?>{'title': 'Two'},
            ),
          ),
          throwsA(
            isA<TagWriteConflictException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.requestIdConflict,
            ),
          ),
        );
        await expectLater(
          env.service.apply(
            env.request(
              requestId: requestId,
              baseVersion: 2,
              fields: const <String, String?>{'title': 'One'},
            ),
          ),
          throwsA(
            isA<TagWriteConflictException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.requestIdConflict,
            ),
          ),
        );
        expect(await env.version(), 2);
        expect(env.platform.writeTempCalls, writes);
        expect((await env.jobs()).length, 1);
        expect(await env.targetFile.readAsBytes(), bytesAfterFirst);
      },
    );

    test(
      'failed job replay returns the stored failure without rewriting',
      () async {
        final env = await TagWriteTestEnv.create();
        env.platform.writeTempErrorCode = TagWriteErrorCodes.accessDenied;
        final request = env.request(
          baseVersion: await env.version(),
          fields: const <String, String?>{'title': 'Will Fail'},
        );
        await expectLater(
          env.service.apply(request),
          throwsA(
            isA<TagWriteIoException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.accessDenied,
            ),
          ),
        );
        final jobs = await env.jobs();
        expect(jobs.single.state, 'failed');
        expect(jobs.single.errorCode, TagWriteErrorCodes.accessDenied);
        expect(env.platform.writeTempCalls, 1);
        await expectLater(
          env.service.apply(request),
          throwsA(
            isA<TagWriteIoException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.accessDenied,
            ),
          ),
        );
        expect(env.platform.writeTempCalls, 1);
        expect((await env.jobs()).length, 1);
        expect(await env.version(), 1);
      },
    );

    test(
      'concurrent requests with the same baseVersion: one succeeds, one 412',
      () async {
        final env = await TagWriteTestEnv.create();
        final baseVersion = await env.version();
        final reqA = env.request(
          baseVersion: baseVersion,
          fields: const {'title': 'Race A'},
        );
        final reqB = env.request(
          baseVersion: baseVersion,
          fields: const {'title': 'Race B'},
        );
        final results = await Future.wait<Object>(<Future<Object>>[
          _captureApply(env, reqA),
          _captureApply(env, reqB),
        ]);
        final successes = results.whereType<TagWriteResult>().toList();
        final stales = results.whereType<StaleVersionException>().toList();
        expect(successes, hasLength(1));
        expect(stales, hasLength(1));
        expect(stales.single.current.metadataVersion, 2);
        expect(await env.version(), 2);
        expect((await env.jobs()).length, 1);
        expect(env.platform.writeTempCalls, 1);
      },
    );

    test(
      'concurrent duplicate requestId runs once and returns a replay',
      () async {
        final env = await TagWriteTestEnv.create();
        final request = env.request(
          baseVersion: await env.version(),
          fields: const <String, String?>{'title': 'Same Request'},
        );
        final results = await Future.wait<Object>(<Future<Object>>[
          _captureApply(env, request),
          _captureApply(env, request),
        ]);
        final successes = results.whereType<TagWriteResult>().toList();
        expect(successes, hasLength(2));
        expect(successes.where((r) => !r.replayed), hasLength(1));
        expect(successes.where((r) => r.replayed), hasLength(1));
        expect(await env.version(), 2);
        expect((await env.jobs()).length, 1);
        expect(env.platform.writeTempCalls, 1);
      },
    );

    test(
      'unfinished active job for the track -> TRACK_BUSY, files preserved',
      () async {
        final env = await TagWriteTestEnv.create();
        final seeded = await seedTagJob(
          env,
          state: 'replacing',
          targetBytesOverride: Uint8List.fromList(<int>[1, 2, 3, 4]),
          backupPresent: false,
          tempPresent: true,
        );
        final unknownBytes = await env.targetFile.readAsBytes();
        final tempBefore = await File(seeded.tempPath).readAsBytes();
        await expectLater(
          env.service.apply(
            env.request(
              baseVersion: await env.version(),
              fields: const {'title': 'Blocked'},
            ),
          ),
          throwsA(
            isA<TagWriteConflictException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.trackBusy,
            ),
          ),
        );
        expect(await env.targetFile.readAsBytes(), unknownBytes);
        expect(await File(seeded.tempPath).readAsBytes(), tempBefore);
        final job = (await env.job(seeded.jobId))!;
        expect(job.state, 'replacing');
        expect(job.errorCode, TagWriteErrorCodes.recoveryAmbiguous);
        // Replaying the seeded request itself also reports the ambiguous state.
        await expectLater(
          env.service.apply(seeded.request),
          throwsA(
            isA<TagWriteIoException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.recoveryAmbiguous,
            ),
          ),
        );
      },
    );
  });

  group('unrelated library state', () {
    test(
      'favorites, playlists, manual order and recent plays are unchanged',
      () async {
        final env = await TagWriteTestEnv.create();
        final otherRel = 'album/other.mp3';
        env.reader.metadata[otherRel] = const AudioMetadata(
          title: 'Other',
          artist: 'Other Artist',
        );
        await env.fixture.writeAudio(otherRel, length: 40, seed: 13);
        await env.fixture.store.rescanRoot(env.root.id, env.reader.call);
        final other = (await env.fixture.store.listTracks()).firstWhere(
          (t) => t.relativePath == otherRel,
        );
        await env.fixture.store.setTrackFavorite(
          trackId: env.trackId,
          favorite: true,
        );
        final playlist = await env.fixture.store.createPlaylist(
          requestId: 'pl-request-1',
          name: 'Road Trip',
          trackIds: <String>[env.trackId, other.id],
        );
        final initialOrder = await env.fixture.store.loadManualOrder();
        final newRevision = await env.fixture.store.saveManualOrder(
          orderedTrackIds: <String>[other.id, env.trackId],
          expectedOrderRevision: initialOrder.orderRevision,
        );
        await env.fixture.store.recordRecentPlay(
          env.trackId,
          playedAt: DateTime.utc(2026, 1, 1, 10),
        );
        await env.fixture.store.recordRecentPlay(
          other.id,
          playedAt: DateTime.utc(2026, 1, 1, 11),
        );
        final recentBefore = await env.fixture.store.listRecentTrackIds();
        await env.fixture.store.savePlaybackState(
          PlaybackStateRecord(
            queueTrackIds: <String>[other.id, env.trackId],
            currentIndex: 1,
            positionMs: 1234,
            playMode: 'repeatAll',
            volume: 0.5,
          ),
        );
        final playbackBefore = await env.fixture.store.loadPlaybackState();
        await env.service.apply(
          env.request(
            baseVersion: await env.version(),
            fields: const <String, String?>{
              'title': 'Collection Safe',
              'artist': 'Safe Artist',
            },
          ),
        );
        final favorites = await env.fixture.store.listFavoriteTrackIds();
        expect(favorites, <String>[env.trackId]);
        final detail = await env.fixture.store.getPlaylist(
          playlist.playlist.id,
        );
        expect(detail!.items.map((i) => i.trackId).toList(), <String>[
          env.trackId,
          other.id,
        ]);
        final order = await env.fixture.store.loadManualOrder();
        expect(order.orderRevision, newRevision);
        expect(order.tracks.map((t) => t.id).toList(), <String>[
          other.id,
          env.trackId,
        ]);
        expect(await env.fixture.store.listRecentTrackIds(), recentBefore);
        expect(await env.fixture.store.loadPlaybackState(), playbackBefore);
        expect(await env.version(), 2);
      },
    );
  });
}
