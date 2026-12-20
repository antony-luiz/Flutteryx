// Mentions in the AI chat: `@HomePage`, `@lib/main.dart` in a message name a
// page, a component or a file of the project; on sending, a short context
// block says which file each one is, and the selected widget's code can go
// along. Pure Dart.

import '../../app/i18n.dart';

/// What can be mentioned.
enum MentionKind { page, component, file, widget }

class MentionItem {
  const MentionItem(this.token, this.path, this.kind);

  /// What goes after `@`: a class name (`HomePage`) or a relative path.
  final String token;

  /// Relative path of the file (posix).
  final String path;
  final MentionKind kind;

  String get kindLabel => switch (kind) {
    MentionKind.page => tr('página'),
    MentionKind.component => tr('componente'),
    MentionKind.file => tr('arquivo'),
    MentionKind.widget => tr('widget selecionado'),
  };
}

/// The widget selected in the editor, sent along when asked.
class WidgetContext {
  const WidgetContext({
    required this.type,
    required this.path,
    required this.startLine,
    required this.endLine,
    required this.code,
    this.owner,
  });

  /// `Container`.
  final String type;

  /// The page or component it is in (`HomePage`).
  final String? owner;

  /// Relative path (posix).
  final String path;
  final int startLine;
  final int endLine;
  final String code;
}

/// Most of the selected widget's code that goes in a message.
const maxWidgetCode = 4000;

/// Everything that can be mentioned: pages and components by name, then
/// files by path (no duplicates, sorted).
List<MentionItem> mentionItems({
  required Map<String, String> pages,
  required Map<String, String> components,
  required Iterable<String> files,
}) {
  final out = <MentionItem>[
    for (final e in (pages.entries.toList()..sort((a, b) => a.key.compareTo(b.key))))
      MentionItem(e.key, e.value, MentionKind.page),
    for (final e in (components.entries.toList()..sort((a, b) => a.key.compareTo(b.key))))
      MentionItem(e.key, e.value, MentionKind.component),
  ];
  final seen = <String>{};
  for (final f in (files.toList()..sort())) {
    if (seen.add(f)) out.add(MentionItem(f, f, MentionKind.file));
  }
  return out;
}

/// The `@word` being typed right before [cursor]: where the `@` is and
/// what follows it; null when the cursor is not in one.
({int start, String query})? mentionAt(String text, int cursor) {
  if (cursor < 0 || cursor > text.length) return null;
  final before = text.substring(0, cursor);
  final m = RegExp(r'(^|\s)@([\w./\\-]*)$').firstMatch(before);
  if (m == null) return null;
  return (start: m.start + m[1]!.length, query: m[2]!);
}

/// [items] that match [query]: names and paths that start with it first,
/// then those that contain it (case does not matter), at most [limit].
List<MentionItem> filterMentions(List<MentionItem> items, String query, {int limit = 12}) {
  final q = query.toLowerCase().replaceAll(r'\', '/');
  bool starts(MentionItem i) =>
      i.token.toLowerCase().startsWith(q) || i.path.split('/').last.toLowerCase().startsWith(q);
  final first = items.where(starts);
  final then = items.where((i) => !starts(i) && i.token.toLowerCase().contains(q));
  return [...first, ...then].take(limit).toList();
}

/// [matches] with the [selected] widget on top, when [query] is empty or is
/// part of its type.
List<MentionItem> withSelectedWidget(
  List<MentionItem> matches,
  String query,
  MentionItem? selected,
) => selected != null && selected.token.toLowerCase().contains(query.toLowerCase())
    ? [selected, ...matches]
    : matches;

/// [text] with the `@query` at [start] replaced by `@token ` and where the
/// cursor goes after it.
({String text, int cursor}) insertMention(String text, int start, int cursor, String token) {
  final out = '${text.substring(0, start)}@$token ${text.substring(cursor)}';
  return (text: out, cursor: start + token.length + 2);
}

/// The mentions [prompt] uses, in the order they appear.
List<MentionItem> mentionsIn(String prompt, List<MentionItem> items) {
  final byToken = {for (final i in items) i.token: i};
  final out = <MentionItem>[];
  for (final m in RegExp(r'(?:^|\s)@([\w./\\-]+)').allMatches(prompt)) {
    var t = m[1]!.replaceAll(r'\', '/');
    // A sentence may end right after it.
    while (t.isNotEmpty && !byToken.containsKey(t) && '.,;:'.contains(t[t.length - 1])) {
      t = t.substring(0, t.length - 1);
    }
    final hit = byToken[t];
    if (hit != null && !out.contains(hit)) out.add(hit);
  }
  return out;
}

/// [prompt] plus a context block: the file of each mention and, when given,
/// the selected widget (where it is and its code, cut at [maxWidgetCode]).
String withMentionContext(String prompt, List<MentionItem> items, {WidgetContext? widget}) {
  final used = mentionsIn(prompt, items);
  if (used.isEmpty && widget == null) return prompt;
  final b = StringBuffer(prompt)..write('\n\n---\n');
  if (used.isNotEmpty) {
    b.writeln(tr('Citados nesta mensagem:'));
    for (final m in used) {
      b.writeln('- @${m.token} → `${m.path}` (${m.kindLabel})');
    }
  }
  if (widget != null) {
    if (used.isNotEmpty) b.writeln();
    final where = widget.owner == null ? '' : ' (${widget.owner})';
    b.writeln(
      trf('Widget selecionado no editor: {0}{1} em `{2}`, linhas {3}–{4}:', [
        widget.type,
        where,
        widget.path,
        widget.startLine,
        widget.endLine,
      ]),
    );
    final cut = widget.code.length > maxWidgetCode;
    final code = cut ? widget.code.substring(0, maxWidgetCode) : widget.code;
    b
      ..writeln('```dart')
      ..writeln(code.trimRight())
      ..writeln(cut ? '// … ${tr('(cortado; o resto está no arquivo)')}' : '')
      ..write('```');
  }
  return b.toString().trimRight();
}
