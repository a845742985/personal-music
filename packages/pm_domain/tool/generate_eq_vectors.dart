/// Deterministically generates the frozen S2-02 EQ spec v1 fixtures.
///
/// Usage (from `packages/pm_domain`):
///
/// ```powershell
/// dart run tool/generate_eq_vectors.dart
/// ```
///
/// Writes `testdata/dsp/v1/{spec,presets,vectors,manifest}.json`. The golden
/// values under `vectors.json` are committed; tests only read them and must
/// never regenerate them. Re-run this tool only for a reviewed spec change
/// (which must bump `eqSpecVersion`).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:pm_domain/pm_domain.dart';

const double _coefficientRelativeTolerance = 1e-6;
const double _outputAbsoluteTolerance = 1e-4;
const int _frameCount = 64;

void main() {
  final packageRoot = _findPackageRoot();
  final outputDir = Directory(
    <String>[packageRoot.path, 'testdata', 'dsp', 'v1'].join(_separator),
  )..createSync(recursive: true);

  final files = <String, List<int>>{
    'spec.json': _encodeJson(_buildSpecJson()),
    'presets.json': _encodeJson(_buildPresetsJson()),
    'vectors.json': _encodeJson(_buildVectorsJson()),
  };

  final hashes = <String, String>{};
  for (final entry in files.entries) {
    final file = File(<String>[outputDir.path, entry.key].join(_separator));
    file.writeAsBytesSync(entry.value, flush: true);
    hashes[entry.key] = sha256.convert(entry.value).toString();
  }

  final manifestBytes = _encodeJson(<String, Object?>{
    'specVersion': eqSpecVersion,
    'files': hashes,
  });
  File(
    <String>[outputDir.path, 'manifest.json'].join(_separator),
  ).writeAsBytesSync(manifestBytes, flush: true);

  final caseCount = _buildVectorsJson()['cases']! as List<Object?>;
  stdout.writeln('Wrote ${files.length + 1} files to ${outputDir.path}');
  stdout.writeln('Cases: ${caseCount.length}');
  for (final entry in hashes.entries) {
    stdout.writeln('${entry.key}: ${entry.value}');
  }
}

String get _separator => Platform.pathSeparator;

List<int> _encodeJson(Object? value) {
  const encoder = JsonEncoder.withIndent('  ');
  return utf8.encode('${encoder.convert(value)}\n');
}

Directory _findPackageRoot() {
  final script = File.fromUri(Platform.script).absolute;
  final candidates = <Directory>[
    Directory.current.absolute,
    script.parent,
    script.parent.parent,
  ];
  for (final candidate in candidates) {
    var current = candidate;
    for (var depth = 0; depth < 8; depth++) {
      final pubspec = File(
        <String>[current.path, 'pubspec.yaml'].join(_separator),
      );
      if (pubspec.existsSync() &&
          pubspec.readAsStringSync().contains('name: pm_domain')) {
        return current;
      }
      final parent = current.parent;
      if (parent.path == current.path) break;
      current = parent;
    }
  }
  throw StateError(
    'Cannot locate the pm_domain package root; run from packages/pm_domain',
  );
}

