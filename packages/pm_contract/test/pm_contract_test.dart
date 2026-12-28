import 'dart:convert';

import 'package:pm_contract/pm_contract.dart';
import 'package:test/test.dart';

String _tokens(int length, [String fill = 'A']) =>
    List.filled(length, fill).join();

void main() {
  group('ApiPaths', () {
    test('exposes the S0-06 endpoint paths', () {
      expect(ApiPaths.info, '/api/info');
      expect(ApiPaths.pair, '/api/pair');
      expect(ApiPaths.streamPrefix, '/api/stream/');
      expect(ApiPaths.stream('alpha.mp3'), '/api/stream/alpha.mp3');
      expect(ApiPaths.uploadInit, '/api/upload/init');
      expect(ApiPaths.uploadPrefix, '/api/upload/');
    });

    test('builds upload endpoint paths with an encoded task id', () {
      const taskId = '8f0c1a2b-3c4d-4e5f-8a6b-7c8d9e0f1a2b';
      expect(ApiPaths.uploadChunk(taskId), '/api/upload/$taskId/chunk');
      expect(
        ApiPaths.uploadChunk(taskId, offset: 42),
        '/api/upload/$taskId/chunk?offset=42',
      );
      expect(ApiPaths.uploadStatus(taskId), '/api/upload/$taskId/status');
      expect(ApiPaths.uploadComplete(taskId), '/api/upload/$taskId/complete');
      expect(ApiPaths.uploadAbort(taskId), '/api/upload/$taskId/abort');
      expect(ApiPaths.uploadChunkTemplate, '/api/upload/<taskId>/chunk');
      expect(ApiPaths.uploadStatusTemplate, '/api/upload/<taskId>/status');
      expect(ApiPaths.uploadCompleteTemplate, '/api/upload/<taskId>/complete');
      expect(ApiPaths.uploadAbortTemplate, '/api/upload/<taskId>/abort');
      final encoded = ApiPaths.uploadStatus('a b');
      expect(encoded, '/api/upload/a%20b/status');
      expect(encoded.split('/'), hasLength(5));
    });

    test('stream() percent-encodes the track id as one path segment', () {
      const trackId = '曲目 一 #1?.mp3';
      final path = ApiPaths.stream(trackId);

      expect(path, startsWith(ApiPaths.streamPrefix));
      expect(path, isNot(contains(' ')));
      expect(path, isNot(contains('#')));
      expect(path, isNot(contains('?')));
      expect(path.split('/'), hasLength(4)); // '', 'api', 'stream', <id>
      expect(Uri.parse(path).pathSegments.last, trackId);
    });
  });

  group('ApiMetadata and token shape', () {
    test('advertises the probe contract', () {
      expect(ApiMetadata.serviceName, 'personal-music-pc-core');
      expect(ApiMetadata.apiVersion, 's2-05');
      expect(ApiMetadata.bearerScheme, 'Bearer');
    });

    test('accepts exactly 43 unpadded base64url characters', () {
      expect(pairingTokenRegExp.hasMatch(_tokens(43)), isTrue);
      expect(
        pairingTokenRegExp.hasMatch(
          'abcDEF0123456789_-abcDEF0123456789_-abcDEF0',
        ),
        isTrue,
      );
      expect(pairingTokenRegExp.hasMatch(_tokens(42)), isFalse);
      expect(pairingTokenRegExp.hasMatch('${_tokens(43)}='), isFalse);
      expect(pairingTokenRegExp.hasMatch('${_tokens(42)}+'), isFalse);
      expect(pairingTokenRegExp.hasMatch('${_tokens(42)}/'), isFalse);
      expect(pairingTokenRegExp.hasMatch('${_tokens(42)} '), isFalse);
    });
  });

  group('ApiErrorCodes and ApiErrorEnvelope', () {
    test('defines the error codes used by the S0-06 probe', () {
      const codes = <String>[
        ApiErrorCodes.invalidRequest,
        ApiErrorCodes.payloadTooLarge,
        ApiErrorCodes.unauthorized,
        ApiErrorCodes.pinInvalid,
        ApiErrorCodes.pinExpired,
        ApiErrorCodes.pinAlreadyUsed,
        ApiErrorCodes.pinLocked,
        ApiErrorCodes.notFound,
        ApiErrorCodes.methodNotAllowed,
        ApiErrorCodes.trackNotFound,
        ApiErrorCodes.rangeNotSatisfiable,
        ApiErrorCodes.internalError,
        ApiErrorCodes.uploadInvalidFileName,
        ApiErrorCodes.uploadForbiddenRemote,
        ApiErrorCodes.uploadNotFound,
        ApiErrorCodes.uploadRequestConflict,
        ApiErrorCodes.uploadStateConflict,
        ApiErrorCodes.uploadDirUnavailable,
        ApiErrorCodes.uploadIncomplete,
        ApiErrorCodes.uploadRequestInProgress,
        ApiErrorCodes.uploadExpired,
        ApiErrorCodes.lengthRequired,
        ApiErrorCodes.uploadUnsupportedMedia,
        ApiErrorCodes.uploadOffsetMismatch,
        ApiErrorCodes.uploadChecksumMismatch,
        ApiErrorCodes.uploadIoError,
        ApiErrorCodes.uploadInsufficientSpace,
      ];
      expect(codes.toSet(), hasLength(codes.length));
      expect(codes, everyElement(matches(RegExp(r'^[A-Z_]+$'))));
    });

    test('serializes the uniform error envelope', () {
      const envelope = ApiErrorEnvelope(
        code: ApiErrorCodes.pinInvalid,
        message: 'The PIN is incorrect.',
      );

      expect(envelope.toJson(), <String, Object?>{
        'error': <String, Object?>{
          'code': 'PIN_INVALID',
          'message': 'The PIN is incorrect.',
        },
      });
      expect(
        jsonEncode(envelope.toJson()),
        '{"error":{"code":"PIN_INVALID","message":"The PIN is incorrect."}}',
      );
    });

    test('round-trips and rejects malformed envelopes', () {
      const envelope = ApiErrorEnvelope(
        code: ApiErrorCodes.rangeNotSatisfiable,
        message: 'The requested byte range is not satisfiable.',
      );
      final decoded = jsonDecode(jsonEncode(envelope.toJson()));
      final parsed = ApiErrorEnvelope.fromJson(decoded);

      expect(parsed.code, envelope.code);
      expect(parsed.message, envelope.message);

      for (final invalid in <Object?>[
        null,
        <String, Object?>{},
        <String, Object?>{'error': 'nope'},
        <String, Object?>{
          'error': <String, Object?>{'code': '', 'message': 'x'},
        },
        <String, Object?>{
          'error': <String, Object?>{'code': 'X', 'message': ''},
        },
        <String, Object?>{
          'error': <String, Object?>{'code': 7, 'message': 'x'},
        },
      ]) {
        expect(() => ApiErrorEnvelope.fromJson(invalid), throwsFormatException);
      }
    });
  });

  group('PairRequest', () {
    test('parses a valid body, trims deviceName, and keeps pin exact', () {
      final request = PairRequest.fromJson(<String, Object?>{
        'pin': ' 742913 ',
        'deviceName': '  Pixel 8  ',
      });

      expect(request.pin, ' 742913 ');
      expect(request.deviceName, 'Pixel 8');
      expect(request.toJson(), <String, Object?>{
        'pin': ' 742913 ',
        'deviceName': 'Pixel 8',
      });
    });

    test('accepts values at the length limits', () {
      final request = PairRequest.fromJson(<String, Object?>{
        'pin': _tokens(maxPinLength, '7'),
        'deviceName': ' ${_tokens(maxDeviceNameLength, 'd')} ',
      });
      expect(request.pin, hasLength(maxPinLength));
      expect(request.deviceName, hasLength(maxDeviceNameLength));
    });

    test('rejects missing, empty, or oversized fields', () {
      final invalidBodies = <Object?>[
        null,
        'not an object',
        <Object?>[],
        <String, Object?>{},
        <String, Object?>{'deviceName': 'Pixel'},
        <String, Object?>{'pin': '742913'},
        <String, Object?>{'pin': '', 'deviceName': 'Pixel'},
        <String, Object?>{'pin': 742913, 'deviceName': 'Pixel'},
        <String, Object?>{
          'pin': _tokens(maxPinLength + 1),
          'deviceName': 'Pixel',
        },
        <String, Object?>{'pin': '742913', 'deviceName': ''},
        <String, Object?>{'pin': '742913', 'deviceName': '   '},
        <String, Object?>{'pin': '742913', 'deviceName': 8},
        <String, Object?>{
          'pin': '742913',
          'deviceName': _tokens(maxDeviceNameLength + 1, 'd'),
        },
      ];

      for (final body in invalidBodies) {
        expect(() => PairRequest.fromJson(body), throwsFormatException);
      }
    });
  });

  group('PairResponse', () {
    test('round-trips a 43-character token with the Bearer token type', () {
      final token = _tokens(43);
      final response = PairResponse(token: token);

      expect(response.tokenType, 'Bearer');
      expect(response.toJson(), <String, Object?>{
        'token': token,
        'tokenType': 'Bearer',
      });
      final parsed = PairResponse.fromJson(
        jsonDecode(jsonEncode(response.toJson())),
      );
      expect(parsed.token, token);
      expect(parsed.tokenType, 'Bearer');
    });

    test('rejects malformed tokens and token types', () {
      final invalidBodies = <Object?>[
        null,
        <Object?>[],
        <String, Object?>{},
        <String, Object?>{'token': _tokens(42), 'tokenType': 'Bearer'},
        <String, Object?>{'token': '${_tokens(43)}=', 'tokenType': 'Bearer'},
        <String, Object?>{'token': _tokens(43, '+'), 'tokenType': 'Bearer'},
        <String, Object?>{'token': _tokens(43), 'tokenType': 'Basic'},
        <String, Object?>{'token': _tokens(43), 'tokenType': 1},
        <String, Object?>{'token': 43, 'tokenType': 'Bearer'},
      ];

      for (final body in invalidBodies) {
        expect(() => PairResponse.fromJson(body), throwsFormatException);
      }
    });
  });

  group('ServerInfo', () {
    test('serializes exactly the non-sensitive capability fields', () {
      const info = ServerInfo(
        service: ApiMetadata.serviceName,
        version: ApiMetadata.serviceVersion,
        apiVersion: ApiMetadata.apiVersion,
        capabilities: ServerCapabilities(),
        trackCount: 2,
      );

      final json = info.toJson();
      expect(json.keys.toSet(), <String>{
        'service',
        'version',
        'apiVersion',
        'capabilities',
        'trackCount',
      });
      expect(json['capabilities'], <String, Object?>{
        'pairing': true,
        'bearerAuth': true,
        'byteRanges': true,
        'etag': true,
        'upload': false,
        'tagEdit': false,
      });

      final parsed = ServerInfo.fromJson(jsonDecode(jsonEncode(json)));
      expect(parsed.service, ApiMetadata.serviceName);
      expect(parsed.version, ApiMetadata.serviceVersion);
      expect(parsed.apiVersion, ApiMetadata.apiVersion);
      expect(parsed.trackCount, 2);
      expect(parsed.capabilities.etag, isTrue);
      expect(parsed.capabilities.upload, isFalse);
      expect(parsed.capabilities.tagEdit, isFalse);
    });

    test('accepts new capabilities and defaults missing ones to false', () {
      final current = ServerCapabilities.fromJson(<String, Object?>{
        'pairing': true,
        'bearerAuth': true,
        'byteRanges': true,
        'etag': true,
        'upload': true,
        'tagEdit': false,
      });
      expect(current.upload, isTrue);
      expect(current.tagEdit, isFalse);
      final legacy = ServerCapabilities.fromJson(<String, Object?>{
        'pairing': true,
        'bearerAuth': true,
        'byteRanges': true,
        'etag': true,
      });
      expect(legacy.upload, isFalse);
      expect(legacy.tagEdit, isFalse);
      for (final bad in <Object?>[1, 'yes']) {
        expect(
          () => ServerCapabilities.fromJson(<String, Object?>{
            'pairing': true,
            'bearerAuth': true,
            'byteRanges': true,
            'etag': true,
            'upload': bad,
          }),
          throwsFormatException,
        );
      }
    });

    test('rejects malformed info and capability values', () {
      final valid = <String, Object?>{
        'service': 'personal-music-pc-core',
        'version': '0.0.1-s0.6',
        'apiVersion': 's0-06',
        'capabilities': <String, Object?>{
          'pairing': true,
          'bearerAuth': true,
          'byteRanges': true,
          'etag': true,
        },
        'trackCount': 0,
      };

      expect(ServerInfo.fromJson(valid).trackCount, 0);

      final invalidBodies = <Object?>[
        null,
        <Object?>[],
        <String, Object?>{...valid, 'service': ''},
        <String, Object?>{...valid, 'version': 1},
        <String, Object?>{...valid, 'apiVersion': ''},
        <String, Object?>{...valid, 'trackCount': -1},
        <String, Object?>{...valid, 'trackCount': '2'},
        <String, Object?>{...valid, 'capabilities': <String, Object?>{}},
        <String, Object?>{
          ...valid,
          'capabilities': <String, Object?>{
            'pairing': true,
            'bearerAuth': true,
            'byteRanges': 'yes',
            'etag': true,
          },
        },
      ];

      for (final body in invalidBodies) {
        expect(() => ServerInfo.fromJson(body), throwsFormatException);
      }
    });
  });

  group('Upload contract', () {
    test('freezes the upload limits', () {
      expect(UploadLimits.chunkSize, 4194304);
      expect(UploadLimits.maxUploadBytes, 2147483648);
      expect(UploadLimits.maxInitBodyBytes, 16384);
      expect(UploadLimits.maxFileNameLength, 120);
      expect(UploadLimits.receivingTtlSeconds, 86400);
      expect(UploadLimits.terminalRetentionSeconds, 604800);
      expect(UploadLimits.maxSuffixAttempts, 99);
      expect(UploadLimits.spaceSafetyMarginBytes, 67108864);
      expect(UploadLimits.maxFinalPathLength, 259);
      expect(UploadLimits.incomingDirectoryName, '.personal-music-incoming');
      expect(UploadLimits.allowedAudioExtensions, <String>{
        'mp3',
        'flac',
        'wav',
        'ape',
        'opus',
      });
      expect(UploadLimits.requestIdPattern.hasMatch('req-12345678'), isTrue);
      expect(UploadLimits.requestIdPattern.hasMatch('short'), isFalse);
      expect(UploadLimits.sha256Pattern.hasMatch('a' * 64), isTrue);
      expect(UploadLimits.sha256Pattern.hasMatch('g' * 64), isFalse);
      expect(
        UploadLimits.taskIdPattern.hasMatch(
          '8f0c1a2b-3c4d-4e5f-8a6b-7c8d9e0f1a2b',
        ),
        isTrue,
      );
    });

    test('parses the init request and rejects wrong shapes', () {
      final parsed = UploadInitRequest.fromJson(<String, Object?>{
        'requestId': 'req-12345678',
        'fileName': 'song.flac',
        'size': 52,
        'sha256': 'a' * 64,
        'extra': 'ignored',
      });
      expect(parsed.requestId, 'req-12345678');
      expect(parsed.fileName, 'song.flac');
      expect(parsed.size, 52);
      expect(parsed.sha256, 'a' * 64);
      expect(parsed.toJson(), <String, Object?>{
        'requestId': 'req-12345678',
        'fileName': 'song.flac',
        'size': 52,
        'sha256': 'a' * 64,
      });
      for (final invalid in <Object?>[
        null,
        'x',
        <Object?>[],
        <String, Object?>{},
        <String, Object?>{
          'requestId': 1,
          'fileName': 'a.mp3',
          'size': 1,
          'sha256': 'a' * 64,
        },
        <String, Object?>{
          'requestId': 'r',
          'fileName': null,
          'size': 1,
          'sha256': 'a' * 64,
        },
        <String, Object?>{
          'requestId': 'r',
          'fileName': 'a.mp3',
          'size': '1',
          'sha256': 'a' * 64,
        },
        <String, Object?>{
          'requestId': 'r',
          'fileName': 'a.mp3',
          'size': 1.5,
          'sha256': 'a' * 64,
        },
        <String, Object?>{
          'requestId': 'r',
          'fileName': 'a.mp3',
          'size': 1,
          'sha256': 5,
        },
      ]) {
        expect(
          () => UploadInitRequest.fromJson(invalid),
          throwsFormatException,
        );
      }
    });
  });
}
