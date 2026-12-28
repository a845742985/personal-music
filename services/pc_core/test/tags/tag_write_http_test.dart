import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:pm_contract/pm_contract.dart';
import 'package:test/test.dart';

import '../support/harness.dart';
import 'tag_write_http_test_utils.dart';
import 'tag_write_test_utils.dart';

const Set<String> _snapshotKeys = <String>{
  'trackId',
  'metadataVersion',
  'fields',
  'coverSha256',
  'capabilities',
};
const Set<String> _capabilityKeys = <String>{
  'readable',
  'writable',
  'reason',
  'encoding',
  'coverWritable',
  'coverReason',
  'playable',
};
const List<String> _fieldOrder = <String>[
  'title',
  'artist',
  'album',
  'genre',
  'year',
  'trackNumber',
];
const Set<String> _allowedLogTemplates = <String>{
  '/api/info',
  '/api/pair',
  '/api/stream/<trackId>',
  '/api/tracks/<trackId>/edit',
  '/api/covers/stage',
  '<unmatched>',
};

Map<String, Object?> expectPreconditionFailed(
  HttpResult result, {
  required int version,
}) {
  expect(result.statusCode, 412, reason: result.body);
  expect(result.header('content-type'), contains('application/json'));
  final map = result.json! as Map<String, Object?>;
  expect(map.keys.toSet(), <String>{'error', 'current'});
  final error = map['error']! as Map<String, Object?>;
  expect(error.keys.toSet(), <String>{'code', 'message'});
  expect(error['code'], ApiErrorCodes.preconditionFailed);
  expect(error['message'], isA<String>());
  expect((error['message']! as String), isNotEmpty);
  final current = TagEditSnapshot.fromJson(map['current']);
  expect(current.metadataVersion, version);
  return map;
}

