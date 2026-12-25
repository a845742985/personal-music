/// M1 equalizer DSP specification v1 for personal-music.
///
/// This library is the single Dart source of truth for the frozen S2-02 EQ
/// specification (specVersion 1): a 10-band RBJ peaking graphic EQ with shared
/// Q = 1.414, preamp/headroom gain, eight built-in presets and a pure bypass
/// rule. The same values are published as JSON/vectors under
/// `testdata/dsp/v1/` and are consumed independently by the PC (Rust) and App
/// (Kotlin) audio processors.
///
/// Scope is M1 only. Parametric EQ, night mode (DRC + low shelf), loudness /
/// ReplayGain, stereo width, fades and the simple three-tone UI are M2+ and
/// are intentionally absent from specVersion 1.
///
/// The reference computation uses IEEE-754 double precision (Dart `double`).
/// Platform processors may use float32 and are compared against the committed
/// vectors with the tolerances in `testdata/dsp/v1/vectors.json`.
library;

import 'dart:math' as math;

/// Version of the shared EQ DSP specification implemented by this library.
const int eqSpecVersion = 1;

/// Number of peaking bands in the M1 graphic EQ.
const int eqBandCount = 10;

/// Center frequencies (Hz) of the ten bands, in ascending order.
const List<double> eqBandFrequencies = <double>[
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
];

/// Quality factor shared by every band (RBJ peaking, constant 0 dB peak gain).
const double eqBandQ = 1.414;

/// Minimum gain of a single band, in dB.
const double eqMinBandGainDb = -12.0;

/// Maximum gain of a single band, in dB.
const double eqMaxBandGainDb = 12.0;

/// Required quantum of a band gain, in dB.
const double eqBandGainStepDb = 0.5;

/// Minimum preamp gain, in dB.
const double eqMinPreampDb = -24.0;

/// Maximum preamp gain, in dB.
const double eqMaxPreampDb = 12.0;

/// Required quantum of the preamp gain, in dB.
const double eqPreampStepDb = 0.5;

/// Bands whose center frequency is at or above this fraction of the sample
/// rate are replaced by an identity filter (and skipped while processing).
const double eqNyquistSkipRatio = 0.49;

/// An immutable built-in EQ preset (spec v1).
class EqPreset {
  /// Creates a preset. [bandGains] must contain exactly [eqBandCount] gains.
  const EqPreset({
    required this.id,
    required this.name,
    required this.tagline,
    required this.bandGains,
    required this.preampDb,
  });

  /// Stable identifier used by settings JSON and the shared preset list.
  final String id;

  /// Display name (zh-CN, matches the v1 preset table).
  final String name;

  /// One-line description shown on the preset card.
  final String tagline;

  /// Band gains in dB, in the order of [eqBandFrequencies].
  final List<double> bandGains;

  /// Fixed preamp of the preset in dB (`-max(0, maximum band gain)`).
  final double preampDb;

  /// JSON form: `id`, `name`, `tagline`, `bandGains`, `preampDb`.
  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'name': name,
    'tagline': tagline,
    'bandGains': List<double>.of(bandGains),
    'preampDb': preampDb,
  };

  @override
  String toString() => 'EqPreset($id, $name)';
}

