import 'loom_expr.dart';

/// A contiguous range in a source file.
class SourceSpan {
  const SourceSpan(this.offset, this.length);
  final int offset;
  final int length;
  int get end => offset + length;

  bool contains(int pos) => pos >= offset && pos < end;
  bool covers(SourceSpan other) => other.offset >= offset && other.end <= end;

  String of(String source) => source.substring(offset, end);

  @override
  bool operator ==(Object other) =>
      other is SourceSpan && other.offset == offset && other.length == length;

  @override
  int get hashCode => Object.hash(offset, length);

  @override
  String toString() => '[$offset+$length]';
}

enum LoomNodeKind { widget, customWidget, helperCall, conditional, loop, opaque }

/// A non-widget argument of a widget constructor.
class LoomProp {
  const LoomProp({
    required this.name,
    required this.argSpan,
    required this.valueSpan,
    required this.value,
  });

  /// Argument name, or `#0`, `#1`... for positional arguments.
  final String name;

  /// Whole argument including `name:` label.
  final SourceSpan argSpan;

  /// Only the value expression.
  final SourceSpan valueSpan;
  final LoomExpr value;

  bool get isPositional => name.startsWith('#');
  String get source => value.source;
}

/// A widget-holding argument (`child`, `children`, `body`, ...).
class LoomSlot {
  const LoomSlot({
    required this.name,
    required this.multi,
    required this.children,
    this.argSpan,
    this.valueSpan,
    this.listSpan,
    this.isConstList = false,
    this.builderParams,
    this.listOps = const [],
    this.prelude = '',
    this.namedParams = const [],
  });

  final String name;
  final bool multi;
  final List<LoomNode> children;

  /// The whole named argument (`child: X`), null for synthetic slots such as
  /// conditional branches and helper bodies.
  final SourceSpan? argSpan;

  /// The value expression of the argument.
  final SourceSpan? valueSpan;

  /// For multi slots: the span of the list literal `[ ... ]`.
  final SourceSpan? listSpan;
  final bool isConstList;

  /// For builder slots (`itemBuilder: (context, index) => X`): the closure
  /// parameter names. The child is the returned widget (a template).
  final List<String>? builderParams;

  /// For builder slots with a block body: the statements before its last
  /// `return` (`final t = _c.value;`), so the canvas can compute the local
  /// variables they set.
  final String prelude;

  /// For a helper method's slot: its named parameters (the positional
  /// ones are in [builderParams]), so the canvas can pass the call's
  /// arguments (`_card(world, tier: 2)`).
  final List<String> namedParams;

  /// FlutterFlow list extensions applied to the list literal, in order:
  /// `[...].divide(SizedBox(height: 8)).addToStart(X)`.
  final List<ListOp> listOps;

  /// Synthetic slots can't receive inserts from the palette.
  bool get isEditable => argSpan != null || listSpan != null;
}

/// `divide` / `addToStart` / `addToEnd` / `around` with its widget
/// argument (rendered in the preview, not selectable).
class ListOp {
  const ListOp(this.method, this.widget);
  final String method;
  final LoomNode widget;
}

/// `.animateOnPageLoad(animationsMap['key']!)` on a widget.
class NodeAnimation {
  const NodeAnimation(this.trigger, this.key);

  /// `animateOnPageLoad` / `animateOnActionTrigger` / `animate`.
  final String trigger;

  /// Key in the State's `animationsMap`, null when not a map lookup.
  final String? key;
}

/// One node of the visual tree.
class LoomNode {
  LoomNode({
    required this.id,
    required this.kind,
    required this.type,
    required this.span,
    required this.file,
    this.props = const {},
    this.slots = const [],
    this.isConst = false,
    this.constKeywordSpan,
    this.argListSpan,
    this.label,
    this.source = '',
    this.isCollectionElement = false,
    this.animations = const [],
    this.conditionSpan,
  });

  /// Conditional nodes (`if` element, `?:`): span of the condition.
  final SourceSpan? conditionSpan;

  /// FlutterFlow animations on this widget (`.animateOnPageLoad(...)`).
  final List<NodeAnimation> animations;

  /// Stable structural id: `<Class>` + `/slot[index]` segments. Survives
  /// property edits and reparse; edit operations return the new id of the
  /// node they create or move.
  final String id;
  final LoomNodeKind kind;

  /// Widget type (`Container`, `ListView.builder`, `MyCard`) or helper name
  /// (`_buildHeader`) or `if` / `for` / `?:` / `</>`.
  final String type;

  /// Span of the whole expression in [file].
  final SourceSpan span;

  /// Absolute path of the file this node lives in.
  final String file;

  final Map<String, LoomProp> props;
  final List<LoomSlot> slots;

  /// Explicit `const` keyword on the creation expression.
  final bool isConst;
  final SourceSpan? constKeywordSpan;

  /// Span of the argument list `( ... )` including parentheses.
  final SourceSpan? argListSpan;

  /// Human label for conditional / loop nodes (`Se loading`).
  final String? label;
  final String source;

  /// `if (...) X`, `for (...) X` or `...spread` inside a list literal: not
  /// an expression, so it can't be wrapped or moved into a single slot.
  final bool isCollectionElement;

  /// Set after construction by the tree builder.
  LoomNode? parent;
  String? parentSlot;

