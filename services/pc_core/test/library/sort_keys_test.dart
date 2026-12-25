import 'package:pc_core/src/library/sort_keys.dart';
import 'package:test/test.dart';

void main() {
  test('sort keys apply NFC, width folding, lowercase, pinyin, and digits', () {
    expect(normalizeSortKey('Cafe\u0301'), normalizeSortKey('Café'));
    expect(normalizeSortKey('  ＡＢＣ   Song  '), 'abc song');
    expect(normalizeSortKey('Ｃｈｅｒｒｙ'), 'cherry');
    expect(normalizeSortKey('曲 2'), 'qu 000000000002');
    expect(normalizeSortKey('曲 10'), 'qu 000000000010');
    expect(
      normalizeSortKey('曲 2').compareTo(normalizeSortKey('曲 10')),
      lessThan(0),
    );
    expect(normalizeSortKey(null), '');
    expect(normalizeSortKey(''), '');
    expect(normalizeSortKey('   '), '');
  });

  test(
    'pinyin conversion is phrase-aware for polyphones and preserves text',
    () {
      expect(hanToPinyin('重庆'), 'chongqing');
      expect(hanToPinyin('成都'), 'chengdu');
      expect(hanToPinyin('音乐'), 'yinyue');
      expect(hanToPinyin('银行'), 'yinhang');
      expect(hanToPinyin('北京'), 'beijing');
      expect(hanToPinyin('上海'), 'shanghai');
      expect(normalizeSortKey('音乐 银行'), 'yinyue yinhang');
      expect(hanToPinyin('曲 2'), 'qu 2');
      expect(hanToPinyin('Hello, 世界!'), 'Hello, shijie!');
    },
  );

  test('search text keeps Han characters and folds width/case/whitespace', () {
    expect(normalizeSearchText('  ＡＢＣ\t曲   2  '), 'abc 曲 2');
    expect(normalizeSearchText('北京'), '北京');
    expect(normalizeSearchText(null), '');
    expect(
      buildSearchText(
        title: ' Ｔｉｔｌｅ ',
        artist: 'Artist',
        album: '',
        albumArtist: null,
      ),
      'title artist',
    );
    expect(
      buildSearchText(
        title: '百分百',
        artist: '   ',
        album: '专辑',
        albumArtist: '群星',
      ),
      '百分百 专辑 群星',
    );
  });
}
