import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:path/path.dart' as p;

import '../model/loom_node.dart';

/// A navigation from one page to another found in the code (Storyboard),
/// or a page opening a component in a dialog or bottom sheet ([opens]).
class StoryLink {
  const StoryLink({
    required this.from,
    required this.to,
    this.replace = false,
    this.via,
    this.file,
    this.offset,
    this.opens = false,
  });

  /// Page classes (or a component opened as a dialog/sheet).
  final String from;
  final String to;

  /// No way back (`pushReplacement`, `goNamed`, `go`).
  final bool replace;

  /// The component of [from] whose code navigates (null: [from] itself).
  final String? via;

  /// Where the navigation is written (file and offset in it).
  final String? file;
  final int? offset;

  /// [to] is a component [from] opens in a dialog or bottom sheet.
  final bool opens;
}

/// The navigations between [pages] (class names) written in the code of
/// [classes] (by name) in [buffers] (file → source). A component on a page
/// counts for the page ([StoryLink.via]). [popups] are components opened in
/// a dialog or bottom sheet: they get links of their own (the page opens
/// them, they navigate). [uses] is [storyComponents]; without it, the
/// components are the ones in the widget tree.
List<StoryLink> storyLinks({
  required Map<String, WidgetClassInfo> classes,
  required Map<String, String> buffers,
  required Set<String> pages,
  Map<String, List<StoryUse>>? uses,
  Set<String> popups = const {},
}) {
  final routes = _routePaths(classes, buffers, pages);
  // Each class's own navigations (its widget and its State class).
  final own = <String, List<_Nav>>{};
  for (final c in classes.values) {
    final src = buffers[c.file];
    if (src == null) continue;
    final found = <_Nav>[];
    for (final sp in _classSpans(c, classes, src)) {
      for (final n in findNavigations(src.substring(sp.offset, sp.end), routes, pages)) {
        if (!pages.contains(n.target)) continue;
        found.add(_Nav(n.target, n.replace, sp.offset + n.offset));
      }
    }
    if (found.isNotEmpty) own[c.name] = found;
  }

  // Components on screen in each class, and the ones it opens as popups.
  final inline = <String, List<String>>{};
  final opened = <String, List<({String comp, int? offset})>>{};
  if (uses != null) {
    for (final e in uses.entries) {
      inline[e.key] = [
        for (final u in e.value)
          if (!u.popup) u.component,
      ];
      opened[e.key] = [
        for (final u in e.value)
          if (u.popup && popups.contains(u.component)) (comp: u.component, offset: u.offset),
      ];
    }
  } else {
    for (final c in classes.values) {
      if (c.root == null) continue;
      inline[c.name] = [
        for (final n in c.root!.descendants)
          if (n.type != c.name &&
              classes.containsKey(baseTypeOf(n.type)) &&
              !pages.contains(baseTypeOf(n.type)))
            baseTypeOf(n.type),
      ];
    }
  }

  final out = <StoryLink>[];
  final seen = <String>{};
  void add(StoryLink l) {
    if (l.from == l.to) return;
    if (seen.add('${l.from}>${l.to}>${l.replace}>${l.opens}')) out.add(l);
  }

  for (final node in {...pages, ...popups}) {
    final info = classes[node];
    if (info == null) continue;
    void from(String cls, String? via) {
      final ci = classes[cls];
      for (final n in own[cls] ?? const <_Nav>[]) {
        add(
          StoryLink(
            from: node,
            to: n.target,
            replace: n.replace,
            via: via,
            file: ci?.file,
            offset: n.offset,
          ),
        );
      }
      for (final o in opened[cls] ?? const <({String comp, int? offset})>[]) {
        add(
          StoryLink(
            from: node,
            to: o.comp,
            via: via,
            file: ci?.file,
            offset: o.offset,
            opens: true,
          ),
        );
      }
    }

    from(node, null);
    // Components on screen, and the components inside those.
    final visited = <String>{node};
    final queue = [...?inline[node]];
    while (queue.isNotEmpty) {
      final comp = queue.removeAt(0);
      if (!visited.add(comp)) continue;
      from(comp, comp);
      queue.addAll(inline[comp] ?? const []);
    }
  }
  return out;
}

class _Nav {
  const _Nav(this.target, this.replace, this.offset);
  final String target;
  final bool replace;
  final int offset;
}

/// A navigation call found in a piece of code.
typedef FoundNavigation = ({String target, bool replace, int offset});

