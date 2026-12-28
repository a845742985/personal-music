/// Shared, dependency-free HTTP contract for the personal-music S0-06 probe.
///
/// This package contains only paths, error codes, and JSON DTOs. It has no
/// client, server, or I/O code.
library;

export 'src/api.dart';
export 'src/error_codes.dart';
export 'src/library.dart';
export 'src/models.dart';
export 'src/tag_edit.dart';
export 'src/upload.dart';
