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
    test('advertises the S3-02 contract revision', () {
      expect(ApiMetadata.serviceName, 'personal-music-pc-core');
      expect(ApiMetadata.serviceVersion, '0.1.0-s3.02');
      expect(ApiMetadata.apiVersion, 's3-02');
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
        'library': false,
        'playlists': false,
      });

      final parsed = ServerInfo.fromJson(jsonDecode(jsonEncode(json)));
      expect(parsed.service, ApiMetadata.serviceName);
      expect(parsed.version, ApiMetadata.serviceVersion);
      expect(parsed.apiVersion, ApiMetadata.apiVersion);
      expect(parsed.trackCount, 2);
      expect(parsed.capabilities.etag, isTrue);
      expect(parsed.capabilities.upload, isFalse);
      expect(parsed.capabilities.tagEdit, isFalse);
      expect(parsed.capabilities.library, isFalse);
      expect(parsed.capabilities.playlists, isFalse);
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
      expect(current.library, isFalse);
      expect(current.playlists, isFalse);
      final legacy = ServerCapabilities.fromJson(<String, Object?>{
        'pairing': true,
        'bearerAuth': true,
        'byteRanges': true,
        'etag': true,
      });
      expect(legacy.upload, isFalse);
      expect(legacy.tagEdit, isFalse);
      expect(legacy.library, isFalse);
      expect(legacy.playlists, isFalse);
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

  group('Tag edit contract', () {
    test('exposes tag edit paths, templates and keeps existing paths', () {
      expect(ApiPaths.trackEditPrefix, '/api/tracks/');
      expect(ApiPaths.coverStage, '/api/covers/stage');
      expect(ApiPaths.trackEditTemplate, '/api/tracks/<trackId>/edit');
      expect(ApiPaths.coverStageTemplate, '/api/covers/stage');
      expect(ApiPaths.trackEdit('abc'), '/api/tracks/abc/edit');
      expect(ApiPaths.trackEdit('a b/c?#'), '/api/tracks/a%20b%2Fc%3F%23/edit');
      expect(ApiPaths.stream('abc'), '/api/stream/abc');
      expect(ApiPaths.uploadInit, '/api/upload/init');
      expect(ApiPaths.info, '/api/info');
      expect(ApiPaths.pair, '/api/pair');
    });

    test('freezes the tag edit and server-side failure codes', () {
      const codes = <String>[
        ApiErrorCodes.trackNotFound,
        ApiErrorCodes.trackBusy,
        ApiErrorCodes.preconditionFailed,
        ApiErrorCodes.coverStageExpired,
        ApiErrorCodes.coverStageInUse,
        ApiErrorCodes.coverInvalid,
        ApiErrorCodes.coverTooLarge,
        ApiErrorCodes.unsupportedCover,
        ApiErrorCodes.invalidFields,
        ApiErrorCodes.requestIdConflict,
        ApiErrorCodes.trackChangedExternally,
        ApiErrorCodes.notWritable,
        ApiErrorCodes.unsupportedFormat,
        ApiErrorCodes.formatNotWritable,
        ApiErrorCodes.encodingSuspected,
        ApiErrorCodes.encodingUnverified,
        ApiErrorCodes.sharedFileReadonly,
        ApiErrorCodes.forbiddenRemote,
        ApiErrorCodes.diskFull,
        ApiErrorCodes.accessDenied,
        ApiErrorCodes.fileLocked,
        ApiErrorCodes.fsError,
        ApiErrorCodes.copyFailed,
        ApiErrorCodes.tagWriteFailed,
        ApiErrorCodes.readbackMismatch,
        ApiErrorCodes.replaceFailed,
        ApiErrorCodes.fsyncFailed,
        ApiErrorCodes.crossVolume,
        ApiErrorCodes.backupExists,
        ApiErrorCodes.alreadyExists,
        ApiErrorCodes.journalError,
        ApiErrorCodes.dbError,
        ApiErrorCodes.recoveryAmbiguous,
        ApiErrorCodes.writeInterrupted,
      ];
      expect(codes.toSet(), hasLength(codes.length));
      expect(codes, everyElement(matches(RegExp(r'^[A-Z_]+$'))));
      expect(ApiErrorCodes.trackNotFound, 'TRACK_NOT_FOUND');
      expect(ApiErrorCodes.trackBusy, 'TRACK_BUSY');
      expect(ApiErrorCodes.preconditionFailed, 'PRECONDITION_FAILED');
      expect(ApiErrorCodes.coverStageExpired, 'COVER_STAGE_EXPIRED');
      expect(ApiErrorCodes.coverStageInUse, 'COVER_STAGE_IN_USE');
      expect(ApiErrorCodes.coverInvalid, 'COVER_INVALID');
      expect(ApiErrorCodes.coverTooLarge, 'COVER_TOO_LARGE');
      expect(ApiErrorCodes.unsupportedCover, 'UNSUPPORTED_COVER');
      expect(ApiErrorCodes.invalidFields, 'INVALID_FIELDS');
      expect(ApiErrorCodes.requestIdConflict, 'REQUEST_ID_CONFLICT');
      expect(ApiErrorCodes.trackChangedExternally, 'TRACK_CHANGED_EXTERNALLY');
      expect(ApiErrorCodes.notWritable, 'NOT_WRITABLE');
      expect(ApiErrorCodes.unsupportedFormat, 'UNSUPPORTED_FORMAT');
      expect(ApiErrorCodes.formatNotWritable, 'FORMAT_NOT_WRITABLE');
      expect(ApiErrorCodes.encodingSuspected, 'ENCODING_SUSPECTED');
      expect(ApiErrorCodes.encodingUnverified, 'ENCODING_UNVERIFIED');
      expect(ApiErrorCodes.sharedFileReadonly, 'SHARED_FILE_READONLY');
      expect(ApiErrorCodes.forbiddenRemote, 'FORBIDDEN_REMOTE');
      expect(ApiErrorCodes.diskFull, 'DISK_FULL');
      // Existing values must stay unchanged.
      expect(ApiErrorCodes.unauthorized, 'UNAUTHORIZED');
      expect(ApiErrorCodes.uploadRequestConflict, 'UPLOAD_REQUEST_CONFLICT');
      expect(ApiErrorCodes.uploadExpired, 'UPLOAD_EXPIRED');
    });

    test('freezes tag edit limits and parses If-Match strictly', () {
      expect(TagEditLimits.maxPatchBodyBytes, 65536);
      expect(TagEditLimits.maxCoverUploadBytes, 10485760);
      expect(TagEditLimits.maxCoverOutputBytes, 5242880);
      expect(TagEditLimits.coverStageTtlSeconds, 7200);
      expect(TagEditLimits.maxCoverEdge, 4096);
      expect(TagEditLimits.coverJpegQuality, 85);
      expect(TagEditLimits.maxTextLength, 512);
      expect(TagEditLimits.maxGenreLength, 255);
      expect(TagEditLimits.editableFields, <String>[
        'title',
        'artist',
        'album',
        'genre',
        'year',
        'trackNumber',
      ]);
      expect(TagEditLimits.coverInputMimeTypes, <String>{
        'image/jpeg',
        'image/png',
        'image/webp',
      });
      expect(TagEditLimits.normalizedCoverMime, 'image/jpeg');
      for (final valid in <String>['req-12345678', 'a' * 64, 'a_B-1234']) {
        expect(TagEditLimits.requestIdPattern.hasMatch(valid), isTrue);
      }
      for (final invalid in <String>[
        'short',
        'a' * 65,
        'bad key!',
        '',
        'a/b',
      ]) {
        expect(TagEditLimits.requestIdPattern.hasMatch(invalid), isFalse);
      }
      expect(parseTagEditIfMatch('"1"'), 1);
      expect(parseTagEditIfMatch('2'), 2);
      expect(parseTagEditIfMatch('  "17"  '), 17);
      expect(parseTagEditIfMatch('"999999999999999999"'), 999999999999999999);
      for (final invalid in <String?>[
        null,
        '',
        '0',
        '"0"',
        '01',
        '"01"',
        '-1',
        '+1',
        'W/"1"',
        '*',
        '"1", "2"',
        '"abc"',
        '1.0',
        '1111111111111111111',
        '"1',
      ]) {
        expect(parseTagEditIfMatch(invalid), isNull, reason: '$invalid');
      }
      expect(parseTagEditIfMatch('1 '), 1);
      expect(parseTagEditIfMatch(' 2 '), 2);
      expect(
        formatTagEditTimestamp(DateTime.utc(2026, 1, 2, 3, 4, 5, 678)),
        '2026-01-02T03:04:05Z',
      );
      expect(
        formatTagEditTimestamp(DateTime.utc(2026, 1, 2, 3, 4, 5)),
        '2026-01-02T03:04:05Z',
      );
    });

    test('parses patch requests with three-state fields and cover modes', () {
      final parsed = TagEditPatchRequest.fromJson(<String, Object?>{
        'fields': <String, Object?>{
          'year': '2024',
          'title': 'New Title',
          'artist': null,
        },
        'cover': <String, Object?>{
          'mode': 'set',
          'stageId': '8f0c1a2b-3c4d-4e5f-8a6b-7c8d9e0f1a2b',
        },
        'ignoredTopLevel': true,
      });
      expect(parsed.fields, <String, String?>{
        'title': 'New Title',
        'artist': null,
        'year': '2024',
      });
      expect(parsed.fields.keys.toList(), <String>['title', 'artist', 'year']);
      expect(parsed.cover.mode, TagEditCoverMode.set);
      expect(parsed.cover.stageId, '8f0c1a2b-3c4d-4e5f-8a6b-7c8d9e0f1a2b');
      expect(parsed.toJson(), <String, Object?>{
        'fields': <String, String?>{
          'title': 'New Title',
          'artist': null,
          'year': '2024',
        },
        'cover': <String, Object?>{
          'mode': 'set',
          'stageId': '8f0c1a2b-3c4d-4e5f-8a6b-7c8d9e0f1a2b',
        },
      });

      final empty = TagEditPatchRequest.fromJson(<String, Object?>{});
      expect(empty.fields, isEmpty);
      expect(empty.cover.mode, TagEditCoverMode.keep);
      expect(empty.cover.stageId, isNull);
      expect(empty.toJson(), <String, Object?>{
        'fields': <String, String?>{},
        'cover': <String, Object?>{'mode': 'keep'},
      });

      final keepWithNull = TagEditPatchRequest.fromJson(<String, Object?>{
        'cover': null,
      });
      expect(keepWithNull.cover.mode, TagEditCoverMode.keep);
      final keepExplicit = TagEditPatchRequest.fromJson(<String, Object?>{
        'cover': <String, Object?>{'mode': 'keep', 'stageId': null},
      });
      expect(keepExplicit.cover.mode, TagEditCoverMode.keep);
      final removed = TagEditPatchRequest.fromJson(<String, Object?>{
        'cover': <String, Object?>{'mode': 'remove'},
      });
      expect(removed.cover.mode, TagEditCoverMode.remove);
      expect(
        (removed.toJson()['cover']! as Map).containsKey('stageId'),
        isFalse,
      );
    });

    test('rejects malformed patch bodies with specific codes', () {
      void expectCode(Object? body, String code) {
        expect(
          () => TagEditPatchRequest.fromJson(body),
          throwsA(
            isA<TagEditRequestException>().having((e) => e.code, 'code', code),
          ),
        );
      }

      for (final body in <Object?>[null, 'x', 5, <Object?>[]]) {
        expectCode(body, ApiErrorCodes.invalidRequest);
      }
      for (final fields in <Object?>['x', null, <Object?>[], 7]) {
        expectCode(<String, Object?>{
          'fields': fields,
        }, ApiErrorCodes.invalidFields);
      }
      expectCode(<String, Object?>{
        'fields': <String, Object?>{'lyrics': 'la la'},
      }, ApiErrorCodes.invalidFields);
      for (final badValue in <Object?>[
        7,
        true,
        <String, Object?>{},
        <Object?>[],
      ]) {
        expectCode(<String, Object?>{
          'fields': <String, Object?>{'title': badValue},
        }, ApiErrorCodes.invalidFields);
      }
      // Numeric fields are canonical decimal strings on the request wire.
      expectCode(<String, Object?>{
        'fields': <String, Object?>{'year': 2024},
      }, ApiErrorCodes.invalidFields);
      expectCode(<String, Object?>{
        'fields': <String, Object?>{'trackNumber': 2},
      }, ApiErrorCodes.invalidFields);
      for (final cover in <Object?>[
        'keep',
        7,
        <Object?>[],
        <String, Object?>{},
        <String, Object?>{'mode': 'SET', 'stageId': 'x'},
        <String, Object?>{'mode': 'delete'},
        <String, Object?>{'mode': 1},
        <String, Object?>{'mode': 'keep', 'stageId': 'x'},
        <String, Object?>{'mode': 'remove', 'stageId': 'x'},
        <String, Object?>{'mode': 'set'},
        <String, Object?>{'mode': 'set', 'stageId': ''},
        <String, Object?>{'mode': 'set', 'stageId': 5},
      ]) {
        expectCode(<String, Object?>{
          'cover': cover,
        }, ApiErrorCodes.coverInvalid);
      }
    });

    test('round-trips snapshot JSON and rejects malformed snapshots', () {
      const snapshot = TagEditSnapshot(
        trackId: 'track-1',
        metadataVersion: 3,
        fields: <String, Object?>{
          'title': 'T',
          'artist': null,
          'album': 'A',
          'genre': null,
          'year': 2020,
          'trackNumber': 2,
        },
        coverSha256: null,
        capabilities: TagEditCapabilities(
          readable: true,
          writable: true,
          reason: null,
          encoding: TagEditEncoding(status: 'clean'),
          coverWritable: true,
          coverReason: null,
          playable: true,
        ),
      );
      final json = snapshot.toJson();
      expect(json.keys.toSet(), <String>{
        'trackId',
        'metadataVersion',
        'fields',
        'coverSha256',
        'capabilities',
      });
      expect(json['fields'], <String, Object?>{
        'title': 'T',
        'artist': null,
        'album': 'A',
        'genre': null,
        'year': 2020,
        'trackNumber': 2,
      });
      final caps = json['capabilities']! as Map<String, Object?>;
      expect(caps.keys.toSet(), <String>{
        'readable',
        'writable',
        'reason',
        'encoding',
        'coverWritable',
        'coverReason',
        'playable',
      });
      expect(caps['encoding'], <String, Object?>{
        'status': 'clean',
        'suspiciousFrames': 0,
      });
      final decoded = jsonDecode(jsonEncode(json)) as Map<String, Object?>;
      final parsed = TagEditSnapshot.fromJson(decoded);
      expect(parsed.trackId, 'track-1');
      expect(parsed.metadataVersion, 3);
      expect(parsed.fields, snapshot.fields);
      expect(parsed.coverSha256, isNull);
      expect(parsed.capabilities.readable, isTrue);
      expect(parsed.capabilities.writable, isTrue);
      expect(parsed.capabilities.reason, isNull);
      expect(parsed.capabilities.encoding.status, 'clean');
      expect(parsed.capabilities.encoding.suspiciousFrames, 0);
      expect(parsed.capabilities.coverWritable, isTrue);
      expect(parsed.capabilities.coverReason, isNull);
      expect(parsed.capabilities.playable, isTrue);

      final withSuspicion =
          jsonDecode(jsonEncode(json)) as Map<String, dynamic>;
      final encoding =
          ((withSuspicion['capabilities'] as Map<String, dynamic>)['encoding']
              as Map<String, dynamic>);
      encoding['status'] = 'suspected_gbk';
      encoding.remove('suspiciousFrames');
      final parsedSuspicion = TagEditSnapshot.fromJson(withSuspicion);
      expect(parsedSuspicion.capabilities.encoding.status, 'suspected_gbk');
      expect(parsedSuspicion.capabilities.encoding.suspiciousFrames, 0);
      encoding['suspiciousFrames'] = 4;
      expect(
        TagEditSnapshot.fromJson(
          withSuspicion,
        ).capabilities.encoding.suspiciousFrames,
        4,
      );

      Map<String, dynamic> mutate(void Function(Map<String, dynamic>) change) {
        final copy = jsonDecode(jsonEncode(json)) as Map<String, dynamic>;
        change(copy);
        return copy;
      }

      for (final bad in <Map<String, dynamic>>[
        mutate((m) => m['trackId'] = ''),
        mutate((m) => m['metadataVersion'] = 0),
        mutate((m) => m['metadataVersion'] = '3'),
        mutate((m) => m['fields'] = <String, Object?>{}),
        mutate((m) => (m['fields'] as Map<String, Object?>)['lyrics'] = 'x'),
        mutate((m) => (m['fields'] as Map<String, Object?>)['title'] = 7),
        mutate((m) => (m['fields'] as Map<String, Object?>)['year'] = '2020'),
        mutate((m) => (m['fields'] as Map<String, Object?>).remove('genre')),
        mutate((m) => m['coverSha256'] = 'abc'),
        mutate((m) => m['coverSha256'] = 'A' * 64),
        mutate((m) => m['capabilities'] = 'x'),
        mutate(
          (m) => (m['capabilities'] as Map<String, Object?>)['writable'] = 1,
        ),
        mutate(
          (m) => (m['capabilities'] as Map<String, Object?>)['encoding'] =
              <String, Object?>{'suspiciousFrames': 0},
        ),
        mutate(
          (m) =>
              (((m['capabilities'] as Map<String, Object?>)['encoding'])
                      as Map<String, Object?>)['suspiciousFrames'] =
                  -1,
        ),
      ]) {
        expect(() => TagEditSnapshot.fromJson(bad), throwsFormatException);
      }
      final validCover = mutate((m) => m['coverSha256'] = 'a' * 64);
      expect(TagEditSnapshot.fromJson(validCover).coverSha256, 'a' * 64);
    });

    test('round-trips the cover stage response and formats expiresAt', () {
      final expiresAt = DateTime.utc(2026, 1, 2, 3, 4, 5, 678);
      final response = CoverStageResponse(
        stageId: '8f0c1a2b-3c4d-4e5f-8a6b-7c8d9e0f1a2b',
        sha256: 'b' * 64,
        mime: 'image/jpeg',
        sizeBytes: 1234,
        expiresAt: expiresAt,
      );
      final json = response.toJson();
      expect(json, <String, Object?>{
        'stageId': '8f0c1a2b-3c4d-4e5f-8a6b-7c8d9e0f1a2b',
        'sha256': 'b' * 64,
        'mime': 'image/jpeg',
        'sizeBytes': 1234,
        'expiresAt': '2026-01-02T03:04:05Z',
      });
      final parsed = CoverStageResponse.fromJson(json);
      expect(parsed.stageId, response.stageId);
      expect(parsed.sha256, response.sha256);
      expect(parsed.mime, 'image/jpeg');
      expect(parsed.sizeBytes, 1234);
      expect(parsed.expiresAt, DateTime.utc(2026, 1, 2, 3, 4, 5));
      expect(parsed.expiresAt.isUtc, isTrue);
      expect(parsed.toJson(), json);

      Map<String, Object?> mutate(String key, Object? value) =>
          <String, Object?>{...json, key: value};

      for (final bad in <Object?>[
        null,
        'x',
        <Object?>[],
        mutate('stageId', 'not-a-uuid'),
        mutate('stageId', '8F0C1A2B-3C4D-4E5F-8A6B-7C8D9E0F1A2B'),
        mutate('stageId', '8f0c1a2b-3c4d-5e5f-8a6b-7c8d9e0f1a2b'),
        mutate('sha256', 'abc'),
        mutate('sha256', 'B' * 64),
        mutate('mime', 'image/png'),
        mutate('sizeBytes', 0),
        mutate('sizeBytes', TagEditLimits.maxCoverOutputBytes + 1),
        mutate('sizeBytes', '12'),
        mutate('expiresAt', 'not-a-date'),
        mutate('expiresAt', '2026-01-02T03:04:05'),
        mutate('expiresAt', 1700000000),
      ]) {
        expect(() => CoverStageResponse.fromJson(bad), throwsFormatException);
      }
    });
  });
}
