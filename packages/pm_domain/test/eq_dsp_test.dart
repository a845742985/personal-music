import 'dart:math' as math;

import 'package:pm_domain/pm_domain.dart';
import 'package:test/test.dart';

EqPreset _preset(String id) => eqPresetById(id)!;

double _dbToLinear(double db) => math.pow(10.0, db / 20.0).toDouble();

List<double> _sine({
  required double frequency,
  required double amplitude,
  required int sampleRate,
  required int frames,
}) {
  return List<double>.generate(frames, (index) {
    return amplitude * math.sin(2.0 * math.pi * frequency * index / sampleRate);
  }, growable: false);
}

/// 64-frame multi-tone used by the committed fixture generator.
List<double> _multiInput(int sampleRate) {
  const frequencies = <double>[62.5, 100.0, 1000.0, 8000.0];
  const amplitudes = <double>[0.06, 0.08, 0.08, 0.06];
  return List<double>.generate(64, (index) {
    var sample = 0.0;
    for (var i = 0; i < frequencies.length; i++) {
      sample +=
          amplitudes[i] *
          math.sin(2.0 * math.pi * frequencies[i] * index / sampleRate);
    }
    return sample;
  }, growable: false);
}

/// Steady-state sine amplitude from RMS, skipping the filter transient.
double _steadyAmplitude(List<double> samples, {int skipFrames = 4800}) {
  var sum = 0.0;
  var count = 0;
  for (var i = skipFrames; i < samples.length; i++) {
    sum += samples[i] * samples[i];
    count++;
  }
  return math.sqrt(sum / count) * math.sqrt2;
}

double _magnitudeAt(EqBandCoefficients c, double frequency, int sampleRate) {
  final w = 2.0 * math.pi * frequency / sampleRate;
  final cosW = math.cos(w);
  final cos2W = math.cos(2.0 * w);
  final sinW = math.sin(w);
  final sin2W = math.sin(2.0 * w);
  final numRe = c.b0 + c.b1 * cosW + c.b2 * cos2W;
  final numIm = -c.b1 * sinW - c.b2 * sin2W;
  final denRe = 1.0 + c.a1 * cosW + c.a2 * cos2W;
  final denIm = -c.a1 * sinW - c.a2 * sin2W;
  final numPower = numRe * numRe + numIm * numIm;
  final denPower = denRe * denRe + denIm * denIm;
  return math.sqrt(numPower / denPower);
}

/// Independent RBJ peaking computation used to cross-check the library.
List<double> _referenceRbj({
  required double frequency,
  required double gainDb,
  required int sampleRate,
}) {
  final a = math.pow(10.0, gainDb / 40.0).toDouble();
  final w0 = 2.0 * math.pi * frequency / sampleRate;
  final alpha = math.sin(w0) / (2.0 * eqBandQ);
  final a0 = 1.0 + alpha / a;
  return <double>[
    (1.0 + alpha * a) / a0,
    (-2.0 * math.cos(w0)) / a0,
    (1.0 - alpha * a) / a0,
    (-2.0 * math.cos(w0)) / a0,
    (1.0 - alpha / a) / a0,
  ];
}

