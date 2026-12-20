import 'loom_node.dart' show SourceSpan;

/// A small, sendable intermediate representation of the Dart expressions
/// Flutteryx understands well enough to evaluate in the canvas and to show
/// as structured values in the properties panel.
///
/// Anything outside this subset becomes [ExprUnknown], which keeps the
/// original source so it can be shown as an "expression" field.
sealed class LoomExpr {
  LoomExpr(this.source);

  /// The exact source text of the expression.
  final String source;

  /// Absolute offset in the file, or -1 when synthetic.
  int offset = -1;
  int get end => offset + source.length;

  /// True when the expression can appear in a `const` context.
  bool get isConstable;
}

/// `'text'`, `12`, `1.5`, `true`, `null`.
final class ExprLiteral extends LoomExpr {
  ExprLiteral(super.source, this.value);
  final Object? value;

  @override
  bool get isConstable => true;
}

/// A string with interpolation, e.g. `'Olá $name'`. [display] is the raw
/// content between the quotes, used as-is by the canvas.
final class ExprInterpolation extends LoomExpr {
  ExprInterpolation(super.source, this.display);
  final String display;

  @override
  bool get isConstable => false;
}

/// A dotted reference: `Colors.red`, `MainAxisAlignment.center`, `myVar`,
/// `widget.title`.
final class ExprRef extends LoomExpr {
  ExprRef(super.source, this.segments);
  final List<String> segments;

  String get last => segments.last;
  String get first => segments.first;

  @override
  bool get isConstable {
    // Static members of types (UpperCase.member) are assumed const, except a
    // few known non-const getters.
    if (segments.length < 2) return false;
    if (segments.first == '.') return true;
    if (!_isUpper(segments.first)) return false;
    if (segments.length > 2) {
      // Colors.red.shade100 is not const.
      return false;
    }
    return true;
  }
}

/// A call: `EdgeInsets.all(8)`, `Text('a')`, `Theme.of(context)`,
/// `Colors.red.withOpacity(.5)`.
///
/// [type] and [constructor] are filled for `Type(...)` / `Type.ctor(...)`.
/// [receiver] + [method] are filled for method calls on arbitrary values.
final class ExprCall extends LoomExpr {
  ExprCall(
    super.source, {
    this.type,
    this.constructor,
    this.receiver,
    this.method,
    this.positional = const [],
    this.named = const {},
    this.isConst = false,
    this.argListSpan,
    this.argSpans = const {},
    this.constKeywordSpan,
  });

  final String? type;
  final String? constructor;
  final LoomExpr? receiver;
  final String? method;
  final List<LoomExpr> positional;
  final Map<String, LoomExpr> named;
  final bool isConst;

  /// `( ... )` including parentheses.
  final SourceSpan? argListSpan;

  /// Whole-argument spans keyed by name (`#0`, `#1` for positional).
  final Map<String, SourceSpan> argSpans;
  final SourceSpan? constKeywordSpan;

  /// `EdgeInsets.all` / `Text` / `null` for method calls.
  String? get qualifiedName =>
      type == null ? null : (constructor == null ? type : '$type.$constructor');

  @override
  bool get isConstable {
    if (type == null) return false;
    if (nonConstConstructors.contains(qualifiedName)) return false;
    return positional.every((e) => e.isConstable) && named.values.every((e) => e.isConstable);
  }
}

/// `target.name` where target is not a plain reference, e.g.
/// `Theme.of(context).colorScheme`.
final class ExprProperty extends LoomExpr {
  ExprProperty(super.source, this.target, this.name);
  final LoomExpr target;
  final String name;

  @override
  bool get isConstable => false;
}

/// `target[index]`, e.g. `Colors.blue[100]`.
final class ExprIndex extends LoomExpr {
  ExprIndex(super.source, this.target, this.index);
  final LoomExpr target;
  final LoomExpr index;

  @override
  bool get isConstable => false;
}

/// `[a, b]` (only plain elements).
final class ExprList extends LoomExpr {
  ExprList(super.source, this.elements, {this.isConst = false});
  final List<LoomExpr> elements;
  final bool isConst;

  @override
  bool get isConstable => elements.every((e) => e.isConstable);
}

/// `-x`, `a * b`, ... evaluated numerically when possible.
final class ExprArithmetic extends LoomExpr {
  ExprArithmetic(super.source, this.op, this.left, this.right);
  final String op;
  final LoomExpr? left;
  final LoomExpr right;

  @override
  bool get isConstable => (left?.isConstable ?? true) && right.isConstable;
}

/// `cond ? a : b`, and simple comparisons used as conditions.
final class ExprConditional extends LoomExpr {
  ExprConditional(super.source, this.condition, this.then, this.otherwise);
  final LoomExpr condition;
  final LoomExpr then;
  final LoomExpr otherwise;

  @override
  bool get isConstable => condition.isConstable && then.isConstable && otherwise.isConstable;
}

/// A closure: `() { ... }` / `(context, i) => ...`.
final class ExprFunction extends LoomExpr {
  ExprFunction(
    super.source,
    this.params,
    this.bodySource, {
    required this.isBlock,
    this.isAsync = false,
  });
  final List<String> params;

  /// `async` closure (`() async { ... }`).
  final bool isAsync;

  /// Statements between the braces (block) or the expression (arrow).
  final String bodySource;
  final bool isBlock;

  @override
  bool get isConstable => false;
}

/// Anything else.
final class ExprUnknown extends LoomExpr {
  ExprUnknown(super.source);

  @override
  bool get isConstable => false;
}

bool _isUpper(String s) {
  if (s.isEmpty) return false;
  final c = s.codeUnitAt(0);
  return c >= 65 && c <= 90;
}

/// Constructors / factories that are known NOT to be const (verified
/// against Flutter 3.47 with the analyzer).
const nonConstConstructors = {
  'Container',
  'AppBar',
  'RichText',
  'DropdownButton',
  'BottomNavigationBar',
  'NavigationBar',
  'GestureDetector',
  'ListView',
  'ListView.builder',
  'ListView.separated',
  'GridView',
  'GridView.builder',
  'GridView.count',
  'PageView',
  'PageView.builder',
  'Transform.rotate',
  'Transform.scale',
  'InteractiveViewer',
  'RefreshIndicator',
  'Image.network',
  'Image.asset',
  'Image.file',
  'Image.memory',
  'BorderRadius.circular',
  'Border.all',
  'MaterialPageRoute',
  'TextEditingController',
  'ThemeData',
  'ColorScheme.fromSeed',
  'Theme.of',
  'MediaQuery.of',
  'Navigator.of',
  'ScaffoldMessenger.of',
  'Uri.parse',
  'DateTime.now',
  'Color.fromARGB',
  'Color.fromRGBO',
  'TextStyle.lerp',
};
