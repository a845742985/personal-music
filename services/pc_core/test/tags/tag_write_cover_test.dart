import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:test/test.dart';

import 'tag_write_test_utils.dart';

void main() {
  group('stageCover normalization', () {
    test(
      'accepts JPEG, PNG and WebP; stores normalized JPEG with TTL metadata',
      () async {
        final inputs = <String, Uint8List>{
          'image/jpeg': makeTestJpeg(width: 18, height: 12, seed: 4),
          'image/png': makeTestPng(width: 18, height: 12, seed: 5),
          'image/webp': makeTestWebp(width: 18, height: 12, seed: 6),
        };
        for (final entry in inputs.entries) {
          final env = await TagWriteTestEnv.create();
          final info = await env.service.stageCover(entry.value, entry.key);
          expect(info.mime, 'image/jpeg', reason: entry.key);
          expect(info.stageId, matches(testUuidRegex), reason: entry.key);
          expect(info.sizeBytes, greaterThan(0));
          expect(info.expiresAt, env.clock.now.add(tagCoverStageTtl));
          final file = File(p.join(env.stageDir.path, '${info.stageId}.jpg'));
          final bytes = await file.readAsBytes();
          expect(bytes.length, info.sizeBytes);
          expect(testSha256Bytes(bytes), info.sha256);
          // Output is a decodable JPEG.
          final decoded = img.decodeJpg(bytes);
          expect(decoded, isNotNull, reason: entry.key);
          expect(info.sha256, isNot(testSha256Bytes(entry.value)));
          final row = await env.stage(info.stageId);
          expect(row, isNotNull);
          expect(row!.sha256, info.sha256);
          expect(row.mime, 'image/jpeg');
          expect(row.sizeBytes, info.sizeBytes);
          expect(row.relPath, '${info.stageId}.jpg');
          expect(row.claimedByJobId, isNull);
          expect(row.createdAt.toUtc(), env.clock.now);
          expect(row.expiresAt.toUtc(), info.expiresAt.toUtc());
        }
      },
    );

    test('content type with parameters is normalized', () async {
      final env = await TagWriteTestEnv.create();
      final info = await env.service.stageCover(
        makeTestPng(width: 4, height: 4),
        'IMAGE/PNG; charset=binary',
      );
      expect(info.mime, 'image/jpeg');
      expect(await env.stages(), hasLength(1));
    });

    test('bakes orientation and strips EXIF metadata', () async {
      final env = await TagWriteTestEnv.create();
      final source = img.Image(width: 20, height: 10);
      for (var y = 0; y < source.height; y++) {
        for (var x = 0; x < source.width; x++) {
          source.setPixelRgb(x, y, (x * 11) & 0xFF, (y * 17) & 0xFF, 80);
        }
      }
      source.exif.imageIfd.orientation = 6;
      source.exif.imageIfd[0x010f] = img.IfdValueAscii('TagTestMake');
      final input = img.encodeJpg(source, quality: 92);
      final inputDecoded = img.decodeJpg(input);
      expect(inputDecoded!.width, 10);
      expect(inputDecoded.height, 20);
      final info = await env.service.stageCover(input, 'image/jpeg');
      final outputBytes = await File(
        p.join(env.stageDir.path, '${info.stageId}.jpg'),
      ).readAsBytes();
      final output = img.decodeJpg(outputBytes);
      expect(output, isNotNull);
      expect(output!.width, 10);
      expect(output.height, 20);
      expect(output.exif.imageIfd.hasOrientation, isFalse);
      final outExif = img.decodeJpgExif(outputBytes);
      expect(outExif?.imageIfd[0x010f], isNull);
    });

    test('downscales longest edge to 4096 without upscaling', () async {
      final env = await TagWriteTestEnv.create();
      final source = makeTestPng(width: 5000, height: 12, seed: 2);
      final info = await env.service.stageCover(source, 'image/png');
      final outputBytes = await File(
        p.join(env.stageDir.path, '${info.stageId}.jpg'),
      ).readAsBytes();
      final output = img.decodeJpg(outputBytes)!;
      expect(output.width, 4096);
      expect(output.height, lessThanOrEqualTo(12));
      final small = makeTestPng(width: 30, height: 20, seed: 3);
      final smallInfo = await env.service.stageCover(small, 'image/png');
      final smallOut = img.decodeJpg(
        await File(
          p.join(env.stageDir.path, '${smallInfo.stageId}.jpg'),
        ).readAsBytes(),
      )!;
      expect(smallOut.width, 30);
      expect(smallOut.height, 20);
    });

    test(
      'rejects bad content type, empty bytes, raw >10 MiB and undecodable bytes without writing',
      () async {
        final env = await TagWriteTestEnv.create();
        Future<void> expectValidation(
          Future<CoverStageInfo> Function() action,
          String code,
        ) async {
          await expectLater(
            action(),
            throwsA(
              isA<TagWriteValidationException>().having(
                (e) => e.code,
                'code',
                code,
              ),
            ),
          );
        }

        await expectValidation(
          () => env.service.stageCover(makeTestJpeg(), 'text/plain'),
          TagWriteErrorCodes.unsupportedCover,
        );
        await expectValidation(
          () => env.service.stageCover(Uint8List(0), 'image/jpeg'),
          TagWriteErrorCodes.coverInvalid,
        );
        await expectValidation(
          () => env.service.stageCover(
            Uint8List(tagMaxCoverUploadBytes + 1),
            'image/jpeg',
          ),
          TagWriteErrorCodes.coverTooLarge,
        );
        await expectValidation(
          () => env.service.stageCover(
            Uint8List.fromList(<int>[1, 2, 3, 4, 5, 6, 7, 8]),
            'image/jpeg',
          ),
          TagWriteErrorCodes.coverInvalid,
        );
        expect(await env.stages(), isEmpty);
        expect(await env.stageDir.list().toList(), isEmpty);
      },
    );

    test('rejects normalized output over 5 MiB without writing', () async {
      final env = await TagWriteTestEnv.create();
      final input = makeNoisyJpeg();
      expect(input.length, lessThanOrEqualTo(tagMaxCoverUploadBytes));
      await expectLater(
        env.service.stageCover(input, 'image/jpeg'),
        throwsA(
          isA<TagWriteValidationException>().having(
            (e) => e.code,
            'code',
            TagWriteErrorCodes.coverTooLarge,
          ),
        ),
      );
      expect(await env.stages(), isEmpty);
      expect(await env.stageDir.list().toList(), isEmpty);
    });
  });

  group('stage expiry and claim rules', () {
    test('stage at 2h boundary is expired (410); 1h59m is accepted', () async {
      final env = await TagWriteTestEnv.create();
      final stage = await env.makeStage();
      env.clock.advance(const Duration(hours: 2));
      await expectLater(
        env.service.apply(
          env.request(
            baseVersion: await env.version(),
            coverAction: TagCoverAction.set,
            stageId: stage.stageId,
          ),
        ),
        throwsA(isA<CoverStageExpiredException>()),
      );
      expect(await env.jobs(), isEmpty);
      expect(await env.version(), 1);
      expect((await env.stage(stage.stageId))!.claimedByJobId, isNull);

      final env2 = await TagWriteTestEnv.create();
      final stage2 = await env2.makeStage();
      env2.clock.advance(const Duration(hours: 1, minutes: 59));
      final result = await env2.service.apply(
        env2.request(
          baseVersion: await env2.version(),
          coverAction: TagCoverAction.set,
          stageId: stage2.stageId,
        ),
      );
      expect(result.snapshot.metadataVersion, 2);
      expect(result.snapshot.coverSha256, stage2.sha256);
    });

    test(
      'apply with missing stage row, missing file or tampered file is rejected without a job',
      () async {
        final env = await TagWriteTestEnv.create();
        // Missing row.
        await expectLater(
          env.service.apply(
            env.request(
              baseVersion: await env.version(),
              coverAction: TagCoverAction.set,
              stageId: testUuidV4(),
            ),
          ),
          throwsA(isA<CoverStageExpiredException>()),
        );
        // Missing file for an existing row.
        final missingFileStage = await env.makeStage();
        await File(
          p.join(env.stageDir.path, '${missingFileStage.stageId}.jpg'),
        ).delete();
        await expectLater(
          env.service.apply(
            env.request(
              baseVersion: await env.version(),
              coverAction: TagCoverAction.set,
              stageId: missingFileStage.stageId,
            ),
          ),
          throwsA(isA<CoverStageExpiredException>()),
        );
        // Tampered file.
        final tampered = await env.makeStage();
        await File(
          p.join(env.stageDir.path, '${tampered.stageId}.jpg'),
        ).writeAsBytes(makeTestJpeg(seed: 99), flush: true);
        await expectLater(
          env.service.apply(
            env.request(
              baseVersion: await env.version(),
              coverAction: TagCoverAction.set,
              stageId: tampered.stageId,
            ),
          ),
          throwsA(
            isA<TagWriteValidationException>().having(
              (e) => e.code,
              'code',
              TagWriteErrorCodes.coverInvalid,
            ),
          ),
        );
        expect(await env.jobs(), isEmpty);
        expect(env.platform.writeTempCalls, 0);
        expect(await env.version(), 1);
      },
    );

    test('stage claimed by another active job -> COVER_STAGE_IN_USE', () async {
      final env = await TagWriteTestEnv.create();
      final stage = await env.makeStage();
      final extra = await env.addTrack();
      await seedRawJob(
        env,
        state: 'preparing',
        trackId: extra.id,
        fields: const <String, String?>{'title': 'Claimer'},
        coverAction: TagCoverAction.set,
        coverStageId: stage.stageId,
      );
      final before = await env.targetFile.readAsBytes();
      await expectLater(
        env.service.apply(
          env.request(
            baseVersion: await env.version(),
            coverAction: TagCoverAction.set,
            stageId: stage.stageId,
          ),
        ),
        throwsA(
          isA<TagWriteConflictException>().having(
            (e) => e.code,
            'code',
            TagWriteErrorCodes.coverStageInUse,
          ),
        ),
      );
      expect(env.platform.writeTempCalls, 0);
      expect(await env.targetFile.readAsBytes(), before);
      expect(await env.version(), 1);
    });
  });

  group('cleanupCoverStages', () {
    test(
      'cleans expired unclaimed, terminal-owned and orphan files; keeps live and unrelated files',
      () async {
        final env = await TagWriteTestEnv.create();
        final now = env.clock.now;
        // Expired unclaimed stage with file.
        final expired = await seedRawStage(
          env,
          expiresAt: now.subtract(const Duration(seconds: 1)),
        );
        final expiredFile = File(p.join(env.stageDir.path, expired.relPath));
        await expiredFile.writeAsBytes(makeTestJpeg(seed: 12), flush: true);
        // Live unclaimed stage.
        final live = await env.makeStage(bytes: makeTestJpeg(seed: 13));
        final liveFile = File(p.join(env.stageDir.path, '${live.stageId}.jpg'));
        // Claimed by a non-terminal job.
        final activeStage = await env.makeStage(bytes: makeTestJpeg(seed: 14));
        final activeTrack = await env.addTrack();
        await seedRawJob(
          env,
          state: 'preparing',
          trackId: activeTrack.id,
          coverAction: TagCoverAction.set,
          coverStageId: activeStage.stageId,
        );
        final activeStageFile = File(
          p.join(env.stageDir.path, '${activeStage.stageId}.jpg'),
        );
        // Claimed by a terminal (completed) job.
        final terminalStage = await env.makeStage(
          bytes: makeTestJpeg(seed: 15),
        );
        final terminalTrack = await env.addTrack();
        await seedRawJob(
          env,
          state: 'completed',
          trackId: terminalTrack.id,
          coverAction: TagCoverAction.set,
          coverStageId: terminalStage.stageId,
        );
        final terminalStageFile = File(
          p.join(env.stageDir.path, '${terminalStage.stageId}.jpg'),
        );
        // Orphans: plain UUID.jpg, stale tmp, fresh tmp, unrelated file.
        final orphanId = testUuidV4();
        final orphan = File(p.join(env.stageDir.path, '$orphanId.jpg'));
        await orphan.writeAsBytes(const <int>[1, 2, 3], flush: true);
        final staleTmpId = testUuidV4();
        final staleTmp = File(p.join(env.stageDir.path, '$staleTmpId.jpg.tmp'));
        await staleTmp.writeAsBytes(const <int>[1], flush: true);
        await staleTmp.setLastModified(now.subtract(const Duration(hours: 3)));
        final freshTmpId = testUuidV4();
        final freshTmp = File(p.join(env.stageDir.path, '$freshTmpId.jpg.tmp'));
        await freshTmp.writeAsBytes(const <int>[1], flush: true);
        await freshTmp.setLastModified(
          now.subtract(const Duration(minutes: 5)),
        );
        final unrelated = File(p.join(env.stageDir.path, 'notes.txt'));
        await unrelated.writeAsString('keep me');

        await env.service.cleanupCoverStages();

        expect(await env.stage(expired.id), isNull);
        expect(expiredFile.existsSync(), isFalse);
        expect(await env.stage(live.stageId), isNotNull);
        expect(liveFile.existsSync(), isTrue);
        expect(await env.stage(activeStage.stageId), isNotNull);
        expect(activeStageFile.existsSync(), isTrue);
        expect(await env.stage(terminalStage.stageId), isNull);
        expect(terminalStageFile.existsSync(), isFalse);
        expect(orphan.existsSync(), isFalse);
        expect(staleTmp.existsSync(), isFalse);
        expect(freshTmp.existsSync(), isTrue);
        expect(unrelated.existsSync(), isTrue);
      },
    );

    test(
      'malformed stage rows never cause deletion outside the stage directory',
      () async {
        final env = await TagWriteTestEnv.create();
        final id = testUuidV4();
        final decoy = File(p.join(env.fixture.tempDir.path, '$id.jpg'));
        await decoy.writeAsBytes(const <int>[9, 9, 9], flush: true);
        final row = await seedRawStage(env, id: id, relPath: '../$id.jpg');
        final mismatch = await seedRawStage(
          env,
          id: testUuidV4(),
          relPath: 'other.jpg',
        );
        await env.service.cleanupCoverStages();
        expect(decoy.existsSync(), isTrue);
        expect(await env.stage(row.id), isNotNull);
        expect(await env.stage(mismatch.id), isNotNull);
        expect((await env.stages()).length, 2);
      },
    );

    test('recover also cleans expired stages and orphan files', () async {
      final env = await TagWriteTestEnv.create();
      final expired = await seedRawStage(
        env,
        expiresAt: env.clock.now.subtract(const Duration(minutes: 1)),
      );
      final expiredFile = File(p.join(env.stageDir.path, expired.relPath));
      await expiredFile.writeAsBytes(const <int>[1, 2], flush: true);
      final orphan = File(p.join(env.stageDir.path, '${testUuidV4()}.jpg'));
      await orphan.writeAsBytes(const <int>[1], flush: true);
      await env.service.recover();
      expect(await env.stage(expired.id), isNull);
      expect(expiredFile.existsSync(), isFalse);
      expect(orphan.existsSync(), isFalse);
    });
  });
}

final RegExp testUuidRegex = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);