Map<String, Object?> _buildSpecJson() {
  return <String, Object?>{
    'specVersion': eqSpecVersion,
    'name': 'personal-music EQ DSP specification v1 (M1)',
    'status': 'frozen',
    'sourceOfTruth': 'packages/pm_domain/lib/src/dsp/eq_dsp.dart',
    'scope': <String, Object?>{
      'milestone': 'M1',
      'includes': <String>[
        '10-band RBJ peaking graphic EQ with a shared Q',
        'automatic or manual preamp (headroom) gain',
        '8 built-in presets',
        'pure bypass / dspActive rule',
      ],
      'excludes': <String>[
        'M2 parametric EQ',
        'M2 night mode (DRC + low shelf bass compensation)',
        'M2 loudness / ReplayGain',
        'M2 three-mode (simple / advanced / pro) UI',
        'simple three-tone EQ (present in the v1.3 archive M1 draft, excluded from S2-02 v1 scope)',
        'M2 stereo width, fades, gapless and custom presets',
      ],
    },
    'bands': <String, Object?>{
      'count': eqBandCount,
      'frequenciesHz': List<double>.of(eqBandFrequencies),
      'q': eqBandQ,
      'filter': 'RBJ peaking EQ (constant 0 dB peak gain)',
      'gainDb': <String, Object?>{
        'min': eqMinBandGainDb,
        'max': eqMaxBandGainDb,
        'step': eqBandGainStepDb,
        'default': 0.0,
      },
    },
    'preamp': <String, Object?>{
      'minDb': eqMinPreampDb,
      'maxDb': eqMaxPreampDb,
      'stepDb': eqPreampStepDb,
      'defaultDb': 0.0,
      'autoRule': 'preampDb = -max(0, max(bandGains))',
      'autoDefault': true,
      'linearGainRule':
          'linearGain = 10^(preampDb / 20), applied before the EQ bands',
    },
    'bypass': <String, Object?>{
      'rule': 'bypass = !enabled || (preampDb == 0 && all 10 bandGains == 0)',
      'ignoresPresetId': true,
      'dspActiveRule': 'dspActive = !bypass',
      'bypassedOutput': 'bit-exact copy of the input samples',
    },
    'process': <String, Object?>{
      'order': <String>[
        'input',
        'preamp',
        for (var i = 0; i < eqBandCount; i++)
          'band $i (${_formatFrequency(eqBandFrequencies[i])} Hz)',
        'output',
      ],
      'bandOrder': 'ascending center frequency',
      'sampleRate': <String, Object?>{
        'type': 'int',
        'mustBeGreaterThan': 0,
        'note':
            'rate of the PCM stream after any platform resampling; coefficients are recomputed when it changes',
      },
      'nyquistSkipRatio': eqNyquistSkipRatio,
      'nyquistSkipRule':
          'frequencyHz >= nyquistSkipRatio * sampleRate -> band coefficients are identity {b0:1,b1:0,b2:0,a1:0,a2:0} and the band is skipped while processing',
      'zeroGainRule':
          'bandGainDb == 0 -> band is skipped while processing; its coefficients entry still uses the RBJ formula',
      'identityCoefficients': <String, Object?>{
        'b0': 1.0,
        'b1': 0.0,
        'b2': 0.0,
        'a1': 0.0,
        'a2': 0.0,
      },
      'coefficientFormula': <String, Object?>{
        'A': '10^(gainDb / 40)',
        'w0': '2 * pi * frequencyHz / sampleRate',
        'alpha': 'sin(w0) / (2 * Q)',
        'b0': '(1 + alpha * A) / a0',
        'b1': '(-2 * cos(w0)) / a0',
        'b2': '(1 - alpha * A) / a0',
        'a0': '1 + alpha / A',
        'a1': '(-2 * cos(w0)) / a0',
        'a2': '(1 - alpha / A) / a0',
      },
      'differenceEquation':
          'y[n] = b0*x[n] + b1*x[n-1] + b2*x[n-2] - a1*y[n-1] - a2*y[n-2]',
      'state':
          'Direct Form I, zero-initialized, one state set per interleaved channel per band',
      'channels': 'interleaved; independent filter state per channel',
      'precision':
          'coefficients and the reference output use IEEE-754 binary64 (Dart double); product processors use float32 and follow the tolerances',
    },
    'presets': <String, Object?>{
      'count': eqPresets.length,
      'ids': eqPresets.map((preset) => preset.id).toList(growable: false),
      'file': 'presets.json',
      'nightPreset': 'M2 only; not part of spec v1',
    },
    'tolerances': <String, Object?>{
      'coefficientRelative': _coefficientRelativeTolerance,
      'coefficientRelativeRule':
          'for expected != 0: |actual - expected| <= tolerance * |expected|; when expected == 0 the actual value must be exactly 0',
      'outputAbsolute': _outputAbsoluteTolerance,
      'outputAbsoluteRule':
          'max_i |actual[i] - expected[i]| <= tolerance; bypass cases must equal the input bit for bit',
    },
    'versioning':
        'Any change to bands, Q, gain/preamp domain, formulas, bypass rule, process order or presets bumps specVersion and adds new vectors; previous vectors stay committed for regression.',
    'files': <String, Object?>{
      'presets': 'presets.json',
      'vectors': 'vectors.json',
      'manifest': 'manifest.json',
    },
    'generator': 'tool/generate_eq_vectors.dart',
  };
}