void main() {
  group('eqBandCoefficients', () {
    test('returns ten coefficients in ascending band order', () {
      final coefficients = eqBandCoefficients(EqSettings.flat(), 44100);
      expect(coefficients, hasLength(eqBandCount));
      for (final coefficient in coefficients) {
        expect(coefficient, isA<EqBandCoefficients>());
      }
    });

    test('flat settings still return normalized RBJ peaking coefficients', () {
      final coefficients = eqBandCoefficients(EqSettings.flat(), 44100);
      for (var band = 0; band < eqBandCount; band++) {
        final c = coefficients[band];
        expect(c.b0, 1.0, reason: 'band $band b0');
        expect(c.b1, c.a1, reason: 'band $band b1 == a1');
        expect(c.b2, c.a2, reason: 'band $band b2 == a2');
        expect(c, isNot(EqBandCoefficients.identity), reason: 'band $band');
        expect(c.b1.isFinite, isTrue, reason: 'band $band b1 finite');
        expect(c.b2.isFinite, isTrue, reason: 'band $band b2 finite');
      }
    });

    test('band 5 +6 dB at 44100 matches an independent RBJ computation', () {
      final settings = EqSettings.flat().withBandGain(5, 6.0).withPreampDb(0.0);
      final coefficients = eqBandCoefficients(settings, 44100);
      final expected = _referenceRbj(
        frequency: 1000.0,
        gainDb: 6.0,
        sampleRate: 44100,
      );
      final actual = coefficients[5];
      expect(actual.b0, closeTo(expected[0], 1e-15));
      expect(actual.b1, closeTo(expected[1], 1e-15));
      expect(actual.b2, closeTo(expected[2], 1e-15));
      expect(actual.a1, closeTo(expected[3], 1e-15));
      expect(actual.a2, closeTo(expected[4], 1e-15));
    });

    test('all ten bands match an independent RBJ computation at 48000', () {
      for (var band = 0; band < eqBandCount; band++) {
        final gain = band.isEven ? 12.0 : -12.0;
        final settings = EqSettings.flat()
            .withBandGain(band, gain)
            .withPreampDb(0.0);
        final actual = eqBandCoefficients(settings, 48000)[band];
        final expected = _referenceRbj(
          frequency: eqBandFrequencies[band],
          gainDb: gain,
          sampleRate: 48000,
        );
        expect(actual.b0, closeTo(expected[0], 1e-14), reason: 'band $band');
        expect(actual.b1, closeTo(expected[1], 1e-14), reason: 'band $band');
        expect(actual.b2, closeTo(expected[2], 1e-14), reason: 'band $band');
        expect(actual.a1, closeTo(expected[3], 1e-14), reason: 'band $band');
        expect(actual.a2, closeTo(expected[4], 1e-14), reason: 'band $band');
      }
    });

    test('each band peaks at its own center frequency with +-6 dB', () {
      for (var band = 0; band < eqBandCount; band++) {
        for (final gain in <double>[6.0, -6.0]) {
          final settings = EqSettings.flat()
              .withBandGain(band, gain)
              .withPreampDb(0.0);
          final coefficients = eqBandCoefficients(settings, 48000);
          final magnitude = _magnitudeAt(
            coefficients[band],
            eqBandFrequencies[band],
            48000,
          );
          expect(
            magnitude,
            closeTo(_dbToLinear(gain), 1e-9),
            reason: 'band $band gain $gain',
          );
          for (var other = 0; other < eqBandCount; other++) {
            if (other == band) continue;
            expect(
              _magnitudeAt(coefficients[other], eqBandFrequencies[band], 48000),
              closeTo(1.0, 1e-9),
              reason: '0 dB band $other at ${eqBandFrequencies[band]} Hz',
            );
          }
        }
      }
    });

    test('coefficients are recomputed per sample rate', () {
      final pop = EqSettings.fromPreset(_preset('pop'));
      final at44100 = eqBandCoefficients(pop, 44100);
      final at48000 = eqBandCoefficients(pop, 48000);
      final at96000 = eqBandCoefficients(pop, 96000);
      for (var band = 0; band < eqBandCount; band++) {
        expect(at44100[band], isNot(EqBandCoefficients.identity));
        expect(at48000[band], isNot(EqBandCoefficients.identity));
        expect(at96000[band], isNot(EqBandCoefficients.identity));
        expect(at44100[band], isNot(at48000[band]), reason: 'band $band');
        expect(at44100[band], isNot(at96000[band]), reason: 'band $band');
        expect(at48000[band], isNot(at96000[band]), reason: 'band $band');
      }
    });

    test('0 dB bands keep RBJ coefficients and are not identity', () {
      final coefficients = eqBandCoefficients(EqSettings.flat(), 48000);
      for (final coefficient in coefficients) {
        expect(coefficient, isNot(EqBandCoefficients.identity));
        expect(coefficient.b0, 1.0);
        expect(coefficient.b1, coefficient.a1);
        expect(coefficient.b2, coefficient.a2);
        expect(coefficient.b1, isNot(0.0));
      }
    });

    test('coefficients ignore enabled and bypass state', () {
      final pop = EqSettings.fromPreset(_preset('pop'));
      final disabledPop = EqSettings.fromPreset(_preset('pop'), enabled: false);
      expect(
        eqBandCoefficients(disabledPop, 48000),
        eqBandCoefficients(pop, 48000),
      );
      expect(
        eqBandCoefficients(EqSettings.flat(enabled: false), 44100),
        eqBandCoefficients(EqSettings.flat(), 44100),
      );
    });

    test('rejects non-positive sample rates with ArgumentError', () {
      for (final sampleRate in <int>[0, -1, -44100, -96000]) {
        expect(
          () => eqBandCoefficients(EqSettings.flat(), sampleRate),
          throwsArgumentError,
          reason: 'sampleRate=$sampleRate',
        );
      }
    });

    test('bands at or above 0.49 * sampleRate are identity', () {
      for (final sampleRate in <int>[32000, 44100, 48000, 96000]) {
        final coefficients = eqBandCoefficients(EqSettings.flat(), sampleRate);
        for (var band = 0; band < eqBandCount; band++) {
          final guarded =
              eqBandFrequencies[band] >= eqNyquistSkipRatio * sampleRate;
          expect(
            coefficients[band] == EqBandCoefficients.identity,
            guarded,
            reason: 'band $band at $sampleRate Hz',
          );
        }
      }
      final at32000 = eqBandCoefficients(EqSettings.flat(), 32000);
      expect(at32000[9], EqBandCoefficients.identity);
      expect(at32000[8], isNot(EqBandCoefficients.identity));
      final at8000 = eqBandCoefficients(EqSettings.flat(), 8000);
      expect(at8000[7], EqBandCoefficients.identity);
      expect(at8000[8], EqBandCoefficients.identity);
      expect(at8000[9], EqBandCoefficients.identity);
      expect(at8000[6], isNot(EqBandCoefficients.identity));
    });

    test('the 0.49 guard uses a >= comparison at the float boundary', () {
      // 0.49 * 32653 = 15999.97 < 16000 -> band 9 is skipped.
      // 0.49 * 32654 = 16000.46 > 16000 -> band 9 is computed.
      final below = eqBandCoefficients(EqSettings.flat(), 32653);
      final above = eqBandCoefficients(EqSettings.flat(), 32654);
      expect(below[9], EqBandCoefficients.identity);
      expect(above[9], isNot(EqBandCoefficients.identity));
      expect(above[9].b1, isNot(0.0));
    });

    test('identity coefficients are the exact canonical values', () {
      const identity = EqBandCoefficients.identity;
      expect(identity.b0, 1.0);
      expect(identity.b1, 0.0);
      expect(identity.b2, 0.0);
      expect(identity.a1, 0.0);
      expect(identity.a2, 0.0);
      expect(identity.b1.isNegative, isFalse);
      expect(identity.toJson(), <String, Object?>{
        'b0': 1.0,
        'b1': 0.0,
        'b2': 0.0,
        'a1': 0.0,
        'a2': 0.0,
      });
    });
  });

  group('eqProcessSamples argument validation', () {
    test('rejects non-positive sample rates even when bypassed', () {
      for (final settings in <EqSettings>[
        EqSettings.flat(),
        EqSettings.fromPreset(_preset('pop')),
      ]) {
        expect(
          () => eqProcessSamples(settings, 0, <double>[0.1, 0.2]),
          throwsArgumentError,
        );
        expect(
          () => eqProcessSamples(settings, -48000, <double>[0.1, 0.2]),
          throwsArgumentError,
        );
      }
    });

    test('rejects channels <= 0 even when bypassed', () {
      for (final settings in <EqSettings>[
        EqSettings.flat(),
        EqSettings.fromPreset(_preset('pop')),
      ]) {
        expect(
          () => eqProcessSamples(settings, 48000, <double>[
            0.1,
            0.2,
          ], channels: 0),
          throwsArgumentError,
        );
        expect(
          () => eqProcessSamples(settings, 48000, <double>[
            0.1,
            0.2,
          ], channels: -2),
          throwsArgumentError,
        );
      }
    });

    test('rejects input lengths that are not a multiple of channels', () {
      final active = EqSettings.flat().withBandGain(5, 6.0);
      final flat = EqSettings.flat();
      for (final settings in <EqSettings>[flat, active]) {
        for (final channels in <int>[2, 3, 4]) {
          for (final length in <int>[1, 3, 5, 7]) {
            if (length % channels == 0) continue;
            expect(
              () => eqProcessSamples(
                settings,
                48000,
                List<double>.filled(length, 0.1),
                channels: channels,
              ),
              throwsArgumentError,
              reason: 'length=$length channels=$channels',
            );
          }
        }
      }
    });

    test('accepts valid interleaved lengths for stereo and quad', () {
      final settings = EqSettings.fromPreset(_preset('pop'));
      for (final channels in <int>[1, 2, 4]) {
        final input = List<double>.filled(channels * 16, 0.05);
        final output = eqProcessSamples(
          settings,
          48000,
          input,
          channels: channels,
        );
        expect(output, hasLength(input.length));
      }
    });

    test('empty inputs return empty outputs for any settings and channels', () {
      for (final settings in <EqSettings>[
        EqSettings.flat(),
        EqSettings.fromPreset(_preset('rock')),
      ]) {
        for (final channels in <int>[1, 2, 4]) {
          expect(
            eqProcessSamples(settings, 48000, <double>[], channels: channels),
            isEmpty,
          );
        }
      }
    });
  });

  group('eqProcessSamples bypass', () {
    test('enabled flat returns an exact copy of the input', () {
      final input = _multiInput(44100);
      final output = eqProcessSamples(EqSettings.flat(), 44100, input);
      expect(output, input);
      expect(identical(output, input), isFalse);
      output[0] = 123.0;
      expect(input[0], 0.0);
    });

    test('disabled non-flat settings echo the input exactly', () {
      final input = _multiInput(48000);
      final settings = EqSettings.fromPreset(_preset('pop'), enabled: false);
      final output = eqProcessSamples(settings, 48000, input);
      expect(output, input);
      expect(identical(output, input), isFalse);
    });

    test(
      'bypass preserves negative zero and extreme finite values bit for bit',
      () {
        final input = <double>[-0.0, 1e-300, -1e-300, 123456.789, -0.5, 1e300];
        final output = eqProcessSamples(EqSettings.flat(), 44100, input);
        expect(output, input);
        expect(output[0].isNegative, input[0].isNegative);
        expect(output[5], input[5]);
      },
    );

    test('processing never mutates the input list', () {
      final input = _multiInput(48000);
      final snapshot = List<double>.of(input);
      final settings = EqSettings.fromPreset(_preset('electronic'));
      final output = eqProcessSamples(settings, 48000, input);
      expect(input, snapshot);
      expect(output, isNot(input));
      expect(output, isNot(snapshot));
    });

    test('a disabled configuration bypasses even with active coefficients', () {
      final settings = EqSettings.fromPreset(_preset('rock'), enabled: false);
      expect(settings.dspActive, isFalse);
      final input = _sine(
        frequency: 1000.0,
        amplitude: 0.2,
        sampleRate: 48000,
        frames: 256,
      );
      expect(eqProcessSamples(settings, 48000, input), input);
    });
  });

  group('preamp and band response', () {
    test('preamp only scales every sample by 10^(preampDb / 20)', () {
      for (final preamp in <double>[-24.0, -6.0, -0.5, 0.5, 12.0]) {
        final settings = EqSettings.flat().withPreampDb(preamp);
        expect(settings.dspActive, isTrue);
        final input = _multiInput(48000);
        final output = eqProcessSamples(settings, 48000, input);
        final gain = _dbToLinear(preamp);
        for (var i = 0; i < input.length; i++) {
          expect(
            output[i],
            closeTo(input[i] * gain, 1e-15),
            reason: 'preamp=$preamp sample=$i',
          );
        }
      }
    });

    test('preamp only at 0 dB is bypassed and returns the exact copy', () {
      final settings = EqSettings.flat().withPreampDb(0.0);
      expect(settings.preampAuto, isFalse);
      expect(settings.bypass, isTrue);
      final input = _multiInput(48000);
      expect(eqProcessSamples(settings, 48000, input), input);
    });

    test('single +6 dB at 1 kHz with auto preamp -6 keeps 1 kHz amplitude', () {
      final settings = EqSettings.flat().withBandGain(5, 6.0);
      expect(settings.preampAuto, isTrue);
      expect(settings.preampDb, -6.0);
      final input = _sine(
        frequency: 1000.0,
        amplitude: 0.2,
        sampleRate: 48000,
        frames: 48000,
      );
      final output = eqProcessSamples(settings, 48000, input);
      final amplitude = _steadyAmplitude(output);
      expect(amplitude, closeTo(0.2, 2e-4));
      expect(amplitude / 0.2, closeTo(1.0, 1e-3));
    });

    test('manual 0 dB preamp makes the 1 kHz boost a +6 dB gain', () {
      final settings = EqSettings.flat().withBandGain(5, 6.0).withPreampDb(0.0);
      expect(settings.preampAuto, isFalse);
      expect(settings.preampDb, 0.0);
      expect(settings.presetId, isNull);
      final input = _sine(
        frequency: 1000.0,
        amplitude: 0.2,
        sampleRate: 48000,
        frames: 48000,
      );
      final output = eqProcessSamples(settings, 48000, input);
      final amplitude = _steadyAmplitude(output);
      final expected = 0.2 * _dbToLinear(6.0);
      expect(expected, closeTo(0.3990524629937759, 1e-15));
      expect(amplitude, closeTo(expected, 1e-3));
      expect(amplitude, greaterThan(0.2 * 1.5));
    });

    test('single -12 dB at 1 kHz with auto preamp 0 attenuates by 12 dB', () {
      final settings = EqSettings.flat().withBandGain(5, -12.0);
      expect(settings.preampAuto, isTrue);
      expect(settings.preampDb, 0.0);
      expect(settings.dspActive, isTrue);
      final input = _sine(
        frequency: 1000.0,
        amplitude: 0.2,
        sampleRate: 48000,
        frames: 48000,
      );
      final output = eqProcessSamples(settings, 48000, input);
      final amplitude = _steadyAmplitude(output);
      expect(amplitude, closeTo(0.2 * _dbToLinear(-12.0), 2e-4));
    });

    test(
      'preamp is applied before the bands: first sample equals preamp * b0 * x0',
      () {
        final input = <double>[0.5, 0.25, 0.0, 0.0, 0.0, 0.0];
        final settings = EqSettings.flat().withBandGain(5, 6.0);
        final coefficients = eqBandCoefficients(settings, 44100);
        final output = eqProcessSamples(settings, 44100, input);
        final expectedFirst = 0.5 * _dbToLinear(-6.0) * coefficients[5].b0;
        expect(output[0], closeTo(expectedFirst, 1e-15));
        expect(output[0], isNot(closeTo(0.5, 1e-6)));
      },
    );

    test('a manual preamp scales the same band chain exactly', () {
      final input = _multiInput(48000);
      final noPreamp = EqSettings.flat().withBandGain(5, 6.0).withPreampDb(0.0);
      final cutPreamp = EqSettings.flat()
          .withBandGain(5, 6.0)
          .withPreampDb(-6.0);
      final loud = eqProcessSamples(noPreamp, 48000, input);
      final quiet = eqProcessSamples(cutPreamp, 48000, input);
      final gain = _dbToLinear(-6.0);
      for (var i = 0; i < input.length; i++) {
        expect(quiet[i], closeTo(loud[i] * gain, 1e-15), reason: 'sample $i');
      }
    });

    test(
      'each preset is finite and unclipped over the 64-frame fixture input',
      () {
        for (final sampleRate in <int>[44100, 48000, 96000]) {
          final input = _multiInput(sampleRate);
          for (final preset in eqPresets) {
            final output = eqProcessSamples(
              EqSettings.fromPreset(preset),
              sampleRate,
              input,
            );
            for (final sample in output) {
              expect(
                sample.isFinite,
                isTrue,
                reason: '${preset.id} at $sampleRate Hz',
              );
              expect(
                sample.abs(),
                lessThan(1.0),
                reason: '${preset.id} at $sampleRate Hz',
              );
            }
          }
        }
      },
    );
  });

  group('Nyquist guard while processing', () {
    test('a guarded band has no effect even when its gain is non-zero', () {
      // 16 kHz >= 0.49 * 32000 = 15680 Hz, so band 9 is skipped. With a
      // manual 0 dB preamp the rest of the chain is flat, so the output is
      // an exact copy although dspActive is true.
      final settings = EqSettings.flat().withBandGain(9, 6.0).withPreampDb(0.0);
      expect(settings.dspActive, isTrue);
      expect(settings.bypass, isFalse);
      final coefficients = eqBandCoefficients(settings, 32000);
      expect(coefficients[9], EqBandCoefficients.identity);
      final input = _multiInput(32000);
      final output = eqProcessSamples(settings, 32000, input);
      expect(output, input);
    });

    test('the 8 kHz band is still processed at 32 kHz', () {
      final settings = EqSettings.flat().withBandGain(8, 6.0).withPreampDb(0.0);
      final coefficients = eqBandCoefficients(settings, 32000);
      expect(coefficients[8], isNot(EqBandCoefficients.identity));
      final input = _multiInput(32000);
      final output = eqProcessSamples(settings, 32000, input);
      expect(output, isNot(input));
    });

    test('at 8 kHz the 4k, 8k and 16k bands are skipped in processing', () {
      final allBoost = EqSettings(
        enabled: true,
        bandGains: List<double>.filled(eqBandCount, 6.0),
        preampDb: 0.0,
        preampAuto: false,
      );
      final onlyAudible = EqSettings(
        enabled: true,
        bandGains: <double>[6, 6, 6, 6, 6, 6, 6, 0, 0, 0],
        preampDb: 0.0,
        preampAuto: false,
      );
      final input = _multiInput(8000);
      final withGuarded = eqProcessSamples(allBoost, 8000, input);
      final withoutGuarded = eqProcessSamples(onlyAudible, 8000, input);
      expect(withGuarded, withoutGuarded);
      expect(withGuarded, isNot(input));
    });

    test('extreme band gains and preamps stay finite at 32k/44.1k/48k/96k', () {
      final bands = <double>[12, -12, 12, -12, 12, -12, 12, -12, 12, -12];
      final settings = EqSettings(bandGains: bands, preampAuto: true);
      for (final sampleRate in <int>[32000, 44100, 48000, 96000]) {
        final input = _multiInput(sampleRate);
        final output = eqProcessSamples(settings, sampleRate, input);
        for (var i = 0; i < output.length; i++) {
          expect(
            output[i].isFinite,
            isTrue,
            reason: 'rate=$sampleRate sample=$i',
          );
          expect(
            output[i].abs(),
            lessThan(4.0),
            reason: 'rate=$sampleRate sample=$i',
          );
        }
      }
    });

    test('manual preamp extremes stay finite with all bands boosted', () {
      final bands = List<double>.filled(eqBandCount, 12.0);
      for (final preamp in <double>[-24.0, 12.0]) {
        final settings = EqSettings(
          bandGains: bands,
          preampDb: preamp,
          preampAuto: false,
        );
        for (final sampleRate in <int>[44100, 48000, 96000]) {
          final input = _multiInput(sampleRate);
          final output = eqProcessSamples(settings, sampleRate, input);
          for (var i = 0; i < output.length; i++) {
            expect(
              output[i].isFinite,
              isTrue,
              reason: 'preamp=$preamp rate=$sampleRate sample=$i',
            );
          }
        }
      }
    });

    test('silence stays exactly zero for extreme settings', () {
      final settings = EqSettings(
        bandGains: List<double>.filled(eqBandCount, 12.0),
        preampAuto: true,
      );
      final input = List<double>.filled(64, 0.0);
      for (final sampleRate in <int>[32000, 48000, 96000]) {
        final output = eqProcessSamples(settings, sampleRate, input);
        expect(output, input);
        for (final sample in output) {
          expect(sample.isFinite, isTrue);
        }
      }
    });
  });

  group('interleaved channels', () {
    test(
      'stereo processing equals independent mono processing per channel',
      () {
        const frames = 64;
        final left = _sine(
          frequency: 1000.0,
          amplitude: 0.2,
          sampleRate: 48000,
          frames: frames,
        );
        final right = _multiInput(48000);
        final interleaved = <double>[
          for (var i = 0; i < frames; i++) ...<double>[left[i], right[i]],
        ];
        final settings = EqSettings.fromPreset(_preset('rock'));
        final stereo = eqProcessSamples(
          settings,
          48000,
          interleaved,
          channels: 2,
        );
        final monoLeft = eqProcessSamples(settings, 48000, left);
        final monoRight = eqProcessSamples(settings, 48000, right);
        expect(stereo, hasLength(interleaved.length));
        for (var i = 0; i < frames; i++) {
          expect(stereo[2 * i], monoLeft[i], reason: 'left frame $i');
          expect(stereo[2 * i + 1], monoRight[i], reason: 'right frame $i');
        }
      },
    );

    test(
      'a silent right channel stays exactly zero with an active left channel',
      () {
        const frames = 32;
        final left = _sine(
          frequency: 1000.0,
          amplitude: 0.2,
          sampleRate: 48000,
          frames: frames,
        );
        final interleaved = <double>[
          for (var i = 0; i < frames; i++) ...<double>[left[i], 0.0],
        ];
        final settings = EqSettings.flat()
            .withBandGain(5, 6.0)
            .withPreampDb(0.0);
        final stereo = eqProcessSamples(
          settings,
          48000,
          interleaved,
          channels: 2,
        );
        var leftHasSignal = false;
        for (var i = 0; i < frames; i++) {
          expect(stereo[2 * i + 1], 0.0, reason: 'right frame $i');
          if (stereo[2 * i] != 0.0) leftHasSignal = true;
        }
        expect(leftHasSignal, isTrue);
      },
    );

    test(
      'stereo output differs from mono processing of the raw interleaved list',
      () {
        final interleaved = <double>[
          for (var i = 0; i < 32; i++) ...<double>[0.2, -0.1],
        ];
        final settings = EqSettings.fromPreset(_preset('pop'));
        final stereo = eqProcessSamples(
          settings,
          48000,
          interleaved,
          channels: 2,
        );
        final mono = eqProcessSamples(settings, 48000, interleaved);
        expect(stereo, isNot(mono));
      },
    );

    test(
      'channels=1 is the default and matches an explicit channels=1 call',
      () {
        final input = _multiInput(48000);
        final settings = EqSettings.fromPreset(_preset('vocal'));
        expect(
          eqProcessSamples(settings, 48000, input),
          eqProcessSamples(settings, 48000, input, channels: 1),
        );
      },
    );

    test('four channels are independent and keep the interleaved length', () {
      const frames = 24;
      final signals = <List<double>>[
        _sine(
          frequency: 1000.0,
          amplitude: 0.2,
          sampleRate: 48000,
          frames: frames,
        ),
        _multiInput(48000).sublist(0, frames),
        List<double>.filled(frames, 0.0),
        _sine(
          frequency: 8000.0,
          amplitude: 0.1,
          sampleRate: 48000,
          frames: frames,
        ),
      ];
      final interleaved = <double>[
        for (var i = 0; i < frames; i++)
          for (var channel = 0; channel < 4; channel++) signals[channel][i],
      ];
      final settings = EqSettings.fromPreset(_preset('electronic'));
      final output = eqProcessSamples(
        settings,
        48000,
        interleaved,
        channels: 4,
      );
      expect(output, hasLength(interleaved.length));
      for (var channel = 0; channel < 4; channel++) {
        final mono = eqProcessSamples(settings, 48000, signals[channel]);
        for (var i = 0; i < frames; i++) {
          expect(
            output[i * 4 + channel],
            mono[i],
            reason: 'channel $channel frame $i',
          );
        }
      }
      for (var i = 0; i < frames; i++) {
        expect(output[i * 4 + 2], 0.0, reason: 'silent channel frame $i');
      }
    });
  });

  group('reference chain sanity', () {
    test('low-rate guard and all bands boosted stay bounded at 32 kHz', () {
      final settings = EqSettings(
        bandGains: List<double>.filled(eqBandCount, 3.0),
        preampAuto: true,
      );
      expect(settings.preampDb, -3.0);
      final coefficients = eqBandCoefficients(settings, 32000);
      expect(coefficients[9], EqBandCoefficients.identity);
      final input = _multiInput(32000);
      final output = eqProcessSamples(settings, 32000, input);
      for (final sample in output) {
        expect(sample.isFinite, isTrue);
        expect(sample.abs(), lessThan(1.0));
      }
    });

    test('impulse response of all-cut bands is bounded and finite', () {
      final input = <double>[0.5, 0.25, ...List<double>.filled(62, 0.0)];
      final settings = EqSettings(
        bandGains: List<double>.filled(eqBandCount, -12.0),
        preampAuto: true,
      );
      expect(settings.preampDb, 0.0);
      final output = eqProcessSamples(settings, 48000, input);
      expect(output, hasLength(64));
      for (final sample in output) {
        expect(sample.isFinite, isTrue);
        expect(sample.abs(), lessThan(0.5));
      }
      expect(output[0], isNot(0.0));
    });

    test('processing is deterministic across repeated calls', () {
      final input = _multiInput(48000);
      final settings = EqSettings.fromPreset(_preset('jazz'));
      final first = eqProcessSamples(settings, 48000, input);
      final second = eqProcessSamples(settings, 48000, input);
      expect(first, second);
    });

    test('sampleRate 44100 vs 48000 yields different outputs for pop', () {
      final pop = EqSettings.fromPreset(_preset('pop'));
      final input = _multiInput(48000);
      final at44100 = eqProcessSamples(pop, 44100, input);
      final at48000 = eqProcessSamples(pop, 48000, input);
      expect(at44100, isNot(at48000));
    });
  });
}
