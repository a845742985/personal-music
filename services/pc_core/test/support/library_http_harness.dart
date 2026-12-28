import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:pm_contract/pm_contract.dart';
import 'package:test/test.dart';

import '../library/library_test_utils.dart';
import 'harness.dart';
import 'sqlite_test_setup.dart';

/// Paths used by the default library fixture, in scan/manual order.
const List<String> defaultLibraryPaths = <String>[
  '01_alpha.mp3',
  '02_beta.flac',
  '03_gamma.wav',
  '04_delta.ape',
  '05_epsilon.opus',
  '06_zeta.mp3',
  '07_eta.flac',
  '08_upper.MP3',
];

/// Deterministic synthetic bytes for the default fixture tracks.
Map<String, List<int>> defaultLibraryAudioBytes() => <String, List<int>>{
  '01_alpha.mp3': syntheticBytes(257, seed: 1),
  '02_beta.flac': syntheticBytes(128, seed: 2),
  '03_gamma.wav': syntheticBytes(96, seed: 3),
  '04_delta.ape': syntheticBytes(200, seed: 4),
  '05_epsilon.opus': syntheticBytes(64, seed: 5),
  '06_zeta.mp3': syntheticBytes(180, seed: 6),
  '07_eta.flac': syntheticBytes(150, seed: 7),
  '08_upper.MP3': syntheticBytes(140, seed: 8),
};

/// Uint8List helper (syntheticBytes returns Uint8List already).
Uint8List solidPng(int width, int height, int seed) {
  final picture = img.Image(width: width, height: height, numChannels: 3);
  img.fill(
    picture,
    color: img.ColorRgb8(
      seed % 256,
      (seed * 53 + 17) % 256,
      (seed * 97 + 41) % 256,
    ),
  );
  return img.encodePng(picture);
}

/// Metadata for the default fixture. Covers: [pngCover] for alpha (valid
/// PNG with derived variants) and opaque JPEG-like bytes for epsilon.
Map<String, AudioMetadata> defaultLibraryMetadata(Uint8List pngCover) {
  return <String, AudioMetadata>{
    '01_alpha.mp3': AudioMetadata(
      title: 'Alpha',
      artist: 'Artist A',
      album: 'Album One',
      albumArtist: 'Band A',
      genre: 'Rock',
      year: 2020,
      trackNumber: 1,
      discNumber: 1,
      durationMs: 1000,
      sampleRate: 44100,
      channels: 2,
      bitDepth: 16,
      coverBytes: pngCover,
      coverMime: 'image/png',
    ),
    '02_beta.flac': AudioMetadata(
      title: 'Beta',
      artist: 'Artist B',
      album: 'Album One',
      albumArtist: 'Band A',
      year: 2021,
      durationMs: 2000,
    ),
    '03_gamma.wav': AudioMetadata(
      title: 'Gamma',
      artist: 'Artist A',
      album: 'Album Two',
      albumArtist: 'Band A',
      year: 2019,
      durationMs: 3000,
    ),
    '04_delta.ape': AudioMetadata(title: 'Delta'),
    '05_epsilon.opus': AudioMetadata(
      title: 'Epsilon',
      artist: 'Artist C',
      album: 'Album Two',
      albumArtist: 'Band B',
      year: 2022,
      durationMs: 500,
      coverBytes: Uint8List.fromList(<int>[
        0xFF,
        0xD8,
        0xFF,
        0xE0,
        0x00,
        0x10,
        0x4A,
        0x46,
        0x49,
        0x46,
        0x00,
        0x01,
        0x01,
        0x00,
        0x00,
        0x01,
        0x00,
        0x01,
        0x00,
        0x00,
        0xFF,
        0xD9,
      ]),
      coverMime: 'image/jpeg',
    ),
    '06_zeta.mp3': AudioMetadata(
      title: 'Zeta',
      artist: 'Artist A',
      album: 'Album One',
      albumArtist: 'Band A',
      year: 2021,
      durationMs: 1500,
    ),
    '07_eta.flac': AudioMetadata(
      title: 'Eta',
      artist: 'Artist D',
      album: 'Album Three',
      albumArtist: 'Band C',
      year: 2023,
      durationMs: 2500,
    ),
    '08_upper.MP3': AudioMetadata(
      title: 'Upper',
      artist: 'Artist E',
      album: 'Album Four',
      albumArtist: 'Band D',
      year: 2024,
      durationMs: 900,
    ),
  };
}

/// Running production PcCoreServer with a real LibraryStore and real HTTP.
class LibraryHttpHarness {
  LibraryHttpHarness._({
    required this.tempDir,
    required this.rootDir,
    required this.store,
    required this.root,
    required this.server,
    required this.client,
    required this.logs,
    required this.clock,
    required this.audioBytes,
    required this.metadata,
    required this.idsByPath,
    required this.config,
    required this.databasePath,
    required this.pngCover,
  });

  final Directory tempDir;
  final Directory rootDir;
  final LibraryStore store;
  final LibraryRoot root;
  final PcCoreServer server;
  final HttpClient client;
  final List<String> logs;
  final FakeClock clock;
  final Map<String, List<int>> audioBytes;
  final Map<String, AudioMetadata> metadata;
  final Map<String, String> idsByPath;
  final ServiceConfig config;
  final String? databasePath;
  final Uint8List pngCover;

  int get port => server.port;

  String trackId(String relativePath) => idsByPath[relativePath]!;

