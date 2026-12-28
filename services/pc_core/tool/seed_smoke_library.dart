// Test-only helper for the installed-candidate smoke walkthrough.
//
// Seeds a real pc_core SQLite library (schema v7) plus cover cache directory
// for a directory of copied audio fixtures WITHOUT needing Flutter/FRB at
// seed time. Metadata is intentionally synthetic; playback still uses the
// real audio engine and bundled ffmpeg sidecar in the installed app.
//
// Usage (from services/pc_core, after loading scripts/env.ps1 for sqlite3.dll):
//   dart run tool/seed_smoke_library.dart <data-dir> <library-dir>
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';

Future<void> main(List<String> args) async {
  if (args.length != 2) {
    stderr.writeln(
      'usage: dart run tool/seed_smoke_library.dart <data-dir> <library-dir>',
    );
    exitCode = 64;
    return;
  }
  final dataDir = Directory(args[0]).absolute;
  final libraryDir = Directory(args[1]).absolute;
  if (!libraryDir.existsSync()) {
    stderr.writeln('library dir does not exist: ${libraryDir.path}');
    exitCode = 66;
    return;
  }
  await dataDir.create(recursive: true);
  final covers = Directory(p.join(dataDir.path, 'covers'));
  await covers.create(recursive: true);
  final dbPath = p.join(dataDir.path, 'library.sqlite');
  if (File(dbPath).existsSync()) {
    stderr.writeln('refusing to overwrite existing database: $dbPath');
    exitCode = 73;
    return;
  }

  final store = await LibraryStore.open(
    databasePath: dbPath,
    coverCacheDir: covers.path,
  );
  try {
    final root = await store.addRoot(libraryDir.path);
    final summary = await store.rescanRoot(root.id, _syntheticReader);
    final tracks = await store.listTracks();
    stdout.writeln(
      'seeded ${tracks.length} tracks (added=${summary.added}, errors=${summary.errors})',
    );
    stdout.writeln('database=$dbPath');
    for (final track in tracks) {
      stdout.writeln(
        '  ${track.title} | ${track.artist} | ${track.relativePath} | ${track.durationMs} ms',
      );
    }
  } finally {
    await store.close();
  }
}

Future<AudioMetadata> _syntheticReader(
  String absolutePath, {
  required bool includeCover,
}) async {
  final ext = p.extension(absolutePath).toLowerCase();
  final sampleRate = ext == '.opus' ? 48000 : 44100;
  // Unique, format-revealing titles make the installed-candidate walkthrough
  // evidence unambiguous (the source fixtures share the tone_* basenames).
  final title = switch (ext) {
    '.ape' => 'Smoke APE 44100',
    '.flac' => 'Smoke FLAC 44100',
    '.mp3' => 'Smoke MP3 44100',
    '.opus' => 'Smoke Opus 48000',
    _ => p.basenameWithoutExtension(absolutePath),
  };
  return AudioMetadata(
    title: title,
    artist: 'Smoke Artist',
    album: 'Installed Smoke',
    albumArtist: 'Smoke Artist',
    genre: 'Test',
    year: 2026,
    trackNumber: null,
    durationMs: 1500,
    sampleRate: sampleRate,
    channels: 2,
    bitDepth: ext == '.opus' ? null : 16,
  );
}
