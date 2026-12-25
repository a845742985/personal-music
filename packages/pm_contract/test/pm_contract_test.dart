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
      expect(ApiMetadata.apiVersion, 's0-06');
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
      });

      final parsed = ServerInfo.fromJson(jsonDecode(jsonEncode(json)));
      expect(parsed.service, ApiMetadata.serviceName);
      expect(parsed.version, ApiMetadata.serviceVersion);
      expect(parsed.apiVersion, ApiMetadata.apiVersion);
      expect(parsed.trackCount, 2);
      expect(parsed.capabilities.etag, isTrue);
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
}
