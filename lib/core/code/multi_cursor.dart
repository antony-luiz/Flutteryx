/// One change between two texts: [removed] characters at [start] replaced by
/// [inserted].
typedef TextDelta = ({int start, int removed, String inserted});

/// The single change that turns [a] into [b] (common prefix and suffix),
/// or null when they are equal.
TextDelta? diffText(String a, String b) {
  if (a == b) return null;
  var s = 0;
  final max = a.length < b.length ? a.length : b.length;
  while (s < max && a.codeUnitAt(s) == b.codeUnitAt(s)) {
    s++;
  }
  var ea = a.length;
  var eb = b.length;
  while (ea > s && eb > s && a.codeUnitAt(ea - 1) == b.codeUnitAt(eb - 1)) {
    ea--;
    eb--;
  }
  return (start: s, removed: ea - s, inserted: b.substring(s, eb));
}

/// The result of typing with several cursors.
typedef MultiEdit = ({String text, int primary, List<(int, int)> extras});

/// Repeats at each of [extras] (selections as start/end offsets in [oldText])
/// the change [delta] made at the primary selection [primary]: what was
/// deleted before and after the primary selection is deleted around each
/// extra one too, and the same text is inserted. Null when [delta] did not
/// happen at the primary selection (a paste elsewhere, an undo...).
MultiEdit? replicateEdit(
  String oldText,
  (int, int) primary,
  TextDelta delta,
  List<(int, int)> extras,
) {
  final (ps, pe) = primary;
  final ds = delta.start;
  final de = delta.start + delta.removed;
  // The change must cover the primary selection, reaching at most one line
  // away from it (Backspace, Delete, typing over a selection).
  if (ds > ps || de < pe) return null;
  final before = ps - ds;
  final after = de - pe;
  if (oldText.substring(ds, ps).contains('\n') && before > 1) return null;
  if (oldText.substring(pe, de).contains('\n') && after > 1) return null;
  final edits = <(int, int)>[(ds, de)];
  for (final (s, e) in extras) {
    final a = (s - before).clamp(0, oldText.length);
    final b = (e + after).clamp(0, oldText.length);
    // Overlapping another edit: skipped (the cursors merge).
    if (edits.any((x) => a < x.$2 && x.$1 < b) || edits.any((x) => x.$1 == a && x.$2 == b)) {
      continue;
    }
    edits.add((a, b));
  }
  final sorted = [...edits]..sort((x, y) => x.$1.compareTo(y.$1));
  final out = StringBuffer();
  var at = 0;
  var shift = 0;
  final newPos = <(int, int), int>{};
  for (final (a, b) in sorted) {
    out.write(oldText.substring(at, a));
    out.write(delta.inserted);
    newPos[(a, b)] = a + shift + delta.inserted.length;
    shift += delta.inserted.length - (b - a);
    at = b;
  }
  out.write(oldText.substring(at));
  return (
    text: out.toString(),
    primary: newPos[(ds, de)]!,
    extras: [for (final e in edits.skip(1)) (newPos[e]!, newPos[e]!)],
  );
}

/// The next place [word] appears in [text] after [from] (wrapping around),
/// as start/end offsets, skipping [taken]; null when there is none.
(int, int)? nextOccurrence(String text, String word, int from, List<(int, int)> taken) {
  if (word.isEmpty) return null;
  final hits = <int>[];
  for (var i = text.indexOf(word); i >= 0; i = text.indexOf(word, i + 1)) {
    hits.add(i);
  }
  final ordered = [...hits.where((i) => i >= from), ...hits.where((i) => i < from)];
  for (final i in ordered) {
    final hit = (i, i + word.length);
    if (!taken.contains(hit)) return hit;
  }
  return null;
}

/// The identifier around [offset] in [text], as start/end offsets.
(int, int) wordAt(String text, int offset) {
  bool isWord(int c) =>
      (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95 || c == 36;
  var s = offset.clamp(0, text.length);
  var e = s;
  while (s > 0 && isWord(text.codeUnitAt(s - 1))) {
    s--;
  }
  while (e < text.length && isWord(text.codeUnitAt(e))) {
    e++;
  }
  return (s, e);
}
