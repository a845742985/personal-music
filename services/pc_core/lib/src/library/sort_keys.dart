import 'package:pinyin/pinyin.dart';
import 'package:unorm_dart/unorm_dart.dart' as unorm;

/// Width used when zero-padding natural digit runs in sort keys.
///
/// Runs longer than this width are kept as-is, so they sort lexicographically.
const int naturalDigitWidth = 12;

final RegExp _whitespaceRun = RegExp(r'\s+');
final RegExp _digitRun = RegExp(r'\d+');

/// Builds a stored display sort key for [input].
///
/// Pipeline: NFC -> fullwidth-to-halfwidth -> lowercase -> Han-to-pinyin
/// (pinyin 3.3.0, without tones, phrase-aware for known words and otherwise
/// first reading) -> whitespace collapse/trim -> natural digit run zero
/// padding. Null and empty input both produce an empty key.
String normalizeSortKey(String? input) {
  if (input == null || input.isEmpty) return '';
  var value = unorm.nfc(input);
  value = toHalfwidth(value);
  value = value.toLowerCase();
  value = hanToPinyin(value);
  value = collapseWhitespace(value);
  return _zeroPadDigits(value);
}

/// Builds a search key fragment. This deliberately keeps Han characters and
/// only applies width folding, lowercase, and whitespace collapse.
String normalizeSearchText(String? input) {
  if (input == null || input.isEmpty) return '';
  return collapseWhitespace(toHalfwidth(input).toLowerCase());
}

/// Builds the stored `search_text` from the display fields.
///
/// File names are not included; the title fallback already covers untagged
/// files, and including extensions would make queries like "mp3" match every
/// track.
String buildSearchText({
  required String title,
  String? artist,
  String? album,
  String? albumArtist,
}) {
  final fields = <String?>[title, artist, album, albumArtist];
  return fields
      .map(normalizeSearchText)
      .where((field) => field.isNotEmpty)
      .join(' ');
}

/// Replaces fullwidth ASCII variants and the ideographic space with their
/// halfwidth counterparts. Other characters are passed through unchanged.
String toHalfwidth(String input) {
  final buffer = StringBuffer();
  for (final rune in input.runes) {
    if (rune == 0x3000) {
      buffer.writeCharCode(0x20);
    } else if (rune >= 0xFF01 && rune <= 0xFF5E) {
      buffer.writeCharCode(rune - 0xFEE0);
    } else {
      buffer.writeCharCode(rune);
    }
  }
  return buffer.toString();
}

/// Converts Han runs to toneless, separator-free pinyin using the package
/// dictionaries. Non-Han characters pass through unchanged. If the package
/// cannot convert a rare Han character, only that character is left intact.
String hanToPinyin(String input) {
  if (input.isEmpty) return input;
  try {
    return PinyinHelper.getPinyin(
      input,
      separator: '',
      format: PinyinFormat.WITHOUT_TONE,
    );
  } on PinyinException {
    final buffer = StringBuffer();
    for (final rune in input.runes) {
      final char = String.fromCharCode(rune);
      try {
        buffer.write(
          PinyinHelper.getPinyin(
            char,
            separator: '',
            format: PinyinFormat.WITHOUT_TONE,
          ),
        );
      } on PinyinException {
        buffer.write(char);
      }
    }
    return buffer.toString();
  }
}

/// Trims and replaces every run of whitespace with one ASCII space.
String collapseWhitespace(String input) {
  return input.replaceAll(_whitespaceRun, ' ').trim();
}

String _zeroPadDigits(String input) {
  return input.replaceAllMapped(_digitRun, (match) {
    final run = match.group(0)!;
    if (run.length >= naturalDigitWidth) return run;
    return run.padLeft(naturalDigitWidth, '0');
  });
}
