import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:personal_music_pc/update/file_update_prefs_store.dart';

void main() {
  late Directory temp;
  late File file;

  FileUpdatePrefsStore store() => FileUpdatePrefsStore(file);

  setUp(() async {
    final base = Directory(
      p.join(Directory.current.path, 'build', 'pm-test-tmp'),
    );
    await base.create(recursive: true);
    temp = await base.createTemp('pm-update-prefs-');
    file = File(p.join(temp.path, FileUpdatePrefsStore.fileName));
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test('missing state loads as null', () async {
    expect(await store().load(), isNull);
  });

  test('save then load round-trips the JSON document', () async {
    const document = '{"schema":1,"disclosureSeen":true,"ver":"1.2.3"}';
    await store().save(document);
    expect(await store().load(), document);
    expect(await file.readAsString(), document);
  });

  test('corrupt, empty or non-object state loads as null', () async {
    await file.writeAsString('{broken');
    expect(await store().load(), isNull);
    await file.writeAsString('');
    expect(await store().load(), isNull);
    await file.writeAsString('   ');
    expect(await store().load(), isNull);
    await file.writeAsString('[1,2,3]');
    expect(await store().load(), isNull);
    await file.writeAsString('{"schema":1}');
    expect(await store().load(), '{"schema":1}');
  });

  test(
    'overwrites an existing document and leaves no temp file behind',
    () async {
      await store().save('{"schema":1,"value":1}');
      await store().save('{"schema":1,"value":2}');
      final loaded = await store().load();
      expect(loaded, isNotNull);
      expect(jsonDecode(loaded!), <String, dynamic>{'schema': 1, 'value': 2});
      final names = temp
          .listSync()
          .map((entity) => p.basename(entity.path))
          .toList();
      expect(names, <String>[FileUpdatePrefsStore.fileName]);
    },
  );

  test(
    'save errors propagate (the core ignores them) and load degrades',
    () async {
      final blocker = File(p.join(temp.path, 'not-a-directory'));
      await blocker.writeAsString('x');
      final bad = FileUpdatePrefsStore(
        File(p.join(blocker.path, FileUpdatePrefsStore.fileName)),
      );
      await expectLater(bad.save('{}'), throwsA(isA<FileSystemException>()));
      expect(await bad.load(), isNull);
    },
  );
}
