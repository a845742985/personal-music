import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:personal_music_pc/remote/remote_access_prefs.dart';

void main() {
  late Directory temp;
  late File file;

  FileRemoteAccessPrefsStore store() => FileRemoteAccessPrefsStore(file);

  setUp(() async {
    final base = Directory(
      p.join(Directory.current.path, 'build', 'pm-test-tmp'),
    );
    await base.create(recursive: true);
    temp = await base.createTemp('pm-remote-prefs-');
    file = File(p.join(temp.path, FileRemoteAccessPrefsStore.fileName));
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test('defaults are disabled, port 8765 and loopback-only', () {
    const defaults = RemoteAccessPrefs.defaults;
    expect(defaults.enabled, isFalse);
    expect(defaults.port, 8765);
    expect(defaults.allowLan, isFalse);
    expect(FileRemoteAccessPrefsStore.fileName, 'remote_access.json');
    expect(isValidRemoteAccessPort(0), isFalse);
    expect(isValidRemoteAccessPort(1), isTrue);
    expect(isValidRemoteAccessPort(65535), isTrue);
    expect(isValidRemoteAccessPort(65536), isFalse);
  });

  test('missing file loads as defaults', () async {
    expect(await store().load(), RemoteAccessPrefs.defaults);
  });

  test('save then load round-trips {enabled, port, allowLan}', () async {
    const prefs = RemoteAccessPrefs(enabled: true, port: 8766, allowLan: true);
    await store().save(prefs);
    expect(await store().load(), prefs);
    final raw = jsonDecode(await file.readAsString());
    expect(raw, <String, dynamic>{
      'enabled': true,
      'port': 8766,
      'allowLan': true,
    });

    const edge = RemoteAccessPrefs(port: 1, allowLan: true);
    await store().save(edge);
    expect(await store().load(), edge);
    const edgeHigh = RemoteAccessPrefs(enabled: true, port: 65535);
    await store().save(edgeHigh);
    expect(await store().load(), edgeHigh);
  });

  test(
    'save rejects invalid ports at runtime instead of relying on asserts',
    () async {
      for (final bad in <int>[-1, 0, 65536, 70000]) {
        await expectLater(
          store().save(RemoteAccessPrefs(enabled: true, port: bad)),
          throwsA(isA<ArgumentError>()),
        );
        expect(
          await file.exists(),
          isFalse,
          reason: 'port $bad must not write',
        );
      }
      await store().save(const RemoteAccessPrefs(port: 1));
      expect((await store().load()).port, 1);
      await store().save(const RemoteAccessPrefs(port: 65535));
      expect((await store().load()).port, 65535);
    },
  );

  test('corrupt or non-object files fall back to defaults', () async {
    final invalidDocuments = <String>[
      '{broken',
      '',
      '   ',
      '[1,2,3]',
      '"just a string"',
      '42',
      'null',
      '{"enabled":"true","port":8765,"allowLan":false}',
      '{"enabled":1,"port":8765,"allowLan":false}',
      '{"enabled":true,"port":"8765","allowLan":false}',
      '{"enabled":true,"port":0,"allowLan":false}',
      '{"enabled":true,"port":65536,"allowLan":false}',
      '{"enabled":true,"port":8765.0,"allowLan":false}',
      '{"enabled":true,"port":-1,"allowLan":false}',
      '{"enabled":false,"port":8765,"allowLan":"yes"}',
      '{"enabled":false,"port":null,"allowLan":false}',
      '{"port":0}',
      '{"allowLan":1}',
    ];
    for (final document in invalidDocuments) {
      await file.writeAsString(document);
      expect(
        await store().load(),
        RemoteAccessPrefs.defaults,
        reason: document,
      );
    }
  });

  test('missing keys use defaults and unknown keys are ignored', () async {
    await file.writeAsString('{"enabled":true}');
    expect(await store().load(), const RemoteAccessPrefs(enabled: true));
    await file.writeAsString('{"port":9000,"allowLan":true,"extra":"ignored"}');
    expect(
      await store().load(),
      const RemoteAccessPrefs(port: 9000, allowLan: true),
    );
    await file.writeAsString(
      '{"enabled":true,"port":1,"allowLan":true,"future":1}',
    );
    expect(
      await store().load(),
      const RemoteAccessPrefs(enabled: true, port: 1, allowLan: true),
    );
  });

  test('overwrites atomically and leaves no temporary files behind', () async {
    await store().save(const RemoteAccessPrefs(port: 8765));
    await store().save(const RemoteAccessPrefs(enabled: true, port: 9001));
    await store().save(
      const RemoteAccessPrefs(enabled: true, port: 9002, allowLan: true),
    );
    expect(
      await store().load(),
      const RemoteAccessPrefs(enabled: true, port: 9002, allowLan: true),
    );
    final names = temp
        .listSync()
        .map((entity) => p.basename(entity.path))
        .toList();
    expect(names, <String>[FileRemoteAccessPrefsStore.fileName]);
  });

  test('save errors propagate and temporary files are cleaned up', () async {
    final blocker = File(p.join(temp.path, 'not-a-directory'));
    await blocker.writeAsString('x');
    final bad = FileRemoteAccessPrefsStore(
      File(p.join(blocker.path, FileRemoteAccessPrefsStore.fileName)),
    );
    await expectLater(
      bad.save(const RemoteAccessPrefs(enabled: true)),
      throwsA(isA<FileSystemException>()),
    );
    expect(await bad.load(), RemoteAccessPrefs.defaults);

    // A rename over an existing directory fails after the temp file is
    // written; the temp file must not be left behind.
    final targetDir = Directory(p.join(temp.path, 'occupied.json'));
    await targetDir.create();
    final occupied = FileRemoteAccessPrefsStore(File(targetDir.path));
    await expectLater(
      occupied.save(const RemoteAccessPrefs(port: 9100)),
      throwsA(isA<FileSystemException>()),
    );
    expect(
      temp.listSync().map((entity) => p.basename(entity.path)).toList(),
      unorderedEquals(<String>['not-a-directory', 'occupied.json']),
    );
  });

  test('remote_access.json is independent from library_view.json', () async {
    final viewFile = File(p.join(temp.path, 'library_view.json'));
    const viewDocument = '{"sortField":"artist","eq":{"enabled":true}}';
    await viewFile.writeAsString(viewDocument);

    await store().save(
      const RemoteAccessPrefs(enabled: true, port: 9010, allowLan: true),
    );
    expect(await viewFile.readAsString(), viewDocument);
    expect(
      await store().load(),
      const RemoteAccessPrefs(enabled: true, port: 9010, allowLan: true),
    );

    await viewFile.writeAsString('{"sortField":"title"}');
    expect(
      await store().load(),
      const RemoteAccessPrefs(enabled: true, port: 9010, allowLan: true),
    );
    expect(
      temp.listSync().map((entity) => p.basename(entity.path)).toSet(),
      <String>{'library_view.json', 'remote_access.json'},
    );
  });
}