String _formatFrequency(double value) {
  return value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toString();
}

Map<String, Object?> _buildPresetsJson() {
  return <String, Object?>{
    'specVersion': eqSpecVersion,
    'presets': eqPresets
        .map((preset) => preset.toJson())
        .toList(growable: false),
  };
}

Map<String, Object?> _buildVectorsJson() {
  final pop = eqPresetById('pop')!;
  final cases = <Map<String, Object?>>[
    _buildCase(
      id: 'bypass_disabled_44100',
      sampleRate: 44100,
      settings: EqSettings.flat(enabled: false),
      input: _multiInput(44100),
    ),
    _buildCase(
      id: 'bypass_flat_44100',
      sampleRate: 44100,
      settings: EqSettings.flat(),
      input: _multiInput(44100),
    ),
    _buildCase(
      id: 'bypass_disabled_nonflat_48000',
      sampleRate: 48000,
      settings: EqSettings.fromPreset(pop, enabled: false),
      input: _multiInput(48000),
    ),
    _buildCase(
      id: 'pop_44100',
      sampleRate: 44100,
      settings: EqSettings.fromPreset(pop),
      input: _multiInput(44100),
    ),
    _buildCase(
      id: 'pop_48000',
      sampleRate: 48000,
      settings: EqSettings.fromPreset(pop),
      input: _multiInput(48000),
    ),
    _buildCase(
      id: 'rock_48000',
      sampleRate: 48000,
      settings: _preset('rock'),
      input: _multiInput(48000),
    ),
    _buildCase(
      id: 'classical_48000',
      sampleRate: 48000,
      settings: _preset('classical'),
      input: _multiInput(48000),
    ),
    _buildCase(
      id: 'jazz_48000',
      sampleRate: 48000,
      settings: _preset('jazz'),
      input: _multiInput(48000),
    ),
    _buildCase(
      id: 'electronic_48000',
      sampleRate: 48000,
      settings: _preset('electronic'),
      input: _multiInput(48000),
    ),
    _buildCase(
      id: 'vocal_48000',
      sampleRate: 48000,
      settings: _preset('vocal'),
      input: _multiInput(48000),
    ),
    _buildCase(
      id: 'bass_48000',
      sampleRate: 48000,
      settings: _preset('bass'),
      input: _impulseInput(),
    ),
    _buildCase(
      id: 'pop_96000',
      sampleRate: 96000,
      settings: EqSettings.fromPreset(pop),
      input: _multiInput(96000),
    ),
    _buildCase(
      id: 'preamp_only_48000',
      sampleRate: 48000,
      settings: EqSettings.flat().withPreampDb(-6.0),
      input: _multiInput(48000),
    ),
    _buildCase(
      id: 'single_1k_boost_44100',
      sampleRate: 44100,
      settings: EqSettings.flat().withBandGain(5, 6.0),
      input: _multiInput(44100),
    ),
    _buildCase(
      id: 'single_1k_boost_manual_48000',
      sampleRate: 48000,
      settings: EqSettings(
        enabled: true,
        bandGains: const <double>[0, 0, 0, 0, 0, 6, 0, 0, 0, 0],
        preampDb: 0.0,
        preampAuto: false,
        presetId: null,
      ),
      input: _sineInput(1000.0, 0.2, 48000),
    ),
    _buildCase(
      id: 'all_boost_44100',
      sampleRate: 44100,
      settings: _autoBands(List<double>.filled(eqBandCount, 12.0)),
      input: _multiInput(44100),
    ),
    _buildCase(
      id: 'all_cut_48000',
      sampleRate: 48000,
      settings: _autoBands(List<double>.filled(eqBandCount, -12.0)),
      input: _multiInput(48000),
    ),
    _buildCase(
      id: 'low_rate_32000_guard',
      sampleRate: 32000,
      settings: _autoBands(List<double>.filled(eqBandCount, 3.0)),
      input: _multiInput(32000),
    ),
    _buildCase(
      id: 'extremes_48000',
      sampleRate: 48000,
      settings: _autoBands(<double>[
        12.0,
        -12.0,
        12.0,
        -12.0,
        12.0,
        -12.0,
        12.0,
        -12.0,
        12.0,
        -12.0,
      ]),
      input: _impulseInput(),
    ),
  ];
  return <String, Object?>{
    'specVersion': eqSpecVersion,
    'tolerances': <String, Object?>{
      'coefficientRelative': _coefficientRelativeTolerance,
      'outputAbsolute': _outputAbsoluteTolerance,
    },
    'cases': cases,
  };
}

