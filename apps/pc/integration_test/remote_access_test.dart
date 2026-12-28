// S3-02 PC-side remote access loopback integration (design §8).
//
// Real LibraryStore + real RemoteHostController + real HTTP + pm_client over
// 127.0.0.1 on an OS-assigned free high port (never the fixed 8765 default).
// Covers pairing (wrong PIN, one-time PIN, rotate/new PIN), library pagination/
// search/locate, albums, covers (original + 128/256/512), playlists
// (create/update/412 current/add/remove), production stream (200/206/HEAD),
// session revoke, revoke-all, stop/restart invalidating old tokens, plus
// capability checks when upload/tag services are injected.
//
// Run from the workspace (P: maps to the repository root):
//   flutter test integration_test\remote_access_test.dart -d windows --no-pub

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/home_shell.dart';
import 'package:personal_music_pc/library_prefs.dart';
import 'package:personal_music_pc/remote/remote_access_host.dart';
import 'package:personal_music_pc/remote/remote_access_prefs.dart';
import 'package:personal_music_pc/remote/remote_host_controller.dart';
import 'package:personal_music_pc/src/rust/frb_generated.dart';
import 'package:personal_music_pc/tag_write/tag_write_platform_frb.dart';
import 'package:pm_client/pm_client.dart';

import 'support/s1_03_support.dart';
import 'support/upload_ui_support.dart';

/// Valid 1x1 PNG: decodes with package:image so the cover cache also derives
/// the 128/256/512 JPEG variants exercised by the cover endpoint.
final Uint8List _pngCover = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

const Key _statusKey = Key('remote-access-status');
const Key _toggleKey = Key('remote-access-toggle');
const Key _pinKey = Key('remote-access-pin');
const Key _loopbackKey = Key('remote-access-address-loopback');

String _text(WidgetTester tester, Key key) {
  final widget = tester.widget<Text>(find.byKey(key));
  return widget.data ?? widget.textSpan?.toPlainText() ?? '';
}

String _selectableText(WidgetTester tester, Key key) {
  return tester.widget<SelectableText>(find.byKey(key)).data ?? '';
}

String _buttonText(WidgetTester tester, Key key) {
  final finder = find.descendant(
    of: find.byKey(key),
    matching: find.byType(Text),
  );
  final widget = tester.widget<Text>(finder.first);
  return widget.data ?? widget.textSpan?.toPlainText() ?? '';
}

Future<int> _findFreePort() async {
  for (var attempt = 0; attempt < 5; attempt++) {
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();
    // Avoid the shared default port so parallel runs never collide.
    if (port != 8765 && port >= 1024) return port;
  }
  throw StateError('could not find a free high port');
}

Future<void> _waitFor(
  WidgetTester tester,
  bool Function() condition, {
  String? reason,
  Duration timeout = const Duration(seconds: 20),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    if (condition()) return;
    await tester.pump(const Duration(milliseconds: 50));
  }
  fail('Timed out waiting${reason == null ? '' : ': $reason'}');
}

Future<Uint8List> _collect(Stream<List<int>> body) async {
  final builder = BytesBuilder(copy: false);
  await for (final chunk in body) {
    builder.add(chunk);
  }
  return builder.takeBytes();
}

