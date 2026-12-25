import 'dart:math' as math;

import 'package:pm_domain/pm_domain.dart';
import 'package:test/test.dart';

import 'eq_test_support.dart';

EqPreset _preset(String id) => eqPresetById(id)!;

EqVectorCaseData _caseById(List<EqVectorCaseData> cases, String id) =>
    cases.firstWhere((vectorCase) => vectorCase.id == id);

double _peak(List<double> samples) {
  var peak = 0.0;
  for (final sample in samples) {
    final magnitude = sample.abs();
    if (magnitude > peak) peak = magnitude;
  }
  return peak;
}

double _dbToLinear(double db) => math.pow(10.0, db / 20.0).toDouble();

void _expectCoefficientValue(
  double actual,
  double expected,
  double tolerance,
  String label,
) {
  if (expected == 0.0) {
    expect(actual, 0.0, reason: '$label must be exactly 0');
  } else {
    final relativeError = (actual - expected).abs() / expected.abs();
    expect(
      relativeError,
      lessThanOrEqualTo(tolerance),
      reason: '$label actual=$actual expected=$expected rel=$relativeError',
    );
  }
}

void _expectCoefficients(
  EqBandCoefficients actual,
  EqBandCoefficients expected,
  double tolerance,
  String label,
) {
  _expectCoefficientValue(actual.b0, expected.b0, tolerance, '$label.b0');
  _expectCoefficientValue(actual.b1, expected.b1, tolerance, '$label.b1');
  _expectCoefficientValue(actual.b2, expected.b2, tolerance, '$label.b2');
  _expectCoefficientValue(actual.a1, expected.a1, tolerance, '$label.a1');
  _expectCoefficientValue(actual.a2, expected.a2, tolerance, '$label.a2');
}

