import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/library_prefs.dart';
import 'package:personal_music_pc/playback/output_device.dart';

void main() {
  test(
    'output option labels include adapter and disambiguate same-name peers',
    () {
      final endpoints = <OutputEndpoint>[
        const OutputEndpoint(
          id: 'wasapi:one',
          name: '扬声器',
          adapter: 'USB Audio Device',
          container: '{container-one-1234567890}',
        ),
        const OutputEndpoint(
          id: 'wasapi:two',
          name: '扬声器',
          adapter: 'USB Audio Device',
          container: '{container-two-0987654321}',
        ),
        const OutputEndpoint(id: 'wasapi:three', name: 'MG27Q', adapter: ''),
      ];
      expect(outputEndpointBaseLabel(endpoints[0]), '扬声器 · USB Audio Device');
      expect(outputEndpointBaseLabel(endpoints[2]), 'MG27Q');
      final labels = buildOutputOptionLabels(endpoints);
      expect(labels['wasapi:one'], isNot(labels['wasapi:two']));
      expect(labels['wasapi:one'], contains('1234567890'));
      expect(labels['wasapi:two'], contains('0987654321'));
      expect(labels['wasapi:three'], 'MG27Q');
    },
  );

  test('output snapshot resolves default and active endpoints by id', () {
    const endpoints = <OutputEndpoint>[
      OutputEndpoint(id: 'a', name: 'Speaker A'),
      OutputEndpoint(id: 'b', name: 'Speaker B', isDefault: true),
    ];
    const snapshot = OutputSnapshot(endpoints: endpoints, defaultId: 'b');
    expect(snapshot.defaultEndpoint?.name, 'Speaker B');
    expect(snapshot.endpointById('a')?.name, 'Speaker A');
    expect(snapshot.endpointById('missing'), isNull);
    expect(
      const OutputSelection.explicit(deviceId: 'b', name: 'Speaker B'),
      const OutputSelection.explicit(deviceId: 'b', name: 'Speaker B'),
    );
    expect(OutputSelection.followSelection.isExplicit, isFalse);
  });

  test('LibraryPrefsStore merges sort and output selection without losing keys', () async {
    final base = Directory('build/pm-test-tmp/output-prefs-$pid');
    if (base.existsSync()) base.deleteSync(recursive: true);
    await base.create(recursive: true);
    final file = File('${base.path}/library_view.json');
    final store = LibraryPrefsStore(file);
    try {
      final missingSort = await store.load();
      expect(missingSort.field, TrackSortField.custom);
      expect((await store.loadOutputSelection()).isExplicit, isFalse);

      const sort = TrackSort(
        field: TrackSortField.title,
        direction: SortDirection.desc,
      );
      await store.save(sort);
      const explicit = OutputSelection.explicit(
        deviceId: 'wasapi:hdmi',
        name: 'MG27Q',
        container: '{container-hdmi}',
      );
      await store.saveOutputSelection(explicit);
      expect(await store.loadOutputSelection(), explicit);
      expect((await store.load()).field, TrackSortField.title);
      expect((await store.load()).direction, SortDirection.desc);

      await store.save(sort);
      expect(await store.loadOutputSelection(), explicit);
      await store.saveOutputSelection(OutputSelection.followSelection);
      expect((await store.loadOutputSelection()).isExplicit, isFalse);
      expect((await store.load()).field, TrackSortField.title);
      final raw = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      expect(raw['output'], <String, dynamic>{'mode': 'follow'});

      // Malformed explicit selection falls back to follow instead of throwing.
      await file.writeAsString(
        jsonEncode(<String, dynamic>{
          'output': <String, dynamic>{
            'mode': 'explicit',
            'id': '',
            'name': 'X',
          },
        }),
      );
      expect((await store.loadOutputSelection()).isExplicit, isFalse);
    } finally {
      if (base.existsSync()) base.deleteSync(recursive: true);
    }
  });

  test(
    'concurrent preference saves serialize and empty-name explicit stays bound',
    () async {
      final base = Directory('build/pm-test-tmp/output-prefs-concurrent-$pid');
      if (base.existsSync()) base.deleteSync(recursive: true);
      await base.create(recursive: true);
      final file = File('${base.path}/library_view.json');
      final store = LibraryPrefsStore(file);
      try {
        const sort = TrackSort(
          field: TrackSortField.artist,
          direction: SortDirection.asc,
        );
        const explicit = OutputSelection.explicit(
          deviceId: 'wasapi:usb-main',
          name: 'Speaker',
          container: '{container}',
        );
        await Future.wait(<Future<void>>[
          store.save(sort),
          store.saveOutputSelection(explicit),
        ]);
        expect(await store.loadOutputSelection(), explicit);
        expect((await store.load()).field, TrackSortField.artist);

        // A persisted explicit selection with an empty friendly name must not
        // silently turn into follow; keep the binding and display the id.
        await file.writeAsString(
          jsonEncode(<String, dynamic>{
            'output': <String, dynamic>{
              'mode': 'explicit',
              'id': 'wasapi:no-name',
              'name': '',
              'container': '{c}',
            },
          }),
        );
        final loaded = await store.loadOutputSelection();
        expect(loaded.isExplicit, isTrue);
        expect(loaded.deviceId, 'wasapi:no-name');
        expect(loaded.name, 'wasapi:no-name');
        expect(loaded.container, '{c}');
      } finally {
        if (base.existsSync()) base.deleteSync(recursive: true);
      }
    },
  );
}