const _replaceMethods = {
  'goNamed',
  'goNamedAuth',
  'go',
  'pushReplacement',
  'pushReplacementNamed',
  'pushAndRemoveUntil',
  'pushNamedAndRemoveUntil',
  'popAndPushNamed',
  'replace',
  'replaceNamed',
};

final _byRoute = RegExp(
  r'\b(pushNamed|goNamed|pushNamedAuth|goNamedAuth|go|push|pushReplacement|'
  r'pushReplacementNamed|pushNamedAndRemoveUntil|popAndPushNamed|replace|replaceNamed)'
  r'\s*\(\s*(?:context\s*,\s*)?(\w+)\.route(?:Name|Path)\b',
);

final _byString = RegExp(
  r'''\b(pushNamed|goNamed|go|push|pushReplacementNamed|pushNamedAndRemoveUntil|'''
  r'''popAndPushNamed|replace|replaceNamed)\s*\(\s*(?:context\s*,\s*)?(['"])([^'"]+)\2''',
);

final _byRouteCall = RegExp(r'\b(push|pushReplacement|pushAndRemoveUntil)\s*(?:<[^>(]*>)?\s*\(');

final _constructor = RegExp(r'\b([A-Z]\w*)\s*(?:<[^>()]*>)?\s*\(');

final _builder = RegExp(
  r'(?:builder|pageBuilder)\s*:\s*\([^)]*\)\s*(?:=>|\{\s*return)\s*(?:const\s+)?(\w+)\s*[(.]',
);

/// Navigation calls in [code]: `context.pushNamed(X.routeName)`,
/// `Navigator.push(context, MaterialPageRoute(builder: (_) => X()))`,
/// `Navigator.pushNamed(context, '/x')` (with [routes]: path → class) and,
/// with [pages], any route that builds one of them
/// (`Navigator.push(context, fadeRoute(const GameScreen()))`).
List<FoundNavigation> findNavigations(
  String code, [
  Map<String, String> routes = const {},
  Set<String> pages = const {},
]) {
  final out = <FoundNavigation>[];
  for (final m in _byRoute.allMatches(code)) {
    out.add((target: m[2]!, replace: _replaceMethods.contains(m[1]), offset: m.start));
  }
  for (final m in _byString.allMatches(code)) {
    final t = routes[m[3]!.split('?').first];
    if (t != null) out.add((target: t, replace: _replaceMethods.contains(m[1]), offset: m.start));
  }
  for (final m in _byRouteCall.allMatches(code)) {
    // The page built by the route, inside the call's parentheses.
    final args = code.substring(m.end, _closing(code, m.end - 1, 800));
    String? target;
    if (pages.isNotEmpty) {
      for (final c in _constructor.allMatches(args)) {
        if (pages.contains(c[1])) {
          target = c[1];
          break;
        }
      }
    }
    target ??= _builder.firstMatch(args)?[1];
    if (target == null) continue;
    out.add((target: target, replace: _replaceMethods.contains(m[1]), offset: m.start));
  }
  out.sort((a, b) => a.offset.compareTo(b.offset));
  return out;
}

/// Route path → page class: `routes: {'/x': (context) => const X()}`,
/// GoRoute/FFRoute `path: '/x', builder: … => X()` and FlutterFlow's
/// `static String routePath = '/x';`.
Map<String, String> _routePaths(
  Map<String, WidgetClassInfo> classes,
  Map<String, String> buffers,
  Set<String> pages,
) {
  final out = <String, String>{};
  final table = RegExp(r'''(['"])(/[^'"]*)\1\s*:\s*\([^)]*\)\s*=>\s*(?:const\s+)?(\w+)\s*\(''');
  final goRoute = RegExp(
    r'''path\s*:\s*(['"])(/[^'"]*)\1\s*,\s*(?:name\s*:[^,]*,\s*)?builder\s*:\s*\([^)]*\)\s*=>\s*(?:const\s+)?(\w+)\s*\(''',
  );
  for (final e in buffers.entries) {
    if (!e.key.endsWith('.dart')) continue;
    for (final re in [table, goRoute]) {
      for (final m in re.allMatches(e.value)) {
        if (pages.contains(m[3])) out.putIfAbsent(m[2]!, () => m[3]!);
      }
    }
  }
  final routePath = RegExp(
    r'''static\s+(?:const\s+)?String\s+route(?:Path|Name)\s*=\s*['"]([^'"]*)['"]''',
  );
  for (final page in pages) {
    final c = classes[page];
    final src = c == null ? null : buffers[c.file];
    if (c == null || src == null || c.span.end > src.length) continue;
    for (final m in routePath.allMatches(src.substring(c.span.offset, c.span.end))) {
      out.putIfAbsent(m[1]!, () => page);
    }
  }
  return out;
}