Future<PcClientException> _expectClientError(
  Future<Object?> Function() action, {
  required int statusCode,
  required String code,
}) async {
  try {
    await action();
  } on PcClientException catch (error) {
    expect(error.statusCode, statusCode);
    expect(error.code, code);
    return error;
  }
  fail('Expected PcClientException($statusCode $code) but call succeeded.');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'real loopback host: pairing, library, covers, playlists, stream, revoke and restart',
    (WidgetTester tester) async {
      final library = await createS103Library(
        count: 6,
        covers: <int, Uint8List>{0: _pngCover, 2: _pngCover},
        coverMimes: <int, String>{0: 'image/png', 2: 'image/png'},
      );
      final prefsFile = File(p.join(library.temp.path, 'remote_access.json'));
      final prefs = FileRemoteAccessPrefsStore(prefsFile);
      final clients = <PcClient>[];
      final logs = <String>[];
      RemoteHostController? host;
      final issuedTokens = <String>[];
      try {
        final port = await _findFreePort();
        await prefs.save(
          RemoteAccessPrefs(enabled: true, port: port, allowLan: false),
        );
        host = RemoteHostController(
          store: library.store,
          prefs: prefs,
          random: Random(20261228),
          logSink: logs.add,
        );
        await host.initialize();

        expect(
          host.view.status,
          RemoteAccessStatus.running,
          reason: host.view.errorMessage,
        );
        expect(host.view.errorMessage, isNull);
        expect(host.view.enabled, isTrue);
        expect(host.view.port, port);
        expect(host.view.allowLan, isFalse);
        expect(host.view.addresses.length, 1);
        final loopback = host.view.addresses.single;
        expect(loopback.kind, RemoteAccessAddressKind.loopback);
        expect(loopback.url, 'http://127.0.0.1:$port');
        final pin = host.pin;
        expect(RegExp(r'^[0-9]{6}$').hasMatch(pin), isTrue);
        expect(host.view.pinExpiresAt, isNotNull);
        expect(host.view.pinExpiresAt!.isAfter(DateTime.now()), isTrue);
        expect(host.view.pinConsumed, isFalse);
        expect(host.view.lockedUntil, isNull);
        expect(host.view.sessions, isEmpty);
        final saved = await prefs.load();
        expect(saved.enabled, isTrue);
        expect(saved.port, port);
        expect(saved.allowLan, isFalse);
        await expectLater(
          host.saveConnectionSettings(port: port, allowLan: false),
          throwsA(isA<StateError>()),
        );

        // The running host notifies at least once per second so the PIN
        // countdown refreshes without any user action, and every view update
        // keeps port/allowLan.
        var periodicNotifies = 0;
        void countPeriodic() => periodicNotifies++;
        host.addListener(countPeriodic);
        await Future<void>.delayed(const Duration(milliseconds: 2300));
        host.removeListener(countPeriodic);
        expect(periodicNotifies, greaterThanOrEqualTo(2));
        expect(host.view.port, port);
        expect(host.view.allowLan, isFalse);

        final baseUri = Uri.parse(loopback.url);
        PcClient newClient({String? token}) {
          final client = PcClient(baseUri: baseUri, token: token);
          clients.add(client);
          return client;
        }

        final unauth = newClient();
        final info = await unauth.fetchInfo();
        expect(info.apiVersion, 's3-02');
        expect(info.capabilities.library, isTrue);
        expect(info.capabilities.playlists, isTrue);
        expect(info.capabilities.upload, isFalse);
        expect(info.capabilities.tagEdit, isFalse);
        expect(info.trackCount, 6);
        await _expectClientError(
          () => unauth.listPlaylists(),
          statusCode: 401,
          code: 'UNAUTHORIZED',
        );

        // Pairing: wrong PIN is rejected without consuming the real PIN.
        final wrongPin = pin == '000000' ? '000001' : '000000';
        await _expectClientError(
          () => unauth.pair(pin: wrongPin, deviceName: '入侵者'),
          statusCode: 401,
          code: 'PIN_INVALID',
        );

        final device1 = newClient();
        final pair1 = await device1.pair(pin: pin, deviceName: 'Pixel 9');
        issuedTokens.add(pair1.token);
        expect(pair1.tokenType, 'Bearer');
        expect(pair1.token.length, 43);
        device1.setToken(pair1.token);

        // One-time PIN: reusing it fails as already used.
        await _expectClientError(
          () => newClient().pair(pin: pin, deviceName: '重复设备'),
          statusCode: 401,
          code: 'PIN_ALREADY_USED',
        );

        await _waitFor(
          tester,
          () => host!.pinConsumed && host.view.sessions.length == 1,
          reason: 'host snapshot sees the first paired session',
        );
        expect(host.view.sessions.single.deviceName, 'Pixel 9');
        expect(host.view.sessions.single.id, isNotEmpty);
        expect(host.view.sessions.single.id, isNot(pair1.token));
        expect(pair1.token.contains(host.view.sessions.single.id), isFalse);
        expect(host.view.port, port);
        expect(host.view.allowLan, isFalse);
        expect((await device1.listPlaylists()), isEmpty);

        // Rotate PIN: new PIN pairs the second device; old token stays valid.
        final oldPin = host.pin;
        await host.rotatePin();
        expect(RegExp(r'^[0-9]{6}$').hasMatch(host.pin), isTrue);
        expect(host.pin, isNot(oldPin));
        expect(host.view.pinConsumed, isFalse);
        expect(host.view.pinExpiresAt!.isAfter(DateTime.now()), isTrue);
        expect(host.view.sessions.length, 1);

        final device2 = newClient();
        final pair2 = await device2.pair(pin: host.pin, deviceName: '办公室平板');
        issuedTokens.add(pair2.token);
        device2.setToken(pair2.token);
        await _waitFor(
          tester,
          () => host!.view.sessions.length == 2 && host.view.pinConsumed,
          reason: 'host snapshot sees the second paired session',
        );
        expect(
          host.view.sessions.map((session) => session.deviceName),
          <String>['Pixel 9', '办公室平板'],
        );
        expect(host.view.port, port);
        expect(host.view.allowLan, isFalse);
        expect(await device1.listPlaylists(), isEmpty);

        // Library pagination over the custom order, search and locate.
        final paged = <String>[];
        final titlesById = <String, String>{};
        String? cursor;
        var pages = 0;
        do {
          final page = await device1.queryTracks(limit: 2, cursor: cursor);
          pages++;
          expect(page.total, 6);
          for (final track in page.tracks) {
            paged.add(track.trackId);
            titlesById[track.trackId] = track.title;
          }
          cursor = page.nextCursor;
        } while (cursor != null && pages < 10);
        expect(pages, 3);
        expect(paged, library.tracks.map((track) => track.id).toList());
        for (final track in library.tracks) {
          expect(titlesById[track.id], track.title);
        }

        final search = await device1.queryTracks(search: '静音艺人 1');
        expect(search.total, 3);
        expect(search.tracks.length, 3);
        for (final track in search.tracks) {
          expect(track.artist, '静音艺人 1');
        }

        final target = library.tracks[3];
        final located = await device1.queryTracks(locate: target.id, limit: 2);
        expect(located.total, 6);
        expect(located.anchorIndex, isNotNull);
        expect(located.tracks[located.anchorIndex!].trackId, target.id);
        final trackDto = await device1.getTrack(target.id);
        expect(trackDto?.title, target.title);
        expect(await device1.getTrack('missing-track-id'), isNull);

        // Albums and covers (original PNG + derived 128/256/512 JPEG).
        final albums = await device1.listAlbums();
        expect(albums.length, 2);
        expect(
          albums.map((album) => album.album),
          unorderedEquals(<String>['测试专辑 1', '测试专辑 2']),
        );
        expect(albums.every((album) => album.trackCount == 3), isTrue);
        final coverSha = crypto.sha256.convert(_pngCover).toString();
        expect(albums.any((album) => album.coverSha256 == coverSha), isTrue);

        final coverTrack = library.tracks[0];
        final original = await device1.getCover(coverTrack.id);
        expect(original, isNotNull);
        expect(original!.mimeType, 'image/png');
        expect(original.bytes, _pngCover);
        expect(original.etag, contains(coverSha));
        for (final size in <int>[128, 256, 512]) {
          final variant = await device1.getCover(coverTrack.id, size: size);
          expect(variant, isNotNull, reason: 'cover size $size');
          expect(variant!.mimeType, 'image/jpeg', reason: 'cover size $size');
          expect(variant.bytes, isNotEmpty, reason: 'cover size $size');
          expect(variant.etag, contains('$coverSha-$size'));
        }
        expect(await device1.getCover('missing-track-id'), isNull);

        // Playlists: create, list, update, stale 412 with current, add, remove.
        final trackIds = library.tracks
            .map((track) => track.id)
            .toList(growable: false);
        final created = await device1.createPlaylist(
          idempotencyKey: 'remote-create-0001',
          name: '公路旅行',
          description: '测试歌单',
          trackIds: <String>[trackIds[0], trackIds[1]],
        );
        expect(created.version, 1);
        expect(created.name, '公路旅行');
        expect(created.description, '测试歌单');
        expect(created.trackCount, 2);
        expect(created.items.map((item) => item.trackId), <String>[
          trackIds[0],
          trackIds[1],
        ]);
        final summaries = await device1.listPlaylists();
        expect(summaries.length, 1);
        expect(summaries.single.id, created.id);

        final updated = await device1.updatePlaylist(
          playlistId: created.id,
          idempotencyKey: 'remote-update-0001',
          expectedVersion: 1,
          name: '公路旅行 2',
          description: '更新后的描述',
        );
        expect(updated.version, 2);
        expect(updated.name, '公路旅行 2');
        expect(updated.trackCount, 2);

        final conflict = await _expectClientError(
          () => device1.updatePlaylist(
            playlistId: created.id,
            idempotencyKey: 'remote-update-stale',
            expectedVersion: 1,
            name: '过期更新',
            description: '过期',
          ),
          statusCode: 412,
          code: 'PRECONDITION_FAILED',
        );
        expect(conflict.currentPlaylist, isNotNull);
        expect(conflict.currentPlaylist!.version, 2);
        expect(conflict.currentPlaylist!.name, '公路旅行 2');

        final added = await device1.addPlaylistTracks(
          playlistId: created.id,
          idempotencyKey: 'remote-add-0001',
          expectedVersion: 2,
          trackIds: <String>[trackIds[2]],
        );
        expect(added.version, 3);
        expect(added.trackCount, 3);
        expect(added.items.map((item) => item.trackId), <String>[
          trackIds[0],
          trackIds[1],
          trackIds[2],
        ]);

        final removed = await device1.removePlaylistTracks(
          playlistId: created.id,
          idempotencyKey: 'remote-remove-0001',
          expectedVersion: 3,
          trackIds: <String>[trackIds[0]],
        );
        expect(removed.version, 4);
        expect(removed.trackCount, 2);
        expect(removed.items.map((item) => item.trackId), <String>[
          trackIds[1],
          trackIds[2],
        ]);
        final detail = await device1.getPlaylist(created.id);
        expect(detail?.version, 4);
        expect(await device1.getPlaylist('missing-playlist-id'), isNull);

        // Production stream: 200 full, 206 range, HEAD, unknown 404.
        final streamTrack = library.tracks[0];
        final fileBytes = await File(library.pathFor(streamTrack))
            .readAsBytes();
        final fileLength = fileBytes.length;
        final full = await device1.openStream(streamTrack.id);
        expect(full.statusCode, 200);
        expect(full.contentLength, fileLength);
        expect(full.contentType, 'audio/wav');
        expect(full.etag, isNotEmpty);
        expect(await _collect(full.body), fileBytes);

        final range = await device1.openStream(
          streamTrack.id,
          rangeStart: 10,
          rangeEnd: 29,
        );
        expect(range.statusCode, 206);
        expect(range.contentLength, 20);
        expect(range.contentRange, 'bytes 10-29/$fileLength');
        expect(await _collect(range.body), fileBytes.sublist(10, 30));

        final head = await device1.openStream(streamTrack.id, head: true);
        expect(head.statusCode, 200);
        expect(head.contentLength, fileLength);
        expect(head.contentType, 'audio/wav');
        expect(head.etag, full.etag);
        expect(await _collect(head.body), isEmpty);

        await _expectClientError(
          () => device1.openStream('missing-track-id'),
          statusCode: 404,
          code: 'TRACK_NOT_FOUND',
        );

        // Revoke one session: only its token stops working.
        final firstSession = host.view.sessions.firstWhere(
          (session) => session.deviceName == 'Pixel 9',
        );
        await host.revokeSession(firstSession.id);
        expect(
          host.view.sessions.map((session) => session.deviceName),
          <String>['办公室平板'],
        );
        await _expectClientError(
          () => device1.listPlaylists(),
          statusCode: 401,
          code: 'UNAUTHORIZED',
        );
        final remainingPlaylists = await device2.listPlaylists();
        expect(remainingPlaylists.length, 1);
        expect(remainingPlaylists.single.id, created.id);

        // Revoke all: the remaining token stops working too.
        await host.revokeAllSessions();
        expect(host.view.sessions, isEmpty);
        await _expectClientError(
          () => device2.listAlbums(),
          statusCode: 401,
          code: 'UNAUTHORIZED',
        );

        // A fresh PIN pairs a third device; then stop/restart invalidates it.
        await host.rotatePin();
        final thirdPin = host.pin;
        final device3 = newClient();
        final pair3 = await device3.pair(pin: thirdPin, deviceName: '客厅音箱');
        issuedTokens.add(pair3.token);
        device3.setToken(pair3.token);
        expect((await device3.listAlbums()).length, 2);
        final staleToken = pair3.token;
        await _waitFor(
          tester,
          () => host!.view.sessions.any(
            (session) => session.deviceName == '客厅音箱',
          ),
          reason: 'third session visible',
        );

        for (final client in clients) {
          client.close();
        }
        clients.clear();

        await host.stop();
        expect(host.view.status, RemoteAccessStatus.stopped);
        expect(host.view.enabled, isFalse);
        expect(host.view.pin, isEmpty);
        expect(host.view.addresses, isEmpty);
        expect(host.view.sessions, isEmpty);
        expect(host.view.errorMessage, isNull);
        expect(host.view.port, port);
        expect(host.view.allowLan, isFalse);
        final stoppedPrefs = await prefs.load();
        expect(stoppedPrefs.enabled, isFalse);
        expect(stoppedPrefs.port, port);

        await host.start();
        expect(
          host.view.status,
          RemoteAccessStatus.running,
          reason: host.view.errorMessage,
        );
        expect(host.view.enabled, isTrue);
        expect(host.view.addresses.single.url, 'http://127.0.0.1:$port');
        expect(RegExp(r'^[0-9]{6}$').hasMatch(host.pin), isTrue);
        expect(host.view.sessions, isEmpty);
        expect(host.view.port, port);
        expect(host.view.allowLan, isFalse);
        expect((await prefs.load()).enabled, isTrue);

        // Old token from before the restart is unknown to the new server.
        final staleClient = newClient(token: staleToken);
        await _expectClientError(
          () => staleClient.listPlaylists(),
          statusCode: 401,
          code: 'UNAUTHORIZED',
        );
        final device4 = newClient();
        final pair4 = await device4.pair(pin: host.pin, deviceName: '重启后的设备');
        issuedTokens.add(pair4.token);
        device4.setToken(pair4.token);
        expect((await device4.fetchInfo()).trackCount, 6);
        expect((await device4.listAlbums()).length, 2);

        // Logs never contain tokens, the temporary library path or PINs.
        expect(logs, isNotEmpty);
        for (final line in logs) {
          for (final token in issuedTokens) {
            expect(line.contains(token), isFalse, reason: 'log leaked a token');
          }
          expect(
            line.contains(library.temp.path),
            isFalse,
            reason: 'log leaked a filesystem path',
          );
          expect(line.contains('Pixel 9'), isFalse);
        }

        // dispose cancels the 1-second timer and closes the listener.
        for (final client in clients) {
          client.close();
        }
        clients.clear();
        var postDisposeNotifies = 0;
        void countPostDispose() => postDisposeNotifies++;
        host.addListener(countPostDispose);
        host.dispose();
        await Future<void>.delayed(const Duration(milliseconds: 1300));
        expect(postDisposeNotifies, 0);
        var refused = false;
        final connectDeadline = DateTime.now().add(const Duration(seconds: 3));
        while (DateTime.now().isBefore(connectDeadline)) {
          try {
            final socket = await Socket.connect(
              InternetAddress.loopbackIPv4,
              port,
              timeout: const Duration(milliseconds: 200),
            );
            socket.destroy();
          } on SocketException {
            refused = true;
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        expect(refused, isTrue, reason: 'dispose closes the listening socket');
      } finally {
        for (final client in clients) {
          client.close();
        }
        final controller = host;
        if (controller != null) {
          try {
            if (!controller.isStopped) await controller.stop();
          } catch (_) {
            // Best-effort cleanup.
          }
          controller.dispose();
        }
        await library.dispose();
      }
    },
  );

  testWidgets(
    'production host advertises upload/tagEdit capabilities and mounts upload routes',
    (WidgetTester tester) async {
      await RustLib.init();
      final library = await createS103Library(count: 2);
      final prefs = FileRemoteAccessPrefsStore(
        File(p.join(library.temp.path, 'remote_access.json')),
      );
      final uploadPlatform = LocalUploadPlatform();
      final uploadService = UploadService(
        store: library.store,
        platform: uploadPlatform,
        metadataReader: uploadUiTestMetadata,
      );
      final tagWriteService = TagWriteService(
        store: library.store,
        platform: const FrbTagWritePlatform(),
        coverStageDir: p.join(library.temp.path, 'cover-stages'),
      );
      final logs = <String>[];
      final clients = <PcClient>[];
      RemoteHostController? host;
      try {
        final port = await _findFreePort();
        host = RemoteHostController(
          store: library.store,
          prefs: prefs,
          uploadService: uploadService,
          tagWriteService: tagWriteService,
          random: Random(20261229),
          logSink: logs.add,
        );
        // Default is disabled: initialize() loads prefs without starting.
        await host.initialize();
        expect(host.view.status, RemoteAccessStatus.stopped);
        expect(host.view.enabled, isFalse);
        expect(host.view.sessions, isEmpty);
        expect(host.view.port, defaultRemoteAccessPort);
        expect(host.view.allowLan, isFalse);

        await expectLater(
          host.saveConnectionSettings(port: 0, allowLan: false),
          throwsA(isA<ArgumentError>()),
        );
        await expectLater(
          host.saveConnectionSettings(port: 65536, allowLan: false),
          throwsA(isA<ArgumentError>()),
        );
        expect(host.view.port, defaultRemoteAccessPort);
        expect((await prefs.load()).enabled, isFalse);

        // allowLan is persisted and survives subsequent view updates.
        await host.saveConnectionSettings(port: port, allowLan: true);
        expect(host.view.port, port);
        expect(host.view.allowLan, isTrue);
        expect((await prefs.load()).allowLan, isTrue);
        expect((await prefs.load()).enabled, isFalse);
        await host.saveConnectionSettings(port: port, allowLan: false);
        expect(host.view.port, port);
        expect(host.view.allowLan, isFalse);
        expect((await prefs.load()).allowLan, isFalse);

        await host.saveConnectionSettings(port: port, allowLan: false);
        expect(host.view.port, port);
        expect((await prefs.load()).port, port);
        expect((await prefs.load()).enabled, isFalse);
        await host.start();
        expect(
          host.view.status,
          RemoteAccessStatus.running,
          reason: host.view.errorMessage,
        );
        final client = PcClient(
          baseUri: Uri.parse(host.view.addresses.single.url),
        );
        clients.add(client);
        final info = await client.fetchInfo();
        expect(info.capabilities.library, isTrue);
        expect(info.capabilities.playlists, isTrue);
        expect(info.capabilities.upload, isTrue);
        expect(info.capabilities.tagEdit, isTrue);
        expect(info.trackCount, 2);

        final pairing = await client.pair(pin: host.pin, deviceName: '能力检查设备');
        client.setToken(pairing.token);
        // The upload route is mounted: an authenticated malformed init reaches
        // its handler (400 INVALID_REQUEST) rather than a 404 route miss.
        final http = HttpClient();
        try {
          final request = await http.postUrl(
            Uri.parse('${host.view.addresses.single.url}/api/upload/init'),
          );
          request.headers.set(
            HttpHeaders.authorizationHeader,
            'Bearer ${pairing.token}',
          );
          request.headers.contentType = ContentType.json;
          request.write('{}');
          final response = await request.close();
          await response.drain<void>();
          expect(response.statusCode, 400);
        } finally {
          http.close(force: true);
        }

        // Stopped host: a port already bound by another listener fails with a
        // safe message (no port details, path or raw exception text).
        for (final closed in clients) {
          closed.close();
        }
        clients.clear();
        await host.stop();
        expect(host.view.status, RemoteAccessStatus.stopped);
        final blocker = await ServerSocket.bind(
          InternetAddress.loopbackIPv4,
          port,
        );
        try {
          await host.start();
          expect(host.view.status, RemoteAccessStatus.failed);
          expect(host.view.errorMessage, '端口已被占用，请更换端口后重试。');
          expect(host.view.errorMessage!.contains('$port'), isFalse);
          expect(host.view.errorMessage!.contains(library.temp.path), isFalse);
          expect(host.view.pin, isEmpty);
          expect(host.view.addresses, isEmpty);
          expect(host.view.sessions, isEmpty);
          expect(host.view.enabled, isTrue);
          expect(host.view.port, port);
          expect(host.view.allowLan, isFalse);
          expect((await prefs.load()).enabled, isTrue);
        } finally {
          await blocker.close();
        }

        // failed is editable and retryable: save (still failed), then start.
        await host.saveConnectionSettings(port: port, allowLan: false);
        expect(host.view.status, RemoteAccessStatus.failed);
        expect(host.view.port, port);
        expect(host.view.allowLan, isFalse);
        await host.start();
        expect(
          host.view.status,
          RemoteAccessStatus.running,
          reason: host.view.errorMessage,
        );
        expect(host.view.errorMessage, isNull);
        expect(host.view.sessions, isEmpty);
        expect(host.view.addresses.single.url, 'http://127.0.0.1:$port');
      } finally {
        for (final client in clients) {
          client.close();
        }
        final controller = host;
        if (controller != null) {
          try {
            if (!controller.isStopped) await controller.stop();
          } catch (_) {}
          controller.dispose();
        }
        await library.dispose();
      }
    },
  );
  testWidgets(
    'HomeShell creates the host from the factory, renders the settings section and disposes it on unmount',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final library = await createS103Library(count: 2);
      final viewPrefs = LibraryPrefsStore(
        File(p.join(library.temp.path, 'library_view.json')),
      );
      final remotePrefs = FileRemoteAccessPrefsStore(
        File(p.join(library.temp.path, 'remote_access.json')),
      );
      final port = await _findFreePort();
      await remotePrefs.save(
        RemoteAccessPrefs(enabled: false, port: port, allowLan: false),
      );
      final logs = <String>[];
      RemoteHostController? createdHost;
      var factoryCalls = 0;
      String? factoryDataDir;
      LibraryStore? factoryStore;
      UploadService? factoryUploadService;

      RemoteAccessHost factory({
        required LibraryStore store,
        required UploadService? uploadService,
        required String dataDir,
      }) {
        factoryCalls++;
        factoryStore = store;
        factoryUploadService = uploadService;
        factoryDataDir = dataDir;
        final host = RemoteHostController(
          store: store,
          prefs: remotePrefs,
          random: Random(20261230),
          logSink: logs.add,
        );
        createdHost = host;
        return host;
      }

      try {
        await tester.pumpWidget(
          MaterialApp(
            home: HomeShell(
              storeFactory: () async => library.store,
              prefsStore: viewPrefs,
              audioBackend: FakeAudioBackend(),
              remoteAccessFactory: factory,
            ),
          ),
        );
        await _waitFor(
          tester,
          () => find.byKey(const Key('nav-settings')).evaluate().isNotEmpty,
          reason: 'HomeShell loads the library',
        );
        expect(factoryCalls, 1);
        expect(factoryStore, same(library.store));
        expect(factoryUploadService, isNull);
        expect(factoryDataDir, isNotNull);
        expect(factoryDataDir, isNotEmpty);
        final host = createdHost!;
        await _waitFor(
          tester,
          () => host.isStopped && host.view.port == port,
          reason: 'host initialize loads the persisted disabled state',
        );
        expect(host.isRunning, isFalse);
        expect(host.view.enabled, isFalse);
        expect(host.view.addresses, isEmpty);

        await tester.tap(find.byKey(const Key('nav-settings')));
        await _waitFor(
          tester,
          () => find.byKey(const Key('settings-page')).evaluate().isNotEmpty,
          reason: 'settings opens',
        );
        await _waitFor(
          tester,
          () => find
              .byKey(const Key('remote-access-section'))
              .evaluate()
              .isNotEmpty,
          reason: 'remote section visible',
        );
        expect(_text(tester, _statusKey), '状态：已关闭');
        expect(find.byKey(_pinKey), findsNothing);

        await tester.ensureVisible(find.byKey(_toggleKey));
        await tester.pump();
        await tester.tap(find.byKey(_toggleKey));
        await _waitFor(
          tester,
          () => host.isRunning,
          reason: 'settings toggle starts the real host',
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(_text(tester, _statusKey), '状态：运行中');
        expect(_selectableText(tester, _pinKey), host.pin);
        expect(_selectableText(tester, _loopbackKey), 'http://127.0.0.1:$port');
        expect(_buttonText(tester, _toggleKey), '停止远程访问');
        expect((await remotePrefs.load()).enabled, isTrue);

        final client = PcClient(baseUri: Uri.parse('http://127.0.0.1:$port'));
        try {
          final info = await client.fetchInfo();
          expect(info.capabilities.library, isTrue);
          expect(info.trackCount, 2);
        } finally {
          client.close();
        }

        await tester.ensureVisible(find.byKey(_toggleKey));
        await tester.pump();
        await tester.tap(find.byKey(_toggleKey));
        await _waitFor(
          tester,
          () => host.isStopped,
          reason: 'settings toggle stops the real host',
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(_text(tester, _statusKey), '状态：已关闭');
        expect((await remotePrefs.load()).enabled, isFalse);

        // Start again, then unmount HomeShell: it must dispose the host
        // (timer cancelled, listener closed, listening socket closed).
        await tester.ensureVisible(find.byKey(_toggleKey));
        await tester.pump();
        await tester.tap(find.byKey(_toggleKey));
        await _waitFor(
          tester,
          () => host.isRunning,
          reason: 'host restarts for the unmount check',
        );
        var afterUnmountNotifies = 0;
        void countAfterUnmount() => afterUnmountNotifies++;
        host.addListener(countAfterUnmount);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 1300));
        expect(afterUnmountNotifies, 0);
        var refused = false;
        final deadline = DateTime.now().add(const Duration(seconds: 3));
        while (DateTime.now().isBefore(deadline)) {
          try {
            final socket = await Socket.connect(
              InternetAddress.loopbackIPv4,
              port,
              timeout: const Duration(milliseconds: 200),
            );
            socket.destroy();
          } on SocketException {
            refused = true;
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        expect(refused, isTrue, reason: 'HomeShell dispose closes the host');
      } finally {
        final host = createdHost;
        if (host != null) {
          try {
            if (!host.isStopped) await host.stop();
          } catch (_) {
            // Best-effort cleanup.
          }
          host.dispose();
        }
        await library.dispose();
      }
    },
  );
}
