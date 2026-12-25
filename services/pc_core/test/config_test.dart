import 'package:pc_core/pc_core.dart';
import 'package:pm_contract/pm_contract.dart' show maxPinLength;
import 'package:test/test.dart';

ServiceConfig _parsedConfig(List<String> arguments) {
  final parsed = ServiceConfig.parseArgs(arguments);
  expect(parsed, isA<CliRunConfig>());
  return (parsed as CliRunConfig).config;
}

void _expectConfigError(List<String> arguments, {String? mustNotContain}) {
  try {
    ServiceConfig.parseArgs(arguments);
    fail('Expected ConfigException');
  } on ConfigException catch (error) {
    if (mustNotContain != null) {
      expect(error.message, isNot(contains(mustNotContain)));
      expect(error.toString(), isNot(contains(mustNotContain)));
    }
  }
}

void main() {
  group('CLI argument parsing', () {
    test('uses the documented defaults', () {
      final config = _parsedConfig(<String>[
        '--media',
        'media-root',
        '--pin',
        '742913',
      ]);

      expect(config.host, '127.0.0.1');
      expect(config.port, 8765);
      expect(config.pinTtlSeconds, 300);
      expect(config.maxPinAttempts, 5);
      expect(config.lockSeconds, 60);
      expect(config.mediaPath, 'media-root');
      expect(config.pin, '742913');
      expect(config.pinTtl, const Duration(seconds: 300));
      expect(config.lockDuration, const Duration(seconds: 60));
    });

    test('accepts explicit overrides including 0.0.0.0 and port 0', () {
      final config = _parsedConfig(<String>[
        '--host',
        '0.0.0.0',
        '--port',
        '0',
        '--media',
        'media-root',
        '--pin',
        's3cret-pin',
        '--pin-ttl-seconds',
        '10',
        '--max-pin-attempts',
        '3',
        '--lock-seconds',
        '5',
      ]);

      expect(config.host, '0.0.0.0');
      expect(config.port, 0);
      expect(config.pinTtlSeconds, 10);
      expect(config.maxPinAttempts, 3);
      expect(config.lockSeconds, 5);
      expect(config.pin, 's3cret-pin');
      expect(config.mediaPath, 'media-root');
    });

    test('supports --option=value syntax', () {
      final config = _parsedConfig(<String>[
        '--media=media-root',
        '--pin=742913',
        '--host=127.0.0.1',
        '--port=9999',
      ]);
      expect(config.port, 9999);
      expect(config.pin, '742913');
    });

    test('prints help that documents options without echoing a PIN', () {
      final parsed = ServiceConfig.parseArgs(<String>[
        '--help',
        '--pin',
        '742913',
      ]);
      expect(parsed, isA<CliShowHelp>());
      final usage = (parsed as CliShowHelp).usage;

      for (final option in <String>[
        '--host',
        '--port',
        '--media',
        '--pin',
        '--pin-ttl-seconds',
        '--max-pin-attempts',
        '--lock-seconds',
      ]) {
        expect(usage, contains(option));
      }
      expect(usage, contains('127.0.0.1'));
      expect(usage, contains('8765'));
      expect(usage, contains('300'));
      expect(usage, contains('0.0.0.0'));
      expect(usage, isNot(contains('742913')));
    });

    test('rejects missing required options', () {
      _expectConfigError(<String>['--media', 'media-root']);
      _expectConfigError(<String>['--pin', '742913']);
    });

    test('rejects invalid values without echoing the PIN', () {
      const secret = '742913';
      final base = <String>['--media', 'media-root', '--pin', secret];

      _expectConfigError(<String>[
        ...base,
        '--port',
        'abc',
      ], mustNotContain: secret);
      _expectConfigError(<String>[
        ...base,
        '--port',
        '-1',
      ], mustNotContain: secret);
      _expectConfigError(<String>[
        ...base,
        '--port',
        '70000',
      ], mustNotContain: secret);
      _expectConfigError(<String>[
        ...base,
        '--host',
        '   ',
      ], mustNotContain: secret);
      _expectConfigError(<String>[
        ...base,
        '--pin-ttl-seconds',
        '0',
      ], mustNotContain: secret);
      _expectConfigError(<String>[
        ...base,
        '--pin-ttl-seconds',
        '-5',
      ], mustNotContain: secret);
      _expectConfigError(<String>[
        ...base,
        '--pin-ttl-seconds',
        'soon',
      ], mustNotContain: secret);
      _expectConfigError(<String>[
        ...base,
        '--max-pin-attempts',
        '0',
      ], mustNotContain: secret);
      _expectConfigError(<String>[
        ...base,
        '--max-pin-attempts',
        'five',
      ], mustNotContain: secret);
      _expectConfigError(<String>[
        ...base,
        '--lock-seconds',
        '0',
      ], mustNotContain: secret);
      _expectConfigError(<String>[
        ...base,
        '--unknown-option',
      ], mustNotContain: secret);
      _expectConfigError(<String>[
        ...base,
        'extra-positional',
      ], mustNotContain: secret);
      _expectConfigError(<String>['--media', 'media-root', '--pin=']);
      _expectConfigError(<String>[
        '--media',
        'media-root',
        '--pin',
        List.filled(maxPinLength + 1, '7').join(),
      ], mustNotContain: List.filled(maxPinLength + 1, '7').join());
      _expectConfigError(<String>[
        '--media',
        '   ',
        '--pin',
        secret,
      ], mustNotContain: secret);
    });
  });

  group('ServiceConfig', () {
    test('redacts the PIN and media path in toString', () {
      final config = ServiceConfig(
        host: '0.0.0.0',
        port: 8765,
        mediaPath: 'private-media-root',
        pin: 'super-secret-pin',
      );

      final rendered = config.toString();
      expect(rendered, isNot(contains('super-secret-pin')));
      expect(rendered, isNot(contains('private-media-root')));
      expect(rendered, contains('pin: <redacted>'));
      expect(rendered, contains('mediaPath: <redacted>'));
      expect(rendered, contains('host: 0.0.0.0'));
    });

    test('trims the host but not the media path or PIN', () {
      final config = ServiceConfig(
        host: '  127.0.0.1  ',
        port: 0,
        mediaPath: ' media-root ',
        pin: ' 742913 ',
      );
      expect(config.host, '127.0.0.1');
      expect(config.mediaPath, ' media-root ');
      expect(config.pin, ' 742913 ');
    });

    test('validates direct construction', () {
      expect(
        () =>
            ServiceConfig(host: '', port: 8765, mediaPath: 'm', pin: '742913'),
        throwsA(isA<ConfigException>()),
      );
      expect(
        () => ServiceConfig(
          host: '127.0.0.1',
          port: 65536,
          mediaPath: 'm',
          pin: '742913',
        ),
        throwsA(isA<ConfigException>()),
      );
      expect(
        () => ServiceConfig(
          host: '127.0.0.1',
          port: -1,
          mediaPath: 'm',
          pin: '742913',
        ),
        throwsA(isA<ConfigException>()),
      );
      expect(
        () => ServiceConfig(
          host: '127.0.0.1',
          port: 8765,
          mediaPath: '   ',
          pin: '742913',
        ),
        throwsA(isA<ConfigException>()),
      );
      expect(
        () => ServiceConfig(
          host: '127.0.0.1',
          port: 8765,
          mediaPath: 'm',
          pin: '',
        ),
        throwsA(isA<ConfigException>()),
      );
      expect(
        () => ServiceConfig(
          host: '127.0.0.1',
          port: 8765,
          mediaPath: 'm',
          pin: List.filled(maxPinLength + 1, '7').join(),
        ),
        throwsA(isA<ConfigException>()),
      );
      expect(
        () => ServiceConfig(
          host: '127.0.0.1',
          port: 8765,
          mediaPath: 'm',
          pin: '742913',
          pinTtlSeconds: 0,
        ),
        throwsA(isA<ConfigException>()),
      );
      expect(
        () => ServiceConfig(
          host: '127.0.0.1',
          port: 8765,
          mediaPath: 'm',
          pin: '742913',
          maxPinAttempts: 0,
        ),
        throwsA(isA<ConfigException>()),
      );
      expect(
        () => ServiceConfig(
          host: '127.0.0.1',
          port: 8765,
          mediaPath: 'm',
          pin: '742913',
          lockSeconds: 0,
        ),
        throwsA(isA<ConfigException>()),
      );
      expect(
        () => ServiceConfig(
          host: '127.0.0.1',
          port: 8765,
          mediaPath: 'm',
          pin: List.filled(maxPinLength, '7').join(),
        ),
        returnsNormally,
      );
    });
  });
}