void main() {
  group('tag edit HTTP auth, remote policy and capability flags', () {
    test('all tag edit endpoints require a valid Bearer token', () async {
      final h = await createTagWriteHttpHarness();
      final coverBytes = makeTestJpeg(width: 8, height: 8, seed: 11);
      final authVariants = <Map<String, String>>[
        const <String, String>{},
        const <String, String>{'authorization': 'Basic abc'},
        <String, String>{'authorization': 'Bearer ${'A' * 43}'},
      ];
      for (final auth in authVariants) {
        final get = await h.getEdit(auth: false, headers: auth);
        expectErrorEnvelope(get, status: 401, code: ApiErrorCodes.unauthorized);
        expect(get.header('www-authenticate'), 'Bearer');
        final patch = await h.patch(
          <String, Object?>{
            'fields': <String, Object?>{'title': 'Secret Patch Title'},
          },
          ifMatch: '"1"',
          idempotencyKey: 'req-auth-0001',
          headers: auth,
          auth: false,
        );
        expectErrorEnvelope(
          patch,
          status: 401,
          code: ApiErrorCodes.unauthorized,
        );
        expect(patch.header('www-authenticate'), 'Bearer');
        final stage = await h.stage(coverBytes, headers: auth, auth: false);
        expectErrorEnvelope(
          stage,
          status: 401,
          code: ApiErrorCodes.unauthorized,
        );
        expect(get.body, isNot(contains('Secret Patch Title')));
        expect(patch.body, isNot(contains('Secret Patch Title')));
      }
      expect(await h.env.version(), 1);
      expect(await h.env.jobs(), isEmpty);
      expect(await h.env.stages(), isEmpty);
      final ok = await h.getEdit();
      expect(ok.statusCode, 200, reason: ok.body);
    });

    test(
      'remote public addresses are forbidden; loopback and private are allowed',
      () async {
        final publicH = await createTagWriteHttpHarness(
          remoteAddress: InternetAddress('203.0.113.5'),
        );
        // Unauthenticated requests still fail with 401 before the remote check.
        final unauth = await publicH.getEdit(auth: false);
        expectErrorEnvelope(
          unauth,
          status: 401,
          code: ApiErrorCodes.unauthorized,
        );
        final get = await publicH.getEdit();
        expectErrorEnvelope(
          get,
          status: 403,
          code: ApiErrorCodes.forbiddenRemote,
        );
        final patch = await publicH.patch(
          <String, Object?>{
            'fields': <String, Object?>{'title': 'Remote'},
          },
          ifMatch: '"1"',
          idempotencyKey: 'req-remote-0001',
        );
        expectErrorEnvelope(
          patch,
          status: 403,
          code: ApiErrorCodes.forbiddenRemote,
        );
        final stage = await publicH.stageJpeg();
        expectErrorEnvelope(
          stage,
          status: 403,
          code: ApiErrorCodes.forbiddenRemote,
        );
        // Upload routes keep their historical UPLOAD_FORBIDDEN_REMOTE code.
        expect(ApiErrorCodes.uploadForbiddenRemote, 'UPLOAD_FORBIDDEN_REMOTE');
        expect(
          ApiErrorCodes.forbiddenRemote,
          isNot(ApiErrorCodes.uploadForbiddenRemote),
        );
        expect(await publicH.env.version(), 1);
        expect(await publicH.env.jobs(), isEmpty);
        expect(await publicH.env.stages(), isEmpty);

        final privateH = await createTagWriteHttpHarness(
          remoteAddress: InternetAddress('192.168.1.50'),
        );
        final privateGet = await privateH.getEdit();
        expect(privateGet.statusCode, 200, reason: privateGet.body);
        final defaultH = await createTagWriteHttpHarness();
        final loopbackGet = await defaultH.getEdit();
        expect(loopbackGet.statusCode, 200, reason: loopbackGet.body);
      },
    );

    test(
      'info advertises tagEdit only when the service is injected; absent routes are 404',
      () async {
        final h = await createTagWriteHttpHarness();
        final infoResult = await h.info();
        expect(infoResult.statusCode, 200);
        final info = ServerInfo.fromJson(infoResult.json);
        expect(info.apiVersion, ApiMetadata.apiVersion);
        expect(info.capabilities.tagEdit, isTrue);
        expect(info.capabilities.upload, isFalse);
        expect(info.capabilities.library, isFalse);
        expect(info.capabilities.playlists, isFalse);
        expect(
          (infoResult.json! as Map<String, Object?>)['capabilities'],
          containsPair('tagEdit', true),
        );
        final bare = await createTagWriteHttpHarness(
          injectTagWriteService: false,
        );
        final bareInfo = ServerInfo.fromJson((await bare.info()).json);
        expect(bareInfo.capabilities.tagEdit, isFalse);
        expect(bareInfo.capabilities.upload, isFalse);
        final bareGet = await bare.getEdit();
        expectErrorEnvelope(bareGet, status: 404, code: ApiErrorCodes.notFound);
        final barePatch = await bare.patch(
          <String, Object?>{
            'fields': <String, Object?>{'title': 'X'},
          },
          ifMatch: '"1"',
          idempotencyKey: 'req-bare-0001',
        );
        expectErrorEnvelope(
          barePatch,
          status: 404,
          code: ApiErrorCodes.notFound,
        );
        final bareStage = await bare.stageJpeg();
        expectErrorEnvelope(
          bareStage,
          status: 404,
          code: ApiErrorCodes.notFound,
        );
        for (final line in bare.logs.skip(1)) {
          final parts = line.split(' ');
          if (parts.length == 4 && parts[2] == '404') {
            expect(parts[1], '<unmatched>', reason: line);
          }
        }
      },
    );
  });

  group('GET track edit snapshot', () {
    test(
      'returns fields, version, capabilities and ETag without paths',
      () async {
        final h = await createTagWriteHttpHarness();
        final result = await h.getEdit();
        expect(result.statusCode, 200, reason: result.body);
        expect(result.header('content-type'), contains('application/json'));
        expect(result.header('etag'), '"1"');
        final json = result.json! as Map<String, Object?>;
        expect(json.keys.toSet(), _snapshotKeys);
        expect(json['trackId'], h.trackId);
        expect(json['metadataVersion'], 1);
        expect(
          json['coverSha256'],
          testSha256Bytes(h.env.metadata.coverBytes!),
        );
        final fields = json['fields']! as Map<String, Object?>;
        expect(fields.keys.toList(), _fieldOrder);
        expect(fields, <String, Object?>{
          'title': 'Old Title',
          'artist': 'Old Artist',
          'album': 'Old Album',
          'genre': 'Old Genre',
          'year': 2001,
          'trackNumber': 2,
        });
        final caps = json['capabilities']! as Map<String, Object?>;
        expect(caps.keys.toSet(), _capabilityKeys);
        expect(caps, <String, Object?>{
          'readable': true,
          'writable': true,
          'reason': null,
          'encoding': <String, Object?>{
            'status': 'clean',
            'suspiciousFrames': 0,
          },
          'coverWritable': true,
          'coverReason': null,
          'playable': true,
        });
        final snapshot = TagEditSnapshot.fromJson(json);
        expect(snapshot.trackId, h.trackId);
        expect(snapshot.metadataVersion, 1);
        expect(snapshot.fields, isNot(contains('lyrics')));
        for (final forbidden in <String>[
          h.env.fixture.tempDir.path,
          h.env.targetFile.path,
          h.env.root.path,
          'album/song.mp3',
          'song.mp3',
        ]) {
          expect(result.body, isNot(contains(forbidden)));
        }
        expect(await h.env.version(), 1);
        expect(await h.env.jobs(), isEmpty);
      },
    );

    test(
      'reports read-only encoding capabilities and platform capability failures',
      () async {
        final h = await createTagWriteHttpHarness();
        final platform = h.env.platform;
        platform.writable = false;
        platform.readable = true;
        platform.playable = true;
        platform.capabilityReason = 'ENCODING_SUSPECTED';
        platform.encodingStatus = 'suspected_gbk';
        platform.encodingSuspiciousFrames = 3;
        platform.coverWritable = false;
        platform.coverReason = 'ENCODING_SUSPECTED';
        final first = await h.getEdit();
        expect(first.statusCode, 200, reason: first.body);
        var caps =
            (first.json! as Map<String, Object?>)['capabilities']!
                as Map<String, Object?>;
        expect(caps['readable'], isTrue);
        expect(caps['writable'], isFalse);
        expect(caps['reason'], 'ENCODING_SUSPECTED');
        expect(caps['coverWritable'], isFalse);
        expect(caps['coverReason'], 'ENCODING_SUSPECTED');
        expect(caps['playable'], isTrue);
        expect(caps['encoding'], <String, Object?>{
          'status': 'suspected_gbk',
          'suspiciousFrames': 3,
        });
        // The snapshot is still readable even though writing is blocked.
        expect(
          (first.json! as Map<String, Object?>)['fields'],
          isA<Map<String, Object?>>(),
        );

        platform.globalCapabilitiesErrorCode = 'TRACK_MISSING';
        final second = await h.getEdit();
        expect(second.statusCode, 200, reason: second.body);
        caps =
            (second.json! as Map<String, Object?>)['capabilities']!
                as Map<String, Object?>;
        expect(caps, <String, Object?>{
          'readable': false,
          'writable': false,
          'reason': 'TRACK_MISSING',
          'encoding': <String, Object?>{
            'status': 'unknown',
            'suspiciousFrames': 0,
          },
          'coverWritable': false,
          'coverReason': 'TRACK_MISSING',
          'playable': false,
        });
      },
    );

    test('unknown track ids return 404 TRACK_NOT_FOUND', () async {
      final h = await createTagWriteHttpHarness();
      const missing = '00000000-0000-4000-8000-000000000000';
      final get = await h.getEdit(trackId: missing);
      expectErrorEnvelope(get, status: 404, code: ApiErrorCodes.trackNotFound);
      final getText = await h.getEdit(trackId: 'no-such-track');
      expectErrorEnvelope(
        getText,
        status: 404,
        code: ApiErrorCodes.trackNotFound,
      );
      final patch = await h.patch(
        <String, Object?>{
          'fields': <String, Object?>{'title': 'Nope'},
        },
        trackId: missing,
        ifMatch: '"1"',
        idempotencyKey: 'req-missing-0001',
      );
      expectErrorEnvelope(
        patch,
        status: 404,
        code: ApiErrorCodes.trackNotFound,
      );
      expect(get.body, isNot(contains(h.env.fixture.tempDir.path)));
      expect(await h.env.version(), 1);
      expect(await h.env.jobs(), isEmpty);
    });
  });

  group('PATCH text, cover and mixed edits', () {
    test(
      'text patch updates fields, bumps version once and returns a new ETag',
      () async {
        final h = await createTagWriteHttpHarness();
        final result = await h.patch(
          <String, Object?>{
            'fields': <String, Object?>{
              'title': '新 标题',
              'artist': null,
              'year': '2020',
            },
          },
          ifMatch: '"1"',
          idempotencyKey: 'req-http-0001',
        );
        expect(result.statusCode, 200, reason: result.body);
        expect(result.header('etag'), '"2"');
        final snapshot = h.decodeSnapshot(result);
        expect(snapshot.metadataVersion, 2);
        expect(snapshot.fields['title'], '新 标题');
        expect(snapshot.fields['artist'], isNull);
        expect(snapshot.fields['year'], 2020);
        expect(snapshot.fields['trackNumber'], 2);
        expect(snapshot.fields['album'], 'Old Album');
        expect(
          snapshot.coverSha256,
          testSha256Bytes(h.env.metadata.coverBytes!),
        );
        expect(snapshot.capabilities.writable, isTrue);
        expect(await h.env.version(), 2);
        final track = await h.env.track();
        expect(track.title, '新 标题');
        expect(track.artist, isNull);
        expect(track.year, 2020);
        expect(h.env.platform.lastChanges, <String, String?>{
          'title': '新 标题',
          'artist': null,
          'year': '2020',
        });
        expect(h.env.platform.lastCoverWrite!.action, TagCoverAction.keep);
        expect(h.env.platform.writeTempCalls, 1);
        expect(h.env.platform.lastSourcePath, h.env.targetFile.path);
        expect((await h.env.jobs()).single.state, 'completed');

        // Unquoted If-Match is accepted; clearing title falls back to the stem.
        final second = await h.patch(
          <String, Object?>{
            'fields': <String, Object?>{'title': null},
          },
          ifMatch: '2',
          idempotencyKey: 'req-http-0002',
        );
        expect(second.statusCode, 200, reason: second.body);
        expect(second.header('etag'), '"3"');
        final secondSnapshot = h.decodeSnapshot(second);
        expect(secondSnapshot.metadataVersion, 3);
        expect(secondSnapshot.fields['title'], 'song');
        expect(secondSnapshot.fields['artist'], isNull);
        expect(await h.env.version(), 3);
        final refreshed = await h.env.service.editSnapshot(h.env.trackId);
        expect(refreshed.metadataVersion, 3);
        expect(refreshed.fields['title'], 'song');
      },
    );

    test(
      'cover stage, mixed text+cover set, keep and remove over HTTP',
      () async {
        final h = await createTagWriteHttpHarness();
        final oldCover = testSha256Bytes(h.env.metadata.coverBytes!);
        final stageResult = await h.stage(
          makeTestPng(width: 20, height: 10, seed: 5),
          contentType: 'image/png',
        );
        expect(stageResult.statusCode, 201, reason: stageResult.body);
        final stage = h.decodeStage(stageResult);
        expect(stage.mime, 'image/jpeg');
        expect(stage.stageId, matches(UploadLimits.taskIdPattern));
        expect(stage.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
        expect(stage.sizeBytes, greaterThan(0));
        expect(stage.expiresAt, h.env.clock.now.add(tagCoverStageTtl));
        final stageRow = await h.env.stage(stage.stageId);
        expect(stageRow, isNotNull);
        expect(stageRow!.claimedByJobId, isNull);

        final set = await h.patch(
          <String, Object?>{
            'fields': <String, Object?>{'title': 'Covered', 'trackNumber': '7'},
            'cover': <String, Object?>{'mode': 'set', 'stageId': stage.stageId},
          },
          ifMatch: '"1"',
          idempotencyKey: 'req-http-0003',
        );
        expect(set.statusCode, 200, reason: set.body);
        expect(set.header('etag'), '"2"');
        final setSnapshot = h.decodeSnapshot(set);
        expect(setSnapshot.metadataVersion, 2);
        expect(setSnapshot.fields['title'], 'Covered');
        expect(setSnapshot.fields['trackNumber'], 7);
        expect(setSnapshot.coverSha256, stage.sha256);
        expect(setSnapshot.coverSha256, isNot(oldCover));
        expect(h.env.platform.lastCoverWrite!.action, TagCoverAction.set);
        expect(h.env.platform.lastCoverWrite!.coverJpegPath, isNotNull);
        expect(
          p.dirname(h.env.platform.lastCoverWrite!.coverJpegPath!),
          h.env.stageDir.path,
        );
        final track = await h.env.track();
        expect(track.title, 'Covered');
        expect(track.trackNumber, 7);
        expect(track.coverSha256, stage.sha256);
        expect(track.coverMime, 'image/jpeg');
        expect(track.coverRelPath, '${stage.sha256}.jpg');
        expect(await h.env.version(), 2);
        // The stage row and file are consumed by the completed job.
        expect(await h.env.stage(stage.stageId), isNull);
        expect(
          File(
            p.join(h.env.stageDir.path, '${stage.stageId}.jpg'),
          ).existsSync(),
          isFalse,
        );

        // Keep: a text-only patch leaves the cover untouched.
        final keep = await h.patch(
          <String, Object?>{
            'fields': <String, Object?>{'album': 'Second'},
          },
          ifMatch: '"2"',
          idempotencyKey: 'req-http-0004',
        );
        expect(keep.statusCode, 200, reason: keep.body);
        expect(keep.header('etag'), '"3"');
        final keepSnapshot = h.decodeSnapshot(keep);
        expect(keepSnapshot.fields['album'], 'Second');
        expect(keepSnapshot.coverSha256, stage.sha256);
        expect(h.env.platform.lastCoverWrite!.action, TagCoverAction.keep);
        expect(await h.env.version(), 3);

        // Explicit keep is accepted as well.
        final explicitKeep = await h.patch(
          <String, Object?>{
            'fields': <String, Object?>{'genre': 'Rock'},
            'cover': <String, Object?>{'mode': 'keep'},
          },
          ifMatch: '"3"',
          idempotencyKey: 'req-http-0005',
        );
        expect(explicitKeep.statusCode, 200, reason: explicitKeep.body);
        expect(h.decodeSnapshot(explicitKeep).coverSha256, stage.sha256);
        expect(await h.env.version(), 4);

        // Remove: clears the cover with an empty fields map.
        final remove = await h.patch(
          <String, Object?>{
            'fields': <String, Object?>{},
            'cover': <String, Object?>{'mode': 'remove'},
          },
          ifMatch: '"4"',
          idempotencyKey: 'req-http-0006',
        );
        expect(remove.statusCode, 200, reason: remove.body);
        expect(remove.header('etag'), '"5"');
        final removeSnapshot = h.decodeSnapshot(remove);
        expect(removeSnapshot.fields['genre'], 'Rock');
        expect(removeSnapshot.coverSha256, isNull);
        expect(h.env.platform.lastCoverWrite!.action, TagCoverAction.remove);
        final afterRemove = await h.env.track();
        expect(afterRemove.coverSha256, isNull);
        expect(afterRemove.coverRelPath, isNull);
        expect(afterRemove.coverMime, isNull);
        expect(await h.env.version(), 5);
        final get = await h.getEdit();
        expect(get.statusCode, 200, reason: get.body);
        expect(get.header('etag'), '"5"');
        expect(h.decodeSnapshot(get).coverSha256, isNull);
      },
    );

    test('stale If-Match returns 412 with current snapshot and no job', () async {
      final h = await createTagWriteHttpHarness();
      final first = await h.patch(
        <String, Object?>{
          'fields': <String, Object?>{'title': 'Current Title'},
        },
        ifMatch: '"1"',
        idempotencyKey: 'req-http-0007',
      );
      expect(first.statusCode, 200, reason: first.body);
      expect(first.header('etag'), '"2"');
      final jobsBefore = (await h.env.jobs()).length;
      final writeCallsBefore = h.env.platform.writeTempCalls;
      final stale = await h.patch(
        <String, Object?>{
          'fields': <String, Object?>{'title': 'Draft Title'},
        },
        ifMatch: '"1"',
        idempotencyKey: 'req-http-0008',
      );
      final map = expectPreconditionFailed(stale, version: 2);
      final current = TagEditSnapshot.fromJson(map['current']);
      expect(current.fields['title'], 'Current Title');
      expect(current.fields['year'], 2001);
      expect(current.capabilities.writable, isTrue);
      expect(stale.body, isNot(contains(h.env.fixture.tempDir.path)));
      expect(stale.body, isNot(contains(h.env.targetFile.path)));
      expect(stale.body, isNot(contains('album/song.mp3')));
      expect(stale.header('etag'), isNull);
      expect(await h.env.version(), 2);
      expect((await h.env.jobs()).length, jobsBefore);
      expect(h.env.platform.writeTempCalls, writeCallsBefore);
      expect((await h.env.track()).title, 'Current Title');

      // A too-new version also yields 412 with the unchanged current snapshot.
      final future = await h.patch(
        <String, Object?>{
          'fields': <String, Object?>{'title': 'Future'},
        },
        ifMatch: '"99"',
        idempotencyKey: 'req-http-0009',
      );
      final futureMap = expectPreconditionFailed(future, version: 2);
      expect(
        TagEditSnapshot.fromJson(futureMap['current']).fields['title'],
        'Current Title',
      );

      // Fresh track: a base version ahead of the DB version returns current=1.
      final fresh = await createTagWriteHttpHarness();
      final ahead = await fresh.patch(
        <String, Object?>{
          'fields': <String, Object?>{'title': 'Ahead'},
        },
        ifMatch: '"7"',
        idempotencyKey: 'req-http-0010',
      );
      final aheadMap = expectPreconditionFailed(ahead, version: 1);
      expect(
        TagEditSnapshot.fromJson(aheadMap['current']).fields['title'],
        'Old Title',
      );
      expect(await fresh.env.jobs(), isEmpty);
      expect(await fresh.env.version(), 1);
    });

    test(
      'idempotent replay returns the completed snapshot without bumping version',
      () async {
        final h = await createTagWriteHttpHarness();
        const key = 'req-idem-0001';
        final body = <String, Object?>{
          'fields': <String, Object?>{'title': 'Once'},
        };
        final first = await h.patch(body, ifMatch: '"1"', idempotencyKey: key);
        expect(first.statusCode, 200, reason: first.body);
        expect(first.header('etag'), '"2"');
        final firstSnapshot = h.decodeSnapshot(first);
        expect(firstSnapshot.metadataVersion, 2);
        expect(firstSnapshot.fields['title'], 'Once');
        final jobsAfterFirst = await h.env.jobs();
        expect(jobsAfterFirst, hasLength(1));
        expect(jobsAfterFirst.single.state, 'completed');
        final writeCalls = h.env.platform.writeTempCalls;
        expect(writeCalls, 1);

        final replay = await h.patch(body, ifMatch: '"1"', idempotencyKey: key);
        expect(replay.statusCode, 200, reason: replay.body);
        expect(replay.header('etag'), '"2"');
        final replaySnapshot = h.decodeSnapshot(replay);
        expect(replaySnapshot.metadataVersion, 2);
        expect(replaySnapshot.fields['title'], 'Once');
        expect(await h.env.version(), 2);
        expect(h.env.platform.writeTempCalls, writeCalls);
        expect(await h.env.jobs(), hasLength(1));

        // Same key + different body -> REQUEST_ID_CONFLICT.
        final conflictBody = await h.patch(
          <String, Object?>{
            'fields': <String, Object?>{'title': 'Twice'},
          },
          ifMatch: '"1"',
          idempotencyKey: key,
        );
        expectErrorEnvelope(
          conflictBody,
          status: 409,
          code: ApiErrorCodes.requestIdConflict,
        );
        // Same key + new baseVersion is also a different fingerprint.
        final conflictVersion = await h.patch(
          body,
          ifMatch: '"2"',
          idempotencyKey: key,
        );
        expectErrorEnvelope(
          conflictVersion,
          status: 409,
          code: ApiErrorCodes.requestIdConflict,
        );
        expect(await h.env.version(), 2);
        expect(h.env.platform.writeTempCalls, writeCalls);
        expect((await h.env.track()).title, 'Once');
        expect(conflictBody.body, isNot(contains('Twice')));
      },
    );
  });

  group('PATCH conflicts, validation, space and IO errors', () {
    test(
      'TRACK_BUSY when another unfinished job exists for the track',
      () async {
        final h = await createTagWriteHttpHarness();
        final seeded = await seedTagJob(
          h.env,
          state: 'replacing',
          targetDeleted: true,
        );
        expect(seeded.job.state, 'replacing');
        final result = await h.patch(
          <String, Object?>{
            'fields': <String, Object?>{'title': 'Blocked'},
          },
          ifMatch: '"1"',
          idempotencyKey: 'req-busy-0001',
        );
        expectErrorEnvelope(result, status: 409, code: ApiErrorCodes.trackBusy);
        expect(await h.env.version(), 1);
        expect(h.env.platform.writeTempCalls, 0);
        expect(result.body, isNot(contains(h.env.fixture.tempDir.path)));
        expect(result.body, isNot(contains('Blocked')));
      },
    );

    test(
      'TRACK_CHANGED_EXTERNALLY when the file changed outside the library',
      () async {
        final h = await createTagWriteHttpHarness();
        final external = Uint8List.fromList(<int>[9, 8, 7, 6, 5]);
        await h.env.platform.writeExternal(h.env.targetFile.path, external);
        final result = await h.patch(
          <String, Object?>{
            'fields': <String, Object?>{'title': 'Should Not Write'},
          },
          ifMatch: '"1"',
          idempotencyKey: 'req-external-0001',
        );
        expectErrorEnvelope(
          result,
          status: 409,
          code: ApiErrorCodes.trackChangedExternally,
        );
        expect(await h.env.version(), 1);
        expect(h.env.platform.writeTempCalls, 0);
        expect(await h.env.targetFile.readAsBytes(), external);
        expect(await h.env.jobs(), isEmpty);
        expect(result.body, isNot(contains('Should Not Write')));
      },
    );

    test('capability reasons map to 409 codes without writing', () async {
      final h = await createTagWriteHttpHarness();
      final platform = h.env.platform;
      final reasons = <String>[
        ApiErrorCodes.unsupportedFormat,
        ApiErrorCodes.formatNotWritable,
        ApiErrorCodes.encodingSuspected,
        ApiErrorCodes.encodingUnverified,
        ApiErrorCodes.sharedFileReadonly,
      ];
      for (var i = 0; i < reasons.length; i++) {
        final reason = reasons[i];
        platform.writable = false;
        platform.capabilityReason = reason;
        platform.encodingStatus = reason == ApiErrorCodes.encodingSuspected
            ? 'suspected_gbk'
            : 'clean';
        platform.encodingSuspiciousFrames =
            reason == ApiErrorCodes.encodingSuspected ? 2 : 0;
        final result = await h.patch(
          <String, Object?>{
            'fields': <String, Object?>{'title': 'Secret $i'},
          },
          ifMatch: '"1"',
          idempotencyKey: 'req-ro-${i.toString().padLeft(4, '0')}',
        );
        expectErrorEnvelope(result, status: 409, code: reason);
        expect(result.body, isNot(contains('Secret')));
        expect(result.body, isNot(contains(h.env.fixture.tempDir.path)));
      }
      expect(await h.env.version(), 1);
      expect(h.env.platform.writeTempCalls, 0);
      expect(await h.env.jobs(), isEmpty);

      // Writable but no specific reason -> NOT_WRITABLE.
      platform.writable = false;
      platform.capabilityReason = null;
      final plain = await h.patch(
        <String, Object?>{
          'fields': <String, Object?>{'title': 'Plain'},
        },
        ifMatch: '"1"',
        idempotencyKey: 'req-ro-0001',
      );
      expectErrorEnvelope(plain, status: 409, code: ApiErrorCodes.notWritable);

      // A field outside the writable capability subset -> NOT_WRITABLE.
      platform.writable = true;
      platform.capabilityReason = null;
      platform.fields = <String>['title'];
      final field = await h.patch(
        <String, Object?>{
          'fields': <String, Object?>{'artist': 'Nope'},
        },
        ifMatch: '"1"',
        idempotencyKey: 'req-ro-0002',
      );
      expectErrorEnvelope(field, status: 409, code: ApiErrorCodes.notWritable);
      expect(await h.env.version(), 1);
      expect(h.env.platform.writeTempCalls, 0);
    });

    test(
      'cover read-only capability blocks set/remove but not keep or text edits',
      () async {
        final h = await createTagWriteHttpHarness();
        final stage = h.decodeStage(await h.stageJpeg());
        h.env.platform.coverWritable = false;
        h.env.platform.coverReason = 'ENCODING_UNVERIFIED';
        final blocked = await h.patch(
          <String, Object?>{
            'fields': <String, Object?>{'title': 'Cover Blocked'},
            'cover': <String, Object?>{'mode': 'set', 'stageId': stage.stageId},
          },
          ifMatch: '"1"',
          idempotencyKey: 'req-coverro-0001',
        );
        expectErrorEnvelope(
          blocked,
          status: 409,
          code: ApiErrorCodes.encodingUnverified,
        );
        expect(await h.env.version(), 1);
        final stageRow = await h.env.stage(stage.stageId);
        expect(stageRow, isNotNull);
        expect(stageRow!.claimedByJobId, isNull);
        final keepOk = await h.patch(
          <String, Object?>{
            'fields': <String, Object?>{'title': 'Text Only'},
          },
          ifMatch: '"1"',
          idempotencyKey: 'req-coverro-0002',
        );
        expect(keepOk.statusCode, 200, reason: keepOk.body);
        expect(await h.env.version(), 2);
        expect(await h.env.stage(stage.stageId), isNotNull);
      },
    );

    test(
      'COVER_STAGE_IN_USE when another job already claimed the stage',
      () async {
        final h = await createTagWriteHttpHarness();
        final stage = h.decodeStage(await h.stageJpeg());
        final extra = await h.env.addTrack();
        await seedRawJob(
          h.env,
          state: 'preparing',
          trackId: extra.id,
          fields: const <String, String?>{'title': 'Claimer'},
          coverAction: TagCoverAction.set,
          coverStageId: stage.stageId,
        );
        final result = await h.patch(
          <String, Object?>{
            'fields': <String, Object?>{'title': 'Blocked'},
            'cover': <String, Object?>{'mode': 'set', 'stageId': stage.stageId},
          },
          ifMatch: '"1"',
          idempotencyKey: 'req-inuse-0001',
        );
        expectErrorEnvelope(
          result,
          status: 409,
          code: ApiErrorCodes.coverStageInUse,
        );
        expect(await h.env.version(), 1);
        expect(h.env.platform.writeTempCalls, 0);
      },
    );

    test('invalid fields and covers map to 422 without side effects', () async {
      final h = await createTagWriteHttpHarness();
      final invalidFields = <Map<String, Object?>>[
        <String, Object?>{'title': ''},
        <String, Object?>{'title': '   '},
        <String, Object?>{'title': 'SECRET-${'a' * 520}'},
        <String, Object?>{'genre': 'g' * 256},
        <String, Object?>{'year': '99'},
        <String, Object?>{'year': '02020'},
        <String, Object?>{'year': '10000'},
        <String, Object?>{'trackNumber': '0'},
        <String, Object?>{'trackNumber': '10000'},
        <String, Object?>{'title': 2020},
        <String, Object?>{'title': 'SECRET-BAD\u0001VALUE'},
        <String, Object?>{'lyrics': 'la la'},
      ];
      for (var i = 0; i < invalidFields.length; i++) {
        final result = await h.patch(
          <String, Object?>{'fields': invalidFields[i]},
          ifMatch: '"1"',
          idempotencyKey: 'req-val-f-${i.toString().padLeft(4, '0')}',
        );
        expectErrorEnvelope(
          result,
          status: 422,
          code: ApiErrorCodes.invalidFields,
        );
        expect(result.body, isNot(contains('SECRET')));
        expect(result.body, isNot(contains(h.env.fixture.tempDir.path)));
      }
      // Nothing to change at all.
      final empty = await h.patch(
        <String, Object?>{'fields': <String, Object?>{}},
        ifMatch: '"1"',
        idempotencyKey: 'req-val-empty-0001',
      );
      expectErrorEnvelope(
        empty,
        status: 422,
        code: ApiErrorCodes.invalidFields,
      );
      final badCovers = <Object?>[
        <String, Object?>{'mode': 'bogus'},
        <String, Object?>{'mode': 'set'},
        <String, Object?>{'mode': 'set', 'stageId': ''},
        <String, Object?>{'mode': 'set', 'stageId': 'not-a-uuid'},
        <String, Object?>{
          'mode': 'keep',
          'stageId': '8f0c1a2b-3c4d-4e5f-8a6b-7c8d9e0f1a2b',
        },
        'x',
      ];
      for (var i = 0; i < badCovers.length; i++) {
        final result = await h.patch(
          <String, Object?>{
            'fields': <String, Object?>{'title': 'Valid Title'},
            'cover': badCovers[i],
          },
          ifMatch: '"1"',
          idempotencyKey: 'req-val-c-${i.toString().padLeft(4, '0')}',
        );
        expectErrorEnvelope(
          result,
          status: 422,
          code: ApiErrorCodes.coverInvalid,
        );
      }
      final badShapes = <Object?>[
        <String, Object?>{'fields': <Object?>[]},
        <String, Object?>{'fields': 'x'},
        <String, Object?>{'fields': null},
      ];
      for (var i = 0; i < badShapes.length; i++) {
        final result = await h.patch(
          badShapes[i],
          ifMatch: '"1"',
          idempotencyKey: 'req-val-s-${i.toString().padLeft(4, '0')}',
        );
        expectErrorEnvelope(
          result,
          status: 422,
          code: ApiErrorCodes.invalidFields,
        );
      }
      // Validation codes raised by the platform writer keep their code at 422.
      final platform = h.env.platform;
      final platformCodes = <String>[
        ApiErrorCodes.coverTooLarge,
        ApiErrorCodes.unsupportedCover,
        ApiErrorCodes.coverInvalid,
        ApiErrorCodes.invalidFields,
      ];
      for (var i = 0; i < platformCodes.length; i++) {
        platform.writeTempErrorCode = platformCodes[i];
        final result = await h.patch(
          <String, Object?>{
            'fields': <String, Object?>{'title': 'Platform $i'},
          },
          ifMatch: '"1"',
          idempotencyKey: 'req-val-p-${i.toString().padLeft(4, '0')}',
        );
        expectErrorEnvelope(result, status: 422, code: platformCodes[i]);
      }
      platform.writeTempErrorCode = null;
      expect(await h.env.version(), 1);
      expect((await h.env.track()).title, 'Old Title');
      expect(h.env.platform.writeTempCalls, platformCodes.length);
    });

    test(
      'missing/malformed headers and JSON bodies are 400; oversized JSON is 413',
      () async {
        final h = await createTagWriteHttpHarness();
        final body = <String, Object?>{
          'fields': <String, Object?>{'title': 'Valid'},
        };
        final missingIfMatch = await h.patch(
          body,
          idempotencyKey: 'req-hdr-0001',
        );
        expectErrorEnvelope(
          missingIfMatch,
          status: 400,
          code: ApiErrorCodes.invalidRequest,
        );
        final badIfMatch = <String>[
          '*',
          'W/"1"',
          '"0"',
          '0',
          'abc',
          '"1", "2"',
          '01',
          '""',
          '"1',
          '-1',
          '+1',
          '1.0',
        ];
        for (var i = 0; i < badIfMatch.length; i++) {
          final result = await h.patch(
            body,
            ifMatch: badIfMatch[i],
            idempotencyKey: 'req-hdr-i-${i.toString().padLeft(4, '0')}',
          );
          expectErrorEnvelope(
            result,
            status: 400,
            code: ApiErrorCodes.invalidRequest,
          );
        }
        final missingKey = await h.patch(body, ifMatch: '"1"');
        expectErrorEnvelope(
          missingKey,
          status: 400,
          code: ApiErrorCodes.invalidRequest,
        );
        final badKeys = <String>['short', 'a' * 65, 'bad key!', 'bad/key'];
        for (var i = 0; i < badKeys.length; i++) {
          final result = await h.patch(
            body,
            ifMatch: '"1"',
            idempotencyKey: badKeys[i],
          );
          expectErrorEnvelope(
            result,
            status: 400,
            code: ApiErrorCodes.invalidRequest,
          );
        }
        final badBodies = <String?>[
          null,
          '',
          '{',
          'not json',
          '[]',
          '"text"',
          'null',
          '5',
        ];
        for (var i = 0; i < badBodies.length; i++) {
          final result = await h.patch(
            badBodies[i],
            ifMatch: '"1"',
            idempotencyKey: 'req-hdr-b-${i.toString().padLeft(4, '0')}',
          );
          expectErrorEnvelope(
            result,
            status: 400,
            code: ApiErrorCodes.invalidRequest,
          );
        }
        expect(await h.env.version(), 1);
        expect(await h.env.jobs(), isEmpty);

        String bodyOfSize(int size) {
          const fields = <String, String?>{'title': 'Pad'};
          final base = jsonEncode(<String, Object?>{'fields': fields, 'p': ''});
          final pad = size - utf8.encode(base).length;
          expect(pad, greaterThan(0));
          return jsonEncode(<String, Object?>{
            'fields': fields,
            'p': 'x' * pad,
          });
        }

        final exact = bodyOfSize(TagEditLimits.maxPatchBodyBytes);
        expect(utf8.encode(exact).length, TagEditLimits.maxPatchBodyBytes);
        final ok = await h.patch(
          exact,
          ifMatch: '"1"',
          idempotencyKey: 'req-hdr-exact-0001',
        );
        expect(ok.statusCode, 200, reason: ok.body);
        expect(ok.header('etag'), '"2"');
        expect(h.decodeSnapshot(ok).fields['title'], 'Pad');
        final over = bodyOfSize(TagEditLimits.maxPatchBodyBytes + 1);
        final rejected = await h.patch(
          over,
          ifMatch: '"2"',
          idempotencyKey: 'req-hdr-over-0001',
        );
        expectErrorEnvelope(
          rejected,
          status: 413,
          code: ApiErrorCodes.payloadTooLarge,
        );
        expect(await h.env.version(), 2);
        expect((await h.env.track()).title, 'Pad');
        expect(await h.env.jobs(), hasLength(1));
        expect(rejected.body, isNot(contains(h.env.fixture.tempDir.path)));
        expect(rejected.body, isNot(contains('xxxx')));
      },
    );

    test(
      'insufficient free space maps to 507 DISK_FULL and can be retried',
      () async {
        final h = await createTagWriteHttpHarness();
        final before = await h.env.targetFile.readAsBytes();
        h.env.platform.freeBytesValue = 0;
        final requestBody = <String, Object?>{
          'fields': <String, Object?>{'title': 'No Space'},
        };
        final noSpace = await h.patch(
          requestBody,
          ifMatch: '"1"',
          idempotencyKey: 'req-space-0001',
        );
        expectErrorEnvelope(noSpace, status: 507, code: ApiErrorCodes.diskFull);
        expect(noSpace.body, isNot(contains('No Space')));
        expect(noSpace.body, isNot(contains(h.env.fixture.tempDir.path)));
        expect(await h.env.version(), 1);
        expect(await h.env.jobs(), isEmpty);
        expect(h.env.platform.writeTempCalls, 0);
        expect(await h.env.targetFile.readAsBytes(), before);
        // One byte short of file size + 64 MiB still fails.
        h.env.platform.freeBytesValue =
            before.length + tagMinFreeSpaceMarginBytes - 1;
        final stillNoSpace = await h.patch(
          requestBody,
          ifMatch: '"1"',
          idempotencyKey: 'req-space-0001',
        );
        expectErrorEnvelope(
          stillNoSpace,
          status: 507,
          code: ApiErrorCodes.diskFull,
        );
        // Freeing space lets the same Idempotency-Key succeed (no job was created).
        h.env.platform.freeBytesValue =
            before.length + tagMinFreeSpaceMarginBytes;
        final retried = await h.patch(
          requestBody,
          ifMatch: '"1"',
          idempotencyKey: 'req-space-0001',
        );
        expect(retried.statusCode, 200, reason: retried.body);
        expect(h.decodeSnapshot(retried).fields['title'], 'No Space');
        expect(await h.env.version(), 2);
        expect(await h.env.jobs(), hasLength(1));
      },
    );

    test(
      'platform IO failures map to 500 stable codes; unknown codes collapse',
      () async {
        final h = await createTagWriteHttpHarness();
        final before = await h.env.targetFile.readAsBytes();
        h.env.platform.writeTempErrorCode = 'ACCESS_DENIED';
        final requestBody = <String, Object?>{
          'fields': <String, Object?>{'title': 'SECRET-IO-TITLE'},
        };
        final io = await h.patch(
          requestBody,
          ifMatch: '"1"',
          idempotencyKey: 'req-io-0001',
        );
        expectErrorEnvelope(io, status: 500, code: ApiErrorCodes.accessDenied);
        expect(io.error.message, 'Tag write failed.');
        expect(io.body, isNot(contains('SECRET-IO-TITLE')));
        expect(io.body, isNot(contains(h.env.fixture.tempDir.path)));
        expect(io.body, isNot(contains(h.env.targetFile.path)));
        expect(await h.env.version(), 1);
        expect(await h.env.targetFile.readAsBytes(), before);
        final jobs = await h.env.jobs();
        expect(jobs, hasLength(1));
        expect(jobs.single.state, 'failed');
        expect(h.env.platform.writeTempCalls, 1);
        // Replaying the failed request returns the stored failure; no retry.
        final replay = await h.patch(
          requestBody,
          ifMatch: '"1"',
          idempotencyKey: 'req-io-0001',
        );
        expectErrorEnvelope(
          replay,
          status: 500,
          code: ApiErrorCodes.accessDenied,
        );
        expect(h.env.platform.writeTempCalls, 1);
        expect(await h.env.jobs(), hasLength(1));
        // An unknown platform code is not exposed: 500 INTERNAL_ERROR.
        h.env.platform.writeTempErrorCode = 'WEIRD_NATIVE_CODE_42';
        final unknown = await h.patch(
          <String, Object?>{
            'fields': <String, Object?>{'title': 'Other'},
          },
          ifMatch: '"1"',
          idempotencyKey: 'req-io-0002',
        );
        expectErrorEnvelope(
          unknown,
          status: 500,
          code: ApiErrorCodes.internalError,
        );
        expect(unknown.body, isNot(contains('WEIRD_NATIVE_CODE_42')));
        expect(await h.env.version(), 1);
      },
    );

    test('cover stage IO failure maps to 500 FS_ERROR', () async {
      final h = await createTagWriteHttpHarness();
      expect(h.env.stageDir.listSync(), isEmpty);
      h.env.stageDir.deleteSync();
      File(h.env.stageDir.path).writeAsBytesSync(<int>[1, 2, 3]);
      final result = await h.stageJpeg();
      expectErrorEnvelope(result, status: 500, code: ApiErrorCodes.fsError);
      expect(result.error.message, 'Tag write failed.');
      expect(result.body, isNot(contains(h.env.fixture.tempDir.path)));
      expect(result.body, isNot(contains(h.env.targetFile.path)));
      expect(await h.env.stages(), isEmpty);
    });
  });

  group('POST /api/covers/stage', () {
    test(
      'stages JPEG/PNG/WebP as normalized JPEG with 201 payload fields',
      () async {
        final h = await createTagWriteHttpHarness();
        final inputs = <(String, List<int>)>[
          ('image/jpeg', makeTestJpeg(width: 18, height: 12, seed: 4)),
          ('image/png', makeTestPng(width: 18, height: 12, seed: 5)),
          ('image/webp', makeTestWebp(width: 18, height: 12, seed: 6)),
          (
            'IMAGE/PNG; charset=binary',
            makeTestPng(width: 18, height: 12, seed: 7),
          ),
        ];
        for (var i = 0; i < inputs.length; i++) {
          final (mime, bytes) = inputs[i];
          final result = await h.stage(bytes, contentType: mime);
          expect(result.statusCode, 201, reason: result.body);
          expect(result.header('content-type'), contains('application/json'));
          expect(result.header('etag'), isNull);
          final json = result.json! as Map<String, Object?>;
          expect(json.keys.toSet(), <String>{
            'stageId',
            'sha256',
            'mime',
            'sizeBytes',
            'expiresAt',
          });
          final info = h.decodeStage(result);
          expect(info.stageId, matches(UploadLimits.taskIdPattern));
          expect(info.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
          expect(info.mime, 'image/jpeg');
          expect(info.sizeBytes, greaterThan(0));
          expect(
            info.sizeBytes,
            lessThanOrEqualTo(TagEditLimits.maxCoverOutputBytes),
          );
          expect(info.expiresAt, h.env.clock.now.add(tagCoverStageTtl));
          expect(json['expiresAt'], '2026-01-01T14:00:00Z');
          expect(info.sha256, isNot(testSha256Bytes(bytes)));
          final row = await h.env.stage(info.stageId);
          expect(row, isNotNull);
          expect(row!.sha256, info.sha256);
          expect(row.mime, 'image/jpeg');
          expect(row.sizeBytes, info.sizeBytes);
          expect(row.relPath, '${info.stageId}.jpg');
          expect(row.claimedByJobId, isNull);
          expect(row.createdAt.toUtc(), h.env.clock.now);
          expect(row.expiresAt.toUtc(), info.expiresAt);
          final file = File(p.join(h.env.stageDir.path, '${info.stageId}.jpg'));
          final stored = await file.readAsBytes();
          expect(stored.length, info.sizeBytes);
          expect(testSha256Bytes(stored), info.sha256);
          expect(result.body, isNot(contains(h.env.fixture.tempDir.path)));
          expect(result.body, isNot(contains(h.env.targetFile.path)));
        }
        expect(await h.env.stages(), hasLength(inputs.length));
        expect(await h.env.version(), 1);
        expect(await h.env.jobs(), isEmpty);
        expect(await h.env.track(), isNotNull);
      },
    );

    test(
      'rejects unsupported or missing Content-Type with 415 and oversized bodies with 413',
      () async {
        final h = await createTagWriteHttpHarness();
        final small = makeTestJpeg(width: 8, height: 8, seed: 1);
        for (final mime in <String?>[
          'text/plain',
          'image/gif',
          'application/octet-stream',
          'image/jpeg2',
          'image/jpeg-png',
        ]) {
          final result = await h.stage(small, contentType: mime);
          expectErrorEnvelope(
            result,
            status: 415,
            code: ApiErrorCodes.unsupportedCover,
          );
        }
        final missing = await h.stage(small, contentType: null);
        expectErrorEnvelope(
          missing,
          status: 415,
          code: ApiErrorCodes.unsupportedCover,
        );
        expect(await h.env.stages(), isEmpty);
        expect(h.env.stageDir.listSync(), isEmpty);

        // Raw body > 10 MiB is rejected while reading, without buffering it.
        final tooLarge = await h.stage(
          Uint8List(TagEditLimits.maxCoverUploadBytes + 1),
          contentType: 'image/jpeg',
        );
        expectErrorEnvelope(
          tooLarge,
          status: 413,
          code: ApiErrorCodes.coverTooLarge,
        );
        expect(tooLarge.body, isNot(contains(h.env.fixture.tempDir.path)));
        expect(await h.env.stages(), isEmpty);
        expect(h.env.stageDir.listSync(), isEmpty);

        // Exactly 10 MiB passes the size gate and then fails decoding.
        final boundary = await h.stage(
          Uint8List(TagEditLimits.maxCoverUploadBytes),
          contentType: 'image/jpeg',
        );
        expectErrorEnvelope(
          boundary,
          status: 422,
          code: ApiErrorCodes.coverInvalid,
        );
        expect(await h.env.stages(), isEmpty);

        // The connection is still usable after the oversized body was drained.
        final ok = await h.stageJpeg();
        expect(ok.statusCode, 201, reason: ok.body);
        expect(await h.env.stages(), hasLength(1));
        expect(await h.env.version(), 1);
        expect(await h.env.jobs(), isEmpty);
      },
    );

    test(
      'rejects corrupt/empty cover bytes with 422 and normalized > 5 MiB with 413',
      () async {
        final h = await createTagWriteHttpHarness();
        for (final bytes in <List<int>>[
          <int>[1, 2, 3, 4],
          utf8.encode('not an image'),
        ]) {
          final result = await h.stage(bytes);
          expectErrorEnvelope(
            result,
            status: 422,
            code: ApiErrorCodes.coverInvalid,
          );
        }
        final empty = await h.stage(<int>[], contentType: 'image/png');
        expectErrorEnvelope(
          empty,
          status: 422,
          code: ApiErrorCodes.coverInvalid,
        );
        expect(await h.env.stages(), isEmpty);
        expect(h.env.stageDir.listSync(), isEmpty);

        final noisy = makeNoisyJpeg();
        expect(
          noisy.length,
          lessThanOrEqualTo(TagEditLimits.maxCoverUploadBytes),
        );
        final tooBig = await h.stage(noisy, contentType: 'image/jpeg');
        expectErrorEnvelope(
          tooBig,
          status: 413,
          code: ApiErrorCodes.coverTooLarge,
        );
        expect(await h.env.stages(), isEmpty);
        expect(h.env.stageDir.listSync(), isEmpty);
      },
    );

    test('stage TTL boundary: 1h59m is accepted, exactly 2h is 410', () async {
      final h = await createTagWriteHttpHarness();
      final first = h.decodeStage(await h.stageJpeg(seed: 21));
      h.env.clock.advance(const Duration(hours: 1, minutes: 59));
      final patchBefore = await h.patch(
        <String, Object?>{
          'cover': <String, Object?>{'mode': 'set', 'stageId': first.stageId},
        },
        ifMatch: '"1"',
        idempotencyKey: 'req-ttl-0001',
      );
      expect(patchBefore.statusCode, 200, reason: patchBefore.body);
      expect(patchBefore.header('etag'), '"2"');
      expect(h.decodeSnapshot(patchBefore).coverSha256, first.sha256);
      expect(await h.env.version(), 2);

      final second = h.decodeStage(await h.stageJpeg(seed: 22));
      expect(second.expiresAt, h.env.clock.now.add(tagCoverStageTtl));
      h.env.clock.advance(tagCoverStageTtl);
      final expired = await h.patch(
        <String, Object?>{
          'fields': <String, Object?>{},
          'cover': <String, Object?>{'mode': 'set', 'stageId': second.stageId},
        },
        ifMatch: '"2"',
        idempotencyKey: 'req-ttl-0002',
      );
      expectErrorEnvelope(
        expired,
        status: 410,
        code: ApiErrorCodes.coverStageExpired,
      );
      expect(expired.body, isNot(contains(h.env.fixture.tempDir.path)));
      expect(await h.env.version(), 2);
      expect((await h.env.track()).coverSha256, first.sha256);
      expect(await h.env.stage(second.stageId), isNotNull);
      // Unknown but well-formed stage ids are also 410.
      final missing = await h.patch(
        <String, Object?>{
          'fields': <String, Object?>{},
          'cover': <String, Object?>{
            'mode': 'set',
            'stageId': '11111111-1111-4111-8111-111111111111',
          },
        },
        ifMatch: '"2"',
        idempotencyKey: 'req-ttl-0003',
      );
      expectErrorEnvelope(
        missing,
        status: 410,
        code: ApiErrorCodes.coverStageExpired,
      );
      expect(await h.env.version(), 2);
    });

    test(
      'server start recovers tag jobs and cleans expired stages first',
      () async {
        late String stageId;
        late String jobId;
        final h = await createTagWriteHttpHarness(
          beforeStart: (env) async {
            final stage = await env.makeStage();
            stageId = stage.stageId;
            final seeded = await seedTagJob(env, state: 'preparing');
            jobId = seeded.jobId;
            env.clock.advance(const Duration(hours: 3));
          },
        );
        expect(await h.env.stage(stageId), isNull);
        expect(
          File(p.join(h.env.stageDir.path, '$stageId.jpg')).existsSync(),
          isFalse,
        );
        final job = await h.env.job(jobId);
        expect(job, isNotNull);
        expect(job!.state, 'failed');
        expect(job.errorCode, TagWriteErrorCodes.writeInterrupted);
        expect(await h.env.version(), 1);
        final get = await h.getEdit();
        expect(get.statusCode, 200, reason: get.body);
        expect(get.header('etag'), '"1"');
      },
    );
  });

  group('HTTP methods, logs and response hygiene', () {
    test('wrong methods return 405 with Allow and unknown paths 404', () async {
      final h = await createTagWriteHttpHarness();
      final editPath = ApiPaths.trackEdit(h.trackId);
      final postEdit = await h.fetch(
        'POST',
        h.uri(editPath),
        headers: h.bearer(),
        body: '{}',
      );
      expectErrorEnvelope(
        postEdit,
        status: 405,
        code: ApiErrorCodes.methodNotAllowed,
      );
      expect(postEdit.header('allow'), 'GET, PATCH');
      final putEdit = await h.fetch(
        'PUT',
        h.uri(editPath),
        headers: h.bearer(),
        body: '{}',
      );
      expectErrorEnvelope(
        putEdit,
        status: 405,
        code: ApiErrorCodes.methodNotAllowed,
      );
      expect(putEdit.header('allow'), 'GET, PATCH');
      final deleteEdit = await h.fetch(
        'DELETE',
        h.uri(editPath),
        headers: h.bearer(),
      );
      expectErrorEnvelope(
        deleteEdit,
        status: 405,
        code: ApiErrorCodes.methodNotAllowed,
      );
      // 405 is decided before the auth wrapper, like the upload routes.
      final unauthPost = await h.fetch('POST', h.uri(editPath), body: '{}');
      expectErrorEnvelope(
        unauthPost,
        status: 405,
        code: ApiErrorCodes.methodNotAllowed,
      );
      final getStage = await h.fetch(
        'GET',
        h.uri(ApiPaths.coverStage),
        headers: h.bearer(),
      );
      expectErrorEnvelope(
        getStage,
        status: 405,
        code: ApiErrorCodes.methodNotAllowed,
      );
      expect(getStage.header('allow'), 'POST');
      final putStage = await h.fetch(
        'PUT',
        h.uri(ApiPaths.coverStage),
        headers: h.bearer(),
        rawBody: <int>[1],
      );
      expectErrorEnvelope(
        putStage,
        status: 405,
        code: ApiErrorCodes.methodNotAllowed,
      );
      expect(putStage.header('allow'), 'POST');
      for (final path in <String>[
        '/api/tracks/${h.trackId}/edit/extra',
        '/api/covers/stage/extra',
        '/api/tracks//edit',
        '/api/no-such-route',
      ]) {
        final result = await h.fetch('GET', h.uri(path), headers: h.bearer());
        expectErrorEnvelope(result, status: 404, code: ApiErrorCodes.notFound);
      }
      for (final line in h.logs.skip(1)) {
        final parts = line.split(' ');
        expect(parts, hasLength(4), reason: line);
        expect(parts[2], isNotNull);
        expect(parts[3], matches(RegExp(r'^[0-9]+ms$')), reason: line);
        if (parts[2] == '405') {
          expect(
            parts[1],
            anyOf('/api/tracks/<trackId>/edit', '/api/covers/stage'),
            reason: line,
          );
        }
        if (parts[2] == '404') {
          expect(parts[1], '<unmatched>', reason: line);
        }
      }
      expect(postEdit.body, isNot(contains(h.trackId)));
      expect(getStage.body, isNot(contains('stage')));
    });

    test(
      'logs and error bodies contain no ids, tokens, paths or raw values',
      () async {
        final h = await createTagWriteHttpHarness();
        const secretTitle = 'SECRET-TITLE-42';
        const secretInvalid = 'SECRET-INVALID-99';
        const key = 'req-log-secret-0001';
        final results = <HttpResult>[];
        results.add(await h.getEdit());
        results.add(
          await h.patch(
            <String, Object?>{
              'fields': <String, Object?>{'title': secretTitle},
            },
            ifMatch: '"1"',
            idempotencyKey: key,
          ),
        );
        results.add(
          await h.patch(
            <String, Object?>{
              'fields': <String, Object?>{'title': 'Draft'},
            },
            ifMatch: '"1"',
            idempotencyKey: 'req-log-stale-0001',
          ),
        );
        results.add(
          await h.patch(
            <String, Object?>{
              'fields': <String, Object?>{'title': secretInvalid, 'year': '99'},
            },
            ifMatch: '"2"',
            idempotencyKey: 'req-log-invalid-0001',
          ),
        );
        results.add(
          await h.patch(
            <String, Object?>{
              'fields': <String, Object?>{'title': 'X'},
            },
            ifMatch: '"2"',
            idempotencyKey: key,
          ),
        );
        final stage = h.decodeStage(await h.stageJpeg(seed: 31));
        results.add(
          await h.stage(<int>[1, 2, 3], contentType: 'application/gif'),
        );
        results.add(
          await h.patch(
            <String, Object?>{
              'fields': <String, Object?>{},
              'cover': <String, Object?>{
                'mode': 'set',
                'stageId': '22222222-2222-4222-8222-222222222222',
              },
            },
            ifMatch: '"2"',
            idempotencyKey: 'req-log-410-0001',
          ),
        );
        expect(results.map((r) => r.statusCode).toList(), <int>[
          200,
          200,
          412,
          422,
          409,
          415,
          410,
        ]);

        final requestLogs = h.logs.skip(1).toList();
        // Pair + one valid stage call (not in results) + the 7 results.
        expect(requestLogs, hasLength(results.length + 2));
        for (final line in requestLogs) {
          final parts = line.split(' ');
          expect(parts, hasLength(4), reason: line);
          expect(parts[0], anyOf('GET', 'PATCH', 'POST'), reason: line);
          expect(_allowedLogTemplates, contains(parts[1]), reason: line);
          expect(int.tryParse(parts[2]), isNotNull, reason: line);
          expect(parts[3], matches(RegExp(r'^[0-9]+ms$')), reason: line);
        }
        final everything = h.logs.join('\n');
        for (final forbidden in <String>[
          h.token,
          h.trackId,
          stage.stageId,
          stage.sha256,
          key,
          secretTitle,
          secretInvalid,
          'Draft',
          h.env.fixture.tempDir.path,
          h.env.targetFile.path,
          'album/song.mp3',
          'song.mp3',
          'Bearer',
          'authorization',
          'if-match',
          'idempotency',
          'SECRET',
          'req-log-',
        ]) {
          expect(everything, isNot(contains(forbidden)), reason: forbidden);
        }
        // Error envelopes are fixed safe messages, without paths or raw values.
        // (Index 2 is the 412 with its contract-mandated `current` snapshot.)
        for (final index in <int>[3, 4, 6]) {
          final body = results[index].body;
          expect(body, isNot(contains(secretTitle)));
          expect(body, isNot(contains(secretInvalid)));
          expect(body, isNot(contains(h.env.fixture.tempDir.path)));
          expect(body, isNot(contains(h.env.targetFile.path)));
          expect(body, isNot(contains('album/song.mp3')));
          expect(body, isNot(contains('package:pc_core')));
          expect(body, isNot(contains('#0 ')));
        }
        // The 412 body embeds the current editable values (by contract) but no
        // path; the same holds for snapshot responses.
        expect(results[2].body, contains(secretTitle));
        expect(results[2].body, isNot(contains(h.env.targetFile.path)));
        expect(results[0].body, isNot(contains(h.env.targetFile.path)));
        expect(results[0].body, isNot(contains('album/song.mp3')));
        // 410/415 messages are fixed safe strings.
        expect(
          results[5].error.message,
          'Cover must be image/jpeg, image/png or image/webp.',
        );
        expect(
          results[6].error.message,
          'The cover stage is missing or expired; upload the cover again.',
        );
      },
    );
  });
}
