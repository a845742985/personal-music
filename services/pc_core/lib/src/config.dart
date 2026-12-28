import 'package:args/args.dart';
import 'package:pm_contract/pm_contract.dart' show maxPinLength;

/// Default bind address. Loopback-only unless the operator explicitly opts in.
const String defaultHost = '127.0.0.1';

/// Default TCP port.
const int defaultPort = 8765;

/// Default lifetime of the pairing PIN, counted from server start.
const int defaultPinTtlSeconds = 300;

/// Default number of consecutive wrong PIN attempts that triggers a lockout.
const int defaultMaxPinAttempts = 5;

/// Default lockout duration after too many wrong PIN attempts.
const int defaultLockSeconds = 60;

/// Invalid command-line configuration. Messages never contain the PIN value.
class ConfigException implements Exception {
  const ConfigException(this.message);

  final String message;

  @override
  String toString() => 'ConfigException: $message';
}

/// Result of parsing CLI arguments.
sealed class CliParseResult {
  const CliParseResult();
}

/// Run the service with [config].
final class CliRunConfig extends CliParseResult {
  const CliRunConfig(this.config);

  final ServiceConfig config;
}

/// Print [usage] and exit successfully.
final class CliShowHelp extends CliParseResult {
  const CliShowHelp(this.usage);

  final String usage;
}

/// Validated runtime configuration for the PC core service.
class ServiceConfig {
  factory ServiceConfig({
    required String host,
    required int port,
    required String mediaPath,
    required String pin,
    int pinTtlSeconds = defaultPinTtlSeconds,
    int maxPinAttempts = defaultMaxPinAttempts,
    int lockSeconds = defaultLockSeconds,
  }) {
    return ServiceConfig._(
      host: _normalizeHost(host),
      port: _validatePort(port),
      mediaPath: _validateMediaPath(mediaPath),
      pin: _validatePin(pin),
      pinTtlSeconds: _validatePinTtlSeconds(pinTtlSeconds),
      maxPinAttempts: _validateMaxPinAttempts(maxPinAttempts),
      lockSeconds: _validateLockSeconds(lockSeconds),
    );
  }

  /// Configuration for an embedded host (S3-02).
  ///
  /// Embedded configuration has no probe media directory: production routes
  /// are served from the injected `LibraryStore`. Starting a server with this
  /// configuration and no injected library store fails in `start()`.
  factory ServiceConfig.embedded({
    required String host,
    required int port,
    required String pin,
    int pinTtlSeconds = defaultPinTtlSeconds,
    int maxPinAttempts = defaultMaxPinAttempts,
    int lockSeconds = defaultLockSeconds,
  }) {
    return ServiceConfig._(
      host: _normalizeHost(host),
      port: _validatePort(port),
      mediaPath: null,
      pin: _validatePin(pin),
      pinTtlSeconds: _validatePinTtlSeconds(pinTtlSeconds),
      maxPinAttempts: _validateMaxPinAttempts(maxPinAttempts),
      lockSeconds: _validateLockSeconds(lockSeconds),
    );
  }

  static String _normalizeHost(String host) {
    final normalizedHost = host.trim();
    if (normalizedHost.isEmpty) {
      throw const ConfigException('host must not be empty.');
    }
    return normalizedHost;
  }

  static int _validatePort(int port) {
    if (port < 0 || port > 65535) {
      throw const ConfigException('port must be between 0 and 65535.');
    }
    return port;
  }

  static String _validateMediaPath(String mediaPath) {
    if (mediaPath.trim().isEmpty) {
      throw const ConfigException('media path must not be empty.');
    }
    return mediaPath;
  }

  static String _validatePin(String pin) {
    if (pin.isEmpty) {
      throw const ConfigException('pin must not be empty.');
    }
    if (pin.length > maxPinLength) {
      throw const ConfigException(
        'pin must be at most $maxPinLength characters.',
      );
    }
    return pin;
  }

  static int _validatePinTtlSeconds(int pinTtlSeconds) {
    if (pinTtlSeconds <= 0) {
      throw const ConfigException('pin-ttl-seconds must be greater than 0.');
    }
    return pinTtlSeconds;
  }

  static int _validateMaxPinAttempts(int maxPinAttempts) {
    if (maxPinAttempts < 1) {
      throw const ConfigException('max-pin-attempts must be at least 1.');
    }
    return maxPinAttempts;
  }

  static int _validateLockSeconds(int lockSeconds) {
    if (lockSeconds < 1) {
      throw const ConfigException('lock-seconds must be at least 1.');
    }
    return lockSeconds;
  }

