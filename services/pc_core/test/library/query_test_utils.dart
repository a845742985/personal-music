import 'dart:io';
import 'dart:typed_data';

import 'package:pc_core/pc_core.dart';

import 'library_test_utils.dart';

/// Test fixture that seeds real temp files plus fake metadata and scans them.
class QueryFixture {
  QueryFixture._(this.f, this.root, this.reader);

  final LibraryFixture f;
  final LibraryRoot root;
  final FakeMetadataReader reader;
  int _nextSeed = 1;

  LibraryStore get store => f.store;

  Future<ScanSummary> rescan() => store.rescanRoot(root.id, reader.call);

  Future<File> addFile(
    String relativePath,
    AudioMetadata metadata, {
    int? length,
  }) async {
    final file = await f.writeAudio(
      relativePath,
      length: length ?? 10 + (reader.metadata.length * 13) % 150,
      seed: _nextSeed++,
    );
    reader.metadata[relativePath] = metadata;
    return file;
  }

  Future<void> addFiles(Map<String, AudioMetadata> metadata) async {
    for (final entry in metadata.entries) {
      await addFile(entry.key, entry.value);
    }
  }

  Future<void> addAndScan(Map<String, AudioMetadata> metadata) async {
    await addFiles(metadata);
    await rescan();
  }
}

Future<QueryFixture> createQueryFixture([
  Map<String, AudioMetadata> metadata = const <String, AudioMetadata>{},
]) async {
  final f = await createLibraryFixture();
  final root = await f.addRoot();
  final reader = FakeMetadataReader(f.rootDir);
  final fixture = QueryFixture._(f, root, reader);
  if (metadata.isNotEmpty) {
    await fixture.addAndScan(metadata);
  }
  return fixture;
}

/// Convenience constructor for test metadata.
AudioMetadata meta(
  String title, {
  String? artist,
  String? album,
  String? albumArtist,
  String? genre,
  int? year,
  int? durationMs,
  Uint8List? coverBytes,
  String? coverMime,
}) {
  return AudioMetadata(
    title: title,
    artist: artist,
    album: album,
    albumArtist: albumArtist,
    genre: genre,
    year: year,
    durationMs: durationMs,
    coverBytes: coverBytes,
    coverMime: coverMime,
  );
}
