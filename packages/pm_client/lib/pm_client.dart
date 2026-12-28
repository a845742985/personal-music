/// Pure Dart HTTP client for the personal-music PC core service.
///
/// The package depends only on `dart:*` and `pm_contract` (no Flutter,
/// shelf or `pc_core`). See `README.md` for the method list, the 404 null
/// conventions, error handling, idempotency headers and streaming rules.
library;

export 'src/pc_client.dart';
export 'src/types.dart';
