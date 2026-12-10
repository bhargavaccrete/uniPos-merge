/// Shelf order for attribute values ("UK 7" before "UK 10", "S" before "XL").
///
/// Stored `sortOrder` is not usable for this: single adds all save 0 and each
/// batch restarts at 0, so the value text itself is the only reliable key.
library;

const List<String> _apparelSizes = [
  'xxs',
  'xs',
  's',
  'm',
  'l',
  'xl',
  'xxl',
  '2xl',
  'xxxl',
  '3xl',
  '4xl',
  '5xl',
];

final RegExp _chunk = RegExp(r'\d+(?:\.\d+)?|\D+');

/// Clothing sizes by size, everything else in natural order: digit runs
/// compare as numbers, text case-insensitively.
int compareVariantValues(String a, String b) {
  final ra = _apparelSizes.indexOf(a.trim().toLowerCase());
  final rb = _apparelSizes.indexOf(b.trim().toLowerCase());
  if (ra >= 0 && rb >= 0) return ra.compareTo(rb);
  if (ra >= 0 || rb >= 0) return ra >= 0 ? -1 : 1;
  return naturalCompare(a, b);
}

int naturalCompare(String a, String b) {
  final ca = _chunk
      .allMatches(a.trim().toLowerCase())
      .map((m) => m[0]!)
      .toList();
  final cb = _chunk
      .allMatches(b.trim().toLowerCase())
      .map((m) => m[0]!)
      .toList();
  for (var i = 0; i < ca.length && i < cb.length; i++) {
    final na = double.tryParse(ca[i]);
    final nb = double.tryParse(cb[i]);
    final c = (na != null && nb != null)
        ? na.compareTo(nb)
        : ca[i].compareTo(cb[i]);
    if (c != 0) return c;
  }
  return ca.length.compareTo(cb.length);
}