void main() {
  late Map<String, Object?> vectors;
  late List<EqVectorCaseData> cases;
  late double coefficientTolerance;
  late double outputTolerance;

  setUpAll(() {
    vectors = readEqFixtureJson('vectors.json');
    cases = readEqVectorCases();
    final tolerances = asJsonObject(vectors['tolerances'], 'tolerances');
    coefficientTolerance = asDouble(
      tolerances['coefficientRelative'],
      'tolerances.coefficientRelative',
    );
    outputTolerance = asDouble(
      tolerances['outputAbsolute'],
      'tolerances.outputAbsolute',
    );
  });

  group('vector tolerances', () {
    test('are the frozen v1 thresholds', () {
      expect(coefficientTolerance, 1e-6);
      expect(outputTolerance, 1e-4);
      expect(cases, hasLength(19));
    });

    test('match spec.json tolerances', () {
      final spec = readEqFixtureJson('spec.json');
      final specTolerances = asJsonObject(
        spec['tolerances'],
        'spec.tolerances',
      );
      expect(coefficientTolerance, specTolerances['coefficientRelative']);
      expect(outputTolerance, specTolerances['outputAbsolute']);
    });
  });

  group('committed golden vectors', () {
    test('every case settings document is canonical and reloads unchanged', () {
      for (final vectorCase in cases) {
        expect(
          vectorCase.settings.toJson(),
          vectorCase.settingsJson,
          reason: vectorCase.id,
        );
        expect(
          EqSettings.tryFromJson(vectorCase.settingsJson),
          vectorCase.settings,
          reason: vectorCase.id,
        );
      }
    });

    test(
      'every expectedBypass flag equals settings.bypass and inverts dspActive',
      () {
        for (final vectorCase in cases) {
          expect(
            vectorCase.expectedBypass,
            vectorCase.settings.bypass,
            reason: vectorCase.id,
          );
          expect(
            vectorCase.settings.dspActive,
            !vectorCase.expectedBypass,
            reason: vectorCase.id,
          );
          expect(
            vectorCase.expectedBypass,
            !vectorCase.settings.enabled ||
                (vectorCase.settings.preampDb == 0.0 &&
                    vectorCase.settings.bandGains.every((gain) => gain == 0.0)),
            reason: vectorCase.id,
          );
        }
      },
    );

    test('all 19 cases match every expected coefficient at 1e-6 relative', () {
      for (final vectorCase in cases) {
        final actual = eqBandCoefficients(
          vectorCase.settings,
          vectorCase.sampleRate,
        );
        expect(actual, hasLength(eqBandCount), reason: vectorCase.id);
        for (var band = 0; band < eqBandCount; band++) {
          _expectCoefficients(
            actual[band],
            vectorCase.expectedCoefficients[band],
            coefficientTolerance,
            '${vectorCase.id} band $band',
          );
        }
      }
    });

    test('all 19 cases match every expected output at 1e-4 absolute', () {
      for (final vectorCase in cases) {
        final actual = eqProcessSamples(
          vectorCase.settings,
          vectorCase.sampleRate,
          vectorCase.input,
        );
        expect(actual, hasLength(64), reason: vectorCase.id);
        expect(
          vectorCase.expectedOutput,
          hasLength(actual.length),
          reason: vectorCase.id,
        );
        if (vectorCase.expectedBypass) {
          for (var i = 0; i < actual.length; i++) {
            expect(
              actual[i],
              vectorCase.input[i],
              reason: '${vectorCase.id} actual[$i]',
            );
          }
          continue;
        }
        var maxError = 0.0;
        var worstIndex = -1;
        for (var i = 0; i < actual.length; i++) {
          final error = (actual[i] - vectorCase.expectedOutput[i]).abs();
          if (error > maxError) {
            maxError = error;
            worstIndex = i;
          }
        }
        expect(
          maxError,
          lessThanOrEqualTo(outputTolerance),
          reason: '${vectorCase.id} maxAbsError=$maxError at index $worstIndex',
        );
      }
    });

    test(
      'bypass cases echo the input bit for bit, including committed expected',
      () {
        const bypassIds = <String>[
          'bypass_disabled_44100',
          'bypass_flat_44100',
          'bypass_disabled_nonflat_48000',
        ];
        for (final id in bypassIds) {
          final vectorCase = _caseById(cases, id);
          expect(vectorCase.expectedBypass, isTrue, reason: id);
          expect(vectorCase.settings.bypass, isTrue, reason: id);
          expect(vectorCase.settings.dspActive, isFalse, reason: id);
          final actual = eqProcessSamples(
            vectorCase.settings,
            vectorCase.sampleRate,
            vectorCase.input,
          );
          for (var i = 0; i < vectorCase.expectedOutput.length; i++) {
            expect(
              vectorCase.expectedOutput[i],
              vectorCase.input[i],
              reason: '$id expected[$i]',
            );
            expect(
              actual[i],
              vectorCase.expectedOutput[i],
              reason: '$id actual[$i]',
            );
          }
          expect(vectorCase.expectedOutput, vectorCase.input, reason: id);
        }
      },
    );

    test('no other vector case is marked bypass', () {
      const bypassIds = <String>{
        'bypass_disabled_44100',
        'bypass_flat_44100',
        'bypass_disabled_nonflat_48000',
      };
      for (final vectorCase in cases) {
        if (bypassIds.contains(vectorCase.id)) continue;
        expect(vectorCase.expectedBypass, isFalse, reason: vectorCase.id);
        expect(vectorCase.settings.dspActive, isTrue, reason: vectorCase.id);
        expect(
          vectorCase.expectedOutput,
          isNot(vectorCase.input),
          reason: vectorCase.id,
        );
      }
    });

    test(
      'bypass cases still carry full RBJ coefficients for their settings',
      () {
        final flat = _caseById(cases, 'bypass_flat_44100');
        expect(
          flat.expectedCoefficients.first,
          isNot(EqBandCoefficients.identity),
        );
        for (final coefficient in flat.expectedCoefficients) {
          expect(coefficient.b0, 1.0);
          expect(coefficient, isNot(EqBandCoefficients.identity));
        }
        final disabledPop = _caseById(cases, 'bypass_disabled_nonflat_48000');
        final activePop = _caseById(cases, 'pop_48000');
        expect(disabledPop.sampleRate, activePop.sampleRate);
        expect(
          disabledPop.expectedCoefficients,
          activePop.expectedCoefficients,
        );
        expect(
          disabledPop.expectedCoefficients,
          isNot(flat.expectedCoefficients),
        );
      },
    );

    test('pop coefficients differ at 44.1k, 48k and 96k', () {
      final at44100 = _caseById(cases, 'pop_44100').expectedCoefficients;
      final at48000 = _caseById(cases, 'pop_48000').expectedCoefficients;
      final at96000 = _caseById(cases, 'pop_96000').expectedCoefficients;
      for (var band = 0; band < eqBandCount; band++) {
        expect(at44100[band], isNot(at48000[band]), reason: 'band $band');
        expect(at44100[band], isNot(at96000[band]), reason: 'band $band');
        expect(at48000[band], isNot(at96000[band]), reason: 'band $band');
      }
    });
  });

  group('preset vector cases', () {
    test('match the Dart EqSettings factories', () {
      expect(
        _caseById(cases, 'bypass_disabled_44100').settings,
        EqSettings.flat(enabled: false),
      );
      expect(_caseById(cases, 'bypass_flat_44100').settings, EqSettings.flat());
      expect(
        _caseById(cases, 'bypass_disabled_nonflat_48000').settings,
        EqSettings.fromPreset(_preset('pop'), enabled: false),
      );
      expect(
        _caseById(cases, 'pop_44100').settings,
        EqSettings.fromPreset(_preset('pop')),
      );
      expect(
        _caseById(cases, 'pop_48000').settings,
        EqSettings.fromPreset(_preset('pop')),
      );
      expect(
        _caseById(cases, 'pop_96000').settings,
        EqSettings.fromPreset(_preset('pop')),
      );
      for (final id in <String>[
        'rock_48000',
        'classical_48000',
        'jazz_48000',
        'electronic_48000',
        'vocal_48000',
        'bass_48000',
      ]) {
        final presetId = id.substring(0, id.indexOf('_'));
        expect(
          _caseById(cases, id).settings,
          EqSettings.fromPreset(_preset(presetId)),
          reason: id,
        );
      }
    });

    test('preset cases carry the preset preamp and auto flag', () {
      for (final vectorCase in cases) {
        final id = vectorCase.settings.presetId;
        if (id == null) continue;
        if (id == 'flat' && vectorCase.id == 'bypass_disabled_44100') continue;
        final preset = _preset(id);
        expect(vectorCase.settings.preampAuto, isTrue, reason: vectorCase.id);
        expect(
          vectorCase.settings.preampDb,
          preset.preampDb,
          reason: vectorCase.id,
        );
        expect(
          vectorCase.settings.bandGains,
          preset.bandGains,
          reason: vectorCase.id,
        );
      }
    });
  });

  group('selected vector case semantics', () {
    test('preamp_only_48000 is a manual -6 dB preamp on flat bands', () {
      final vectorCase = _caseById(cases, 'preamp_only_48000');
      final settings = vectorCase.settings;
      expect(settings.enabled, isTrue);
      expect(settings.preampAuto, isFalse);
      expect(settings.preampDb, -6.0);
      expect(settings.presetId, isNull);
      expect(settings.bandGains, everyElement(0.0));
      expect(settings.bypass, isFalse);
      expect(settings.dspActive, isTrue);
      expect(vectorCase.expectedBypass, isFalse);
      expect(vectorCase.expectedOutput, isNot(vectorCase.input));
      final gain = _dbToLinear(-6.0);
      for (var i = 0; i < vectorCase.input.length; i++) {
        expect(
          vectorCase.expectedOutput[i],
          closeTo(vectorCase.input[i] * gain, 1e-12),
          reason: 'sample $i',
        );
      }
      for (final coefficient in vectorCase.expectedCoefficients) {
        expect(coefficient, isNot(EqBandCoefficients.identity));
      }
    });

    test('single_1k_boost_44100 is only band 5 +6 dB with auto preamp -6', () {
      final vectorCase = _caseById(cases, 'single_1k_boost_44100');
      final settings = vectorCase.settings;
      expect(settings.enabled, isTrue);
      expect(settings.preampAuto, isTrue);
      expect(settings.preampDb, -6.0);
      expect(settings.presetId, isNull);
      expect(settings.bandGains, <double>[0, 0, 0, 0, 0, 6, 0, 0, 0, 0]);
      expect(settings.bypass, isFalse);
      expect(settings.dspActive, isTrue);
      expect(vectorCase.expectedBypass, isFalse);
      // The committed input is the 100/1000/8000/62.5 Hz multi-tone.
      expect(vectorCase.input[0], 0.0);
      expect(vectorCase.input[1], isNot(0.0));
      expect(_peak(vectorCase.input), lessThanOrEqualTo(0.35));
      expect(
        vectorCase.expectedCoefficients[5],
        isNot(EqBandCoefficients.identity),
      );
    });

    test('single_1k_boost_manual_48000 uses a manual 0 dB preamp', () {
      final vectorCase = _caseById(cases, 'single_1k_boost_manual_48000');
      final settings = vectorCase.settings;
      expect(vectorCase.sampleRate, 48000);
      expect(settings.enabled, isTrue);
      expect(settings.preampAuto, isFalse);
      expect(settings.preampDb, 0.0);
      expect(settings.presetId, isNull);
      expect(settings.bandGains, <double>[0, 0, 0, 0, 0, 6, 0, 0, 0, 0]);
      expect(settings.bypass, isFalse);
      expect(settings.dspActive, isTrue);
      expect(vectorCase.expectedBypass, isFalse);
    });

    test(
      'single_1k_boost_manual_48000 input is a 64-frame 1 kHz sine at 0.2',
      () {
        final vectorCase = _caseById(cases, 'single_1k_boost_manual_48000');
        expect(vectorCase.input, hasLength(64));
        for (var n = 0; n < vectorCase.input.length; n++) {
          final expected = 0.2 * math.sin(2.0 * math.pi * 1000.0 * n / 48000.0);
          expect(vectorCase.input[n], closeTo(expected, 1e-15), reason: 'n=$n');
        }
        expect(_peak(vectorCase.input), closeTo(0.2, 1e-12));
      },
    );

    test(
      'single_1k_boost_manual_48000 output peak is clearly above the input',
      () {
        final vectorCase = _caseById(cases, 'single_1k_boost_manual_48000');
        final inputPeak = _peak(vectorCase.input);
        final outputPeak = _peak(vectorCase.expectedOutput);
        expect(inputPeak, closeTo(0.2, 1e-12));
        expect(outputPeak, greaterThan(0.37));
        expect(outputPeak, lessThan(0.41));
        expect(outputPeak / inputPeak, greaterThan(1.8));
        // The committed expected values are the +6 dB boost, not the -6 dB preamp
        // cancellation used by single_1k_boost_44100.
        final auto = _caseById(cases, 'single_1k_boost_44100');
        expect(auto.settings.preampDb, -6.0);
        expect(vectorCase.settings.preampDb, 0.0);
        expect(_peak(auto.expectedOutput), lessThan(inputPeak));
      },
    );

    test('all_boost_44100 uses +12 dB bands and auto preamp -12', () {
      final vectorCase = _caseById(cases, 'all_boost_44100');
      final settings = vectorCase.settings;
      expect(settings.enabled, isTrue);
      expect(settings.preampAuto, isTrue);
      expect(settings.preampDb, -12.0);
      expect(settings.presetId, isNull);
      expect(settings.bandGains, List<double>.filled(10, 12.0));
      expect(settings.bypass, isFalse);
      expect(settings.dspActive, isTrue);
      expect(_peak(vectorCase.expectedOutput), lessThan(1.0));
    });

    test('all_cut_48000 uses -12 dB bands and auto preamp 0', () {
      final vectorCase = _caseById(cases, 'all_cut_48000');
      final settings = vectorCase.settings;
      expect(settings.enabled, isTrue);
      expect(settings.preampAuto, isTrue);
      expect(settings.preampDb, 0.0);
      expect(settings.presetId, isNull);
      expect(settings.bandGains, List<double>.filled(10, -12.0));
      expect(settings.bypass, isFalse);
      expect(settings.dspActive, isTrue);
      expect(
        _peak(vectorCase.expectedOutput),
        lessThan(_peak(vectorCase.input)),
      );
    });

    test('low_rate_32000_guard makes only band 9 (16 kHz) identity', () {
      final vectorCase = _caseById(cases, 'low_rate_32000_guard');
      final settings = vectorCase.settings;
      expect(vectorCase.sampleRate, 32000);
      expect(settings.preampAuto, isTrue);
      expect(settings.preampDb, -3.0);
      expect(settings.bandGains, List<double>.filled(10, 3.0));
      expect(settings.bypass, isFalse);
      expect(vectorCase.expectedCoefficients[9], EqBandCoefficients.identity);
      for (var band = 0; band < 9; band++) {
        expect(
          vectorCase.expectedCoefficients[band],
          isNot(EqBandCoefficients.identity),
          reason: 'band $band',
        );
      }
      expect(16000.0, greaterThanOrEqualTo(eqNyquistSkipRatio * 32000));
      expect(_peak(vectorCase.expectedOutput), lessThan(1.0));
    });

    test('extremes_48000 alternates +12/-12 dB with auto preamp -12', () {
      final vectorCase = _caseById(cases, 'extremes_48000');
      final settings = vectorCase.settings;
      expect(settings.enabled, isTrue);
      expect(settings.preampAuto, isTrue);
      expect(settings.preampDb, -12.0);
      expect(settings.presetId, isNull);
      expect(settings.bandGains, <double>[
        12,
        -12,
        12,
        -12,
        12,
        -12,
        12,
        -12,
        12,
        -12,
      ]);
      expect(settings.bypass, isFalse);
      expect(vectorCase.input[0], 0.5);
      expect(vectorCase.input[1], 0.25);
      for (final coefficient in vectorCase.expectedCoefficients) {
        expect(coefficient.b0.isFinite, isTrue);
        expect(coefficient.b1.isFinite, isTrue);
        expect(coefficient.b2.isFinite, isTrue);
        expect(coefficient.a1.isFinite, isTrue);
        expect(coefficient.a2.isFinite, isTrue);
      }
      for (final sample in vectorCase.expectedOutput) {
        expect(sample.isFinite, isTrue);
        expect(sample.abs(), lessThan(1.0));
      }
    });
  });
}