  /// Copy with another span/source (used when the widget is the target of
  /// a method chain like `.animateOnPageLoad(...)`).
  LoomNode withSpan(SourceSpan newSpan, String newSource, {NodeAnimation? animation}) => LoomNode(
    id: id,
    kind: kind,
    type: type,
    span: newSpan,
    file: file,
    props: props,
    slots: slots,
    isConst: isConst,
    constKeywordSpan: constKeywordSpan,
    argListSpan: argListSpan,
    label: label,
    source: newSource,
    isCollectionElement: isCollectionElement,
    animations: animation == null ? animations : [...animations, animation],
    conditionSpan: conditionSpan,
  );

  LoomSlot? slot(String name) {
    for (final s in slots) {
      if (s.name == name) return s;
    }
    return null;
  }

  /// Base type without named constructor: `ListView.builder` -> `ListView`.
  String get baseType => baseTypeOf(type);

  Iterable<LoomNode> get children sync* {
    for (final s in slots) {
      yield* s.children;
    }
  }

  /// Depth-first traversal including this node.
  Iterable<LoomNode> get descendants sync* {
    yield this;
    for (final c in children) {
      yield* c.descendants;
    }
  }

  LoomNode? find(String nodeId) {
    if (id == nodeId) return this;
    if (!nodeId.startsWith(id)) return null;
    for (final c in children) {
      final f = c.find(nodeId);
      if (f != null) return f;
    }
    return null;
  }

  /// Index inside the parent's slot.
  int get indexInParent {
    final p = parent;
    if (p == null) return 0;
    return p.slot(parentSlot!)!.children.indexOf(this);
  }

  bool get hasActions => const [
    'onPressed',
    'onTap',
    'onDoubleTap',
    'onLongPress',
    'onChanged',
  ].any((k) => props[k]?.value is ExprFunction);

  @override
  String toString() => '$kind $type $id';
}

/// A widget class declared in the project.
class WidgetClassInfo {
  WidgetClassInfo({
    required this.name,
    required this.file,
    required this.isStateful,
    required this.span,
    this.root,
    this.buildBodySpan,
    this.stateClassName,
    this.fields = const [],
    this.params = const [],
    this.constants = const {},
    this.stateValues = const {},
    this.buildPrelude = '',
  });

  final String name;
  final String file;
  final bool isStateful;
  final SourceSpan span;

  /// Root of the build method's returned expression.
  final LoomNode? root;
  final SourceSpan? buildBodySpan;
  final String? stateClassName;
  final List<String> fields;

  /// Constructor parameters (named or positional) with defaults.
  final List<WidgetParam> params;

  /// `static const` / `static final` fields of the widget and its State
  /// (name → initializer source), e.g. `width` → `330.0`.
  final Map<String, String> constants;

  /// Starting values of the State's fields (initializers and plain
  /// assignments at the top of `initState`), name → code, so the canvas
  /// shows `Nível 1` instead of `Nível …`.
  final Map<String, String> stateValues;

  /// The statements of `build` before its last `return`
  /// (`final enabled = widget.onTap != null;`, `if (x) content = …;`), so
  /// the canvas can compute the local variables they set.
  final String buildPrelude;

  bool get isPage => root != null && root!.descendants.any((n) => n.type == 'Scaffold');

  /// Name shown in lists: FlutterFlow style, without the `Widget` suffix
  /// (`Homev2Widget` in `homev2_widget.dart` → `homev2`).
  String get displayName => widgetDisplayName(name, file);
}

/// Class of a constructor call: `ListView.builder` -> `ListView`, and an
/// import prefix is skipped: `custom_widgets.MyMap` -> `MyMap`.
String baseTypeOf(String type) {
  final parts = type.split('.');
  if (parts.length > 1 && parts.first.startsWith(RegExp('[a-z_]'))) return parts[1];
  return parts.first;
}

String widgetDisplayName(String className, [String? file]) {
  if (!className.endsWith('Widget') || className.length <= 6) return className;
  final base = className.substring(0, className.length - 6);
  final ff = file != null && file.endsWith('_widget.dart');
  return ff ? base[0].toLowerCase() + base.substring(1) : base;
}

class WidgetParam {
  const WidgetParam(
    this.name, {
    this.isNamed = true,
    this.defaultSource,
    this.isRequired = false,
    this.type,
  });
  final String name;
  final bool isNamed;
  final String? defaultSource;

  /// `required` named, or positional without `[]`.
  final bool isRequired;

  /// Declared type (`String`, `int?`…), from the parameter or its field.
  final String? type;
}

/// Parse result for one file.
class ParsedFile {
  ParsedFile({
    required this.path,
    required this.source,
    required this.classes,
    required this.syntaxErrors,
    required this.imports,
    this.declarations = const {},
  });

  final String path;

  /// Code of each top-level declaration (classes, enums, top-level
  /// variables and functions) by name, so the canvas can compute the
  /// project's own data (`progress.world.name`).
  final Map<String, String> declarations;
  final String source;
  final List<WidgetClassInfo> classes;
  final List<SyntaxProblem> syntaxErrors;
  final List<String> imports;

  bool get hasErrors => syntaxErrors.isNotEmpty;

  WidgetClassInfo? classNamed(String name) {
    for (final c in classes) {
      if (c.name == name) return c;
    }
    return null;
  }

  LoomNode? findNode(String id) {
    final cls = id.split('/').first;
    return classNamed(cls)?.root?.find(id);
  }
}

class SyntaxProblem {
  const SyntaxProblem(this.message, this.offset, this.line, this.column);
  final String message;
  final int offset;
  final int line;
  final int column;
}
