import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:personal_music_pc/pc_data_directory.dart';

/// Default TCP port for the embedded remote-access HTTP host.
const int defaultRemoteAccessPort = 8765;

/// Inclusive lower bound for a persisted/entered remote-access port.
const int minRemoteAccessPort = 1;

/// Inclusive upper bound for a persisted/entered remote-access port.
const int maxRemoteAccessPort = 65535;

/// Whether [port] is a valid TCP port for remote access.
bool isValidRemoteAccessPort(int port) =>
    port >= minRemoteAccessPort && port <= maxRemoteAccessPort;

/// Persisted remote-access preferences (`remote_access.json`).
///
/// Defaults are `enabled=false`, `port=8765`, `allowLan=false`. The document
/// is independent from `library_view.json` and never carries a PIN or token.
class RemoteAccessPrefs {
  /// Constructs a preference value. The constructor does not enforce the
  /// port range in release mode; [FileRemoteAccessPrefsStore.save] validates
  /// it at runtime and [RemoteAccessPrefs.fromJson] rejects bad persisted data.
  const RemoteAccessPrefs({
    this.enabled = false,
    this.port = defaultRemoteAccessPort,
    this.allowLan = false,
  });

  /// Factory defaults used when the file is missing or unusable.
  static const RemoteAccessPrefs defaults = RemoteAccessPrefs();

  /// Whether remote access should be running (persisted user intent).
  final bool enabled;

  /// Listening port, 1..65535.
  final int port;

  /// Whether non-loopback LAN addresses are exposed.
  final bool allowLan;

  /// Parses a decoded JSON value. A non-object, a wrong-typed field or an
  /// out-of-range port discards the whole document and returns [defaults] so a
  /// damaged file can never silently enable remote access with partial data.
  /// Missing keys use their defaults; unknown keys are ignored.
  factory RemoteAccessPrefs.fromJson(Object? json) {
    if (json is! Map) return defaults;
    var enabled = defaults.enabled;
    var port = defaults.port;
    var allowLan = defaults.allowLan;
    if (json.containsKey('enabled')) {
      final value = json['enabled'];
      if (value is! bool) return defaults;
      enabled = value;
    }
    if (json.containsKey('port')) {
      final value = json['port'];
      if (value is! int || !isValidRemoteAccessPort(value)) return defaults;
      port = value;
    }
    if (json.containsKey('allowLan')) {
      final value = json['allowLan'];
      if (value is! bool) return defaults;
      allowLan = value;
    }
    return RemoteAccessPrefs(enabled: enabled, port: port, allowLan: allowLan);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'enabled': enabled,
    'port': port,
    'allowLan': allowLan,
  };

  RemoteAccessPrefs copyWith({bool? enabled, int? port, bool? allowLan}) {
    return RemoteAccessPrefs(
      enabled: enabled ?? this.enabled,
      port: port ?? this.port,
      allowLan: allowLan ?? this.allowLan,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RemoteAccessPrefs &&
      other.enabled == enabled &&
      other.port == port &&
      other.allowLan == allowLan;

  @override
  int get hashCode => Object.hash(enabled, port, allowLan);

  @override
  String toString() =>
      'RemoteAccessPrefs(enabled: $enabled, port: $port, allowLan: $allowLan)';
}

/// Persistence seam for [RemoteAccessPrefs] (file-backed in production).
abstract interface class RemoteAccessPrefsStore {
  Future<RemoteAccessPrefs> load();

  /// Persists [prefs]. Ports outside 1..65535 are rejected at runtime with an
  /// [ArgumentError]; file errors propagate so the host can show a safe
  /// failure message instead of pretending the setting was saved.
  Future<void> save(RemoteAccessPrefs prefs);
}

/// [RemoteAccessPrefsStore] backed by `<PC data dir>/remote_access.json`.
///
/// Missing, unreadable or corrupt data loads as [RemoteAccessPrefs.defaults].
/// Saves use a unique temporary file in the same directory and a rename over
/// the target (atomic on Windows and POSIX), leaving the old document intact
/// when writing fails. Only `remote_access.json` is ever read or written;
/// `library_view.json` is untouched.
class FileRemoteAccessPrefsStore implements RemoteAccessPrefsStore {
  FileRemoteAccessPrefsStore(this.file);

  /// Default location beside `library.sqlite` and `library_view.json`.
  factory FileRemoteAccessPrefsStore.defaultLocation() {
    return FileRemoteAccessPrefsStore(
      File(p.join(defaultPcDataDirectory(), fileName)),
    );
  }

  /// File name inside the PC data directory.
  static const String fileName = 'remote_access.json';

  /// Target file.
  final File file;

  int _writeCounter = 0;

  @override
  Future<RemoteAccessPrefs> load() async {
    try {
      if (!await file.exists()) return RemoteAccessPrefs.defaults;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return RemoteAccessPrefs.defaults;
      final Object? decoded;
      try {
        decoded = jsonDecode(raw);
      } on FormatException {
        return RemoteAccessPrefs.defaults;
      }
      return RemoteAccessPrefs.fromJson(decoded);
    } catch (_) {
      // Unreadable/corrupt prefs fall back to the safe defaults; never throws.
      return RemoteAccessPrefs.defaults;
    }
  }

  @override
  Future<void> save(RemoteAccessPrefs prefs) async {
    if (!isValidRemoteAccessPort(prefs.port)) {
      throw ArgumentError('remote access port must be between 1 and 65535');
    }
    await file.parent.create(recursive: true);
    _writeCounter++;
    final temp = File(
      '${file.path}.$pid.$_writeCounter.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    try {
      await temp.writeAsString(jsonEncode(prefs.toJson()), flush: true);
      // Same-directory rename replaces the existing target atomically on
      // Windows (MoveFileEx REPLACE_EXISTING) and POSIX.
      await temp.rename(file.path);
    } catch (_) {
      try {
        if (await temp.exists()) await temp.delete();
      } catch (_) {
        // Best-effort cleanup of the temporary file.
      }
      rethrow;
    }
  }
}