/// The page the app opens on: `home:` of the MaterialApp, else the route at
/// `/` (go_router / FlutterFlow's `FFRoute(path: '/', …)`).
String? storyStartPage({
  required Map<String, String> buffers,
  required Set<String> pages,
  String? home,
}) {
  if (home != null && pages.contains(home)) return home;
  final root = RegExp(
    r'''path\s*:\s*(['"])/\1\s*,\s*(?:name\s*:[^,]*,\s*)?builder\s*:\s*\([^)]*\)\s*=>([^;]{0,300})''',
  );
  final initial = RegExp(r'''initialRoute\s*:\s*(['"])(/[^'"]*)\1''');
  final table = RegExp(r'''(['"])(/[^'"]*)\1\s*:\s*\([^)]*\)\s*=>\s*(?:const\s+)?(\w+)\s*\(''');
  for (final src in buffers.values) {
    final m = root.firstMatch(src);
    if (m != null) {
      for (final c in RegExp(r'(\w+)\s*\(').allMatches(m[2]!)) {
        if (pages.contains(c[1])) return c[1];
      }
    }
    final i = initial.firstMatch(src);
    if (i != null) {
      for (final t in table.allMatches(src)) {
        if (t[2] == i[2] && pages.contains(t[3])) return t[3];
      }
    }
  }
  return null;
}

/// The position of the `)` closing the `(` at [open] (or [max] chars later).
int _closing(String code, int open, int max) {
  final end = open + max < code.length ? open + max : code.length;
  var depth = 0;
  for (var i = open; i < end; i++) {
    final ch = code.codeUnitAt(i);
    if (ch == 0x28) depth++;
    if (ch == 0x29 && --depth == 0) return i;
  }
  return end;
}

/// Where the class that starts at [start] ends (its closing brace).
int _classEnd(String src, int start) {
  final open = src.indexOf('{', start);
  if (open < 0) return src.length;
  var depth = 0;
  for (var i = open; i < src.length; i++) {
    final ch = src.codeUnitAt(i);
    if (ch == 0x7B) depth++;
    if (ch == 0x7D && --depth == 0) return i + 1;
  }
  return src.length;
}

/// A point of the storyboard (top-left corner of a page).
typedef StoryPoint = ({double x, double y});

/// The pages' positions on the storyboard, kept in
/// `.flutteryx/storyboard.json` (only the ones the user moved).
class StoryboardLayout {
  const StoryboardLayout([this.positions = const {}]);

  final Map<String, StoryPoint> positions;

  static const file = '.flutteryx/storyboard.json';

  static StoryboardLayout read(String root) {
    try {
      final f = File(p.join(root, file));
      if (!f.existsSync()) return const StoryboardLayout();
      final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      final pos = <String, StoryPoint>{};
      for (final e in (j['pages'] as Map? ?? const {}).entries) {
        final v = e.value;
        if (v is Map && v['x'] is num && v['y'] is num) {
          pos['${e.key}'] = (x: (v['x'] as num).toDouble(), y: (v['y'] as num).toDouble());
        }
      }
      return StoryboardLayout(pos);
    } catch (_) {
      return const StoryboardLayout();
    }
  }

  String toJson() => const JsonEncoder.withIndent('  ').convert({
    'pages': {
      for (final e in positions.entries) e.key: {'x': e.value.x.round(), 'y': e.value.y.round()},
    },
  });

  /// Writes the file (removes it when nothing was moved).
  void write(String root) {
    final f = File(p.join(root, file));
    try {
      if (positions.isEmpty) {
        if (f.existsSync()) f.deleteSync();
        return;
      }
      f.parent.createSync(recursive: true);
      f.writeAsStringSync(toJson());
    } catch (_) {}
  }
}