  ServiceConfig._({
    required this.host,
    required this.port,
    required this.mediaPath,
    required this.pin,
    required this.pinTtlSeconds,
    required this.maxPinAttempts,
    required this.lockSeconds,
  });

  final String host;
  final int port;

  /// Probe media directory or file. Null for [ServiceConfig.embedded].
  final String? mediaPath;
  final String pin;
  final int pinTtlSeconds;
  final int maxPinAttempts;
  final int lockSeconds;

  Duration get pinTtl => Duration(seconds: pinTtlSeconds);

  Duration get lockDuration => Duration(seconds: lockSeconds);

  /// Never includes the PIN or media path; safe if logged accidentally.
  @override
  String toString() =>
      'ServiceConfig(host: $host, port: $port, '
      'mediaPath: ${mediaPath == null ? '<none>' : '<redacted>'}, '
      'pin: <redacted>, pinTtlSeconds: $pinTtlSeconds, '
      'maxPinAttempts: $maxPinAttempts, lockSeconds: $lockSeconds)';

  /// Builds the CLI parser. Help text never includes an actual PIN.
  static ArgParser buildArgParser() {
    return ArgParser()
      ..addOption(
        'host',
        defaultsTo: defaultHost,
        help:
            'Bind address. Default 127.0.0.1 (loopback only); pass 0.0.0.0 '
            'to explicitly allow LAN clients.',
      )
      ..addOption(
        'port',
        defaultsTo: '$defaultPort',
        help: 'TCP port (default $defaultPort; 0 selects an ephemeral port).',
      )
      ..addOption(
        'media',
        help:
            'Directory of copied/synthetic audio files, or one audio file. '
            'Required.',
      )
      ..addOption('pin', help: 'Required pairing PIN. Never logged or echoed.')
      ..addOption(
        'pin-ttl-seconds',
        defaultsTo: '$defaultPinTtlSeconds',
        help:
            'Seconds the PIN stays valid from server start '
            '(default $defaultPinTtlSeconds).',
      )
      ..addOption(
        'max-pin-attempts',
        defaultsTo: '$defaultMaxPinAttempts',
        help:
            'Consecutive wrong PIN attempts before lockout '
            '(default $defaultMaxPinAttempts).',
      )
      ..addOption(
        'lock-seconds',
        defaultsTo: '$defaultLockSeconds',
        help: 'Lockout duration in seconds (default $defaultLockSeconds).',
      )
      ..addFlag(
        'help',
        abbr: 'h',
        negatable: false,
        help: 'Show this usage text.',
      );
  }

  /// Parses [arguments] into a runnable configuration or a help request.
  ///
  /// Throws [ConfigException] for invalid input. Messages never contain the
  /// supplied PIN.
  static CliParseResult parseArgs(List<String> arguments) {
    final parser = buildArgParser();
    final ArgResults results;
    try {
      results = parser.parse(arguments);
    } on ArgParserException catch (error) {
      throw ConfigException(error.message);
    }
    if (results.flag('help')) {
      return CliShowHelp(_usageText(parser));
    }
    if (results.rest.isNotEmpty) {
      throw const ConfigException('Unexpected positional arguments.');
    }
    final mediaPath = results.option('media');
    if (mediaPath == null) {
      throw const ConfigException('Missing required option --media.');
    }
    final pin = results.option('pin');
    if (pin == null) {
      throw const ConfigException('Missing required option --pin.');
    }
    final config = ServiceConfig(
      host: results.option('host')!,
      port: _parseInt(results, 'port'),
      mediaPath: mediaPath,
      pin: pin,
      pinTtlSeconds: _parseInt(results, 'pin-ttl-seconds'),
      maxPinAttempts: _parseInt(results, 'max-pin-attempts'),
      lockSeconds: _parseInt(results, 'lock-seconds'),
    );
    return CliRunConfig(config);
  }

  static int _parseInt(ArgResults results, String name) {
    final raw = results.option(name)!;
    final value = int.tryParse(raw.trim());
    if (value == null) {
      throw ConfigException('--$name must be an integer.');
    }
    return value;
  }

  static String _usageText(ArgParser parser) {
    return 'pc_core - personal-music S0-06 LAN pairing and byte-range streaming probe.\n'
        '\n'
        'Usage: dart run bin/pc_core_server.dart --media <dir-or-file> --pin <pin> [options]\n'
        '\n'
        '${parser.usage}';
  }
}
