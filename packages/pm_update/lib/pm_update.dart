/// Pure Dart shared update-check core for personal-music (PC2/App1).
///
/// See `README.md` for the release/tag/asset contract, the state table and the
/// scheduling policy. The package has no runtime dependencies and no I/O,
/// Flutter or HTTP implementation: hosts inject transport, clock, delayer and
/// preference persistence.
library;

export 'src/interfaces.dart';
export 'src/models.dart';
export 'src/policy.dart';
export 'src/release_asset.dart';
export 'src/semver.dart';
export 'src/update_controller.dart';
