import '../model/loom_node.dart';
import 'data_binding.dart' show tableOfFuture;
import 'actions_codec.dart' show isGestureWrapper;

/// Wrappers the tree hides, like FlutterFlow: their settings are edited on
/// the widget they wrap (padding, opacity, expansion, visibility, clicks,
/// elevation, alignment, blur corners, component models, and the page's own
/// SafeArea / hide-keyboard / shortcuts).
enum WrapperKind {
  /// InkWell/GestureDetector that only adds actions (shown on the child).
  gesture,

  /// GestureDetector around the Scaffold that hides the keyboard on tap.
  unfocus,

  /// `PopScope(canPop: false)` around the Scaffold: the Android back button
  /// does not leave the page (FlutterFlow's "Disable Android Back Button").
  backButton,

  /// `AuthRequired(child: Scaffold(…))` (Flutteryx apps with login): only a
  /// signed-in user sees the page ("Exige login").
  authRequired,
  padding,
  opacity,

  /// `Material(color: Colors.transparent, elevation: …)`: the shadow
  /// FlutterFlow gives a Container ("Elevation").
  elevation,

  /// `Align(alignment: …)`: where the widget sits in its parent's space
  /// (FlutterFlow's "Alignment" of a widget).
  align,

  /// `ClipRRect(borderRadius: …)` around a BackdropFilter: the rounded
  /// corners of FlutterFlow's "Blur".
  blurClip,

  /// FlutterFlow's `wrapWithModel(model: …, updateCallback: …, child: X())`
  /// that ties a component's model to the page (no visual).
  componentModel,

  /// A `Form` around one text field (its "Dentro de um formulário"
  /// switch): validated by the "Validar formulário" action.
  fieldForm,

  /// Expanded / Flexible inside a Row/Column.
  flex,
  safeArea,

  /// `if (cond) X` in a list, or `Visibility(visible: cond, child: X)`.
  condition,

  /// Shortcuts / Actions / Focus / CallbackShortcuts at the top of a page
  /// (keyboard shortcuts of the page).
  pageShortcuts,

  /// `SingleChildScrollView` around a Row/Column: FlutterFlow's
  /// "Scrollable" (horizontal for a Row).
  scroll,

  /// `FutureBuilder` that reads a database table for the ListView or table
  /// inside (set in "Dados da lista" / "Dados da tabela"), or the
  /// `StreamBuilder` of a realtime query.
  dataQuery,

  /// `NotificationListener<ScrollNotification>` of a query that loads more
  /// rows near the end of the list ("Carregar mais ao rolar").
  loadMore,

  /// `ClipOval` around an image: its "Circular" switch.
  circle,

  /// `Tooltip(message: …)`: the widget's "Dica".
  tooltip,

  /// `MouseRegion(cursor: …)`: the widget's "Cursor".
  cursor,

  /// `ClipRRect(borderRadius: …)` around an image: its rounded corners.
  imageRadius,

  /// `FittedBox` around a text: "Encolher para caber".
  textFit,

  /// `AspectRatio(aspectRatio: …)`: the widget's "Proporção".
  aspect,

  /// `Positioned(top/left/right/bottom)` of a widget in a Stack.
  positioned,

  /// `Transform.rotate(angle: …)`: the widget's "Girar".
  rotate,

  /// `Transform.scale(scale: …)`: the widget's "Ampliar / reduzir".
  scale,

  /// `InteractiveViewer(minScale, maxScale)`: "Zoom com os dedos".
  zoom,
}

const _paddingArgs = {'padding'};
const _opacityArgs = {'opacity', 'alwaysIncludeSemantics'};
const _flexArgs = {'flex', 'fit'};
const _safeAreaArgs = {'top', 'bottom', 'left', 'right', 'minimum', 'maintainBottomViewPadding'};
const _visibilityArgs = {'visible'};
const _alignArgs = {'alignment'};
const _elevationArgs = {'color', 'elevation', 'shape', 'shadowColor', 'borderRadius'};
const _shortcutArgs = {
  'Shortcuts': {'shortcuts'},
  'CallbackShortcuts': {'bindings'},
  'Actions': {'actions'},
  'Focus': {'autofocus', 'focusNode', 'canRequestFocus'},
};

bool _singleChild(LoomNode n) =>
    n.kind == LoomNodeKind.widget &&
    n.children.length == 1 &&
    n.children.single.parentSlot == 'child';

bool _only(LoomNode n, Set<String> args) => n.props.keys.every(args.contains);

/// [n] holds a widget whose type starts with [type], directly or through
/// other hidden wrappers (an image in a ClipRRect in an AspectRatio…).
bool _wrapsType(LoomNode n, String type) {
  var c = n.children.single;
  for (var i = 0; i < 8; i++) {
    if (c.type.startsWith(type)) return true;
    if (!_singleChild(c) || hiddenWrapperKind(c) == null) return false;
    c = c.children.single;
  }
  return false;
}

