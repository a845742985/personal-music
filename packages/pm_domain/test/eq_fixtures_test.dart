import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:pm_domain/pm_domain.dart';
import 'package:test/test.dart';

import 'eq_test_support.dart';

const List<String> _fixtureFiles = <String>[
  'spec.json',
  'presets.json',
  'vectors.json',
];

const List<String> _vectorCaseIds = <String>[
  'bypass_disabled_44100',
  'bypass_flat_44100',
  'bypass_disabled_nonflat_48000',
  'pop_44100',
  'pop_48000',
  'rock_48000',
  'classical_48000',
  'jazz_48000',
  'electronic_48000',
  'vocal_48000',
  'bass_48000',
  'pop_96000',
  'preamp_only_48000',
  'single_1k_boost_44100',
  'single_1k_boost_manual_48000',
  'all_boost_44100',
  'all_cut_48000',
  'low_rate_32000_guard',
  'extremes_48000',
];

/// The frozen v1 preset table (archive v1.3 §4.9, night removed to M2).
const List<Map<String, Object>> _presetTable = <Map<String, Object>>[
  <String, Object>{
    'id': 'flat',
    'name': '平直',
    'tagline': '原汁原味，不做修饰',
    'bandGains': <double>[0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    'preampDb': 0.0,
  },
  <String, Object>{
    'id': 'pop',
    'name': '流行',
    'tagline': '人声明亮，节奏有弹性',
    'bandGains': <double>[2, 2.5, 1.5, 0.5, 0, 0.5, 1, 2, 2.5, 1.5],
    'preampDb': -2.5,
  },
  <String, Object>{
    'id': 'rock',
    'name': '摇滚',
    'tagline': '更有冲击的鼓与吉他',
    'bandGains': <double>[3, 2.5, 1, 0, -1, 0, 1.5, 2.5, 3, 2.5],
    'preampDb': -3.0,
  },
  <String, Object>{
    'id': 'classical',
    'name': '古典',
    'tagline': '保持厅堂的层次与空气感',
    'bandGains': <double>[0, 0.5, 0, -0.5, -0.5, 0, 0.5, 1, 1.5, 1],
    'preampDb': -1.5,
  },
  <String, Object>{
    'id': 'jazz',
    'name': '爵士',
    'tagline': '低音松弛，铜管不刺耳',
    'bandGains': <double>[1.5, 1, 0.5, 0, -0.5, 0, 0.5, 1, 1.5, 1.5],
    'preampDb': -1.5,
  },
  <String, Object>{
    'id': 'electronic',
    'name': '电子',
    'tagline': '两端打开，低频有力',
    'bandGains': <double>[3, 3, 2, 0.5, -1, -0.5, 1, 2.5, 3, 2],
    'preampDb': -3.0,
  },
  <String, Object>{
    'id': 'vocal',
    'name': '人声',
    'tagline': '中频靠前，听清每个字',
    'bandGains': <double>[-1, -1, 0, 1.5, 2.5, 2.5, 1.5, 0.5, 0, 0],
    'preampDb': -2.5,
  },
  <String, Object>{
    'id': 'bass',
    'name': '低音增强',
    'tagline': '给耳机一点下潜',
    'bandGains': <double>[5, 4.5, 3.5, 1.5, 0, 0, 0, 0, 0, 0],
    'preampDb': -5.0,
  },
];

const List<String> _bandOrderLabels = <String>[
  'band 0 (31.25 Hz)',
  'band 1 (62.5 Hz)',
  'band 2 (125 Hz)',
  'band 3 (250 Hz)',
  'band 4 (500 Hz)',
  'band 5 (1000 Hz)',
  'band 6 (2000 Hz)',
  'band 7 (4000 Hz)',
  'band 8 (8000 Hz)',
  'band 9 (16000 Hz)',
];

void main() {
  group('manifest.json', () {
    test('declares specVersion 1 and lists exactly the three data files', () {
      final manifest = readEqFixtureJson('manifest.json');
      expect(manifest.keys.toSet(), <String>{'specVersion', 'files'});
      expect(manifest['specVersion'], eqSpecVersion);
      final files = asJsonObject(manifest['files'], 'manifest.files');
      expect(files.keys.toList(), _fixtureFiles);
      expect(files.keys.toSet(), _fixtureFiles.toSet());
      expect(manifest.containsKey('manifest.json'), isFalse);
    });

    test('stores lowercase hex SHA-256 for every fixture file', () {
      final manifest = readEqFixtureJson('manifest.json');
      final files = asJsonObject(manifest['files'], 'manifest.files');
      final hex = RegExp(r'^[0-9a-f]{64}$');
      final seen = <String>{};
      for (final name in _fixtureFiles) {
        final value = asString(files[name], 'manifest.files.$name');
        expect(value, matches(hex), reason: name);
        expect(seen.add(value), isTrue, reason: 'hash duplicated: $name');
        final digest = sha256.convert(readEqFixtureBytes(name)).toString();
        expect(
          value,
          digest,
          reason: 'committed $name changed without manifest',
        );
      }
    });

    test('vectors.json stays below the 250 KB fixture budget', () {
      final length = File('$eqFixturesPath/vectors.json').lengthSync();
      expect(length, lessThan(250 * 1024));
      expect(length, greaterThan(1000));
    });
  });

  group('spec.json', () {
    late Map<String, Object?> spec;

    setUpAll(() {
      spec = readEqFixtureJson('spec.json');
    });

    test('freezes specVersion 1 and the M1-only scope', () {
      expect(spec.keys.toSet(), <String>{
        'specVersion',
        'name',
        'status',
        'sourceOfTruth',
        'scope',
        'bands',
        'preamp',
        'bypass',
        'process',
        'presets',
        'tolerances',
        'versioning',
        'files',
        'generator',
      });
      expect(spec['specVersion'], eqSpecVersion);
      expect(spec['status'], 'frozen');
      expect(
        asString(spec['sourceOfTruth'], 'sourceOfTruth'),
        'packages/pm_domain/lib/src/dsp/eq_dsp.dart',
      );
      expect(
        asString(spec['generator'], 'generator'),
        'tool/generate_eq_vectors.dart',
      );
      final scope = asJsonObject(spec['scope'], 'scope');
      expect(scope['milestone'], 'M1');
      final includes = asJsonList(scope['includes'], 'scope.includes');
      final excludes = asJsonList(scope['excludes'], 'scope.excludes');
      expect(includes, hasLength(4));
      expect(includes.join(' | '), contains('10-band'));
      expect(includes.join(' | '), contains('preamp'));
      expect(includes.join(' | '), contains('8 built-in presets'));
      expect(excludes, hasLength(6));
      final excluded = excludes.join(' | ');
      expect(excluded, contains('parametric EQ'));
      expect(excluded, contains('night mode'));
      expect(excluded, contains('ReplayGain'));
      expect(excluded, contains('three-mode'));
      expect(excluded, contains('simple three-tone EQ'));
      expect(excluded, contains('custom presets'));
      // The archive v1.3 simple three-tone M1 feature is deliberately not in v1.
      expect(excluded, contains('S2-02 v1 scope'));
    });

    test('bands match the Dart constants', () {
      final bands = asJsonObject(spec['bands'], 'bands');
      expect(bands['count'], eqBandCount);
      expect(
        asDoubleList(bands['frequenciesHz'], 'bands.frequenciesHz'),
        eqBandFrequencies,
      );
      expect(bands['q'], eqBandQ);
      expect(asString(bands['filter'], 'bands.filter'), contains('peaking'));
      final gain = asJsonObject(bands['gainDb'], 'bands.gainDb');
      expect(gain['min'], eqMinBandGainDb);
      expect(gain['max'], eqMaxBandGainDb);
      expect(gain['step'], eqBandGainStepDb);
      expect(gain['default'], 0.0);
    });

    test('preamp block matches the Dart constants and auto rule', () {
      final preamp = asJsonObject(spec['preamp'], 'preamp');
      expect(preamp['minDb'], eqMinPreampDb);
      expect(preamp['maxDb'], eqMaxPreampDb);
      expect(preamp['stepDb'], eqPreampStepDb);
      expect(preamp['defaultDb'], 0.0);
      expect(preamp['autoRule'], 'preampDb = -max(0, max(bandGains))');
      expect(preamp['autoDefault'], isTrue);
      expect(
        asString(preamp['linearGainRule'], 'preamp.linearGainRule'),
        contains('10^(preampDb / 20)'),
      );
    });

    test('bypass block matches the pure bypass rule', () {
      final bypass = asJsonObject(spec['bypass'], 'bypass');
      expect(
        bypass['rule'],
        'bypass = !enabled || (preampDb == 0 && all 10 bandGains == 0)',
      );
      expect(bypass['ignoresPresetId'], isTrue);
      expect(bypass['dspActiveRule'], 'dspActive = !bypass');
      expect(
        asString(bypass['bypassedOutput'], 'bypass.bypassedOutput'),
        contains('bit-exact'),
      );
    });

    test('process order is input -> preamp -> ten ascending bands -> output', () {
      final process = asJsonObject(spec['process'], 'process');
      expect(asJsonList(process['order'], 'process.order'), <String>[
        'input',
        'preamp',
        ..._bandOrderLabels,
        'output',
      ]);
      expect(process['bandOrder'], 'ascending center frequency');
      final sampleRate = asJsonObject(
        process['sampleRate'],
        'process.sampleRate',
      );
      expect(sampleRate['mustBeGreaterThan'], 0);
      expect(
        asString(sampleRate['note'], 'process.sampleRate.note'),
        contains('recomputed'),
      );
      expect(process['nyquistSkipRatio'], eqNyquistSkipRatio);
      expect(eqNyquistSkipRatio, 0.49);
      expect(
        asString(process['nyquistSkipRule'], 'process.nyquistSkipRule'),
        'frequencyHz >= nyquistSkipRatio * sampleRate -> band coefficients are identity {b0:1,b1:0,b2:0,a1:0,a2:0} and the band is skipped while processing',
      );
      expect(
        asString(process['zeroGainRule'], 'process.zeroGainRule'),
        'bandGainDb == 0 -> band is skipped while processing; its coefficients entry still uses the RBJ formula',
      );
      expect(
        process['identityCoefficients'],
        EqBandCoefficients.identity.toJson(),
      );
      final formula = asJsonObject(
        process['coefficientFormula'],
        'process.coefficientFormula',
      );
      expect(formula, <String, Object?>{
        'A': '10^(gainDb / 40)',
        'w0': '2 * pi * frequencyHz / sampleRate',
        'alpha': 'sin(w0) / (2 * Q)',
        'b0': '(1 + alpha * A) / a0',
        'b1': '(-2 * cos(w0)) / a0',
        'b2': '(1 - alpha * A) / a0',
        'a0': '1 + alpha / A',
        'a1': '(-2 * cos(w0)) / a0',
        'a2': '(1 - alpha / A) / a0',
      });
      expect(
        process['differenceEquation'],
        'y[n] = b0*x[n] + b1*x[n-1] + b2*x[n-2] - a1*y[n-1] - a2*y[n-2]',
      );
      expect(
        asString(process['state'], 'process.state'),
        contains('Direct Form I'),
      );
      expect(asString(process['state'], 'process.state'), contains('zero'));
      expect(
        asString(process['precision'], 'process.precision'),
        contains('binary64'),
      );
    });

    test('presets summary points at presets.json and excludes night', () {
      final presets = asJsonObject(spec['presets'], 'presets');
      expect(presets['count'], eqPresets.length);
      expect(
        asJsonList(presets['ids'], 'presets.ids'),
        eqPresets.map((preset) => preset.id).toList(),
      );
      expect(presets['file'], 'presets.json');
      expect(
        asString(presets['nightPreset'], 'presets.nightPreset'),
        contains('M2'),
      );
      expect(
        asJsonList(presets['ids'], 'presets.ids'),
        isNot(contains('night')),
      );
    });

    test('tolerances, files and versioning are frozen', () {
      final tolerances = asJsonObject(spec['tolerances'], 'tolerances');
      expect(tolerances['coefficientRelative'], 1e-6);
      expect(tolerances['outputAbsolute'], 1e-4);
      expect(
        asString(
          tolerances['coefficientRelativeRule'],
          'tolerances.coefficientRelativeRule',
        ),
        contains('exactly 0'),
      );
      expect(
        asString(
          tolerances['outputAbsoluteRule'],
          'tolerances.outputAbsoluteRule',
        ),
        contains('bit for bit'),
      );
      expect(spec['files'], <String, Object?>{
        'presets': 'presets.json',
        'vectors': 'vectors.json',
        'manifest': 'manifest.json',
      });
      expect(
        asString(spec['versioning'], 'versioning'),
        contains('bumps specVersion'),
      );
    });

    test('spec tolerances equal vectors.json tolerances', () {
      final specTolerances = asJsonObject(
        spec['tolerances'],
        'spec.tolerances',
      );
      final vectors = readEqFixtureJson('vectors.json');
      final vectorTolerances = asJsonObject(
        vectors['tolerances'],
        'vectors.tolerances',
      );
      expect(vectorTolerances, <String, Object?>{
        'coefficientRelative': specTolerances['coefficientRelative'],
        'outputAbsolute': specTolerances['outputAbsolute'],
      });
    });
  });

  group('presets.json', () {
    late Map<String, Object?> root;
    late List<Object?> presets;

    setUpAll(() {
      root = readEqFixtureJson('presets.json');
      presets = asJsonList(root['presets'], 'presets');
    });

    test('lists all eight v1 presets with the frozen table values', () {
      expect(root.keys.toSet(), <String>{'specVersion', 'presets'});
      expect(root['specVersion'], eqSpecVersion);
      expect(presets, hasLength(8));
      expect(presets, _presetTable);
      for (var i = 0; i < presets.length; i++) {
        final preset = asJsonObject(presets[i], 'presets[$i]');
        expect(preset.keys.toSet(), <String>{
          'id',
          'name',
          'tagline',
          'bandGains',
          'preampDb',
        });
        expect(
          asDoubleList(preset['bandGains'], 'presets[$i].bandGains'),
          hasLength(eqBandCount),
        );
        expect(asString(preset['tagline'], 'presets[$i].tagline'), isNotEmpty);
      }
    });

    test('JSON presets equal the Dart eqPresets constants', () {
      expect(eqPresets, hasLength(8));
      for (var i = 0; i < eqPresets.length; i++) {
        expect(eqPresets[i].toJson(), presets[i], reason: eqPresets[i].id);
      }
    });

    test('names and taglines follow the frozen v1 copy', () {
      const names = <String>['平直', '流行', '摇滚', '古典', '爵士', '电子', '人声', '低音增强'];
      const taglines = <String>[
        '原汁原味，不做修饰',
        '人声明亮，节奏有弹性',
        '更有冲击的鼓与吉他',
        '保持厅堂的层次与空气感',
        '低音松弛，铜管不刺耳',
        '两端打开，低频有力',
        '中频靠前，听清每个字',
        '给耳机一点下潜',
      ];
      for (var i = 0; i < eqPresets.length; i++) {
        expect(eqPresets[i].name, names[i]);
        expect(eqPresets[i].tagline, taglines[i]);
      }
    });

    test(
      'every preset preamp follows the auto rule and fits the preamp domain',
      () {
        for (final preset in eqPresets) {
          expect(
            preset.preampDb,
            eqAutoPreampDb(preset.bandGains),
            reason: preset.id,
          );
          expect(
            preset.preampDb,
            inInclusiveRange(eqMinPreampDb, eqMaxPreampDb),
          );
          for (final gain in preset.bandGains) {
            expect(gain, inInclusiveRange(eqMinBandGainDb, eqMaxBandGainDb));
          }
        }
      },
    );

    test('preset ids resolve through eqPresetById and stay in order', () {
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
        expect(identical(eqPresetById(preset.id), preset), isTrue);
      }
      expect(eqPresetById('night'), isNull);
      expect(eqPresetById(''), isNull);
      expect(eqPresetById('Pop'), isNull);
    });
  });

  group('vectors.json', () {
    late Map<String, Object?> vectors;
    late List<EqVectorCaseData> cases;

    setUpAll(() {
      vectors = readEqFixtureJson('vectors.json');
      cases = readEqVectorCases();
    });

    test('has the v1 envelope, tolerances and 19 cases in frozen order', () {
      expect(vectors.keys.toSet(), <String>{
        'specVersion',
        'tolerances',
        'cases',
      });
      expect(vectors['specVersion'], eqSpecVersion);
      expect(vectors['tolerances'], <String, Object?>{
        'coefficientRelative': 1e-6,
        'outputAbsolute': 1e-4,
      });
      expect(cases, hasLength(19));
      expect(cases.map((vectorCase) => vectorCase.id).toList(), _vectorCaseIds);
      expect(cases.map((vectorCase) => vectorCase.id).toSet(), hasLength(19));
    });

    test('every case has the frozen fields, 64 frames and 10 coefficients', () {
      for (final vectorCase in cases) {
        final id = vectorCase.id;
        final raw = asJsonObject(
          asJsonList(vectors['cases'], 'cases').firstWhere((element) {
            return asJsonObject(element, 'case')['id'] == id;
          }),
          id,
        );
        expect(raw.keys.toSet(), <String>{
          'id',
          'sampleRate',
          'settings',
          'input',
          'expectedBypass',
          'coefficients',
          'expected',
        }, reason: id);
        expect(vectorCase.settingsJson.keys.toSet(), <String>{
          'specVersion',
          'enabled',
          'bandGains',
          'preampDb',
          'preampAuto',
          'presetId',
        }, reason: id);
        expect(vectorCase.input, hasLength(64), reason: id);
        expect(vectorCase.expectedOutput, hasLength(64), reason: id);
        expect(vectorCase.coefficientsJson, hasLength(eqBandCount), reason: id);
        expect(
          vectorCase.expectedCoefficients,
          hasLength(eqBandCount),
          reason: id,
        );
        for (final coefficient in vectorCase.coefficientsJson) {
          expect(coefficient.keys.toSet(), <String>{
            'b0',
            'b1',
            'b2',
            'a1',
            'a2',
          }, reason: id);
        }
        expect(vectorCase.sampleRate, greaterThan(0), reason: id);
        expect(
          vectorCase.expectedBypass,
          vectorCase.settings.bypass,
          reason: id,
        );
      }
    });

    test('covers 32, 44.1, 48 and 96 kHz', () {
      final rates = cases.map((vectorCase) => vectorCase.sampleRate).toSet();
      expect(rates, <int>{32000, 44100, 48000, 96000});
    });

    test('inputs stay at or below 0.35 except the documented 0.5 impulse', () {
      for (final vectorCase in cases) {
        final peak = vectorCase.input.fold<double>(
          0.0,
          (current, sample) => sample.abs() > current ? sample.abs() : current,
        );
        expect(peak, lessThanOrEqualTo(1.0), reason: vectorCase.id);
        if (peak > 0.35) {
          expect(vectorCase.input[0], 0.5, reason: vectorCase.id);
          expect(vectorCase.input[1], 0.25, reason: vectorCase.id);
          for (var i = 2; i < vectorCase.input.length; i++) {
            expect(vectorCase.input[i], 0.0, reason: '${vectorCase.id}[$i]');
          }
        }
      }
    });

    test('all expected outputs are finite, bounded and unclipped', () {
      for (final vectorCase in cases) {
        for (var i = 0; i < vectorCase.expectedOutput.length; i++) {
          final sample = vectorCase.expectedOutput[i];
          expect(sample.isFinite, isTrue, reason: '${vectorCase.id}[$i]');
          expect(sample.abs(), lessThan(1.0), reason: '${vectorCase.id}[$i]');
        }
      }
    });

    test('only the three bypass cases echo the input bit for bit', () {
      const bypassIds = <String>{
        'bypass_disabled_44100',
        'bypass_flat_44100',
        'bypass_disabled_nonflat_48000',
      };
      for (final vectorCase in cases) {
        final isBypass = bypassIds.contains(vectorCase.id);
        expect(vectorCase.expectedBypass, isBypass, reason: vectorCase.id);
        if (isBypass) {
          expect(
            vectorCase.expectedOutput,
            vectorCase.input,
            reason: vectorCase.id,
          );
        } else {
          expect(
            vectorCase.expectedOutput,
            isNot(vectorCase.input),
            reason: vectorCase.id,
          );
        }
      }
    });

    test('uses both deterministic input generators', () {
      final ids = cases.map((vectorCase) => vectorCase.id).toSet();
      // Multi-tone cases carry 62.5/100/1000/8000 Hz energy; impulse cases
      // have the frozen 0.5, 0.25 preamble.
      for (final id in <String>['pop_44100', 'single_1k_boost_44100']) {
        final vectorCase = cases.firstWhere((element) => element.id == id);
        expect(vectorCase.input[0], 0.0, reason: id);
        expect(vectorCase.input[1], isNot(0.0), reason: id);
        expect(vectorCase.input[1], isNot(0.5), reason: id);
      }
      for (final id in <String>['bass_48000', 'extremes_48000']) {
        final vectorCase = cases.firstWhere((element) => element.id == id);
        expect(vectorCase.input[0], 0.5, reason: id);
        expect(vectorCase.input[1], 0.25, reason: id);
        expect(
          vectorCase.input.sublist(2).every((sample) => sample == 0.0),
          isTrue,
          reason: id,
        );
      }
      expect(ids, containsAll(<String>['single_1k_boost_manual_48000']));
    });
  });
}
