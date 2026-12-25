/// Inclusive byte range within a resource.
class ByteRange {
  const ByteRange({required this.start, required this.end});

  /// First byte offset, inclusive.
  final int start;

  /// Last byte offset, inclusive.
  final int end;

  int get length => end - start + 1;
}

/// Parses a single `Range: bytes=...` header for a resource of [size] bytes.
///
/// Supports closed (`bytes=0-9`), open-ended (`bytes=10-`), and suffix
/// (`bytes=-8`) ranges. Returns null when the header is invalid, uses a unit
/// other than bytes, requests multiple ranges, or is not satisfiable for
/// [size]. A range end beyond the resource size is clamped to the last byte.
ByteRange? parseByteRange(String header, int size) {
  if (size < 0) return null;

  final value = header.trim();
  final equalsIndex = value.indexOf('=');
  if (equalsIndex <= 0) return null;
  if (value.substring(0, equalsIndex).toLowerCase() != 'bytes') return null;

  final spec = value.substring(equalsIndex + 1);
  if (spec.isEmpty || spec.contains(',')) return null;

  final dashIndex = spec.indexOf('-');
  if (dashIndex < 0 || spec.indexOf('-', dashIndex + 1) != -1) return null;

  final startText = spec.substring(0, dashIndex);
  final endText = spec.substring(dashIndex + 1);

  if (startText.isEmpty) {
    // Suffix range: bytes=-N requests the final N bytes.
    if (endText.isEmpty || !_isAsciiDigits(endText)) return null;
    final suffixLength = int.tryParse(endText);
    if (suffixLength == null || suffixLength <= 0 || size == 0) return null;
    final start = suffixLength >= size ? 0 : size - suffixLength;
    return ByteRange(start: start, end: size - 1);
  }

  if (!_isAsciiDigits(startText)) return null;
  final start = int.tryParse(startText);
  if (start == null || start >= size) return null;

  if (endText.isEmpty) {
    return ByteRange(start: start, end: size - 1);
  }

  if (!_isAsciiDigits(endText)) return null;
  final requestedEnd = int.tryParse(endText);
  if (requestedEnd == null || requestedEnd < start) return null;
  final end = requestedEnd >= size ? size - 1 : requestedEnd;
  return ByteRange(start: start, end: end);
}

bool _isAsciiDigits(String text) {
  if (text.isEmpty) return false;
  for (final unit in text.codeUnits) {
    if (unit < 0x30 || unit > 0x39) return false;
  }
  return true;
}