/// A `FutureBuilder` written by "Dados da lista/tabela": reads a database
/// table and builds one ListView or table (or another such query).
bool isDataQuery(LoomNode n) {
  if (n.kind != LoomNodeKind.widget) return false;
  final stream = n.type.startsWith('StreamBuilder');
  if (!stream && !n.type.startsWith('FutureBuilder')) return false;
  if (!_only(n, stream ? const {'stream', 'builder'} : const {'future', 'builder'})) return false;
  final future = n.props[stream ? 'stream' : 'future']?.value.source;
  // A database table, or an API call (FlutterFlow's API backend query).
  final api = future != null && RegExp(r'^\s*\w+Call\s*\.\s*call\s*\(').hasMatch(future);
  if (future == null || (tableOfFuture(future) == null && !api)) return false;
  final kids = n.children.toList();
  if (kids.length != 1 || kids.single.parentSlot != 'builder') return false;
  // The page's own query ("Ao carregar a página › Consulta"): around the
  // whole page, whatever it holds.
  if (n.parent == null) return true;
  final t = kids.single.type;
  if (t == 'AppDataTable' || t == 'ListView.builder' || isDataQuery(kids.single)) return true;
  if (isLoadMore(kids.single)) return true;
  // A widget's own query (FlutterFlow "Backend Query" on a Container…):
  // its rows are named in the builder.
  return _rowsDecl.hasMatch(n.source);
}

final _rowsDecl = RegExp(r'(?:final|List<[\w<>, ]+>)\s+\w+\s*=\s*snapshot\.data!\s*;');

/// The `FutureBuilder` of [n]'s own database query (set in "Consulta ao
/// banco"), or null. The query of a list/table bound to a table ("Dados da
/// lista/tabela", rows in `rows`) is not one.
LoomNode? widgetQueryWrapper(LoomNode n) {
  // Through the "load more" listener of the query.
  final up = n.parent;
  if (up != null && isLoadMore(up)) return widgetQueryWrapper(up);
  final w = n.parent;
  if (w == null || n.parentSlot != 'builder' || !isDataQuery(w) || w.parent == null) return null;
  final listBinding =
      (n.type == 'ListView.builder' || n.type == 'AppDataTable') &&
      RegExp(r'\bfinal\s+rows\s*=\s*snapshot\.data!').hasMatch(w.source);
  return listBinding ? null : w;
}

/// A text field right inside [n] (through other hidden wrappers, like
/// FlutterFlow's Padding).
bool _isFieldInside(LoomNode n) {
  var x = n.children.single;
  while (true) {
    if (x.type == 'TextFormField' || x.type == 'TextField') return true;
    if (x.type == 'Form' || !_singleChild(x) || hiddenWrapperKind(x) == null) return false;
    x = x.children.single;
  }
}

/// The "load more" listener a query puts around what it shows: it grows
/// the query's limit field near the end of the scrolling.
bool isLoadMore(LoomNode n) =>
    n.kind == LoomNodeKind.widget &&
    n.baseType == 'NotificationListener' &&
    _singleChild(n) &&
    _only(n, const {'onNotification'}) &&
    RegExp(r'\b\w+Limit\s*\+=\s*\d+').hasMatch(n.props['onNotification']?.source ?? '');