/// The eight built-in presets of spec v1, in wire order.
///
/// Values are copied from the v1 preset table (archive v1.3 §4.9). The night
/// preset belongs to M2 and is deliberately not part of this list.
const List<EqPreset> eqPresets = <EqPreset>[
  EqPreset(
    id: 'flat',
    name: '平直',
    tagline: '原汁原味，不做修饰',
    bandGains: <double>[0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    preampDb: 0.0,
  ),
  EqPreset(
    id: 'pop',
    name: '流行',
    tagline: '人声明亮，节奏有弹性',
    bandGains: <double>[2, 2.5, 1.5, 0.5, 0, 0.5, 1, 2, 2.5, 1.5],
    preampDb: -2.5,
  ),
  EqPreset(
    id: 'rock',
    name: '摇滚',
    tagline: '更有冲击的鼓与吉他',
    bandGains: <double>[3, 2.5, 1, 0, -1, 0, 1.5, 2.5, 3, 2.5],
    preampDb: -3.0,
  ),
  EqPreset(
    id: 'classical',
    name: '古典',
    tagline: '保持厅堂的层次与空气感',
    bandGains: <double>[0, 0.5, 0, -0.5, -0.5, 0, 0.5, 1, 1.5, 1],
    preampDb: -1.5,
  ),
  EqPreset(
    id: 'jazz',
    name: '爵士',
    tagline: '低音松弛，铜管不刺耳',
    bandGains: <double>[1.5, 1, 0.5, 0, -0.5, 0, 0.5, 1, 1.5, 1.5],
    preampDb: -1.5,
  ),
  EqPreset(
    id: 'electronic',
    name: '电子',
    tagline: '两端打开，低频有力',
    bandGains: <double>[3, 3, 2, 0.5, -1, -0.5, 1, 2.5, 3, 2],
    preampDb: -3.0,
  ),
  EqPreset(
    id: 'vocal',
    name: '人声',
    tagline: '中频靠前，听清每个字',
    bandGains: <double>[-1, -1, 0, 1.5, 2.5, 2.5, 1.5, 0.5, 0, 0],
    preampDb: -2.5,
  ),
  EqPreset(
    id: 'bass',
    name: '低音增强',
    tagline: '给耳机一点下潜',
    bandGains: <double>[5, 4.5, 3.5, 1.5, 0, 0, 0, 0, 0, 0],
    preampDb: -5.0,
  ),
];

/// Returns the preset with [id], or `null` when [id] is not a v1 preset id.
EqPreset? eqPresetById(String id) {
  for (final preset in eqPresets) {
    if (preset.id == id) return preset;
  }
  return null;
}

/// Automatic preamp rule of spec v1: `-max(0, maximum band gain)`.
///
/// Returns `0.0` for an empty list or when no gain is positive. Values are
/// expected to be in dB; this helper does not validate its input because
/// [EqSettings] performs the validation on construction.
double eqAutoPreampDb(List<double> bandGains) {
  var maxGain = 0.0;
  for (final gain in bandGains) {
    if (gain > maxGain) maxGain = gain;
  }
  return maxGain > 0.0 ? -maxGain : 0.0;
}

/// Validated, immutable EQ settings (spec v1).
///
/// Invariants enforced by the constructor:
/// * [bandGains] holds exactly [eqBandCount] finite values in
///   `[eqMinBandGainDb, eqMaxBandGainDb]` on [eqBandGainStepDb] steps.
/// * [preampDb] is finite, in `[eqMinPreampDb, eqMaxPreampDb]` on
///   [eqPreampStepDb] steps.
/// * [preampAuto] being `true` implies `preampDb == eqAutoPreampDb(bandGains)`;
///   the constructor canonicalizes the supplied preamp in that case.
/// * [presetId] is `null` or one of the ids in [eqPresets].
///
/// Invalid arguments throw [ArgumentError]. [bandGains] is stored as an
/// unmodifiable list.
class EqSettings {
  /// Creates validated settings. Throws [ArgumentError] for invalid bands,
  /// preamp or preset id.
  factory EqSettings({
    bool enabled = true,
    required List<double> bandGains,
    double preampDb = 0.0,
    bool preampAuto = false,
    String? presetId,
  }) {
    final bands = _validateBandGains(bandGains);
    final validatedPreamp = _validatePreampDb(preampDb);
    final validatedPresetId = _validatePresetId(presetId);
    return EqSettings._(
      enabled: enabled,
      bandGains: bands,
      preampDb: preampAuto ? eqAutoPreampDb(bands) : validatedPreamp,
      preampAuto: preampAuto,
      presetId: validatedPresetId,
    );
  }

  EqSettings._({
    required this.enabled,
    required this.bandGains,
    required this.preampDb,
    required this.preampAuto,
    required this.presetId,
  });

  /// Default, bypassed state of the flat preset.
  factory EqSettings.flat({bool enabled = true}) {
    return EqSettings.fromPreset(eqPresets.first, enabled: enabled);
  }

  /// Settings of a built-in preset (auto preamp, `presetId == pres.id`).
  factory EqSettings.fromPreset(EqPreset pres, {bool enabled = true}) {
    return EqSettings(
      enabled: enabled,
      bandGains: pres.bandGains,
      preampDb: pres.preampDb,
      preampAuto: true,
      presetId: pres.id,
    );
  }

  /// Whether the EQ switch is on. A disabled switch always bypasses.
  final bool enabled;

  /// Ten band gains in dB, unmodifiable, in [eqBandFrequencies] order.
  final List<double> bandGains;

  /// Preamp gain in dB, applied before the bands.
  final double preampDb;

  /// Whether [preampDb] follows [eqAutoPreampDb] automatically.
  final bool preampAuto;

  /// Selected preset id when the bands came from a preset, otherwise `null`.
  final String? presetId;

  /// `true` when the chain must be bypassed: the EQ is disabled, or the
  /// preamp is 0 dB and all ten band gains are 0 dB.
  bool get bypass {
    if (!enabled) return true;
    if (preampDb != 0.0) return false;
    for (final gain in bandGains) {
      if (gain != 0.0) return false;
    }
    return true;
  }

  /// `!bypass`; the host must disable audio offload while this is `true`.
  bool get dspActive => !bypass;

  /// Returns a copy with the EQ switch set to [value].
  EqSettings withEnabled(bool value) {
    return EqSettings._(
      enabled: value,
      bandGains: bandGains,
      preampDb: preampDb,
      preampAuto: preampAuto,
      presetId: presetId,
    );
  }

  /// Returns a copy using preset [id]; throws [ArgumentError] if unknown.
  EqSettings withPreset(String id) {
    final preset = eqPresetById(id);
    if (preset == null) {
      throw ArgumentError.value(id, 'id', 'Unknown EQ preset id');
    }
    return EqSettings.fromPreset(preset, enabled: enabled);
  }

  /// Returns a copy with band [index] set to [value] dB.
  ///
  /// Clears [presetId]. When [preampAuto] is on the preamp is recomputed
  /// from the new band gains; a manual preamp is preserved. Throws
  /// [ArgumentError] for an invalid value and [RangeError] for a bad index.
  EqSettings withBandGain(int index, double value) {
    if (index < 0 || index >= eqBandCount) {
      throw RangeError.index(index, bandGains, 'index');
    }
    final gain = _validateBandGain(value, 'bandGains[$index]');
    final gains = List<double>.of(bandGains);
    gains[index] = gain;
    return EqSettings._(
      enabled: enabled,
      bandGains: List<double>.unmodifiable(gains),
      preampDb: preampAuto ? eqAutoPreampDb(gains) : preampDb,
      preampAuto: preampAuto,
      presetId: null,
    );
  }

  /// Returns a copy with a manual preamp of [value] dB.
  ///
  /// Clears [presetId] and sets [preampAuto] to `false`. Throws
  /// [ArgumentError] for an invalid value.
  EqSettings withPreampDb(double value) {
    final preamp = _validatePreampDb(value);
    return EqSettings._(
      enabled: enabled,
      bandGains: bandGains,
      preampDb: preamp,
      preampAuto: false,
      presetId: null,
    );
  }

  /// Returns a copy with the preamp recomputed by [eqAutoPreampDb].
  ///
  /// Sets [preampAuto] to `true`; [presetId] is kept.
  EqSettings withPreampAuto() {
    return EqSettings._(
      enabled: enabled,
      bandGains: bandGains,
      preampDb: eqAutoPreampDb(bandGains),
      preampAuto: true,
      presetId: presetId,
    );
  }

  /// Resets to [EqSettings.flat] (enabled, flat preset, 0 dB preamp).
  EqSettings reset() => EqSettings.flat();

  /// JSON form: `specVersion`, `enabled`, `bandGains`, `preampDb`,
  /// `preampAuto` and `presetId`.
  Map<String, Object?> toJson() => <String, Object?>{
    'specVersion': eqSpecVersion,
    'enabled': enabled,
    'bandGains': List<double>.of(bandGains),
    'preampDb': preampDb,
    'preampAuto': preampAuto,
    'presetId': presetId,
  };

  /// Parses settings JSON, returning `null` for any invalid document.
  ///
  /// Rules: [json] must be a map; `specVersion` must be the integer 1;
  /// `enabled` and `preampAuto` must be booleans; `bandGains` must hold
  /// exactly ten finite numbers within range and on the 0.5 dB step;
  /// `preampDb` must be a finite number within range and on the 0.5 dB step;
  /// `presetId` must be `null` or a string. An unknown preset id is not
  /// fatal: it is normalized to `null`. When `preampAuto` is true the parsed
  /// `preampDb` is canonicalized to `eqAutoPreampDb(bandGains)`.
  static EqSettings? tryFromJson(Object? json) {
    if (json is! Map<Object?, Object?>) return null;
    final version = json['specVersion'];
    if (version is! int || version != eqSpecVersion) return null;
    final enabled = json['enabled'];
    if (enabled is! bool) return null;
    final rawBands = json['bandGains'];
    if (rawBands is! List<Object?>) return null;
    if (rawBands.length != eqBandCount) return null;
    final bands = List<double>.filled(eqBandCount, 0.0, growable: false);
    for (var i = 0; i < eqBandCount; i++) {
      final raw = rawBands[i];
      if (raw is! num) return null;
      final gain = raw.toDouble();
      if (!_isValidBandGain(gain)) return null;
      bands[i] = gain == 0.0 ? 0.0 : gain;
    }
    final rawPreamp = json['preampDb'];
    if (rawPreamp is! num) return null;
    final parsedPreamp = rawPreamp.toDouble();
    if (!_isValidPreampDb(parsedPreamp)) return null;
    final preampAuto = json['preampAuto'];
    if (preampAuto is! bool) return null;
    final rawPresetId = json['presetId'];
    String? presetId;
    if (rawPresetId != null) {
      if (rawPresetId is! String) return null;
      presetId = eqPresetById(rawPresetId) == null ? null : rawPresetId;
    }
    return EqSettings._(
      enabled: enabled,
      bandGains: List<double>.unmodifiable(bands),
      preampDb: preampAuto
          ? eqAutoPreampDb(bands)
          : (parsedPreamp == 0.0 ? 0.0 : parsedPreamp),
      preampAuto: preampAuto,
      presetId: presetId,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! EqSettings) return false;
    if (enabled != other.enabled ||
        preampDb != other.preampDb ||
        preampAuto != other.preampAuto ||
        presetId != other.presetId) {
      return false;
    }
    for (var i = 0; i < eqBandCount; i++) {
      if (bandGains[i] != other.bandGains[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    enabled,
    Object.hashAll(bandGains),
    preampDb,
    preampAuto,
    presetId,
  );

  @override
  String toString() =>
      'EqSettings(enabled: $enabled, bandGains: $bandGains, preampDb: $preampDb, '
      'preampAuto: $preampAuto, presetId: $presetId)';
}

/// Normalized biquad coefficients of one EQ band (`a0` is always 1).
///
/// Difference equation:
/// `y[n] = b0*x[n] + b1*x[n-1] + b2*x[n-2] - a1*y[n-1] - a2*y[n-2]`.
class EqBandCoefficients {
  /// Creates coefficients; all values are finite doubles.
  const EqBandCoefficients({
    required this.b0,
    required this.b1,
    required this.b2,
    required this.a1,
    required this.a2,
  });

  /// Identity filter `y[n] = x[n]`, used for skipped bands.
  static const EqBandCoefficients identity = EqBandCoefficients(
    b0: 1.0,
    b1: 0.0,
    b2: 0.0,
    a1: 0.0,
    a2: 0.0,
  );

  /// Numerator coefficient of `x[n]`.
  final double b0;

  /// Numerator coefficient of `x[n-1]`.
  final double b1;

  /// Numerator coefficient of `x[n-2]`.
  final double b2;

  /// Denominator coefficient of `y[n-1]` (the `a1` of the normalized form).
  final double a1;

  /// Denominator coefficient of `y[n-2]` (the `a2` of the normalized form).
  final double a2;

  /// JSON form: `b0`, `b1`, `b2`, `a1`, `a2`.
  Map<String, Object?> toJson() => <String, Object?>{
    'b0': b0,
    'b1': b1,
    'b2': b2,
    'a1': a1,
    'a2': a2,
  };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is EqBandCoefficients &&
        b0 == other.b0 &&
        b1 == other.b1 &&
        b2 == other.b2 &&
        a1 == other.a1 &&
        a2 == other.a2;
  }

  @override
  int get hashCode => Object.hash(b0, b1, b2, a1, a2);

  @override
  String toString() =>
      'EqBandCoefficients(b0: $b0, b1: $b1, b2: $b2, a1: $a1, a2: $a2)';
}

/// Computes the ten RBJ peaking coefficients of [settings] at [sampleRate].
///
/// Bands are returned in [eqBandFrequencies] order. Coefficients are computed
/// in double precision for every band regardless of `enabled`/`bypass`, except
/// that a band whose center frequency is at or above
/// `[eqNyquistSkipRatio] * sampleRate` is returned as
/// [EqBandCoefficients.identity]. A 0 dB band still receives its RBJ
/// peaking coefficients here, even though [eqProcessSamples] skips it.
/// Throws [ArgumentError] when [sampleRate] is not greater than zero.
List<EqBandCoefficients> eqBandCoefficients(
  EqSettings settings,
  int sampleRate,
) {
  if (sampleRate <= 0) {
    throw ArgumentError.value(
      sampleRate,
      'sampleRate',
      'Must be greater than 0',
    );
  }
  final sampleRateHz = sampleRate.toDouble();
  return List<EqBandCoefficients>.generate(eqBandCount, (index) {
    final frequency = eqBandFrequencies[index];
    if (frequency >= eqNyquistSkipRatio * sampleRateHz) {
      return EqBandCoefficients.identity;
    }
    return _peakingCoefficients(
      frequency: frequency,
      gainDb: settings.bandGains[index],
      sampleRate: sampleRateHz,
    );
  }, growable: false);
}

/// Applies the reference EQ chain to interleaved [input] samples.
///
/// Chain order: input -> preamp linear gain `10^(preampDb/20)` -> ten RBJ
/// peaking bands in ascending frequency order -> output. Bands with a 0 dB
/// gain and bands at or above `[eqNyquistSkipRatio] * sampleRate` are skipped.
/// Each interleaved channel has independent filter state, initially zero.
/// When [EqSettings.bypass] is `true` the result is an exact copy of [input].
///
/// Throws [ArgumentError] when [sampleRate] is not greater than zero, when
/// [channels] is not greater than zero, or when `input.length` is not a
/// multiple of [channels].
List<double> eqProcessSamples(
  EqSettings settings,
  int sampleRate,
  List<double> input, {
  int channels = 1,
}) {
  if (sampleRate <= 0) {
    throw ArgumentError.value(
      sampleRate,
      'sampleRate',
      'Must be greater than 0',
    );
  }
  if (channels <= 0) {
    throw ArgumentError.value(channels, 'channels', 'Must be greater than 0');
  }
  if (input.length % channels != 0) {
    throw ArgumentError.value(
      input.length,
      'input',
      'Length must be a multiple of channels ($channels)',
    );
  }
  if (settings.bypass) {
    return List<double>.of(input);
  }
  final output = List<double>.of(input);
  final preampDb = settings.preampDb;
  if (preampDb != 0.0) {
    final linearGain = math.pow(10.0, preampDb / 20.0).toDouble();
    for (var i = 0; i < output.length; i++) {
      output[i] = output[i] * linearGain;
    }
  }
  final coefficients = eqBandCoefficients(settings, sampleRate);
  final frameCount = input.length ~/ channels;
  for (var band = 0; band < eqBandCount; band++) {
    if (settings.bandGains[band] == 0.0) continue;
    if (eqBandFrequencies[band] >= eqNyquistSkipRatio * sampleRate) continue;
    final c = coefficients[band];
    final x1 = List<double>.filled(channels, 0.0);
    final x2 = List<double>.filled(channels, 0.0);
    final y1 = List<double>.filled(channels, 0.0);
    final y2 = List<double>.filled(channels, 0.0);
    for (var frame = 0; frame < frameCount; frame++) {
      final base = frame * channels;
      for (var channel = 0; channel < channels; channel++) {
        final position = base + channel;
        final x = output[position];
        final y =
            c.b0 * x +
            c.b1 * x1[channel] +
            c.b2 * x2[channel] -
            c.a1 * y1[channel] -
            c.a2 * y2[channel];
        x2[channel] = x1[channel];
        x1[channel] = x;
        y2[channel] = y1[channel];
        y1[channel] = y;
        output[position] = y;
      }
    }
  }
  return output;
}

EqBandCoefficients _peakingCoefficients({
  required double frequency,
  required double gainDb,
  required double sampleRate,
}) {
  final a = math.pow(10.0, gainDb / 40.0).toDouble();
  final w0 = 2.0 * math.pi * frequency / sampleRate;
  final cosW0 = math.cos(w0);
  final alpha = math.sin(w0) / (2.0 * eqBandQ);
  final a0 = 1.0 + alpha / a;
  return EqBandCoefficients(
    b0: (1.0 + alpha * a) / a0,
    b1: (-2.0 * cosW0) / a0,
    b2: (1.0 - alpha * a) / a0,
    a1: (-2.0 * cosW0) / a0,
    a2: (1.0 - alpha / a) / a0,
  );
}

double _validateBandGain(double value, String name) {
  if (!value.isFinite) {
    throw ArgumentError.value(value, name, 'Must be finite');
  }
  if (value < eqMinBandGainDb || value > eqMaxBandGainDb) {
    throw ArgumentError.value(
      value,
      name,
      'Must be within [$eqMinBandGainDb, $eqMaxBandGainDb] dB',
    );
  }
  if (!_isOnStep(value, eqBandGainStepDb)) {
    throw ArgumentError.value(
      value,
      name,
      'Must be a multiple of $eqBandGainStepDb dB',
    );
  }
  return value == 0.0 ? 0.0 : value;
}

double _validatePreampDb(double value) {
  if (!value.isFinite) {
    throw ArgumentError.value(value, 'preampDb', 'Must be finite');
  }
  if (value < eqMinPreampDb || value > eqMaxPreampDb) {
    throw ArgumentError.value(
      value,
      'preampDb',
      'Must be within [$eqMinPreampDb, $eqMaxPreampDb] dB',
    );
  }
  if (!_isOnStep(value, eqPreampStepDb)) {
    throw ArgumentError.value(
      value,
      'preampDb',
      'Must be a multiple of $eqPreampStepDb dB',
    );
  }
  return value == 0.0 ? 0.0 : value;
}

List<double> _validateBandGains(List<double> gains) {
  if (gains.length != eqBandCount) {
    throw ArgumentError.value(
      gains.length,
      'bandGains',
      'Must contain exactly $eqBandCount gains',
    );
  }
  final validated = List<double>.filled(eqBandCount, 0.0, growable: false);
  for (var i = 0; i < eqBandCount; i++) {
    validated[i] = _validateBandGain(gains[i], 'bandGains[$i]');
  }
  return List<double>.unmodifiable(validated);
}

String? _validatePresetId(String? id) {
  if (id == null) return null;
  if (eqPresetById(id) == null) {
    throw ArgumentError.value(id, 'presetId', 'Unknown EQ preset id');
  }
  return id;
}

bool _isValidBandGain(double value) =>
    value.isFinite &&
    value >= eqMinBandGainDb &&
    value <= eqMaxBandGainDb &&
    _isOnStep(value, eqBandGainStepDb);

bool _isValidPreampDb(double value) =>
    value.isFinite &&
    value >= eqMinPreampDb &&
    value <= eqMaxPreampDb &&
    _isOnStep(value, eqPreampStepDb);

bool _isOnStep(double value, double step) {
  final steps = value / step;
  return steps == steps.roundToDouble();
}
