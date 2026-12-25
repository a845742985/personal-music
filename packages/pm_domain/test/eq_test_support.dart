import 'dart:convert';
import 'dart:io';

import 'package:pm_domain/pm_domain.dart';

/// Directory that holds the committed spec v1 fixtures, relative to the
/// package root (`dart test` runs from there).
const String eqFixturesPath = 'testdata/dsp/v1';

List<int> readEqFixtureBytes(String name) =>
    File('$eqFixturesPath/$name').readAsBytesSync();

String readEqFixtureText(String name) =>
    File('$eqFixturesPath/$name').readAsStringSync();

Map<String, Object?> readEqFixtureJson(String name) {
  final decoded = jsonDecode(readEqFixtureText(name));
  if (decoded is! Map<String, Object?>) {
    throw StateError('$name must contain a JSON object');
  }
  return decoded;
}

Map<String, Object?> asJsonObject(Object? value, String what) {
  if (value is! Map<String, Object?>) {
    throw StateError('$what must be a JSON object');
  }
  return value;
}

List<Object?> asJsonList(Object? value, String what) {
  if (value is! List<Object?>) {
    throw StateError('$what must be a JSON list');
  }
  return value;
}

double asDouble(Object? value, String what) {
  if (value is! num) {
    throw StateError('$what must be a number');
  }
  return value.toDouble();
}

int asInt(Object? value, String what) {
  if (value is! int) {
    throw StateError('$what must be an integer');
  }
  return value;
}

String asString(Object? value, String what) {
  if (value is! String) {
    throw StateError('$what must be a string');
  }
  return value;
}

bool asBool(Object? value, String what) {
  if (value is! bool) {
    throw StateError('$what must be a boolean');
  }
  return value;
}

List<double> asDoubleList(Object? value, String what) {
  final list = asJsonList(value, what);
  return <double>[
    for (var i = 0; i < list.length; i++) asDouble(list[i], '$what[$i]'),
  ];
}

/// Parsed form of one committed golden-vector case.
class EqVectorCaseData {
  EqVectorCaseData({
    required this.id,
    required this.sampleRate,
    required this.settingsJson,
    required this.settings,
    required this.input,
    required this.expectedBypass,
    required this.coefficientsJson,
    required this.expectedCoefficients,
    required this.expectedOutput,
  });

  final String id;
  final int sampleRate;
  final Map<String, Object?> settingsJson;
  final EqSettings settings;
  final List<double> input;
  final bool expectedBypass;
  final List<Map<String, Object?>> coefficientsJson;
  final List<EqBandCoefficients> expectedCoefficients;
  final List<double> expectedOutput;
}

EqVectorCaseData parseEqVectorCase(Object? raw, int index) {
  final map = asJsonObject(raw, 'cases[$index]');
  final id = asString(map['id'], 'cases[$index].id');
  final sampleRate = asInt(map['sampleRate'], '$id.sampleRate');
  final settingsJson = asJsonObject(map['settings'], '$id.settings');
  final settings = EqSettings.tryFromJson(settingsJson);
  if (settings == null) {
    throw StateError('$id.settings is not a valid EqSettings document');
  }
  final input = asDoubleList(map['input'], '$id.input');
  final expectedBypass = asBool(map['expectedBypass'], '$id.expectedBypass');
  final rawCoefficients = asJsonList(map['coefficients'], '$id.coefficients');
  final coefficientsJson = <Map<String, Object?>>[];
  final expectedCoefficients = <EqBandCoefficients>[];
  for (var i = 0; i < rawCoefficients.length; i++) {
    final coefficient = asJsonObject(
      rawCoefficients[i],
      '$id.coefficients[$i]',
    );
    coefficientsJson.add(coefficient);
    expectedCoefficients.add(
      EqBandCoefficients(
        b0: asDouble(coefficient['b0'], '$id.coefficients[$i].b0'),
        b1: asDouble(coefficient['b1'], '$id.coefficients[$i].b1'),
        b2: asDouble(coefficient['b2'], '$id.coefficients[$i].b2'),
        a1: asDouble(coefficient['a1'], '$id.coefficients[$i].a1'),
        a2: asDouble(coefficient['a2'], '$id.coefficients[$i].a2'),
      ),
    );
  }
  final expectedOutput = asDoubleList(map['expected'], '$id.expected');
  return EqVectorCaseData(
    id: id,
    sampleRate: sampleRate,
    settingsJson: settingsJson,
    settings: settings,
    input: input,
    expectedBypass: expectedBypass,
    coefficientsJson: coefficientsJson,
    expectedCoefficients: expectedCoefficients,
    expectedOutput: expectedOutput,
  );
}

List<EqVectorCaseData> readEqVectorCases() {
  final vectors = readEqFixtureJson('vectors.json');
  final cases = asJsonList(vectors['cases'], 'vectors.cases');
  return <EqVectorCaseData>[
    for (var i = 0; i < cases.length; i++) parseEqVectorCase(cases[i], i),
  ];
}