/// What kind of hidden wrapper [n] is, or null when the tree shows it.
WrapperKind? hiddenWrapperKind(LoomNode n) {
  if (isDataQuery(n)) return WrapperKind.dataQuery;
  if (isLoadMore(n)) return WrapperKind.loadMore;
  if (n.type == 'if' && n.kind == LoomNodeKind.conditional) {
    final then = n.slot('then');
    final otherwise = n.slot('else');
    return then != null && then.children.length == 1 && (otherwise?.children.isEmpty ?? true)
        ? WrapperKind.condition
        : null;
  }
  // The project's own widget (lib/auth/supabase_auth.dart), so not `widget`.
  if (n.type == 'AuthRequired' &&
      n.children.length == 1 &&
      n.children.single.parentSlot == 'child' &&
      n.props.isEmpty &&
      _wrapsType(n, 'Scaffold')) {
    return WrapperKind.authRequired;
  }
  if (!_singleChild(n)) return null;
  switch (n.type) {
    case 'Form' when _only(n, const {'key', 'autovalidateMode'}) && _isFieldInside(n):
      return WrapperKind.fieldForm;
    case 'Padding' when _only(n, _paddingArgs):
      return WrapperKind.padding;
    case 'Opacity' when _only(n, _opacityArgs):
      return WrapperKind.opacity;
    case 'Expanded' || 'Flexible' when _only(n, _flexArgs):
      return WrapperKind.flex;
    case 'PopScope'
        when _only(n, const {'canPop'}) &&
            n.props['canPop']?.source == 'false' &&
            _wrapsType(n, 'Scaffold'):
      return WrapperKind.backButton;
    case 'SafeArea' when _only(n, _safeAreaArgs):
      return WrapperKind.safeArea;
    case 'Visibility' when _only(n, _visibilityArgs):
      return WrapperKind.condition;
    case 'wrapWithModel' when _only(n, const {'model', 'updateCallback', 'updateOnChange'}):
      return WrapperKind.componentModel;
    case 'SingleChildScrollView'
        when _only(n, const {'scrollDirection', 'primary'}) &&
            const {'Row', 'Column'}.contains(n.children.single.baseType):
      return WrapperKind.scroll;
    case 'Align' when _only(n, _alignArgs):
      return WrapperKind.align;
    case 'ClipOval' when n.props.isEmpty && _wrapsType(n, 'Image.'):
      return WrapperKind.circle;
    case 'ClipRRect' when _only(n, const {'borderRadius'}) && _wrapsType(n, 'Image.'):
      return WrapperKind.imageRadius;
    case 'Tooltip' when _only(n, const {'message'}) && n.props.containsKey('message'):
      return WrapperKind.tooltip;
    case 'MouseRegion' when _only(n, const {'cursor'}) && n.props.containsKey('cursor'):
      return WrapperKind.cursor;
    case 'FittedBox' when n.props.isEmpty && _wrapsType(n, 'Text'):
      return WrapperKind.textFit;
    case 'AspectRatio' when _only(n, const {'aspectRatio'}):
      return WrapperKind.aspect;
    case 'Positioned'
        when _only(n, const {'top', 'left', 'right', 'bottom'}) && n.parent?.type == 'Stack':
      return WrapperKind.positioned;
    case 'Transform.rotate' when _only(n, const {'angle'}) && n.props.containsKey('angle'):
      return WrapperKind.rotate;
    case 'Transform.scale' when _only(n, const {'scale'}) && n.props.containsKey('scale'):
      return WrapperKind.scale;
    case 'InteractiveViewer' when _only(n, const {'minScale', 'maxScale'}):
      return WrapperKind.zoom;
    case 'ClipRRect'
        when _only(n, const {'borderRadius'}) && n.children.single.type == 'BackdropFilter':
      return WrapperKind.blurClip;
    case 'Material'
        when _only(n, _elevationArgs) &&
            n.props.containsKey('elevation') &&
            n.props['color']?.source == 'Colors.transparent':
      return WrapperKind.elevation;
  }
  if (isGestureWrapper(n)) {
    final onTap = n.props['onTap']?.source ?? '';
    // FlutterFlow writes GestureDetector › PopScope › Scaffold.
    return _wrapsType(n, 'Scaffold') && onTap.contains('unfocus')
        ? WrapperKind.unfocus
        : WrapperKind.gesture;
  }
  final shortcutArgs = _shortcutArgs[n.type];
  if (shortcutArgs != null && _only(n, shortcutArgs) && _atPageTop(n)) {
    return WrapperKind.pageShortcuts;
  }
  return null;
}

/// Only hidden wrappers above [n] (it is part of the page's top chain).
bool _atPageTop(LoomNode n) {
  for (var p = n.parent; p != null; p = p.parent) {
    if (hiddenWrapperKind(p) == null) return false;
  }
  return true;
}

bool isHiddenWrapper(LoomNode n) => hiddenWrapperKind(n) != null;

/// The widget shown for [n]: inside its hidden wrappers.
LoomNode visibleNode(LoomNode n) {
  var x = n;
  while (isHiddenWrapper(x)) {
    x = x.children.single;
  }
  return x;
}

/// [n] plus the hidden wrappers around it (what moves/deletes with it).
LoomNode outerNode(LoomNode n) {
  var o = n;
  while (o.parent != null && isHiddenWrapper(o.parent!)) {
    o = o.parent!;
  }
  return o;
}

/// Hidden wrappers around [n], innermost first.
List<LoomNode> wrappersOf(LoomNode n) => [
  for (var p = n.parent; p != null && isHiddenWrapper(p); p = p.parent) p,
];

/// The wrapper of [kind] around [n], if any.
LoomNode? wrapperOf(LoomNode n, WrapperKind kind) {
  for (final w in wrappersOf(n)) {
    if (hiddenWrapperKind(w) == kind) return w;
  }
  return null;
}

/// The widget shown as the page/component itself (top of the tree).
bool isViewRoot(LoomNode n) => outerNode(n).parent == null;

/// `AlignmentDirectional(0.0, -1.0)` / `Alignment.topCenter` → `topCenter`.
String prettyAlignment(String src) {
  final names = {
    (-1.0, -1.0): 'topLeft',
    (0.0, -1.0): 'topCenter',
    (1.0, -1.0): 'topRight',
    (-1.0, 0.0): 'centerLeft',
    (0.0, 0.0): 'center',
    (1.0, 0.0): 'centerRight',
    (-1.0, 1.0): 'bottomLeft',
    (0.0, 1.0): 'bottomCenter',
    (1.0, 1.0): 'bottomRight',
  };
  final m = RegExp(r'Alignment(?:Directional)?\(\s*([-\d.]+)\s*,\s*([-\d.]+)\s*\)').firstMatch(src);
  if (m != null) {
    final x = double.tryParse(m[1]!), y = double.tryParse(m[2]!);
    if (x != null && y != null) return names[(x, y)] ?? '$x, $y';
  }
  return src.replaceFirst(RegExp(r'^(const\s+)?Alignment(Directional)?\.'), '');
}
