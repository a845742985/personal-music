import 'dart:io';

import 'package:test/test.dart';

import 'support/harness.dart';

void main() {
  test(
    'HEAD closes the reader and repeated HEAD requests do not lock the file',
    () async {
      final harness = await startHarness();
      final token = await harness.pairAndGetToken();
      final file = File(
        '${harness.tempDir.path}${Platform.pathSeparator}alpha.mp3',
      );

      for (var i = 0; i < 100; i++) {
        final res = await harness.fetch(
          'HEAD',
          harness.streamUri('alpha.mp3'),
          headers: harness.bearer(token),
        );
        expect(res.statusCode, 200, reason: 'request ${i + 1}');
        expect(res.bodyBytes, isEmpty);
      }

      // If any HEAD left the RandomAccessFile open this throws on Windows.
      expect(file.deleteSync, returnsNormally);

      final after = await harness.fetch(
        'HEAD',
        harness.streamUri('alpha.mp3'),
        headers: harness.bearer(token),
      );
      // HEAD responses have no body; status and headers are observable.
      expect(after.statusCode, 404);
      expect(after.header('content-type'), contains('application/json'));
    },
  );

  test(
    'HEAD with a satisfiable range returns 206 headers only and no handle',
    () async {
      final harness = await startHarness();
      final token = await harness.pairAndGetToken();
      final res = await harness.fetch(
        'HEAD',
        harness.streamUri('alpha.mp3'),
        headers: <String, String>{
          ...harness.bearer(token),
          'range': 'bytes=0-3',
        },
      );

      expect(res.statusCode, 206);
      expect(res.bodyBytes, isEmpty);
      expect(res.header('content-range'), 'bytes 0-3/257');
      expect(res.header('content-length'), '4');

      final file = File(
        '${harness.tempDir.path}${Platform.pathSeparator}alpha.mp3',
      );
      expect(file.deleteSync, returnsNormally);
    },
  );

  test(
    'HEAD requires bearer auth and rejects an unsatisfiable range',
    () async {
      final harness = await startHarness();
      final token = await harness.pairAndGetToken();

      final noAuth = await harness.fetch(
        'HEAD',
        harness.streamUri('alpha.mp3'),
      );
      expect(noAuth.statusCode, 401);

      final badRange = await harness.fetch(
        'HEAD',
        harness.streamUri('alpha.mp3'),
        headers: <String, String>{
          ...harness.bearer(token),
          'range': 'bytes=999-1000',
        },
      );
      expect(badRange.statusCode, 416);
      expect(badRange.header('content-range'), 'bytes */257');
    },
  );
}