EqSettings _preset(String id, {bool enabled = true}) {
  final preset = eqPresetById(id);
  if (preset == null) {
    throw StateError('Unknown preset id: $id');
  }
  return EqSettings.fromPreset(preset, enabled: enabled);
}

EqSettings _autoBands(List<double> gains) {
  return EqSettings(
    enabled: true,
    bandGains: gains,
    preampDb: eqAutoPreampDb(gains),
    preampAuto: true,
    presetId: null,
  );
}

Map<String, Object?> _buildCase({
  required String id,
  required int sampleRate,
  required EqSettings settings,
  required List<double> input,
}) {
  if (input.length != _frameCount) {
    throw StateError('Case $id must have $_frameCount input frames');
  }
  final coefficients = eqBandCoefficients(settings, sampleRate);
  final expected = eqProcessSamples(settings, sampleRate, input);
  if (settings.bypass) {
    for (var i = 0; i < input.length; i++) {
      if (expected[i] != input[i]) {
        throw StateError('Bypass case $id must echo the input bit for bit');
      }
    }
  }
  return <String, Object?>{
    'id': id,
    'sampleRate': sampleRate,
    'settings': settings.toJson(),
    'input': List<double>.of(input),
    'expectedBypass': settings.bypass,
    'coefficients': coefficients
        .map((coefficient) => coefficient.toJson())
        .toList(growable: false),
    'expected': expected,
  };
}

/// Deterministic 64-frame multi-tone input (mono).
///
/// Components: 62.5 Hz (0.06), 100 Hz (0.08), 1000 Hz (0.08), 8000 Hz (0.06).
/// The theoretical peak is 0.28, below 0.35.
List<double> _multiInput(int sampleRate) {
  const frequencies = <double>[62.5, 100.0, 1000.0, 8000.0];
  const amplitudes = <double>[0.06, 0.08, 0.08, 0.06];
  return List<double>.generate(_frameCount, (index) {
    var sample = 0.0;
    for (var i = 0; i < frequencies.length; i++) {
      sample +=
          amplitudes[i] *
          math.sin(2.0 * math.pi * frequencies[i] * index / sampleRate);
    }
    return sample;
  }, growable: false);
}

/// Deterministic 64-frame impulse: 0.5, 0.25, then zeros.
List<double> _impulseInput() {
  final input = List<double>.filled(_frameCount, 0.0, growable: false);
  input[0] = 0.5;
  input[1] = 0.25;
  return input;
}

/// Deterministic 64-frame sine at [frequency] with the given peak amplitude.
List<double> _sineInput(double frequency, double amplitude, int sampleRate) {
  return List<double>.generate(_frameCount, (index) {
    return amplitude * math.sin(2.0 * math.pi * frequency * index / sampleRate);
  }, growable: false);
}
