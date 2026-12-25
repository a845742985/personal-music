/// The four mutually exclusive playback modes (`player.playMode`).
///
/// The wire name is identical to the enum [name] and is persisted by the host.
enum PlaybackMode {
  /// Plays the queue in order and stops after the last track.
  sequential,

  /// Plays the queue in order and wraps from the last track back to the first.
  repeatAll,

  /// Replays the current track automatically; manual skips follow list loop.
  repeatOne,

  /// Plays a shuffled arrangement of the queue without reordering the queue.
  shuffle;

  /// The persisted wire name; identical to [name].
  String get wireName => name;

  /// The user-facing mode name shown in the playback-mode menu.
  String get label => switch (this) {
    PlaybackMode.sequential => '顺序播放',
    PlaybackMode.repeatAll => '列表循环',
    PlaybackMode.repeatOne => '单曲循环',
    PlaybackMode.shuffle => '随机播放',
  };

  /// The one-sentence explanation shown with [label] (PRD 5.7).
  String get description => switch (this) {
    PlaybackMode.sequential => '按队列顺序播放，播完最后一首后停止。',
    PlaybackMode.repeatAll => '按队列顺序循环，播完最后一首后回到开头。',
    PlaybackMode.repeatOne => '当前歌曲播完后重播；手动切歌仍按列表循环。',
    PlaybackMode.shuffle => '随机生成播放顺序，一轮播完再重新洗牌；不改变队列顺序。',
  };

  /// Returns the mode whose [wireName] equals [value], or `null` if unknown.
  static PlaybackMode? tryFromWireName(String value) {
    for (final mode in PlaybackMode.values) {
      if (mode.wireName == value) {
        return mode;
      }
    }
    return null;
  }

  /// Returns the mode whose [wireName] equals [value].
  ///
  /// Throws an [ArgumentError] when [value] is not a known wire name.
  static PlaybackMode fromWireName(String value) {
    final mode = tryFromWireName(value);
    if (mode == null) {
      throw ArgumentError.value(
        value,
        'value',
        'Unknown PlaybackMode wire name',
      );
    }
    return mode;
  }
}
