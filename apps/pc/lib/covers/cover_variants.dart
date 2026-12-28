/// Chooses which cached cover variant (128/256/512) to show for artwork drawn
/// at [displaySize] logical pixels. The store falls back to the original cover
/// when that variant is unavailable, so callers keep their existing
/// errorBuilder/placeholder handling.
int coverVariantSizeFor(double displaySize) {
  if (displaySize <= 64) return 128;
  if (displaySize <= 192) return 256;
  return 512;
}
