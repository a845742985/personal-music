import 'package:pm_domain/pm_domain.dart';
import 'package:test/test.dart';

void main() {
  group('PlaybackMode', () {
    test('declares exactly four modes in wire order', () {
      expect(PlaybackMode.values, <PlaybackMode>[
        PlaybackMode.sequential,
        PlaybackMode.repeatAll,
        PlaybackMode.repeatOne,
        PlaybackMode.shuffle,
      ]);
    });

    test('wireName equals the enum name', () {
      expect(PlaybackMode.sequential.wireName, 'sequential');
      expect(PlaybackMode.repeatAll.wireName, 'repeatAll');
      expect(PlaybackMode.repeatOne.wireName, 'repeatOne');
      expect(PlaybackMode.shuffle.wireName, 'shuffle');
      for (final mode in PlaybackMode.values) {
        expect(mode.wireName, mode.name);
      }
    });

    test('labels match the PRD menu names', () {
      expect(PlaybackMode.sequential.label, '顺序播放');
      expect(PlaybackMode.repeatAll.label, '列表循环');
      expect(PlaybackMode.repeatOne.label, '单曲循环');
      expect(PlaybackMode.shuffle.label, '随机播放');
    });

    test('descriptions match PRD 5.7 text exactly', () {
      expect(PlaybackMode.sequential.description, '按队列顺序播放，播完最后一首后停止。');
      expect(PlaybackMode.repeatAll.description, '按队列顺序循环，播完最后一首后回到开头。');
      expect(PlaybackMode.repeatOne.description, '当前歌曲播完后重播；手动切歌仍按列表循环。');
      expect(PlaybackMode.shuffle.description, '随机生成播放顺序，一轮播完再重新洗牌；不改变队列顺序。');
    });

    test('tryFromWireName accepts every exact wire name', () {
      for (final mode in PlaybackMode.values) {
        expect(PlaybackMode.tryFromWireName(mode.wireName), mode);
        expect(PlaybackMode.tryFromWireName(mode.name), mode);
      }
    });

    test('tryFromWireName rejects unknown, empty and wrongly cased names', () {
      for (final value in <String>[
        '',
        'Sequential',
        'SEQUENTIAL',
        'repeat-all',
        'repeat_all',
        'repeat',
        'shuffle ',
        ' shuffle',
        '顺序播放',
        'unknown',
        '0',
      ]) {
        expect(PlaybackMode.tryFromWireName(value), isNull, reason: value);
      }
    });

    test('fromWireName returns the mode for valid names', () {
      expect(PlaybackMode.fromWireName('sequential'), PlaybackMode.sequential);
      expect(PlaybackMode.fromWireName('repeatAll'), PlaybackMode.repeatAll);
      expect(PlaybackMode.fromWireName('repeatOne'), PlaybackMode.repeatOne);
      expect(PlaybackMode.fromWireName('shuffle'), PlaybackMode.shuffle);
    });

    test('fromWireName throws ArgumentError for invalid names', () {
      expect(() => PlaybackMode.fromWireName(''), throwsArgumentError);
      expect(() => PlaybackMode.fromWireName('bogus'), throwsArgumentError);
      expect(() => PlaybackMode.fromWireName('Shuffle'), throwsArgumentError);
      expect(
        () => PlaybackMode.fromWireName('random'),
        throwsA(isA<ArgumentError>()),
      );
    });
  });
}
