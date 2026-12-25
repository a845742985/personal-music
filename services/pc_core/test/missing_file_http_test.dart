import 'dart:io';

import 'package:pm_contract/pm_contract.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

void main() {
  test(
    'returns sanitized JSON 404 when a catalogued file disappears after startup',
    () async {
      final harness = await startHarness();
      final token = await harness.pairAndGetToken();
      final file = File(
        '${harness.tempDir.path}${Platform.pathSeparator}alpha.mp3',
      );
      file.deleteSync();

      final res = await harness.fetch(
        'GET',
        harness.streamUri('alpha.mp3'),
        headers: harness.bearer(token),
      );

      expectErrorEnvelope(res, status: 404, code: ApiErrorCodes.trackNotFound);
      expect(res.body, contains('no longer available'));
      expect(res.body, isNot(contains(harness.tempDir.path)));
      expect(res.body, isNot(contains('alpha.mp3')));
      expect(res.body, isNot(contains('FileSystemException')));
      expect(
        harness.logs
            .where((line) => line.startsWith('GET /api/stream/'))
            .single,
        startsWith('GET /api/stream/<trackId> 404 '),
      );
      for (final line in harness.logs) {
        expect(line, isNot(contains(harness.tempDir.path)));
        expect(line, isNot(contains('alpha.mp3')));
        expect(line, isNot(contains('FileSystemException')));
      }

      final again = await harness.fetch(
        'GET',
        harness.streamUri('alpha.mp3'),
        headers: <String, String>{
          ...harness.bearer(token),
          'range': 'bytes=0-3',
        },
      );
      expectErrorEnvelope(
        again,
        status: 404,
        code: ApiErrorCodes.trackNotFound,
      );
    },
  );
}