/// Positions for [pages] not in [saved]: columns by how many steps they are
/// from [start] (left to right), pages nobody opens in a last column. Every
/// cell is [cell] wide/high. With [folders] (page → folder, '' = none) and
/// more than one folder, each folder is a block of its own, side by side
/// (four per row): the start page's folder first, then by name. With
/// [heights] (page → height), a column stacks its pages by their own height
/// plus a gap (`cell.h` is then only the gap); with [widths], a column is as
/// wide as its widest page plus a gap (`cell.w` is then only the gap).
Map<String, StoryPoint> autoStoryLayout({
  required List<String> pages,
  required List<StoryLink> links,
  String? start,
  Map<String, StoryPoint> saved = const {},
  ({double w, double h}) cell = (w: 260, h: 480),
  Map<String, String> folders = const {},
  Map<String, double> heights = const {},
  Map<String, double> widths = const {},
}) {
  double colW(List<String> col) =>
      widths.isEmpty ? cell.w : col.fold(0.0, (m, pg) => math.max(m, widths[pg] ?? 0)) + cell.w;
  double h(String pg) => heights.isEmpty ? cell.h : (heights[pg] ?? 0) + cell.h;
  final next = <String, List<String>>{};
  final incoming = <String>{};
  for (final l in links) {
    (next[l.from] ??= []).add(l.to);
    incoming.add(l.to);
  }
  // Steps from the start; then from every page that nothing opens.
  final depth = <String, int>{};
  void walk(String from, int base) {
    final queue = [from];
    depth.putIfAbsent(from, () => base);
    while (queue.isNotEmpty) {
      final cur = queue.removeAt(0);
      for (final t in next[cur] ?? const <String>[]) {
        if (depth.containsKey(t)) continue;
        depth[t] = depth[cur]! + 1;
        queue.add(t);
      }
    }
  }

  if (start != null && pages.contains(start)) walk(start, 0);
  for (final pg in pages) {
    if (!depth.containsKey(pg) && !incoming.contains(pg) && next.containsKey(pg)) walk(pg, 0);
  }
  for (final pg in pages) {
    if (!depth.containsKey(pg) && next.containsKey(pg)) walk(pg, 0);
  }

  /// Columns of [group]: its steps from the start without gaps, then the
  /// pages without links, up to 4 per column.
  List<List<String>> columnsOf(List<String> group) {
    final steps = {for (final pg in group) ?depth[pg]}.toList()..sort();
    final cols = [for (final _ in steps) <String>[]];
    final loose = <String>[];
    for (final pg in group) {
      final d = depth[pg];
      d == null ? loose.add(pg) : cols[steps.indexOf(d)].add(pg);
    }
    for (var i = 0; i < loose.length; i += 4) {
      cols.add(loose.sublist(i, i + 4 > loose.length ? loose.length : i + 4));
    }
    return cols;
  }

  final out = <String, StoryPoint>{};

  /// Places [cols] from (x0, y0); returns their width and the height of the
  /// tallest column.
  (double, double) place(List<List<String>> cols, double x0, double y0) {
    var tallest = 0.0;
    var x = x0;
    for (final col in cols) {
      var y = y0;
      for (final pg in col) {
        out[pg] = saved[pg] ?? (x: x, y: y);
        y += h(pg);
      }
      if (y - y0 > tallest) tallest = y - y0;
      x += colW(col);
    }
    return (x - x0, tallest);
  }

  final groups = <String, List<String>>{};
  for (final pg in pages) {
    (groups[folders[pg] ?? ''] ??= []).add(pg);
  }
  if (groups.length < 2) {
    place(columnsOf(pages), 0, 0);
    return out;
  }
  final startFolder = start == null ? null : folders[start] ?? '';
  final order = groups.keys.toList()
    ..sort((a, b) {
      if (a == startFolder) return -1;
      if (b == startFolder) return 1;
      return a.compareTo(b);
    });
  // Blocks side by side, 4 per row; a gap for the folder's name on top.
  const gap = 140.0;
  var x = 0.0, y = 0.0, rowH = 0.0;
  for (var i = 0; i < order.length; i++) {
    if (i > 0 && i % 4 == 0) {
      x = 0;
      y += rowH + gap;
      rowH = 0;
    }
    final (wide, tall) = place(columnsOf(groups[order[i]]!), x, y);
    x += wide + gap;
    if (tall > rowH) rowH = tall;
  }
  return out;
}

/// A component in a page's code.
class StoryUse {
  const StoryUse(this.component, {this.popup = false, this.offset});
  final String component;

  /// Where it is written in its class's file.
  final int? offset;

  /// Opened by a dialog or bottom sheet, not drawn on the page itself.
  final bool popup;
}