  Uri uri(String path, [Map<String, String>? query]) => Uri(
    scheme: 'http',
    host: '127.0.0.1',
    port: port,
    path: path,
    queryParameters: (query == null || query.isEmpty) ? null : query,
  );

  Map<String, String> bearer(String token) => <String, String>{
    'authorization': 'Bearer $token',
  };

  Future<HttpResult> fetch(
    String method,
    Uri url, {
    Map<String, String> headers = const <String, String>{},
    String? body,
  }) async {
    final request = await client.openUrl(method, url);
    request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    headers.forEach((name, value) => request.headers.set(name, value));
    if (body != null) {
      final encoded = utf8.encode(body);
      if (!headers.keys.any((name) => name.toLowerCase() == 'content-type')) {
        request.headers.set(
          HttpHeaders.contentTypeHeader,
          'application/json; charset=utf-8',
        );
      }
      request.contentLength = encoded.length;
      request.add(encoded);
    } else if (method != 'GET' && method != 'HEAD') {
      request.contentLength = 0;
    }
    final response = await request.close();
    final responseBody = await response.fold<List<int>>(<int>[], (
      buffer,
      chunk,
    ) {
      buffer.addAll(chunk);
      return buffer;
    });
    final responseHeaders = <String, List<String>>{};
    response.headers.forEach((name, values) {
      responseHeaders[name.toLowerCase()] = List<String>.of(values);
    });
    return HttpResult(
      statusCode: response.statusCode,
      headers: responseHeaders,
      bodyBytes: responseBody,
    );
  }

  Future<HttpResult> pair({
    String pin = testPin,
    String deviceName = testDeviceName,
  }) {
    return fetch(
      'POST',
      uri(ApiPaths.pair),
      body: jsonEncode(<String, String>{'pin': pin, 'deviceName': deviceName}),
    );
  }

  Future<String> pairAndGetToken() async {
    final response = await pair();
    expect(response.statusCode, 201, reason: response.body);
    return PairResponse.fromJson(response.json).token;
  }

  Future<LibraryTrack> trackByPath(String relativePath) async {
    final tracks = await store.queryTracks(
      query: const TrackQuery(),
      limit: 200,
    );
    return tracks.tracks.firstWhere(
      (track) => track.relativePath == relativePath,
    );
  }
}

/// Starts a production server on 127.0.0.1 with an ephemeral port.
Future<LibraryHttpHarness> startLibraryHttpHarness({
  Map<String, AudioMetadata>? metadata,
  Map<String, List<int>>? audioBytes,
  bool inMemory = true,
  InternetAddress? remoteAddress,
  int pinTtlSeconds = defaultPinTtlSeconds,
  int maxPinAttempts = defaultMaxPinAttempts,
  int lockSeconds = defaultLockSeconds,
  Uint8List? pngCover,
}) async {
  configureSqliteForTests();
  final cover = pngCover ?? solidPng(32, 32, 11);
  final effectiveMetadata = metadata ?? defaultLibraryMetadata(cover);
  final effectiveAudio = audioBytes ?? defaultLibraryAudioBytes();
  final tempDir = Directory.systemTemp.createTempSync('pc_core_library_http_');
  final rootDir = Directory(p.join(tempDir.path, 'music'))
    ..createSync(recursive: true);
  final coverDir = p.join(tempDir.path, 'covers');
  for (final path in effectiveMetadata.keys) {
    final file = File(p.joinAll(<String>[rootDir.path, ...path.split('/')]));
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(
      effectiveAudio[path] ?? syntheticBytes(100, seed: path.length),
      flush: true,
    );
  }
  final databasePath = inMemory ? null : p.join(tempDir.path, 'library.sqlite');
  final store = inMemory
      ? await LibraryStore.openInMemory(coverCacheDir: coverDir)
      : await LibraryStore.open(
          databasePath: databasePath!,
          coverCacheDir: coverDir,
        );
  final root = await store.addRoot(rootDir.path);
  final reader = FakeMetadataReader(rootDir, metadata: effectiveMetadata);
  await store.rescanRoot(root.id, reader.call);
  final resolvedIds = <String, String>{};
  for (final track in await store.listTracks()) {
    resolvedIds[track.relativePath] = track.id;
  }
  final clock = FakeClock(DateTime.utc(2026, 12, 28, 12));
  final logs = <String>[];
  final config = ServiceConfig.embedded(
    host: '127.0.0.1',
    port: 0,
    pin: testPin,
    pinTtlSeconds: pinTtlSeconds,
    maxPinAttempts: maxPinAttempts,
    lockSeconds: lockSeconds,
  );
  final server = PcCoreServer(
    config: config,
    logSink: logs.add,
    now: () => clock.now,
    libraryStore: store,
    uploadRemoteAddressResolver: remoteAddress == null
        ? null
        : (request) => remoteAddress,
  );
  try {
    await server.start();
  } catch (_) {
    await store.close();
    tempDir.deleteSync(recursive: true);
    rethrow;
  }
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  final harness = LibraryHttpHarness._(
    tempDir: tempDir,
    rootDir: rootDir,
    store: store,
    root: root,
    server: server,
    client: client,
    logs: logs,
    clock: clock,
    audioBytes: effectiveAudio,
    metadata: effectiveMetadata,
    idsByPath: resolvedIds,
    config: config,
    databasePath: databasePath,
    pngCover: cover,
  );
  addTearDown(() async {
    client.close(force: true);
    await server.close(force: true);
    await store.close();
    try {
      tempDir.deleteSync(recursive: true);
    } on FileSystemException {
      // Best-effort cleanup.
    }
  });
  return harness;
}
