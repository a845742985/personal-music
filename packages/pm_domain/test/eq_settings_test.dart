import 'dart:convert';

import 'package:pm_domain/pm_domain.dart';
import 'package:test/test.dart';

List<double> _zeros() => List<double>.filled(eqBandCount, 0.0);

EqPreset _preset(String id) => eqPresetById(id)!;

const List<double> _popBands = <double>[
  2,
  2.5,
  1.5,
  0.5,
  0,
  0.5,
  1,
  2,
  2.5,
  1.5,
];

Map<String, Object?> _baseJson() => <String, Object?>{
  'specVersion': 1,
  'enabled': true,
  'bandGains': _zeros(),
  'preampDb': 0.0,
  'preampAuto': false,
  'presetId': null,
};

void main() {
  group('spec constants', () {
    test('freeze specVersion 1, ten bands, Q and the gain/preamp domains', () {
      expect(eqSpecVersion, 1);
      expect(eqBandCount, 10);
      expect(eqBandFrequencies, <double>[
        31.25,
        62.5,
        125,
        250,
        500,
        1000,
        2000,
        4000,
        8000,
        16000,
      ]);
      expect(eqBandQ, 1.414);
      expect(eqMinBandGainDb, -12.0);
      expect(eqMaxBandGainDb, 12.0);
      expect(eqBandGainStepDb, 0.5);
      expect(eqMinPreampDb, -24.0);
      expect(eqMaxPreampDb, 12.0);
      expect(eqPreampStepDb, 0.5);
      expect(eqNyquistSkipRatio, 0.49);
    });

    test('band frequencies are strictly ascending and unmodifiable', () {
      expect(eqBandFrequencies, hasLength(eqBandCount));
      for (var i = 1; i < eqBandFrequencies.length; i++) {
        expect(eqBandFrequencies[i], greaterThan(eqBandFrequencies[i - 1]));
      }
      expect(() => eqBandFrequencies.add(32000), throwsUnsupportedError);
    });
  });

  group('eqAutoPreampDb', () {
    test('returns -max(0, max band gain)', () {
      expect(eqAutoPreampDb(_zeros()), 0.0);
      expect(eqAutoPreampDb(<double>[0.5, 1.5, 0.5]), -1.5);
      expect(eqAutoPreampDb(<double>[-3, -1, -0.5]), 0.0);
      expect(eqAutoPreampDb(<double>[0, 0, 12]), -12.0);
      expect(eqAutoPreampDb(<double>[-12, -6, 6, 0]), -6.0);
      expect(eqAutoPreampDb(<double>[3.5]), -3.5);
    });

    test('returns 0.0 for an empty list and never returns negative zero', () {
      final empty = eqAutoPreampDb(<double>[]);
      expect(empty, 0.0);
      expect(empty.isNegative, isFalse);
      final none = eqAutoPreampDb(<double>[-12, 0, -0.5]);
      expect(none, 0.0);
      expect(none.isNegative, isFalse);
    });

    test('matches the preampDb of every built-in preset', () {
      for (final preset in eqPresets) {
        expect(
          eqAutoPreampDb(preset.bandGains),
          preset.preampDb,
          reason: preset.id,
        );
      }
    });

    test('matches the rule across the full legal gain domain', () {
      for (var halfSteps = -24; halfSteps <= 24; halfSteps++) {
        final gain = halfSteps * 0.5;
        final expected = gain > 0 ? -gain : 0.0;
        expect(
          eqAutoPreampDb(<double>[gain, 0, 0]),
          expected,
          reason: 'gain=$gain',
        );
      }
    });
  });

  group('presets', () {
    test('exposes exactly the eight v1 presets in wire order', () {
      expect(eqPresets.map((preset) => preset.id).toList(), <String>[
        'flat',
        'pop',
        'rock',
        'classical',
        'jazz',
        'electronic',
        'vocal',
        'bass',
      ]);
      for (final preset in eqPresets) {
        expect(preset.bandGains, hasLength(eqBandCount));
        expect(preset.name, isNotEmpty);
        expect(preset.tagline, isNotEmpty);
        expect(preset.preampDb, inInclusiveRange(eqMinPreampDb, eqMaxPreampDb));
      }
    });

    test('eqPresetById resolves every id and rejects unknown ids', () {
      for (final preset in eqPresets) {
        expect(identical(eqPresetById(preset.id), preset), isTrue);
      }
      expect(eqPresetById('night'), isNull);
      expect(eqPresetById('unknown'), isNull);
      expect(eqPresetById(''), isNull);
      expect(eqPresetById('POP'), isNull);
    });

    test('eqPresets and its band lists are unmodifiable', () {
      expect(() => eqPresets.add(eqPresets.first), throwsUnsupportedError);
      expect(() => eqPresets.first.bandGains.add(1.0), throwsUnsupportedError);
      expect(() => eqPresets.first.bandGains[0] = 1.0, throwsUnsupportedError);
    });

    test('EqPreset.toJson has the frozen keys and a defensive band copy', () {
      final preset = _preset('pop');
      final json = preset.toJson();
      expect(json.keys.toList(), <String>[
        'id',
        'name',
        'tagline',
        'bandGains',
        'preampDb',
      ]);
      expect(json['id'], 'pop');
      expect(json['name'], '流行');
      expect(json['tagline'], '人声明亮，节奏有弹性');
      expect(json['preampDb'], -2.5);
      final bands = json['bandGains']! as List<double>;
      expect(bands, _popBands);
      bands[0] = 99.0;
      expect(preset.bandGains[0], 2.0);
    });
  });

  group('EqSettings.flat and fromPreset', () {
    test('flat() is the enabled, bypassed default state', () {
      final flat = EqSettings.flat();
      expect(flat.enabled, isTrue);
      expect(flat.bandGains, _zeros());
      expect(flat.preampDb, 0.0);
      expect(flat.preampAuto, isTrue);
      expect(flat.presetId, 'flat');
      expect(flat.bypass, isTrue);
      expect(flat.dspActive, isFalse);
    });

    test(
      'flat(enabled: false) keeps the bands and preamp but forces bypass',
      () {
        final flat = EqSettings.flat(enabled: false);
        expect(flat.enabled, isFalse);
        expect(flat.bandGains, _zeros());
        expect(flat.preampDb, 0.0);
        expect(flat.preampAuto, isTrue);
        expect(flat.presetId, 'flat');
        expect(flat.bypass, isTrue);
        expect(flat.dspActive, isFalse);
        expect(flat, isNot(EqSettings.flat()));
      },
    );

    test('fromPreset copies bands, preamp, auto flag and preset id', () {
      for (final preset in eqPresets) {
        final settings = EqSettings.fromPreset(preset);
        expect(settings.enabled, isTrue, reason: preset.id);
        expect(settings.bandGains, preset.bandGains, reason: preset.id);
        expect(settings.preampDb, preset.preampDb, reason: preset.id);
        expect(settings.preampAuto, isTrue, reason: preset.id);
        expect(settings.presetId, preset.id, reason: preset.id);
        expect(settings.bypass, preset.id == 'flat', reason: preset.id);
      }
    });

    test('fromPreset honours enabled: false', () {
      final settings = EqSettings.fromPreset(_preset('pop'), enabled: false);
      expect(settings.enabled, isFalse);
      expect(settings.bandGains, _popBands);
      expect(settings.preampDb, -2.5);
      expect(settings.preampAuto, isTrue);
      expect(settings.presetId, 'pop');
      expect(settings.bypass, isTrue);
      expect(settings.dspActive, isFalse);
    });

    test('defensively copies the constructor band list', () {
      final source = _zeros();
      final settings = EqSettings(bandGains: source);
      source[0] = 6.0;
      expect(settings.bandGains[0], 0.0);
      expect(settings.bandGains, _zeros());
    });

    test('bandGains is unmodifiable on settings', () {
      final settings = EqSettings.flat();
      expect(() => settings.bandGains.add(1.0), throwsUnsupportedError);
      expect(() => settings.bandGains[0] = 1.0, throwsUnsupportedError);
      expect(settings.bandGains, isA<List<double>>());
    });

    test(
      'constructor defaults: enabled, preamp 0, manual preamp, no preset',
      () {
        final settings = EqSettings(bandGains: _zeros());
        expect(settings.enabled, isTrue);
        expect(settings.preampDb, 0.0);
        expect(settings.preampAuto, isFalse);
        expect(settings.presetId, isNull);
        expect(settings.bypass, isTrue);
        expect(settings.dspActive, isFalse);
      },
    );
  });

  group('validated constructor', () {
    test('accepts the inclusive band gain range on 0.5 dB steps', () {
      for (final gain in <double>[-12, -11.5, -0.5, 0, 0.5, 11.5, 12]) {
        expect(
          () =>
              EqSettings(bandGains: <double>[0, 0, 0, 0, 0, gain, 0, 0, 0, 0]),
          returnsNormally,
          reason: 'gain=$gain',
        );
      }
    });

    test('rejects a band list whose length is not ten', () {
      for (final length in <int>[0, 1, 9, 11, 12]) {
        expect(
          () => EqSettings(bandGains: List<double>.filled(length, 0.0)),
          throwsArgumentError,
          reason: 'length=$length',
        );
      }
    });

    test('rejects out-of-range and off-step band gains', () {
      for (final gain in <double>[
        12.5,
        -12.5,
        12.25,
        -12.25,
        0.25,
        -0.25,
        0.1,
        1.25,
        11.75,
      ]) {
        expect(
          () =>
              EqSettings(bandGains: <double>[0, 0, 0, 0, 0, gain, 0, 0, 0, 0]),
          throwsArgumentError,
          reason: 'gain=$gain',
        );
      }
    });

    test('rejects non-finite band gains', () {
      for (final gain in <double>[
        double.nan,
        double.infinity,
        -double.infinity,
      ]) {
        expect(
          () =>
              EqSettings(bandGains: <double>[0, 0, 0, 0, 0, gain, 0, 0, 0, 0]),
          throwsArgumentError,
          reason: 'gain=$gain',
        );
      }
    });

    test('accepts the inclusive preamp range on 0.5 dB steps', () {
      for (final preamp in <double>[-24, -23.5, -6, -0.5, 0, 0.5, 11.5, 12]) {
        final settings = EqSettings(bandGains: _zeros(), preampDb: preamp);
        expect(settings.preampDb, preamp);
      }
    });

    test('rejects out-of-range, off-step and non-finite preamp values', () {
      for (final preamp in <double>[
        12.5,
        -24.5,
        0.25,
        0.1,
        -6.25,
        11.75,
        double.nan,
        double.infinity,
        -double.infinity,
      ]) {
        expect(
          () => EqSettings(bandGains: _zeros(), preampDb: preamp),
          throwsArgumentError,
          reason: 'preamp=$preamp',
        );
      }
    });

    test('rejects unknown preset ids and accepts known ids or null', () {
      expect(
        () => EqSettings(bandGains: _zeros(), presetId: 'night'),
        throwsArgumentError,
      );
      expect(
        () => EqSettings(bandGains: _zeros(), presetId: ''),
        throwsArgumentError,
      );
      expect(
        () => EqSettings(bandGains: _zeros(), presetId: 'bogus'),
        throwsArgumentError,
      );
      expect(EqSettings(bandGains: _zeros()).presetId, isNull);
      expect(EqSettings(bandGains: _zeros(), presetId: 'pop').presetId, 'pop');
    });

    test('canonicalizes a valid preamp when preampAuto is true', () {
      final settings = EqSettings(
        bandGains: _popBands,
        preampDb: -6.0,
        preampAuto: true,
        presetId: 'pop',
      );
      expect(settings.preampAuto, isTrue);
      expect(settings.preampDb, -2.5);
      expect(settings, EqSettings.fromPreset(_preset('pop')));
      final manualPreamp = EqSettings(
        bandGains: _popBands,
        preampDb: -6.0,
        preampAuto: false,
        presetId: 'pop',
      );
      expect(manualPreamp.preampDb, -6.0);
      expect(manualPreamp.preampAuto, isFalse);
    });

    test('still validates the supplied preamp when preampAuto is true', () {
      expect(
        () =>
            EqSettings(bandGains: _popBands, preampDb: 100.0, preampAuto: true),
        throwsArgumentError,
      );
      expect(
        () =>
            EqSettings(bandGains: _popBands, preampDb: 0.25, preampAuto: true),
        throwsArgumentError,
      );
    });

    test('normalizes negative zero band and preamp values', () {
      final settings = EqSettings(
        bandGains: <double>[-0.0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        preampDb: -0.0,
      );
      expect(settings.bandGains[0], 0.0);
      expect(settings.bandGains[0].isNegative, isFalse);
      expect(settings.preampDb, 0.0);
      expect(settings.preampDb.isNegative, isFalse);
    });
  });

  group('bypass and dspActive', () {
    test('disabled always bypasses, even with a non-flat preset', () {
      final disabledFlat = EqSettings.flat(enabled: false);
      expect(disabledFlat.bypass, isTrue);
      expect(disabledFlat.dspActive, isFalse);
      final disabledPop = EqSettings.fromPreset(_preset('pop'), enabled: false);
      expect(disabledPop.bypass, isTrue);
      expect(disabledPop.dspActive, isFalse);
    });

    test('a flat, enabled state with 0 dB preamp bypasses', () {
      expect(EqSettings.flat().bypass, isTrue);
      expect(EqSettings.flat().dspActive, isFalse);
      expect(EqSettings(bandGains: _zeros(), preampAuto: false).bypass, isTrue);
    });

    test('flat gains with a non-zero preamp are active', () {
      for (final preamp in <double>[-24, -6, -0.5, 0.5, 12]) {
        final settings = EqSettings.flat().withPreampDb(preamp);
        expect(settings.bypass, isFalse, reason: 'preamp=$preamp');
        expect(settings.dspActive, isTrue, reason: 'preamp=$preamp');
      }
    });

    test('a single non-zero band is active even with 0 dB preamp', () {
      final boost = EqSettings.flat().withBandGain(5, 0.5);
      expect(boost.preampDb, -0.5);
      expect(boost.bypass, isFalse);
      expect(boost.dspActive, isTrue);
      final cut = EqSettings.flat().withBandGain(5, -0.5);
      expect(cut.preampDb, 0.0);
      expect(cut.bypass, isFalse);
      expect(cut.dspActive, isTrue);
    });

    test('bypass ignores presetId when the numeric state is flat', () {
      final settings = EqSettings(
        bandGains: _zeros(),
        preampDb: 0.0,
        preampAuto: false,
        presetId: 'pop',
      );
      expect(settings.presetId, 'pop');
      expect(settings.bypass, isTrue);
      expect(settings.dspActive, isFalse);
    });

    test(
      'every non-flat preset is active and flat is the only bypassed preset',
      () {
        for (final preset in eqPresets) {
          final settings = EqSettings.fromPreset(preset);
          expect(settings.bypass, preset.id == 'flat', reason: preset.id);
          expect(settings.dspActive, preset.id != 'flat', reason: preset.id);
        }
      },
    );

    test('withEnabled toggles bypass while preserving the tone state', () {
      final pop = EqSettings.fromPreset(_preset('pop'));
      final off = pop.withEnabled(false);
      expect(off.bypass, isTrue);
      expect(off.dspActive, isFalse);
      expect(off.bandGains, pop.bandGains);
      expect(off.preampDb, pop.preampDb);
      expect(off.preampAuto, pop.preampAuto);
      expect(off.presetId, pop.presetId);
      expect(off.withEnabled(true), pop);
      expect(pop.bypass, isFalse);
    });
  });

  group('withPreset', () {
    test('loads preset bands, auto preamp, id and enabled state', () {
      final rock = EqSettings.flat().withPreset('rock');
      final expected = EqSettings.fromPreset(_preset('rock'));
      expect(rock, expected);
      expect(rock.bandGains, _preset('rock').bandGains);
      expect(rock.preampDb, -3.0);
      expect(rock.preampAuto, isTrue);
      expect(rock.presetId, 'rock');
      expect(rock.enabled, isTrue);
      expect(rock.bypass, isFalse);
    });

    test('preserves a disabled switch', () {
      final settings = EqSettings.flat(enabled: false).withPreset('vocal');
      expect(settings.enabled, isFalse);
      expect(settings.presetId, 'vocal');
      expect(settings.preampDb, -2.5);
      expect(settings.bypass, isTrue);
    });

    test('withPreset(flat) returns the enabled flat state', () {
      final settings = EqSettings.fromPreset(_preset('pop')).withPreset('flat');
      expect(settings, EqSettings.flat());
      expect(settings.bypass, isTrue);
    });

    test('throws ArgumentError for unknown preset ids', () {
      final settings = EqSettings.flat();
      expect(() => settings.withPreset('night'), throwsArgumentError);
      expect(() => settings.withPreset(''), throwsArgumentError);
      expect(() => settings.withPreset('ROCK'), throwsArgumentError);
      expect(() => settings.withPreset('bogus'), throwsArgumentError);
    });

    test('replaces manual edits and restores the preset auto preamp', () {
      final edited = EqSettings.fromPreset(
        _preset('pop'),
      ).withPreampDb(-8.0).withBandGain(5, 6.0);
      expect(edited.presetId, isNull);
      expect(edited.preampDb, -8.0);
      final restored = edited.withPreset('pop');
      expect(restored, EqSettings.fromPreset(_preset('pop')));
      expect(restored.preampAuto, isTrue);
    });
  });

  group('withBandGain', () {
    test('edits one band, clears presetId and recomputes the auto preamp', () {
      final settings = EqSettings.flat().withBandGain(5, 6.0);
      expect(settings.bandGains, <double>[0, 0, 0, 0, 0, 6, 0, 0, 0, 0]);
      expect(settings.preampAuto, isTrue);
      expect(settings.preampDb, -6.0);
      expect(settings.presetId, isNull);
      expect(settings.enabled, isTrue);
      expect(settings.bypass, isFalse);
      expect(EqSettings.flat().preampAuto, isTrue);
    });

    test('auto preamp follows the new maximum band gain', () {
      final settings = EqSettings.fromPreset(
        _preset('pop'),
      ).withBandGain(1, 6.0);
      expect(settings.bandGains[1], 6.0);
      expect(settings.bandGains[0], 2.0);
      expect(settings.preampDb, -6.0);
      expect(settings.preampAuto, isTrue);
      expect(settings.presetId, isNull);
    });

    test('auto preamp falls when the maximum band gain is lowered', () {
      final settings = EqSettings.flat()
          .withBandGain(5, 6.0)
          .withBandGain(5, 2.0);
      expect(settings.preampDb, -2.0);
      expect(settings.preampAuto, isTrue);
      final cut = EqSettings.flat().withBandGain(5, 6.0).withBandGain(5, -3.0);
      expect(cut.preampDb, 0.0);
      expect(cut.bandGains[5], -3.0);
      expect(cut.bypass, isFalse);
    });

    test('preserves a manual preamp and its preampAuto=false flag', () {
      final settings = EqSettings.flat()
          .withPreampDb(-3.0)
          .withBandGain(5, 6.0);
      expect(settings.preampAuto, isFalse);
      expect(settings.preampDb, -3.0);
      expect(settings.presetId, isNull);
      expect(settings.bandGains[5], 6.0);
      expect(settings.bypass, isFalse);
    });

    test('does not mutate the receiver', () {
      final settings = EqSettings.fromPreset(_preset('rock'));
      final copy = EqSettings.fromPreset(_preset('rock'));
      final edited = settings.withBandGain(0, 9.0);
      expect(settings, copy);
      expect(edited.bandGains[0], 9.0);
      expect(edited.bandGains[6], settings.bandGains[6]);
    });

    test('accepts the inclusive range and step boundaries', () {
      for (final gain in <double>[-12, -11.5, -0.5, 0, 0.5, 11.5, 12]) {
        final settings = EqSettings.flat().withBandGain(0, gain);
        expect(settings.bandGains[0], gain, reason: 'gain=$gain');
      }
    });

    test('rejects invalid band values with ArgumentError', () {
      final settings = EqSettings.flat();
      for (final gain in <double>[
        12.5,
        -12.5,
        0.25,
        0.1,
        double.nan,
        double.infinity,
      ]) {
        expect(
          () => settings.withBandGain(5, gain),
          throwsArgumentError,
          reason: 'gain=$gain',
        );
      }
      expect(settings, EqSettings.flat());
    });

    test('rejects indexes outside 0..9 with RangeError', () {
      final settings = EqSettings.flat();
      for (final index in <int>[-1, 10, 100]) {
        expect(
          () => settings.withBandGain(index, 1.0),
          throwsRangeError,
          reason: 'index=$index',
        );
      }
      expect(
        () => settings.withBandGain(-1, 1.0),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('returns to bypass when an edited flat state is zeroed again', () {
      final settings = EqSettings.flat()
          .withBandGain(5, 0.5)
          .withBandGain(5, 0.0);
      expect(settings.presetId, isNull);
      expect(settings.preampAuto, isTrue);
      expect(settings.preampDb, 0.0);
      expect(settings.preampAuto, isTrue);
      expect(settings.bypass, isTrue);
      expect(settings.dspActive, isFalse);
      expect(settings, isNot(EqSettings.flat()));
    });

    test('preserves a disabled switch', () {
      final settings = EqSettings.flat(enabled: false).withBandGain(5, 3.0);
      expect(settings.enabled, isFalse);
      expect(settings.preampDb, -3.0);
      expect(settings.bypass, isTrue);
    });
  });

  group('withPreampDb', () {
    test('switches to manual preamp and clears presetId but keeps bands', () {
      final pop = EqSettings.fromPreset(_preset('pop'));
      final settings = pop.withPreampDb(-6.0);
      expect(settings.preampDb, -6.0);
      expect(settings.preampAuto, isFalse);
      expect(settings.presetId, isNull);
      expect(settings.bandGains, pop.bandGains);
      expect(settings.enabled, isTrue);
      expect(settings.bypass, isFalse);
      expect(pop.preampDb, -2.5);
      expect(pop.presetId, 'pop');
    });

    test('accepts the inclusive preamp domain', () {
      for (final preamp in <double>[-24, -6, -0.5, 0, 0.5, 12]) {
        final settings = EqSettings.flat().withPreampDb(preamp);
        expect(settings.preampDb, preamp, reason: 'preamp=$preamp');
        expect(settings.preampAuto, isFalse);
        expect(settings.presetId, isNull);
      }
    });

    test('rejects invalid preamp values', () {
      final settings = EqSettings.flat();
      for (final preamp in <double>[
        -24.5,
        12.5,
        0.25,
        double.nan,
        double.infinity,
      ]) {
        expect(
          () => settings.withPreampDb(preamp),
          throwsArgumentError,
          reason: 'preamp=$preamp',
        );
      }
    });

    test('manual 0 dB preamp on flat bands is bypass but no longer auto', () {
      final settings = EqSettings.flat().withPreampDb(0.0);
      expect(settings.preampAuto, isFalse);
      expect(settings.presetId, isNull);
      expect(settings.preampDb, 0.0);
      expect(settings.bypass, isTrue);
    });

    test('a manual 0 dB preamp with non-zero bands stays active', () {
      final settings = EqSettings.flat().withBandGain(5, 6.0).withPreampDb(0.0);
      expect(settings.preampAuto, isFalse);
      expect(settings.preampDb, 0.0);
      expect(settings.bypass, isFalse);
      expect(settings.dspActive, isTrue);
    });
  });

  group('withPreampAuto', () {
    test('recomputes the preamp and keeps bands and presetId', () {
      final settings = EqSettings.flat()
          .withBandGain(5, 3.0)
          .withPreampDb(-7.0)
          .withPreampAuto();
      expect(settings.preampDb, -3.0);
      expect(settings.preampAuto, isTrue);
      expect(settings.bandGains[5], 3.0);
      expect(settings.presetId, isNull);
      expect(settings.bypass, isFalse);
    });

    test('keeps a known presetId when the preamp was manual', () {
      final manual = EqSettings(
        bandGains: _popBands,
        preampDb: -6.0,
        preampAuto: false,
        presetId: 'pop',
      );
      final restored = manual.withPreampAuto();
      expect(restored.preampDb, -2.5);
      expect(restored.preampAuto, isTrue);
      expect(restored.presetId, 'pop');
      expect(restored, EqSettings.fromPreset(_preset('pop')));
    });

    test('is idempotent on auto-preamp settings', () {
      final pop = EqSettings.fromPreset(_preset('pop'));
      expect(pop.withPreampAuto(), pop);
    });

    test('all-cut bands with auto preamp are active at 0 dB preamp', () {
      final settings = EqSettings.flat()
          .withBandGain(0, -12.0)
          .withBandGain(1, -12.0)
          .withPreampAuto();
      expect(settings.preampDb, 0.0);
      expect(settings.preampAuto, isTrue);
      expect(settings.bypass, isFalse);
    });
  });

  group('reset', () {
    test('returns EqSettings.flat() regardless of prior state', () {
      final started = EqSettings.fromPreset(
        _preset('pop'),
      ).withBandGain(5, 6.0).withPreampDb(-9.0).withEnabled(false);
      final reset = started.reset();
      expect(reset, EqSettings.flat());
      expect(reset.enabled, isTrue);
      expect(reset.bypass, isTrue);
      expect(reset.preampAuto, isTrue);
      expect(reset.presetId, 'flat');
      expect(identical(started, reset), isFalse);
    });

    test('reset of a modified flat() restores the flat preset id', () {
      final modified = EqSettings.flat().withBandGain(5, 2.0);
      expect(modified.presetId, isNull);
      expect(modified.reset(), EqSettings.flat());
    });
  });

  group('JSON', () {
    test('toJson has the frozen keys in order and exact flat values', () {
      final flat = EqSettings.flat();
      final json = flat.toJson();
      expect(json.keys.toList(), <String>[
        'specVersion',
        'enabled',
        'bandGains',
        'preampDb',
        'preampAuto',
        'presetId',
      ]);
      expect(json, <String, Object?>{
        'specVersion': 1,
        'enabled': true,
        'bandGains': _zeros(),
        'preampDb': 0.0,
        'preampAuto': true,
        'presetId': 'flat',
      });
      expect(json['specVersion'], isA<int>());
      expect(json['bandGains'], isA<List<double>>());
    });

    test('toJson reflects disabled, preset, manual preamp and edit state', () {
      final pop = EqSettings.fromPreset(_preset('pop'), enabled: false);
      expect(pop.toJson(), <String, Object?>{
        'specVersion': 1,
        'enabled': false,
        'bandGains': _popBands,
        'preampDb': -2.5,
        'preampAuto': true,
        'presetId': 'pop',
      });
      final edited = EqSettings.fromPreset(_preset('pop')).withBandGain(5, 6.0);
      expect(edited.toJson(), <String, Object?>{
        'specVersion': 1,
        'enabled': true,
        'bandGains': <double>[2, 2.5, 1.5, 0.5, 0, 6, 1, 2, 2.5, 1.5],
        'preampDb': -6.0,
        'preampAuto': true,
        'presetId': null,
      });
    });

    test('toJson returns a band list copy that cannot mutate settings', () {
      final settings = EqSettings.fromPreset(_preset('pop'));
      final json = settings.toJson();
      final bands = json['bandGains']! as List<double>;
      bands[0] = 99.0;
      expect(settings.bandGains[0], 2.0);
    });

    test('round-trips every preset and representative edited states', () {
      final states = <EqSettings>[
        EqSettings.flat(),
        EqSettings.flat(enabled: false),
        for (final preset in eqPresets) EqSettings.fromPreset(preset),
        for (final preset in eqPresets)
          EqSettings.fromPreset(preset, enabled: false),
        EqSettings.flat().withBandGain(5, 6.0),
        EqSettings.flat().withBandGain(5, 6.0).withPreampDb(0.0),
        EqSettings.flat().withBandGain(5, -12.0),
        EqSettings.flat().withPreampDb(-24.0),
        EqSettings.flat().withPreampDb(12.0),
        EqSettings.fromPreset(_preset('pop')).withPreampDb(-1.0),
        EqSettings.fromPreset(_preset('rock')).withBandGain(3, 12.0),
        EqSettings(
          bandGains: <double>[12, -12, 12, -12, 12, -12, 12, -12, 12, -12],
          preampAuto: true,
        ),
      ];
      for (final state in states) {
        final encoded = jsonEncode(state.toJson());
        final decoded = jsonDecode(encoded);
        final restored = EqSettings.tryFromJson(decoded);
        expect(restored, isNotNull, reason: encoded);
        expect(restored, state, reason: encoded);
        expect(restored!.hashCode, state.hashCode, reason: encoded);
        expect(EqSettings.tryFromJson(state.toJson()), state, reason: encoded);
      }
    });

    test('accepts integer JSON numbers and normalizes them to doubles', () {
      final decoded = jsonDecode(
        '{"specVersion":1,"enabled":true,'
        '"bandGains":[0,0,0,0,0,6,0,0,0,0],'
        '"preampDb":-6,"preampAuto":true,"presetId":null}',
      );
      final settings = EqSettings.tryFromJson(decoded);
      expect(settings, isNotNull);
      expect(settings!.bandGains[5], 6.0);
      expect(settings.bandGains[5], isA<double>());
      expect(settings.preampDb, -6.0);
      expect(settings, EqSettings.flat().withBandGain(5, 6.0));
    });

    test(
      'unknown presetId is normalized to null without rejecting the rest',
      () {
        final json = _baseJson()
          ..['bandGains'] = List<double>.of(_popBands)
          ..['preampDb'] = -2.5
          ..['preampAuto'] = true
          ..['presetId'] = 'night';
        final settings = EqSettings.tryFromJson(json);
        expect(settings, isNotNull);
        expect(settings!.presetId, isNull);
        expect(settings.bandGains, _popBands);
        expect(settings.preampDb, -2.5);
        expect(settings.preampAuto, isTrue);
        expect(settings.bypass, isFalse);
        expect(
          settings,
          EqSettings(bandGains: _popBands, preampDb: -2.5, preampAuto: true),
        );
      },
    );

    test('absent or null presetId parses as null', () {
      final absent = _baseJson()..remove('presetId');
      final parsedAbsent = EqSettings.tryFromJson(absent);
      expect(parsedAbsent, isNotNull);
      expect(parsedAbsent!.presetId, isNull);
      expect(parsedAbsent, EqSettings.tryFromJson(_baseJson()));
      final explicitNull = _baseJson()..['presetId'] = null;
      expect(EqSettings.tryFromJson(explicitNull)!.presetId, isNull);
    });

    test('canonicalizes preampDb when preampAuto is true', () {
      final json = _baseJson()
        ..['bandGains'] = List<double>.of(_popBands)
        ..['preampDb'] = -6.0
        ..['preampAuto'] = true
        ..['presetId'] = 'pop';
      final settings = EqSettings.tryFromJson(json);
      expect(settings, isNotNull);
      expect(settings!.preampDb, -2.5);
      expect(settings, EqSettings.fromPreset(_preset('pop')));
      final single = _baseJson()
        ..['bandGains'] = <double>[0, 0, 0, 0, 0, 6, 0, 0, 0, 0]
        ..['preampDb'] = 0.0
        ..['preampAuto'] = true;
      final parsedSingle = EqSettings.tryFromJson(single);
      expect(parsedSingle!.preampDb, -6.0);
    });

    test('keeps an explicit manual preamp when preampAuto is false', () {
      final json = _baseJson()
        ..['bandGains'] = List<double>.of(_popBands)
        ..['preampDb'] = -6.0
        ..['preampAuto'] = false;
      final settings = EqSettings.tryFromJson(json);
      expect(settings, isNotNull);
      expect(settings!.preampDb, -6.0);
      expect(settings.preampAuto, isFalse);
      expect(settings.presetId, isNull);
    });

    test('validates the supplied preampDb even when preampAuto is true', () {
      final tooHigh = _baseJson()
        ..['preampDb'] = 100.0
        ..['preampAuto'] = true;
      expect(EqSettings.tryFromJson(tooHigh), isNull);
      final offStep = _baseJson()
        ..['preampDb'] = 0.25
        ..['preampAuto'] = true;
      expect(EqSettings.tryFromJson(offStep), isNull);
    });

    test('rejects unknown or wrongly typed specVersion values', () {
      for (final version in <Object?>[null, 0, 2, -1, 1.0, 1.5, '1', true]) {
        final json = _baseJson()..['specVersion'] = version;
        expect(
          EqSettings.tryFromJson(json),
          isNull,
          reason: 'version=$version',
        );
      }
      expect(
        EqSettings.tryFromJson(_baseJson()..remove('specVersion')),
        isNull,
      );
    });

    test('rejects non-map and missing-field documents', () {
      expect(EqSettings.tryFromJson(null), isNull);
      expect(EqSettings.tryFromJson(42), isNull);
      expect(EqSettings.tryFromJson('{}'), isNull);
      expect(EqSettings.tryFromJson(true), isNull);
      expect(EqSettings.tryFromJson(<Object?>[]), isNull);
      expect(EqSettings.tryFromJson(<Object?, Object?>{}), isNull);
      for (final key in <String>[
        'specVersion',
        'enabled',
        'bandGains',
        'preampDb',
        'preampAuto',
      ]) {
        final json = _baseJson()..remove(key);
        expect(EqSettings.tryFromJson(json), isNull, reason: 'missing $key');
      }
    });

    test('rejects invalid enabled, preampAuto and presetId types', () {
      for (final value in <Object?>[null, 0, 1, 'true', <Object?>[]]) {
        expect(
          EqSettings.tryFromJson(_baseJson()..['enabled'] = value),
          isNull,
          reason: 'enabled=$value',
        );
        expect(
          EqSettings.tryFromJson(_baseJson()..['preampAuto'] = value),
          isNull,
          reason: 'preampAuto=$value',
        );
      }
      for (final value in <Object?>[
        0,
        true,
        <Object?>[],
        <String, Object?>{},
      ]) {
        expect(
          EqSettings.tryFromJson(_baseJson()..['presetId'] = value),
          isNull,
          reason: 'presetId=$value',
        );
      }
    });

    test('rejects invalid bandGains shapes and values', () {
      final badBands = <Object?>[
        null,
        'bands',
        10,
        <String, Object?>{'0': 0},
        <double>[],
        List<double>.filled(9, 0.0),
        List<double>.filled(11, 0.0),
        <Object?>[0, 0, 0, 0, 0, 6, 0, 0, 0, '6'],
        <Object?>[0, 0, 0, 0, 0, 6, 0, 0, 0, null],
        <Object?>[0, 0, 0, 0, 0, 12.5, 0, 0, 0, 0],
        <Object?>[0, 0, 0, 0, 0, -12.5, 0, 0, 0, 0],
        <Object?>[0, 0, 0, 0, 0, 0.25, 0, 0, 0, 0],
        <Object?>[0, 0, 0, 0, 0, double.nan, 0, 0, 0, 0],
        <Object?>[0, 0, 0, 0, 0, double.infinity, 0, 0, 0, 0],
      ];
      for (final bands in badBands) {
        expect(
          EqSettings.tryFromJson(_baseJson()..['bandGains'] = bands),
          isNull,
          reason: 'bandGains=$bands',
        );
      }
    });

    test('rejects invalid preampDb shapes and values', () {
      for (final preamp in <Object?>[
        null,
        '0',
        12.5,
        -24.5,
        0.25,
        0.1,
        double.nan,
        double.infinity,
        -double.infinity,
      ]) {
        expect(
          EqSettings.tryFromJson(_baseJson()..['preampDb'] = preamp),
          isNull,
          reason: 'preampDb=$preamp',
        );
      }
    });

    test('round-trips a disabled populated state through jsonEncode', () {
      final settings = EqSettings.fromPreset(
        _preset('electronic'),
        enabled: false,
      );
      final parsed = EqSettings.tryFromJson(
        jsonDecode(jsonEncode(settings.toJson())),
      );
      expect(parsed, settings);
      expect(parsed!.bypass, isTrue);
      expect(parsed.enabled, isFalse);
      expect(parsed.presetId, 'electronic');
    });
  });

  group('equality and hashCode', () {
    test('equal values are equal and share a hashCode', () {
      final a = EqSettings.fromPreset(_preset('jazz'));
      final b = EqSettings.fromPreset(_preset('jazz'));
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a == a, isTrue);
      expect(EqSettings.flat(), EqSettings.flat());
    });

    test('every field participates in equality', () {
      final base = EqSettings.fromPreset(_preset('pop'));
      final differentEnabled = base.withEnabled(false);
      final differentBand = base.withBandGain(0, 3.0);
      final differentPreamp = base.withPreampDb(-6.0);
      final differentPresetId = EqSettings(
        bandGains: base.bandGains,
        preampDb: base.preampDb,
        preampAuto: base.preampAuto,
        presetId: 'rock',
      );
      final differentAuto = EqSettings(
        bandGains: base.bandGains,
        preampDb: base.preampDb,
        preampAuto: false,
        presetId: base.presetId,
      );
      for (final other in <EqSettings>[
        differentEnabled,
        differentBand,
        differentPreamp,
        differentPresetId,
        differentAuto,
      ]) {
        expect(base, isNot(other));
      }
      expect(base, isNot(EqSettings.flat()));
      expect(base == Object(), isFalse);
    });

    test('band order matters even when the multiset of gains is equal', () {
      final a = EqSettings(bandGains: <double>[6, 0, 0, 0, 0, 0, 0, 0, 0, 0]);
      final b = EqSettings(bandGains: <double>[0, 0, 0, 0, 0, 6, 0, 0, 0, 0]);
      expect(a, isNot(b));
      expect(a.bandGains, isNot(b.bandGains));
    });

    test('EqBandCoefficients implements value equality and JSON', () {
      const first = EqBandCoefficients(
        b0: 1.0,
        b1: 0.5,
        b2: 0.25,
        a1: -0.5,
        a2: 0.125,
      );
      const second = EqBandCoefficients(
        b0: 1.0,
        b1: 0.5,
        b2: 0.25,
        a1: -0.5,
        a2: 0.125,
      );
      const different = EqBandCoefficients(
        b0: 1.0,
        b1: 0.5,
        b2: 0.25,
        a1: -0.5,
        a2: 0.126,
      );
      expect(first, second);
      expect(first.hashCode, second.hashCode);
      expect(first, isNot(different));
      expect(first.toJson(), <String, Object?>{
        'b0': 1.0,
        'b1': 0.5,
        'b2': 0.25,
        'a1': -0.5,
        'a2': 0.125,
      });
      expect(first.toJson().keys.toList(), <String>[
        'b0',
        'b1',
        'b2',
        'a1',
        'a2',
      ]);
      expect(
        EqBandCoefficients.identity,
        const EqBandCoefficients(b0: 1.0, b1: 0.0, b2: 0.0, a1: 0.0, a2: 0.0),
      );
      expect(first == Object(), isFalse);
    });

    test('toString exposes all state fields for diagnostics', () {
      final text = EqSettings.fromPreset(_preset('pop')).toString();
      expect(text, contains('EqSettings'));
      expect(text, contains('enabled: true'));
      expect(text, contains('preampDb: -2.5'));
      expect(text, contains('preampAuto: true'));
      expect(text, contains('presetId: pop'));
    });
  });
}
