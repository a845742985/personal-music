import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pc_core/pc_core.dart';
import 'package:pm_domain/pm_domain.dart';
import 'package:personal_music_pc/library_prefs.dart';
import 'package:personal_music_pc/playback/output_device.dart';

void main() {
  test('EQ prefs roundtrip preserves sort, output and unknown keys', () async {
    final base = Directory('build/pm-test-tmp/eq-prefs-$pid');
    if (base.existsSync()) base.deleteSync(recursive: true);
    await base.create(recursive: true);
    final file = File('${base.path}/library_view.json');
    await file.writeAsString(
      jsonEncode(<String, dynamic>{
        'unknownKey': <String, dynamic>{'keep': true},
        'sortField': 'title',
        'sortDirection': 'desc',
        'output': <String, dynamic>{
          'mode': 'explicit',
          'id': 'wasapi:usb',
          'name': 'USB DAC',
          'container': '{c}',
        },
      }),
    );
    final store = LibraryPrefsStore(file);
    try {
      final defaultEq = await store.loadEqSettings();
      expect(defaultEq, EqSettings.flat());
      expect(defaultEq.bypass, isTrue);
      final rawBefore =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      expect(rawBefore.containsKey('eq'), isFalse);

      final pop = EqSettings.fromPreset(eqPresetById('pop')!);
      await store.saveEqSettings(pop);
      expect(await store.loadEqSettings(), pop);
      expect(
        (await store.load()).field,
        TrackSortField.title,
        reason: 'saving EQ must not touch sort',
      );
      expect(
        await store.loadOutputSelection(),
        const OutputSelection.explicit(
          deviceId: 'wasapi:usb',
          name: 'USB DAC',
          container: '{c}',
        ),
        reason: 'saving EQ must not touch output',
      );
      final raw = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      expect(raw['unknownKey'], <String, dynamic>{'keep': true});
      expect((raw['eq'] as Map<String, dynamic>)['specVersion'], eqSpecVersion);
      expect((raw['eq'] as Map<String, dynamic>)['presetId'], 'pop');

      // Saving output/sort afterwards leaves the EQ object intact.
      await store.saveOutputSelection(OutputSelection.followSelection);
      await store.save(
        const TrackSort(
          field: TrackSortField.artist,
          direction: SortDirection.asc,
        ),
      );
      expect(await store.loadEqSettings(), pop);

      final custom = pop.withBandGain(0, 4.5).withPreampDb(-7.0);
      await store.saveEqSettings(custom);
      expect(await store.loadEqSettings(), custom);
      expect((await store.loadEqSettings()).presetId, isNull);
      expect((await store.loadEqSettings()).preampAuto, isFalse);
    } finally {
      if (base.existsSync()) base.deleteSync(recursive: true);
    }
  });

  test(
    'malformed EQ falls back to flat without breaking other prefs',
    () async {
      final base = Directory('build/pm-test-tmp/eq-prefs-bad-$pid');
      if (base.existsSync()) base.deleteSync(recursive: true);
      await base.create(recursive: true);
      final file = File('${base.path}/library_view.json');
      final store = LibraryPrefsStore(file);
      try {
        final badValues = <Object?>[
          'not-a-map',
          <String, dynamic>{'specVersion': 99},
          <String, dynamic>{
            'specVersion': eqSpecVersion,
            'enabled': true,
            'bandGains': <double>[0, 0, 0],
            'preampDb': 0,
            'preampAuto': true,
            'presetId': 'flat',
          },
          <String, dynamic>{
            'specVersion': eqSpecVersion,
            'enabled': true,
            'bandGains': <double>[13, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            'preampDb': 0,
            'preampAuto': true,
            'presetId': 'flat',
          },
          <String, dynamic>{
            'specVersion': eqSpecVersion,
            'enabled': true,
            'bandGains': <double>[0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            'preampDb': 0.25,
            'preampAuto': false,
            'presetId': null,
          },
        ];
        for (final bad in badValues) {
          await file.writeAsString(
            jsonEncode(<String, dynamic>{
              'eq': bad,
              'output': <String, dynamic>{'mode': 'follow'},
              'sortField': 'artist',
            }),
          );
          expect(
            await store.loadEqSettings(),
            EqSettings.flat(),
            reason: '$bad',
          );
          expect((await store.load()).field, TrackSortField.artist);
          expect((await store.loadOutputSelection()).isExplicit, isFalse);
        }
      } finally {
        if (base.existsSync()) base.deleteSync(recursive: true);
      }
    },
  );
}
