// WB-C cross-layer fault-injection and recovery integration tests: a
// fault-injecting decorator over the real FrbTagWritePlatform, real temporary
// files, real file-backed LibraryStore and real TagWriteService. Seeds real
// checkpoint A (after ReplaceFileW, before DB commit) and checkpoint B (DB
// committed, before cleanup) states, reopens the store and runs recover.
// No real music library is touched; fixtures are copied read-only.
//
// Run from P:\\apps\\pc:
//   flutter test integration_test\\wb_c_fault_recovery_test.dart -d windows --no-pub

import 'dart:convert';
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

Future<void> _expectFileUnchanged(
  WbCEnv env,
  File file, {
  required String sha256,
  required Uint8List bytes,
}) async {
  expect(await env.platform.inner.sha256File(file.path), sha256);
  expect(await file.readAsBytes(), bytes);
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

  testWidgets(
    'WB-C fault writeTemp: before/after real write keeps original+DB, releases stage, cleans temp; failed replay not retried',
    (WidgetTester tester) async {
      final env = await WbCEnv.create(label: 'wt', formats: <String>['mp3']);
      addTearDown(env.dispose);
      final track = env.trackFor('mp3');
      final targetFile = File(_trackAbsPath(env, track));
      final originalBytes = await targetFile.readAsBytes();
      final originalSha = wbCSha256(originalBytes);
      final stage = await env.service.stageCover(
        await env.coverPng(),
        'image/png',
      );
      final stageFile = File(p.join(env.stageDir.path, '${stage.stageId}.jpg'));
      final cachedCover = File(
        p.join(env.coverDir.path, '${stage.sha256}.jpg'),
      );

      // (a) writeTemp throws before touching temp.
      env.platform.writeTempFailCode = TagWriteErrorCodes.accessDenied;
      final request1 = TagWriteRequest(
        requestId: 'wb-c-wt-0001',
        trackId: track.id,
        baseVersion: 1,
        fields: const <String, String?>{'title': '写前失败'},
        coverAction: TagCoverAction.set,
        coverStageId: stage.stageId,
      );
      await wbCExpectIo(
        () => env.service.apply(request1),
        code: TagWriteErrorCodes.accessDenied,
      );
      expect(env.platform.writeTempCalls, 1);
      expect(env.platform.replaceCalls, 0);
      await _expectFileUnchanged(
        env,
        targetFile,
        sha256: originalSha,
        bytes: originalBytes,
      );
      expect((await env.store.getTrackFileState(track.id))!.metadataVersion, 1);
      final jobsA = await env.jobs();
      expect(jobsA, hasLength(1));
      expect(jobsA.single.state, 'failed');
      expect(jobsA.single.errorCode, TagWriteErrorCodes.accessDenied);
      expect(jobsA.single.requestId, request1.requestId);
      expect(_leftoverWritebackFiles(env), isEmpty);
      final stageRowA = await env.stage(stage.stageId);
      expect(stageRowA, isNotNull);
      expect(stageRowA!.claimedByJobId, isNull);
      expect(stageFile.existsSync(), isTrue);
      expect(cachedCover.existsSync(), isFalse);
      expect(await env.stage(stage.stageId), isNotNull);

      // Failed request replay returns the stored failure and never redoes work.
      await wbCExpectIo(
        () => env.service.apply(request1),
        code: TagWriteErrorCodes.accessDenied,
      );
      expect(env.platform.writeTempCalls, 1);
      expect(await env.jobs(), hasLength(1));
      await _expectFileUnchanged(
        env,
        targetFile,
        sha256: originalSha,
        bytes: originalBytes,
      );

      // (b) writeTemp writes the real temp and then throws: the service must
      // delete that temp and still leave target/DB untouched.
      env.platform.writeTempFailCode = TagWriteErrorCodes.copyFailed;
      env.platform.writeTempFailAfterDelegate = true;
      final request2 = TagWriteRequest(
        requestId: 'wb-c-wt-0002',
        trackId: track.id,
        baseVersion: 1,
        fields: const <String, String?>{'title': '写后失败'},
        coverAction: TagCoverAction.set,
        coverStageId: stage.stageId,
      );
      await wbCExpectIo(
        () => env.service.apply(request2),
        code: TagWriteErrorCodes.copyFailed,
      );
      expect(env.platform.writeTempCalls, 2);
      expect(env.platform.replaceCalls, 0);
      await _expectFileUnchanged(
        env,
        targetFile,
        sha256: originalSha,
        bytes: originalBytes,
      );
      expect((await env.store.getTrackFileState(track.id))!.metadataVersion, 1);
      final jobsB = await env.jobs();
      expect(jobsB, hasLength(2));
      final jobB = jobsB.firstWhere(
        (TagWriteJobRow job) => job.requestId == request2.requestId,
      );
      expect(jobB.state, 'failed');
      expect(jobB.errorCode, TagWriteErrorCodes.copyFailed);
      expect(_leftoverWritebackFiles(env), isEmpty);
      final stageRowB = await env.stage(stage.stageId);
      expect(stageRowB, isNotNull);
      expect(stageRowB!.claimedByJobId, isNull);
      expect(stageFile.existsSync(), isTrue);
      expect(cachedCover.existsSync(), isFalse);

      // (c) Clear the fault; the released stage is still usable and a new
      // requestId succeeds (one version bump, cover written).
      env.platform.writeTempFailCode = null;
      env.platform.writeTempFailAfterDelegate = false;
      final applied = await env.service.apply(
        TagWriteRequest(
          requestId: 'wb-c-wt-0003',
          trackId: track.id,
          baseVersion: 1,
          fields: const <String, String?>{'title': '重试成功'},
          coverAction: TagCoverAction.set,
          coverStageId: stage.stageId,
        ),
      );
      expect(applied.replayed, isFalse);
      expect(applied.snapshot.metadataVersion, 2);
      expect(applied.snapshot.fields['title'], '重试成功');
      expect(applied.snapshot.coverSha256, stage.sha256);
      expect(await env.stage(stage.stageId), isNull);
      expect(stageFile.existsSync(), isFalse);
      expect(cachedCover.existsSync(), isTrue);
      final meta = await readAudioMetadataWithFrb(
        targetFile.path,
        includeCover: true,
      );
      expect(meta.title, '重试成功');
      expect(wbCSha256(meta.coverBytes!), stage.sha256);
      expect(await env.jobs(), hasLength(3));
      expect(
        (await env.jobs()).where(
          (TagWriteJobRow job) => job.state == 'completed',
        ),
        hasLength(1),
      );
      expect(_leftoverWritebackFiles(env), isEmpty);
    },
  );

  testWidgets(
    'WB-C fault writeTemp result/readback tampering -> READBACK_MISMATCH, no replace, target/DB intact',
    (WidgetTester tester) async {
      final env = await WbCEnv.create(label: 'rb', formats: <String>['mp3']);
      addTearDown(env.dispose);
      final track = env.trackFor('mp3');
      final targetFile = File(_trackAbsPath(env, track));
      final originalBytes = await targetFile.readAsBytes();
      final originalSha = wbCSha256(originalBytes);
      final stage = await env.service.stageCover(
        await env.coverPng(),
        'image/png',
      );
      final stageFile = File(p.join(env.stageDir.path, '${stage.stageId}.jpg'));
      final cachedCover = File(
        p.join(env.coverDir.path, '${stage.sha256}.jpg'),
      );
      var requestCounter = 0;

      Future<TagWriteIoException> attempt(String title) async {
        requestCounter++;
        try {
          await env.service.apply(
            TagWriteRequest(
              requestId: 'wb-c-rb-000$requestCounter',
              trackId: track.id,
              baseVersion: 1,
              fields: <String, String?>{'title': title},
              coverAction: TagCoverAction.set,
              coverStageId: stage.stageId,
            ),
          );
        } on TagWriteIoException catch (error) {
          return error;
        }
        fail('expected READBACK_MISMATCH for $title');
      }

      Future<void> expectIntactAfterFailure(String code) async {
        expect(env.platform.replaceCalls, 0);
        await _expectFileUnchanged(
          env,
          targetFile,
          sha256: originalSha,
          bytes: originalBytes,
        );
        expect(
          (await env.store.getTrackFileState(track.id))!.metadataVersion,
          1,
        );
        expect(_leftoverWritebackFiles(env), isEmpty);
        final jobs = await env.jobs();
        expect(jobs.last.state, 'failed');
        expect(jobs.last.errorCode, code);
        final stageRow = await env.stage(stage.stageId);
        expect(stageRow, isNotNull);
        expect(stageRow!.claimedByJobId, isNull);
        expect(stageFile.existsSync(), isTrue);
        expect(cachedCover.existsSync(), isFalse);
      }

      // (a) writeTemp reports a wrong written digest.
      env.platform.mutateWriteTempResult = (TagWriteTempResult result) =>
          TagWriteTempResult(
            writtenSha256: 'a' * 64,
            sizeBytes: result.sizeBytes,
            format: result.format,
            changedFields: result.changedFields,
            coverAction: result.coverAction,
          );
      var error = await attempt('篡改哈希');
      expect(error.code, TagWriteErrorCodes.readbackMismatch);
      await expectIntactAfterFailure(TagWriteErrorCodes.readbackMismatch);
      expect(env.platform.writeTempCalls, 1);

      // (b) writeTemp result reports wrong changedFields.
      env.platform.mutateWriteTempResult = (TagWriteTempResult result) =>
          TagWriteTempResult(
            writtenSha256: result.writtenSha256,
            sizeBytes: result.sizeBytes,
            format: result.format,
            changedFields: const <String>[],
            coverAction: result.coverAction,
          );
      error = await attempt('篡改字段');
      expect(error.code, TagWriteErrorCodes.readbackMismatch);
      await expectIntactAfterFailure(TagWriteErrorCodes.readbackMismatch);
      expect(env.platform.writeTempCalls, 2);

      // (c) readWrittenCover returns different bytes than the staged cover.
      env.platform.mutateWriteTempResult = null;
      env.platform.readWrittenCoverOverride = (String path) async =>
          Uint8List.fromList(<int>[1, 2, 3, 4, 5]);
      error = await attempt('篡改封面回读');
      expect(error.code, TagWriteErrorCodes.readbackMismatch);
      await expectIntactAfterFailure(TagWriteErrorCodes.readbackMismatch);
      expect(env.platform.writeTempCalls, 3);
      // No three failed attempts created cover cache entries.
      expect(cachedCover.existsSync(), isFalse);

      // (d) Clear the tampering hooks; the released stage works and the
      // successful apply commits once.
      env.platform.readWrittenCoverOverride = null;
      final applied = await env.service.apply(
        TagWriteRequest(
          requestId: 'wb-c-rb-0009',
          trackId: track.id,
          baseVersion: 1,
          fields: const <String, String?>{'title': '回读通过'},
          coverAction: TagCoverAction.set,
          coverStageId: stage.stageId,
        ),
      );
      expect(applied.snapshot.metadataVersion, 2);
      expect(applied.snapshot.coverSha256, stage.sha256);
      expect(env.platform.replaceCalls, 1);
      expect(await env.jobs(), hasLength(4));
      expect(await env.stage(stage.stageId), isNull);
      expect(cachedCover.existsSync(), isTrue);
      final meta = await readAudioMetadataWithFrb(
        targetFile.path,
        includeCover: true,
      );
      expect(meta.title, '回读通过');
      expect(wbCSha256(meta.coverBytes!), stage.sha256);
    },
  );

  testWidgets(
    'WB-C fault replaceTarget: throw, no-op success, wrong content -> rollback; original/DB stay intact',
    (WidgetTester tester) async {
      final env = await WbCEnv.create(label: 'rep', formats: <String>['mp3']);
      addTearDown(env.dispose);
      final track = env.trackFor('mp3');
      final targetFile = File(_trackAbsPath(env, track));
      final originalBytes = await targetFile.readAsBytes();
      final originalSha = wbCSha256(originalBytes);
      final originalIdentity = await env.platform.inner.fileIdentity(
        targetFile.path,
      );
      expect(originalIdentity, isNotNull);
      var requestCounter = 0;

      Future<CoverStageInfo> newStage() async =>
          env.service.stageCover(await env.coverPng(), 'image/png');

      TagWriteRequest newRequest(CoverStageInfo stage, String title) {
        requestCounter++;
        return TagWriteRequest(
          requestId: 'wb-c-rep-000$requestCounter',
          trackId: track.id,
          baseVersion: 1,
          fields: <String, String?>{'title': title},
          coverAction: TagCoverAction.set,
          coverStageId: stage.stageId,
        );
      }

      // (a) replaceTarget throws before doing anything -> failed, original.
      env.platform.replaceOverride =
          (String target, String temp, String backup) async {
            throw const TagWritePlatformException(
              TagWriteErrorCodes.accessDenied,
              osCode: 5,
            );
          };
      final stageA = await newStage();
      final stageAFile = File(
        p.join(env.stageDir.path, '${stageA.stageId}.jpg'),
      );
      final requestA = newRequest(stageA, '替换抛错');
      final errorA = await wbCExpectIo(
        () => env.service.apply(requestA),
        code: TagWriteErrorCodes.accessDenied,
      );
      expect(errorA.osCode, 5);
      expect(env.platform.replaceCalls, 1);
      await _expectFileUnchanged(
        env,
        targetFile,
        sha256: originalSha,
        bytes: originalBytes,
      );
      expect((await env.store.getTrackFileState(track.id))!.metadataVersion, 1);
      var job = (await env.jobs()).singleWhere(
        (TagWriteJobRow row) => row.requestId == requestA.requestId,
      );
      expect(job.state, 'failed');
      expect(job.errorCode, TagWriteErrorCodes.accessDenied);
      expect(_leftoverWritebackFiles(env), isEmpty);
      expect(await env.stage(stageA.stageId), isNull);
      expect(stageAFile.existsSync(), isFalse);

      // (b) replaceTarget reports success but does not replace -> failed, not
      // a false success.
      env.platform.replaceOverride = (
        String target,
        String temp,
        String backup,
      ) async => const TagReplaceOutcome(succeeded: true, win32Code: 0);
      final stageB = await newStage();
      final requestB = newRequest(stageB, '成功但未替换');
      final errorB = await wbCExpectIo(
        () => env.service.apply(requestB),
        code: TagWriteErrorCodes.replaceFailed,
      );
      expect(errorB.code, TagWriteErrorCodes.replaceFailed);
      expect(env.platform.replaceCalls, 2);
      await _expectFileUnchanged(
        env,
        targetFile,
        sha256: originalSha,
        bytes: originalBytes,
      );
      expect((await env.store.getTrackFileState(track.id))!.metadataVersion, 1);
      job = (await env.jobs()).singleWhere(
        (TagWriteJobRow row) => row.requestId == requestB.requestId,
      );
      expect(job.state, 'failed');
      expect(job.errorCode, TagWriteErrorCodes.replaceFailed);
      expect(_leftoverWritebackFiles(env), isEmpty);
      expect(await env.stage(stageB.stageId), isNull);

      // (c) Real replace followed by target corruption (wrong content): the
      // service notices the unknown target and rolls back from the backup.
      env.platform.replaceOverride =
          (String target, String temp, String backup) async {
            final outcome = await env.platform.inner.replaceTarget(
              target,
              temp,
              backup,
            );
            final written = await File(target).readAsBytes();
            await File(target).writeAsBytes(
              Uint8List.fromList(<int>[9, 9, 9, ...written]),
              flush: true,
            );
            return outcome;
          };
      final stageC = await newStage();
      final requestC = newRequest(stageC, '替换错误内容');
      final errorC = await wbCExpectIo(
        () => env.service.apply(requestC),
        code: TagWriteErrorCodes.replaceFailed,
      );
      expect(errorC.code, TagWriteErrorCodes.replaceFailed);
      expect(env.platform.replaceCalls, 3);
      expect(env.platform.rollbackCalls, 1);
      await _expectFileUnchanged(
        env,
        targetFile,
        sha256: originalSha,
        bytes: originalBytes,
      );
      expect(
        await env.platform.inner.fileIdentity(targetFile.path),
        originalIdentity,
      );
      expect((await env.store.getTrackFileState(track.id))!.metadataVersion, 1);
      job = (await env.jobs()).singleWhere(
        (TagWriteJobRow row) => row.requestId == requestC.requestId,
      );
      expect(job.state, 'rolled_back');
      expect(job.errorCode, TagWriteErrorCodes.replaceFailed);
      expect(await env.stage(stageC.stageId), isNull);
      expect(_leftoverWritebackFiles(env), isEmpty);

      // (d) Clear the failure: a fresh apply succeeds and commits once.
      env.platform.replaceOverride = null;
      final stageD = await newStage();
      final applied = await env.service.apply(newRequest(stageD, '最终成功'));
      expect(applied.replayed, isFalse);
      expect(applied.snapshot.metadataVersion, 2);
      expect(applied.snapshot.coverSha256, stageD.sha256);
      expect(env.platform.replaceCalls, 4);
      final meta = await readAudioMetadataWithFrb(
        targetFile.path,
        includeCover: true,
      );
      expect(meta.title, '最终成功');
      expect(wbCSha256(meta.coverBytes!), stageD.sha256);
      expect(await env.jobs(), hasLength(4));
      expect(_leftoverWritebackFiles(env), isEmpty);
    },
  );

  testWidgets(
    'WB-C fault replaceTarget perform-then-throw: target hash classifies as written and forward-rolls to success',
    (WidgetTester tester) async {
      final env = await WbCEnv.create(
        label: 'repthrow',
        formats: <String>['mp3'],
      );
      addTearDown(env.dispose);
      final track = env.trackFor('mp3');
      final targetFile = File(_trackAbsPath(env, track));
      final stage = await env.service.stageCover(
        await env.coverJpeg(),
        'image/jpeg',
      );
      env.platform.replaceOverride =
          (String target, String temp, String backup) async {
            final outcome = await env.platform.inner.replaceTarget(
              target,
              temp,
              backup,
            );
            expect(outcome.succeeded, isTrue);
            throw const TagWritePlatformException(
              TagWriteErrorCodes.accessDenied,
              osCode: 5,
            );
          };
      final applied = await env.service.apply(
        TagWriteRequest(
          requestId: 'wb-c-repthrow-0001',
          trackId: track.id,
          baseVersion: 1,
          fields: const <String, String?>{'title': '错误返回不影响前滚'},
          coverAction: TagCoverAction.set,
          coverStageId: stage.stageId,
        ),
      );
      expect(applied.replayed, isFalse);
      expect(applied.snapshot.metadataVersion, 2);
      expect(applied.snapshot.fields['title'], '错误返回不影响前滚');
      expect(applied.snapshot.coverSha256, stage.sha256);
      expect(env.platform.replaceCalls, 1);
      final job = (await env.jobs()).single;
      expect(job.state, 'completed');
      expect(job.errorCode, isNull);
      final meta = await readAudioMetadataWithFrb(
        targetFile.path,
        includeCover: true,
      );
      expect(meta.title, '错误返回不影响前滚');
      expect(wbCSha256(meta.coverBytes!), stage.sha256);
      expect(await env.stage(stage.stageId), isNull);
      expect(_leftoverWritebackFiles(env), isEmpty);
      // No backup/temp residue and no second version bump.
      expect((await env.store.getTrackFileState(track.id))!.metadataVersion, 2);
    },
  );

  testWidgets(
    'WB-C fault freeBytes small: DISK_FULL before job/temp, no side effects, stage reusable',
    (WidgetTester tester) async {
      final env = await WbCEnv.create(label: 'full', formats: <String>['mp3']);
      addTearDown(env.dispose);
      final track = env.trackFor('mp3');
      final targetFile = File(_trackAbsPath(env, track));
      final originalBytes = await targetFile.readAsBytes();
      final originalSha = wbCSha256(originalBytes);
      final stage = await env.service.stageCover(
        await env.coverPng(),
        'image/png',
      );
      final stageFile = File(p.join(env.stageDir.path, '${stage.stageId}.jpg'));
      env.platform.freeBytesOverride = 1024 * 1024;
      final request = TagWriteRequest(
        requestId: 'wb-c-full-0001',
        trackId: track.id,
        baseVersion: 1,
        fields: const <String, String?>{'title': '磁盘空间不足'},
        coverAction: TagCoverAction.set,
        coverStageId: stage.stageId,
      );
      await wbCExpectIo(
        () => env.service.apply(request),
        code: TagWriteErrorCodes.diskFull,
      );
      expect(env.platform.writeTempCalls, 0);
      expect(env.platform.replaceCalls, 0);
      expect(env.platform.rollbackCalls, 0);
      expect(await env.jobs(), isEmpty);
      expect(await env.rawCount('tag_write_jobs'), 0);
      await _expectFileUnchanged(
        env,
        targetFile,
        sha256: originalSha,
        bytes: originalBytes,
      );
      expect((await env.store.getTrackFileState(track.id))!.metadataVersion, 1);
      final stageRow = await env.stage(stage.stageId);
      expect(stageRow, isNotNull);
      expect(stageRow!.claimedByJobId, isNull);
      expect(stageFile.existsSync(), isTrue);
      expect(await env.jobByRequestId(request.requestId), isNull);
      expect(_leftoverWritebackFiles(env), isEmpty);

      // Clear the injected free space: the same request and stage now work.
      env.platform.freeBytesOverride = null;
      final applied = await env.service.apply(request);
      expect(applied.replayed, isFalse);
      expect(applied.snapshot.metadataVersion, 2);
      expect(applied.snapshot.coverSha256, stage.sha256);
      expect(env.platform.writeTempCalls, 1);
      expect(env.platform.replaceCalls, 1);
      expect(await env.stage(stage.stageId), isNull);
    },
  );

  testWidgets(
    'WB-C fault fileIdentity null: degraded hash/size path succeeds, records SHA, and a later apply backfills identity',
    (WidgetTester tester) async {
      final env = await WbCEnv.create(label: 'noid', formats: <String>['mp3']);
      addTearDown(env.dispose);
      final track = env.trackFor('mp3');
      final targetFile = File(_trackAbsPath(env, track));
      env.platform.identityReturnsNull = true;
      final first = await env.service.apply(
        TagWriteRequest(
          requestId: 'wb-c-noid-0001',
          trackId: track.id,
          baseVersion: 1,
          fields: const <String, String?>{'title': '无身份写入', 'artist': '艺术家'},
        ),
      );
      expect(first.snapshot.metadataVersion, 2);
      expect(first.snapshot.fields['title'], '无身份写入');
      final targetSha1 = await env.platform.inner.sha256File(targetFile.path);
      var raw = await env.rawTrack(track.id);
      expect(raw['metadata_version'], 2);
      expect(raw['content_sha256'], targetSha1);
      expect(raw['volume_serial_hex'], isNull);
      expect(raw['file_id_hex'], isNull);
      var state = (await env.store.getTrackFileState(track.id))!;
      expect(state.volumeSerialHex, isNull);
      expect(state.fileIdHex, isNull);
      expect(state.contentSha256, targetSha1);
      var job = (await env.jobs()).single;
      expect(job.state, 'completed');
      expect(job.finalVolumeSerialHex, isNull);
      expect(job.finalFileIdHex, isNull);
      final meta1 = await readAudioMetadataWithFrb(
        targetFile.path,
        includeCover: false,
      );
      expect(meta1.title, '无身份写入');
      expect((await env.scan()).unchanged, 1);

      // Identity becomes available: the next apply uses the size/mtime path
      // (DB identity is null) and backfills real FILE_ID_INFO columns.
      env.platform.identityReturnsNull = false;
      final second = await env.service.apply(
        TagWriteRequest(
          requestId: 'wb-c-noid-0002',
          trackId: track.id,
          baseVersion: 2,
          fields: const <String, String?>{'artist': '新艺术家'},
        ),
      );
      expect(second.snapshot.metadataVersion, 3);
      final identity = await env.platform.inner.fileIdentity(targetFile.path);
      expect(identity, isNotNull);
      final targetSha2 = await env.platform.inner.sha256File(targetFile.path);
      raw = await env.rawTrack(track.id);
      expect(raw['metadata_version'], 3);
      expect(raw['content_sha256'], targetSha2);
      expect(raw['volume_serial_hex'], identity!.volumeSerialHex);
      expect(raw['file_id_hex'], identity.fileIdHex);
      state = (await env.store.getTrackFileState(track.id))!;
      expect(state.volumeSerialHex, identity.volumeSerialHex);
      expect(state.fileIdHex, identity.fileIdHex);
      jobsLoop:
      for (final TagWriteJobRow row in await env.jobs()) {
        if (row.requestId == 'wb-c-noid-0002') {
          job = row;
          break jobsLoop;
        }
      }
      expect(job.finalVolumeSerialHex, identity.volumeSerialHex);
      expect(job.finalFileIdHex, identity.fileIdHex);
      expect(_leftoverWritebackFiles(env), isEmpty);
    },
  );

  testWidgets(
    'WB-C fault rollback fails: job stays rolling_back ambiguous; recover after restart restores original and is idempotent',
    (WidgetTester tester) async {
      final env = await WbCEnv.create(
        label: 'rbfail',
        formats: <String>['mp3'],
      );
      addTearDown(env.dispose);
      final track = env.trackFor('mp3');
      final targetFile = File(_trackAbsPath(env, track));
      final originalBytes = await targetFile.readAsBytes();
      final originalSha = wbCSha256(originalBytes);
      final originalIdentity = await env.platform.inner.fileIdentity(
        targetFile.path,
      );
      final stage = await env.service.stageCover(
        await env.coverPng(),
        'image/png',
      );
      env.platform.replaceOverride =
          (String target, String temp, String backup) async {
            final outcome = await env.platform.inner.replaceTarget(
              target,
              temp,
              backup,
            );
            final written = await File(target).readAsBytes();
            await File(target).writeAsBytes(
              Uint8List.fromList(<int>[9, 9, 9, ...written]),
              flush: true,
            );
            return outcome;
          };
      env.platform.rollbackReturnFalse = true;
      final error = await wbCExpectIo(
        () => env.service.apply(
          TagWriteRequest(
            requestId: 'wb-c-rbfail-0001',
            trackId: track.id,
            baseVersion: 1,
            fields: const <String, String?>{'title': '回滚失败'},
            coverAction: TagCoverAction.set,
            coverStageId: stage.stageId,
          ),
        ),
        code: TagWriteErrorCodes.recoveryAmbiguous,
      );
      expect(error.code, TagWriteErrorCodes.recoveryAmbiguous);
      expect(env.platform.replaceCalls, 1);
      expect(env.platform.rollbackCalls, 1);
      var job = (await env.jobs()).single;
      final jobId = job.id;
      final backupPath = p.join(
        targetFile.parent.path,
        tagBackupNameForJob(jobId),
      );
      final tempPath = p.join(targetFile.parent.path, tagTempNameForJob(jobId));
      final stageFile = File(p.join(env.stageDir.path, '${stage.stageId}.jpg'));
      // Ambiguous state is retained, never reported as success.
      expect(job.state, 'rolling_back');
      expect(job.errorCode, TagWriteErrorCodes.replaceFailed);
      expect(File(backupPath).existsSync(), isTrue);
      expect(await env.platform.inner.sha256File(backupPath), originalSha);
      expect(File(tempPath).existsSync(), isFalse);
      expect(
        await env.platform.inner.sha256File(targetFile.path),
        isNot(originalSha),
      );
      expect((await env.store.getTrackFileState(track.id))!.metadataVersion, 1);
      final stageRow = await env.stage(stage.stageId);
      expect(stageRow, isNotNull);
      expect(stageRow!.claimedByJobId, jobId);
      expect(stageFile.existsSync(), isTrue);

      // Fix the injected rollback failure, restart (close/reopen), recover.
      env.platform.rollbackReturnFalse = false;
      await env.reopen();
      await env.service.recover();
      job = (await env.job(jobId))!;
      expect(job.state, 'rolled_back');
      expect(job.errorCode, TagWriteErrorCodes.replaceFailed);
      expect(job.recovered, 1);
      expect(
        await inMemoryBytes(targetFile),
        originalBytes,
        reason: 'original file restored from backup',
      );
      expect(await env.platform.inner.sha256File(targetFile.path), originalSha);
      expect(
        await env.platform.inner.fileIdentity(targetFile.path),
        originalIdentity,
      );
      expect((await env.store.getTrackFileState(track.id))!.metadataVersion, 1);
      expect(File(backupPath).existsSync(), isFalse);
      expect(File(tempPath).existsSync(), isFalse);
      expect(await env.stage(stage.stageId), isNull);
      expect(stageFile.existsSync(), isFalse);
      // Second recover is idempotent.
      await env.service.recover();
      expect((await env.job(jobId))!.state, 'rolled_back');
      expect((await env.store.getTrackFileState(track.id))!.metadataVersion, 1);
      expect(await env.platform.inner.sha256File(targetFile.path), originalSha);
      // Clear the corruption override before the next real write.
      env.platform.replaceOverride = null;
      // The rolled-back track is writable again.
      final applied = await env.service.apply(
        TagWriteRequest(
          requestId: 'wb-c-rbfail-0002',
          trackId: track.id,
          baseVersion: 1,
          fields: const <String, String?>{'title': '回滚后可写'},
        ),
      );
      expect(applied.snapshot.metadataVersion, 2);
      expect(applied.snapshot.fields['title'], '回滚后可写');
      final meta = await readAudioMetadataWithFrb(
        targetFile.path,
        includeCover: false,
      );
      expect(meta.title, '回滚后可写');
      expect(_leftoverWritebackFiles(env), isEmpty);
    },
  );

  testWidgets(
    'WB-C recovery checkpoint A (ReplaceFileW done, DB old): reopen+recover forward-rolls once, replay works, idempotent',
    (WidgetTester tester) async {
      final env = await WbCEnv.create(label: 'ckptA', formats: <String>['mp3']);
      addTearDown(env.dispose);
      final track = env.trackFor('mp3');
      final targetFile = File(_trackAbsPath(env, track));
      final stage = await env.service.stageCover(
        await env.coverPng(),
        'image/png',
      );
      final fields = <String, String?>{
        'title': '检查点A标题',
        'artist': '艺术家A',
        'album': '专辑A',
        'genre': '民谣',
        'year': '2024',
        'trackNumber': '9',
      };
      const jobId = '00000000-0000-4000-8000-0000000000a1';
      const requestId = 'wb-c-ckpt-a-0001';
      final seed = await seedWbCReplacingJob(
        env,
        track: track,
        jobId: jobId,
        requestId: requestId,
        fields: fields,
        coverAction: TagCoverAction.set,
        stage: stage,
      );
      // Checkpoint A invariants before the simulated restart: target is the
      // written file, backup is the original, DB is still version 1, job is
      // replacing, temp is gone, stage is claimed.
      expect((await env.store.getTrackFileState(track.id))!.metadataVersion, 1);
      expect((await env.rawTrack(track.id))['title'], 'wb_mp3');
      expect((await env.job(jobId))!.state, 'replacing');
      expect(File(seed.backupPath).existsSync(), isTrue);
      expect(
        await env.platform.inner.sha256File(seed.backupPath),
        seed.originalSha256,
      );
      expect(
        await env.platform.inner.sha256File(seed.targetPath),
        seed.writeResult.writtenSha256,
      );
      expect(File(seed.tempPath).existsSync(), isFalse);
      final stageRowBefore = await env.stage(stage.stageId);
      expect(stageRowBefore, isNotNull);
      expect(stageRowBefore!.claimedByJobId, jobId);

      // Simulated process restart followed by recover on a fresh service.
      await env.reopen();
      await env.service.recover();
      var state = (await env.store.getTrackFileState(track.id))!;
      expect(state.metadataVersion, 2);
      final targetSha = await env.platform.inner.sha256File(targetFile.path);
      expect(targetSha, seed.writeResult.writtenSha256);
      expect(state.contentSha256, targetSha);
      final identity = await env.platform.inner.fileIdentity(targetFile.path);
      expect(identity, isNotNull);
      expect(identity!.isWellFormed, isTrue);
      expect(state.volumeSerialHex, identity.volumeSerialHex);
      expect(state.fileIdHex, identity.fileIdHex);
      final raw = await env.rawTrack(track.id);
      expect(raw['metadata_version'], 2);
      expect(raw['title'], '检查点A标题');
      expect(raw['artist'], '艺术家A');
      expect(raw['album'], '专辑A');
      expect(raw['genre'], '民谣');
      expect(raw['year'], 2024);
      expect(raw['track_number'], 9);
      expect(raw['cover_rel_path'], '${stage.sha256}.jpg');
      expect(raw['cover_mime'], 'image/jpeg');
      expect(raw['cover_sha256'], stage.sha256);
      expect(raw['content_sha256'], targetSha);
      expect(raw['sort_title'], isNotEmpty);
      expect(raw['sort_artist'], isNotEmpty);
      expect(raw['sort_album'], isNotEmpty);
      // search_text folds case/width: uppercase ASCII A becomes 'a'.
      expect(raw['search_text'], contains('检查点a标题'));
      expect(
        (await env.store.queryTracks(
          query: const TrackQuery(search: '检查点A标题'),
          limit: 10,
        )).tracks.map((LibraryTrack t) => t.id),
        <String>[track.id],
      );
      expect(
        (await env.store.queryTracks(
          query: const TrackQuery(search: 'wb_mp3'),
          limit: 10,
        )).tracks,
        isEmpty,
      );
      final meta = await readAudioMetadataWithFrb(
        targetFile.path,
        includeCover: true,
      );
      expect(meta.title, '检查点A标题');
      expect(meta.artist, '艺术家A');
      expect(meta.album, '专辑A');
      expect(meta.genre, '民谣');
      expect(meta.year, 2024);
      expect(meta.trackNumber, 9);
      expect(wbCSha256(meta.coverBytes!), stage.sha256);
      final cachedCover = File(
        p.join(env.coverDir.path, '${stage.sha256}.jpg'),
      );
      expect(cachedCover.existsSync(), isTrue);
      expect(wbCSha256(await cachedCover.readAsBytes()), stage.sha256);
      // Job is completed, backup/temp/stage are cleaned.
      var job = (await env.job(jobId))!;
      expect(job.state, 'completed');
      expect(job.recovered, 1);
      expect(job.errorCode, isNull);
      expect(File(seed.backupPath).existsSync(), isFalse);
      expect(File(seed.tempPath).existsSync(), isFalse);
      expect(await env.stage(stage.stageId), isNull);
      expect(
        File(p.join(env.stageDir.path, '${stage.stageId}.jpg')).existsSync(),
        isFalse,
      );
      expect(await env.jobs(), hasLength(1));
      expect(_leftoverWritebackFiles(env), isEmpty);

      // A second recover changes nothing.
      await env.service.recover();
      state = (await env.store.getTrackFileState(track.id))!;
      expect(state.metadataVersion, 2);
      expect(await env.platform.inner.sha256File(targetFile.path), targetSha);
      job = (await env.job(jobId))!;
      expect(job.state, 'completed');
      expect(await env.jobs(), hasLength(1));

      // Completed request replay after restart returns the current (version 2)
      // snapshot without rewriting the file, bumping the version or recreating
      // the cleaned stage.
      final replay = await env.service.apply(
        TagWriteRequest(
          requestId: requestId,
          trackId: track.id,
          baseVersion: 1,
          fields: fields,
          coverAction: TagCoverAction.set,
          coverStageId: stage.stageId,
        ),
      );
      expect(replay.replayed, isTrue);
      expect(replay.snapshot.metadataVersion, 2);
      expect(replay.snapshot.fields['title'], '检查点A标题');
      expect(replay.snapshot.coverSha256, stage.sha256);
      expect(await env.platform.inner.sha256File(targetFile.path), targetSha);
      expect((await env.store.getTrackFileState(track.id))!.metadataVersion, 2);
      expect(await env.stage(stage.stageId), isNull);
      final again = await env.scan();
      expect(again.added, 0);
      expect(again.updated, 0);
      expect(again.unchanged, 1);
      expect(again.errors, 0);
    },
  );

  testWidgets(
    'WB-C recovery checkpoint B (DB committed, cleanup pending): reopen+recover completes without another version bump, idempotent',
    (WidgetTester tester) async {
      final env = await WbCEnv.create(label: 'ckptB', formats: <String>['mp3']);
      addTearDown(env.dispose);
      final track = env.trackFor('mp3');
      final targetFile = File(_trackAbsPath(env, track));
      final stage = await env.service.stageCover(
        await env.coverPng(),
        'image/png',
      );
      const jobId = '00000000-0000-4000-8000-0000000000b2';
      const requestId = 'wb-c-ckpt-b-0001';
      final seed = await seedWbCReplacingJob(
        env,
        track: track,
        jobId: jobId,
        requestId: requestId,
        coverAction: TagCoverAction.set,
        stage: stage,
      );
      await commitWbCFinalizing(
        env,
        seed,
        coverAction: TagCoverAction.set,
        stage: stage,
      );
      // Checkpoint B invariants: DB already new version, target written,
      // backup/stage still present, job finalizing.
      var state = (await env.store.getTrackFileState(track.id))!;
      expect(state.metadataVersion, 2);
      expect(state.contentSha256, seed.writeResult.writtenSha256);
      final rawBefore = await env.rawTrack(track.id);
      expect(rawBefore['title'], 'wb_mp3');
      expect(rawBefore['cover_sha256'], stage.sha256);
      expect(File(seed.backupPath).existsSync(), isTrue);
      expect(
        await env.platform.inner.sha256File(seed.backupPath),
        seed.originalSha256,
      );
      expect((await env.job(jobId))!.state, 'finalizing');
      final stageRowBefore = await env.stage(stage.stageId);
      expect(stageRowBefore, isNotNull);
      expect(stageRowBefore!.claimedByJobId, jobId);
      expect(seed.writeResult.writtenSha256, isNotEmpty);
      final writtenSha = seed.writeResult.writtenSha256;

      // Restart + recover: cleanup only, no version increment.
      await env.reopen();
      await env.service.recover();
      state = (await env.store.getTrackFileState(track.id))!;
      expect(state.metadataVersion, 2);
      expect(state.contentSha256, writtenSha);
      final rawAfter = await env.rawTrack(track.id);
      expect(rawAfter['title'], 'wb_mp3');
      expect(rawAfter['cover_sha256'], stage.sha256);
      expect(rawAfter['cover_rel_path'], '${stage.sha256}.jpg');
      expect(rawAfter['metadata_version'], 2);
      expect(await env.platform.inner.sha256File(targetFile.path), writtenSha);
      var job = (await env.job(jobId))!;
      expect(job.state, 'completed');
      expect(job.recovered, 1);
      expect(job.errorCode, isNull);
      expect(File(seed.backupPath).existsSync(), isFalse);
      expect(File(seed.tempPath).existsSync(), isFalse);
      expect(await env.stage(stage.stageId), isNull);
      expect(
        File(p.join(env.stageDir.path, '${stage.stageId}.jpg')).existsSync(),
        isFalse,
      );
      final meta = await readAudioMetadataWithFrb(
        targetFile.path,
        includeCover: true,
      );
      expect(meta.title, isNull);
      expect(meta.coverBytes, isNotNull);
      expect(wbCSha256(meta.coverBytes!), stage.sha256);
      expect(
        File(p.join(env.coverDir.path, '${stage.sha256}.jpg')).existsSync(),
        isTrue,
      );

      // Second recover is idempotent.
      await env.service.recover();
      expect((await env.store.getTrackFileState(track.id))!.metadataVersion, 2);
      expect(await env.platform.inner.sha256File(targetFile.path), writtenSha);
      job = (await env.job(jobId))!;
      expect(job.state, 'completed');
      expect(await env.jobs(), hasLength(1));
      // A later apply at the recovered version works and keeps working state.
      final applied = await env.service.apply(
        TagWriteRequest(
          requestId: 'wb-c-ckpt-b-0002',
          trackId: track.id,
          baseVersion: 2,
          fields: const <String, String?>{'title': '检查点B之后'},
        ),
      );
      expect(applied.snapshot.metadataVersion, 3);
      expect(applied.snapshot.fields['title'], '检查点B之后');
      expect(applied.snapshot.coverSha256, stage.sha256);
      final meta2 = await readAudioMetadataWithFrb(
        targetFile.path,
        includeCover: true,
      );
      expect(meta2.title, '检查点B之后');
      expect(wbCSha256(meta2.coverBytes!), stage.sha256);
      expect(_leftoverWritebackFiles(env), isEmpty);
    },
  );

  testWidgets(
    'WB-C recovery: unknown target + missing backup stays replacing + RECOVERY_AMBIGUOUS, retains files',
    (WidgetTester tester) async {
      final env = await WbCEnv.create(label: 'nobak', formats: <String>['mp3']);
      addTearDown(env.dispose);
      final track = env.trackFor('mp3');
      final targetFile = File(_trackAbsPath(env, track));
      final originalBytes = await targetFile.readAsBytes();
      final originalSha = wbCSha256(originalBytes);
      final unknownBytes = await env.fixtureBytes(wbCExternalMp3Fixture);
      await targetFile.writeAsBytes(unknownBytes, flush: true);
      const jobId = '00000000-0000-4000-8000-0000000000c1';
      await seedWbCRawJob(
        env,
        jobId: jobId,
        requestId: 'wb-c-nobak-0001',
        state: 'replacing',
        track: track,
        fields: const <String, String?>{'title': '缺失备份'},
        originalSha256: originalSha,
        writtenSha256: wbCSha256(utf8.encode('written-that-never-happened')),
      );
      final backupPath = p.join(
        targetFile.parent.path,
        tagBackupNameForJob(jobId),
      );
      final tempPath = p.join(targetFile.parent.path, tagTempNameForJob(jobId));
      expect(File(backupPath).existsSync(), isFalse);
      expect(File(tempPath).existsSync(), isFalse);

      await env.service.recover();
      var job = (await env.job(jobId))!;
      expect(job.state, 'replacing');
      expect(job.errorCode, TagWriteErrorCodes.recoveryAmbiguous);
      // No valid backup: nothing is deleted or rewritten.
      await _expectFileUnchanged(
        env,
        targetFile,
        sha256: wbCExternalMp3Sha256,
        bytes: unknownBytes,
      );
      expect(File(backupPath).existsSync(), isFalse);
      expect(File(tempPath).existsSync(), isFalse);
      expect((await env.store.getTrackFileState(track.id))!.metadataVersion, 1);
      expect(await env.jobs(), hasLength(1));

      // A second recover must not flap or change the ambiguous row.
      final before = job.updatedAt.millisecondsSinceEpoch;
      await env.service.recover();
      job = (await env.job(jobId))!;
      expect(job.state, 'replacing');
      expect(job.errorCode, TagWriteErrorCodes.recoveryAmbiguous);
      expect(job.recovered, 1);
      expect(job.updatedAt.millisecondsSinceEpoch, before);
      await _expectFileUnchanged(
        env,
        targetFile,
        sha256: wbCExternalMp3Sha256,
        bytes: unknownBytes,
      );
      expect(_leftoverWritebackFiles(env), isEmpty);
    },
  );

  testWidgets(
    'WB-C recovery: path-escaping journal row is ambiguous and never touches decoy/target files',
    (WidgetTester tester) async {
      final env = await WbCEnv.create(
        label: 'escape',
        formats: <String>['mp3'],
      );
      addTearDown(env.dispose);
      final track = env.trackFor('mp3');
      final targetFile = File(_trackAbsPath(env, track));
      final originalBytes = await targetFile.readAsBytes();
      final originalSha = wbCSha256(originalBytes);
      // Victim audio outside the library root + derived-name decoys next to it.
      final victim = File(p.join(env.tempDir.path, 'victim.mp3'));
      await targetFile.copy(victim.path);
      const jobId = '00000000-0000-4000-8000-0000000000d1';
      final decoyTemp = File(
        p.join(env.tempDir.path, tagTempNameForJob(jobId)),
      );
      final decoyBackup = File(
        p.join(env.tempDir.path, tagBackupNameForJob(jobId)),
      );
      final decoyTempBytes = utf8.encode('decoy-temp');
      final decoyBackupBytes = utf8.encode('decoy-backup');
      await decoyTemp.writeAsBytes(decoyTempBytes, flush: true);
      await decoyBackup.writeAsBytes(decoyBackupBytes, flush: true);
      await seedWbCRawJob(
        env,
        jobId: jobId,
        requestId: 'wb-c-escape-0001',
        state: 'replacing',
        track: track,
        fields: const <String, String?>{'title': '路径越界'},
        relativePathOverride: '../victim.mp3',
        originalSha256: originalSha,
        writtenSha256: wbCSha256(utf8.encode('escape-written')),
      );
      await env.service.recover();
      final job = (await env.job(jobId))!;
      expect(job.state, 'replacing');
      expect(job.errorCode, TagWriteErrorCodes.recoveryAmbiguous);
      expect(job.recovered, 1);
      await _expectFileUnchanged(
        env,
        victim,
        sha256: originalSha,
        bytes: originalBytes,
      );
      expect(await decoyTemp.readAsBytes(), decoyTempBytes);
      expect(await decoyBackup.readAsBytes(), decoyBackupBytes);
      await _expectFileUnchanged(
        env,
        targetFile,
        sha256: originalSha,
        bytes: originalBytes,
      );
      expect((await env.store.getTrackFileState(track.id))!.metadataVersion, 1);
      expect(_leftoverWritebackFiles(env), isEmpty);
    },
  );

  testWidgets(
    'WB-C recovery: unknown target + original backup -> rollback after reopen, idempotent, track writable again',
    (WidgetTester tester) async {
      final env = await WbCEnv.create(
        label: 'ckptrb',
        formats: <String>['mp3'],
      );
      addTearDown(env.dispose);
      final track = env.trackFor('mp3');
      final targetFile = File(_trackAbsPath(env, track));
      final stage = await env.service.stageCover(
        await env.coverJpeg(),
        'image/jpeg',
      );
      final stageFile = File(p.join(env.stageDir.path, '${stage.stageId}.jpg'));
      const jobId = '00000000-0000-4000-8000-0000000000e1';
      final seed = await seedWbCReplacingJob(
        env,
        track: track,
        jobId: jobId,
        requestId: 'wb-c-ckpt-rb-0001',
        fields: const <String, String?>{'title': '回滚检查点'},
        coverAction: TagCoverAction.set,
        stage: stage,
      );
      // Simulate a crash after ReplaceFileW with a corrupted/unknown target;
      // the backup still holds the original bytes.
      final written = await File(seed.targetPath).readAsBytes();
      await File(seed.targetPath).writeAsBytes(
        Uint8List.fromList(<int>[7, 7, 7, ...written]),
        flush: true,
      );
      expect((await env.job(jobId))!.state, 'replacing');
      expect((await env.store.getTrackFileState(track.id))!.metadataVersion, 1);

      await env.reopen();
      await env.service.recover();
      final job = (await env.job(jobId))!;
      expect(job.state, 'rolled_back');
      expect(job.errorCode, TagWriteErrorCodes.replaceFailed);
      expect(job.recovered, 1);
      await _expectFileUnchanged(
        env,
        targetFile,
        sha256: seed.originalSha256,
        bytes: seed.originalBytes,
      );
      expect(
        await env.platform.inner.fileIdentity(targetFile.path),
        seed.originalIdentity,
      );
      expect((await env.store.getTrackFileState(track.id))!.metadataVersion, 1);
      expect(File(seed.backupPath).existsSync(), isFalse);
      expect(File(seed.tempPath).existsSync(), isFalse);
      expect(await env.stage(stage.stageId), isNull);
      expect(stageFile.existsSync(), isFalse);
      expect(await env.jobs(), hasLength(1));
      expect(_leftoverWritebackFiles(env), isEmpty);

      // Second recover/idempotence.
      await env.service.recover();
      expect((await env.job(jobId))!.state, 'rolled_back');
      expect((await env.store.getTrackFileState(track.id))!.metadataVersion, 1);
      expect(
        await env.platform.inner.sha256File(targetFile.path),
        seed.originalSha256,
      );

      // The restored track can be written normally again.
      final applied = await env.service.apply(
        TagWriteRequest(
          requestId: 'wb-c-ckpt-rb-0002',
          trackId: track.id,
          baseVersion: 1,
          fields: const <String, String?>{'title': '回滚后写入'},
        ),
      );
      expect(applied.snapshot.metadataVersion, 2);
      expect(applied.snapshot.fields['title'], '回滚后写入');
      expect(applied.snapshot.coverSha256, isNull);
      final meta = await readAudioMetadataWithFrb(
        targetFile.path,
        includeCover: true,
      );
      expect(meta.title, '回滚后写入');
      expect(meta.coverBytes, isNull);
      final again = await env.scan();
      expect(again.added, 0);
      expect(again.updated, 0);
      expect(again.unchanged, 1);
    },
  );
}

Future<Uint8List> inMemoryBytes(File file) => file.readAsBytes();
