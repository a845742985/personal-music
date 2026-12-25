import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/src/rust/api/metadata.dart' as frb;

/// Adapts the FRB metadata call (lofty in Rust) to the pc_core scanner contract.
Future<AudioMetadata> readAudioMetadataWithFrb(
  String absolutePath, {
  required bool includeCover,
}) async {
  final value = await frb.audioReadMetadata(
    path: absolutePath,
    includeCover: includeCover,
  );
  return AudioMetadata(
    title: value.title,
    artist: value.artist,
    album: value.album,
    albumArtist: value.albumArtist,
    genre: value.genre,
    year: value.year,
    trackNumber: value.trackNumber,
    discNumber: value.discNumber,
    durationMs: value.durationMs,
    sampleRate: value.sampleRate,
    channels: value.channels,
    bitDepth: value.bitDepth,
    coverBytes: value.coverBytes,
    coverMime: value.coverMime,
  );
}