final _popupCall = RegExp(
  r'\b(?:showDialog|showModalBottomSheet|showAlignedDialog|showCupertinoModalPopup|'
  r'showGeneralDialog|showBottomSheet)\b',
);

/// The [components] each page (and each component) has in its code — on
/// screen, in `wrapWithModel(child: …)`, in a dialog or a bottom sheet — in
/// the order they appear, without repeats.
Map<String, List<StoryUse>> storyComponents({
  required Map<String, WidgetClassInfo> classes,
  required Map<String, String> buffers,
  required Set<String> pages,
  required Set<String> components,
}) {
  if (components.isEmpty) return {for (final pg in pages) pg: const []};
  final names = [...components]..sort((a, b) => b.length.compareTo(a.length));
  final call = RegExp(
    '(?<![\\w.])(${names.map(RegExp.escape).join('|')})\\s*(?:<[^>()]*>)?\\s*\\(',
  );
  List<StoryUse> scan(String cls) {
    final info = classes[cls];
    final src = info == null ? null : buffers[info.file];
    if (info == null || src == null) return const [];
    final out = <StoryUse>[];
    for (final sp in _classSpans(info, classes, src)) {
      final code = src.substring(sp.offset, sp.end);
      for (final m in call.allMatches(code)) {
        final name = m[1]!;
        final popup = _insidePopup(code, m.start);
        if (name == cls || out.any((u) => u.component == name && u.popup == popup)) continue;
        out.add(StoryUse(name, popup: popup, offset: sp.offset + m.start));
      }
    }
    return out;
  }

  return {
    for (final c in {...pages, ...components}) c: scan(c),
  };
}

/// [at] is inside the arguments of a `showDialog(…)`-like call.
bool _insidePopup(String code, int at) {
  final from = at - 600 < 0 ? 0 : at - 600;
  final before = code.substring(from, at);
  final calls = _popupCall.allMatches(before).toList();
  if (calls.isEmpty) return false;
  // Still inside its parentheses?
  var depth = 0;
  for (final ch in before.substring(calls.last.end).codeUnits) {
    if (ch == 0x28) depth++;
    if (ch == 0x29) depth--;
  }
  return depth > 0;
}

/// The code of [c]: its widget class and its State class.
List<SourceSpan> _classSpans(WidgetClassInfo c, Map<String, WidgetClassInfo> classes, String src) {
  final spans = [c.span];
  if (c.stateClassName != null) {
    final st = classes[c.stateClassName];
    if (st != null && st.file == c.file) {
      spans.add(st.span);
    } else {
      final m = RegExp('class\\s+${RegExp.escape(c.stateClassName!)}\\s+extends\\s+State<')
          .firstMatch(src);
      if (m != null) spans.add(SourceSpan(m.start, _classEnd(src, m.start) - m.start));
    }
  }
  return [
    for (final s in spans)
      if (s.end <= src.length) s,
  ];
}

/// Every component of [page], also those inside its components: component →
/// the page's own component it comes inside of (null: straight on the page).
Map<String, String?> storyAllComponents(String page, Map<String, List<StoryUse>> uses) {
  final out = <String, String?>{};
  final queue = <(String, String?)>[
    for (final u in uses[page] ?? const <StoryUse>[]) (u.component, null),
  ];
  while (queue.isNotEmpty) {
    final (cur, via) = queue.removeAt(0);
    if (cur == page || out.containsKey(cur)) continue;
    out[cur] = via;
    for (final u in uses[cur] ?? const <StoryUse>[]) {
      queue.add((u.component, via ?? cur));
    }
  }
  return out;
}

/// The components opened as a dialog or bottom sheet somewhere (not
/// [pages]), and [uses] with every use of them counted as opening them: a
/// component with a card of its own is not also shown inside a page.
({Map<String, List<StoryUse>> uses, List<String> popups}) storyPopups(
  Map<String, List<StoryUse>> uses,
  Set<String> pages,
) {
  final popups = <String>[];
  for (final l in uses.values) {
    for (final u in l) {
      if (u.popup && !pages.contains(u.component) && !popups.contains(u.component)) {
        popups.add(u.component);
      }
    }
  }
  final set = popups.toSet();
  return (
    popups: popups,
    uses: {
      for (final e in uses.entries)
        e.key: [
          for (final u in e.value)
            if (!set.contains(u.component))
              u
            else if (u.popup || !e.value.any((o) => o.component == u.component && o.popup))
              StoryUse(u.component, popup: true, offset: u.offset),
        ],
    },
  );
}
