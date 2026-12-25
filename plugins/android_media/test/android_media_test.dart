import 'package:android_media/android_media.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('fromMap parses a ready snapshot', () {
    final PlaybackSnapshot snapshot = PlaybackSnapshot.fromMap(<Object?, Object?>{
      'isPlaying': true,
      'playWhenReady': true,
      'playbackState': 'ready',
      'positionMs': 4200,
      'durationMs': 180000,
      'bufferedPositionMs': 9000,
      'queueSize': 1,
      'currentIndex': 0,
      'uri': 'file:///sdcard/Music/demo.mp3',
      'title': 'demo.mp3',
      'error': null,
    });

    expect(snapshot.isPlaying, isTrue);
    expect(snapshot.playbackState, 'ready');
    expect(snapshot.position, const Duration(milliseconds: 4200));
    expect(snapshot.duration, const Duration(milliseconds: 180000));
    expect(snapshot.bufferedPosition, const Duration(milliseconds: 9000));
    expect(snapshot.title, 'demo.mp3');
    expect(snapshot.hasMedia, isTrue);
    expect(snapshot.canSeek, isTrue);
    expect(snapshot.error, isNull);
  });

  test('negative durationMs means duration unknown', () {
    final PlaybackSnapshot snapshot = PlaybackSnapshot.fromMap(<Object?, Object?>{
      'playbackState': 'idle',
      'durationMs': -1,
    });

    expect(snapshot.duration, isNull);
    expect(snapshot.canSeek, isFalse);
    expect(snapshot.hasMedia, isFalse);
    expect(snapshot.playbackState, 'idle');
  });

  test('missing fields fall back without inventing media', () {
    final PlaybackSnapshot snapshot = PlaybackSnapshot.fromMap(
      const <Object?, Object?>{},
    );

    expect(snapshot.isPlaying, isFalse);
    expect(snapshot.playbackState, 'unknown');
    expect(snapshot.position, Duration.zero);
    expect(snapshot.queueSize, 0);
    expect(snapshot.currentIndex, -1);
    expect(snapshot.hasMedia, isFalse);
  });
}
