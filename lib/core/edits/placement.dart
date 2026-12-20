// Where a widget can't go: placements that compile but break the layout
// when the app runs (Flutter throws and the screen turns red), so the editor
// refuses them and says why.

import '../../app/i18n.dart';
import '../model/loom_node.dart';
import '../schema/widget_schema.dart';

const _flexParents = {'Row', 'Column', 'Flex'};
const _flexChildren = {'Expanded', 'Flexible', 'Spacer'};
const _vertical = {'Column', 'ListView', 'ListView.builder', 'ListView.separated'};

/// Slots of the Scaffold each structure widget belongs to (the first free
/// one is used).
const scaffoldSlots = {
  'AppBar': ['appBar'],
  'BottomNavigationBar': ['bottomNavigationBar'],
  'Drawer': ['drawer', 'endDrawer'],
};

/// Widgets that need a height (and a width) given by their parent.
const _needsSize = {
  'PageView',
  'PageView.builder',
  'TabBarView',
  // Wraps a list that fills the height it is given.
  'RefreshIndicator',
  'SingleChildScrollView',
  'CustomScrollView',
};

/// The widget type created by [source] (`Transform.rotate(…)` → `Transform.rotate`).
String? typeOfSource(String source) {
  final m = RegExp(r'^\s*(?:const\s+)?([A-Z]\w*(?:\.[a-z]\w*)?)\s*(?:<[^(]*>)?\(')
      .firstMatch(source);
  if (m == null) return null;
  final name = m[1]!;
  return specFor(name) != null ? name : name.split('.').first;
}

String _name(String type) => specFor(type)?.displayName ?? type;

bool _scrollsVertically(LoomNode n) {
  if (n.type == 'SingleChildScrollView' || _vertical.contains(n.type) && n.type != 'Column') {
    final dir = n.props['scrollDirection']?.value.source ?? '';
    return !dir.contains('horizontal');
  }
  return false;
}

bool _scrollsHorizontally(LoomNode n) =>
    (n.type == 'SingleChildScrollView' || n.type.startsWith('ListView')) &&
    (n.props['scrollDirection']?.value.source ?? '').contains('horizontal');

bool _fixes(LoomNode n, String axis) =>
    n.props.containsKey(axis) || _flexChildren.contains(n.type) || n.type == 'Positioned';

/// The Row/Column [flex] has no limit on its main axis: it sits (through
/// wrappers that don't set a size) in a scroll view of the same direction.
/// An Expanded or Spacer inside it throws "RenderFlex children have non-zero
/// flex but incoming constraints are unbounded".
bool flexIsUnbounded(LoomNode flex) {
  final column = flex.type == 'Column';
  final axis = column ? 'height' : 'width';
  if (_fixes(flex, axis)) return false;
  for (var p = flex.parent; p != null; p = p.parent) {
    if (column ? _scrollsVertically(p) : _scrollsHorizontally(p)) return true;
    // A size set on the way, or another flex that divides its space, limits it.
    if (_fixes(p, axis) || _flexParents.contains(p.type) || p.type == 'Scaffold') return false;
  }
  return false;
}

/// Why a widget of [type] can't be placed in [slot] of [parent], or null
/// when it can.
String? placementError(LoomNode parent, String slot, String type) {
  if (_flexChildren.contains(type)) {
    if (!_flexParents.contains(parent.type) || slot != 'children') {
      return trf(
        'Não é possível colocar {0} em {1}: ele só funciona direto dentro de uma Row ou '
        'Column e quebraria o layout.',
        [_name(type), _name(parent.type)],
      );
    }
    // Flexible only takes the space it needs, so it survives there; Expanded
    // and Spacer demand a share of a space that has no end.
    if (type != 'Flexible' && flexIsUnbounded(parent)) {
      return trf(
        'Não é possível colocar {0} aqui: esta {1} está dentro de uma área que rola, sem '
        'tamanho definido, e o app quebraria. Dê um tamanho à {1} ou tire a rolagem.',
        [_name(type), _name(parent.type)],
      );
    }
  }
  if (type == 'Positioned' && (parent.type != 'Stack' || slot != 'children')) {
    return trf(
      'Não é possível colocar {0} em {1}: ele só funciona direto dentro de uma Stack e '
      'quebraria o layout.',
      [_name(type), _name(parent.type)],
    );
  }
  if (type == 'Scaffold') {
    return tr(
      'Não é possível colocar um Scaffold dentro de outro widget: ele é a base da página '
      '(crie uma página nova).',
    );
  }
  if (type == 'BottomNavigationBarItem' && parent.type != 'BottomNavigationBar') {
    return trf('Não é possível colocar {0} em {1}: ele só vai dentro da barra de navegação.', [
      _name(type),
      _name(parent.type),
    ]);
  }
  return null;
}

/// A widget that needs its size from the parent ([type]: a PageView…) placed
/// where there is none (straight in a Row/Column or a scroll view): it has to
/// come inside a box with a height.
bool needsSizedBox(LoomNode parent, String type) {
  if (!_needsSize.contains(type)) return false;
  return _flexParents.contains(parent.type) ||
      parent.type == 'Wrap' ||
      parent.type == 'SingleChildScrollView' ||
      parent.type.startsWith('ListView');
}

/// Lists and pages that scroll down: they fill the height they are given.
const _scrollsDown = {
  'ListView',
  'ListView.builder',
  'ListView.separated',
  'GridView',
  'GridView.count',
  'GridView.builder',
  'SingleChildScrollView',
  'RefreshIndicator',
  'PageView',
  'PageView.builder',
  'TabBarView',
  'CustomScrollView',
};

/// Widgets that fill the width they are given: a Row gives none.
const _fillsWidth = {
  ..._scrollsDown,
  'TextField',
  'TextFormField',
  'AppDropdown',
  'AppDataTable',
  'AppChart',
  'AppMap',
  'AppWebView',
  'AppVideoPlayer',
  'AppCarousel',
  'AppTabBar',
  'AppCalendar',
  'AppSignature',
  'AppQrScanner',
  'AppSkeleton',
  'AppEmptyState',
  'LinearProgressIndicator',
  'Divider',
};

/// Single-child widgets that pass the limits of their parent on to the
/// child (a size they don't set themselves stays open).
const _passThrough = {
  'SizedBox',
  'Container',
  'AnimatedContainer',
  'Padding',
  'Center',
  'Align',
  'ConstrainedBox',
  'DecoratedBox',
  'ClipRRect',
  'ClipOval',
  'Opacity',
  'Card',
  'Material',
  'InkWell',
  'GestureDetector',
  'Tooltip',
  'MouseRegion',
  'Visibility',
  'Semantics',
  'RefreshIndicator',
  'Form',
  'SafeArea',
  'Transform',
  'Builder',
};

bool _givesSize(LoomNode n, String axis) {
  if (_fixes(n, axis)) return true;
  if (n.type == 'ConstrainedBox' || n.type == 'Container') {
    final c = n.props['constraints']?.value.source ?? '';
    final max = axis == 'width' ? 'maxWidth' : 'maxHeight';
    final m = RegExp('$max:\\s*([^,)]+)').firstMatch(c);
    if (m != null && !m[1]!.contains('infinity')) return true;
    if (c.contains(axis == 'width' ? 'tightFor(width' : 'tightFor(height')) return true;
  }
  return false;
}

/// The limit a widget has to get from its parents, or null when it needs
/// none: `width` for lists and fields that fill the width, `height` for
/// what scrolls down without shrinkWrap (and lists that scroll sideways).
List<String> axesNeeded(LoomNode n) {
  final t = n.type;
  final across = (n.props['scrollDirection']?.value.source ?? '').contains('horizontal');
  final shrink = (n.props['shrinkWrap']?.value.source ?? '') == 'true';
  final list = t.startsWith('ListView') || t.startsWith('GridView');
  // The RefreshIndicator itself passes its limits to its list (checked
  // there); a SingleChildScrollView with no limit just takes its content's
  // size (it works, it only doesn't scroll).
  if (t == 'RefreshIndicator' || t == 'SingleChildScrollView') return const [];
  if (across && (list || t.startsWith('PageView'))) {
    return [if (!shrink) 'width', 'height'];
  }
  return [
    if (_throwsWithoutWidth.contains(t)) 'width',
    if (_scrollsDown.contains(t) && !(list && shrink)) 'height',
  ];
}

/// Flutter widgets that throw (or hang the preview) with no width limit.
const _throwsWithoutWidth = {
  'ListView',
  'ListView.builder',
  'ListView.separated',
  'GridView',
  'GridView.count',
  'GridView.builder',
  'PageView',
  'PageView.builder',
  'TabBarView',
  'CustomScrollView',
  'TextField',
  'TextFormField',
  'LinearProgressIndicator',
};

/// Why [n] has no limit on [axis]: the Row/Column (or scroll view) that
/// leaves it open, or null when something on the way gives it one.
/// With [moved], [n] is inside a widget being moved to [slot] of [to]: the
/// walk goes on from there instead of its current place.
LoomNode? _openingParent(LoomNode n, String axis, {LoomNode? moved, LoomNode? to, String? slot}) {
  var p = n;
  while (true) {
    if (_givesSize(p, axis)) return null;
    final movesHere = moved != null && identical(p, moved);
    final parent = movesHere ? to : p.parent;
    if (parent == null) return null;
    // `if (…) X` / `for (…) X` inside a list: the list's parent decides.
    if (parent.kind == LoomNodeKind.conditional || parent.kind == LoomNodeKind.loop) {
      p = parent;
      continue;
    }
    final inSlot = (movesHere ? slot : p.parentSlot) == 'children';
    if (axis == 'width') {
      if (parent.type == 'Row' && inSlot) return parent;
      if (_scrollsHorizontally(parent)) return parent;
      // A Column or a Stack passes its own width on.
      if (!_passThrough.contains(parent.type) &&
          !{'Column', 'Stack', 'Wrap'}.contains(parent.type)) {
        return null;
      }
    } else {
      if (parent.type == 'Column' && inSlot) return parent;
      if (_scrollsVertically(parent)) return parent;
      if (!_passThrough.contains(parent.type) && !{'Row', 'Stack'}.contains(parent.type)) {
        return null;
      }
    }
    p = parent;
  }
}

/// A list, page view or field with no limit on a side it fills: the app
/// throws (and, without Flutter's checks, the preview would stop
/// responding). [axis] is `width` or `height`; [opener] is the Row, Column
/// or scroll view that leaves it open.
typedef UnboundedLayout = ({LoomNode node, String axis, LoomNode opener});

UnboundedLayout? unboundedLayoutOf(LoomNode n) {
  if (n.kind != LoomNodeKind.widget) return null;
  for (final axis in axesNeeded(n)) {
    final o = _openingParent(n, axis);
    if (o != null) return (node: n, axis: axis, opener: o);
  }
  return null;
}

/// What would have no limit if [moved] (and everything inside it) went
/// into [slot] of [to]: a box with only a height, holding a list, moved
/// into a Row leaves the list with no width.
UnboundedLayout? unboundedAfterMove(LoomNode moved, LoomNode to, String slot) {
  for (final n in moved.descendants) {
    if (n.kind != LoomNodeKind.widget) continue;
    for (final axis in axesNeeded(n)) {
      final o = _openingParent(n, axis, moved: moved, to: to, slot: slot);
      // A problem inside what moves goes along with it: not caused here.
      if (o != null && !moved.descendants.any((d) => identical(d, o))) {
        return (node: n, axis: axis, opener: o);
      }
    }
  }
  return null;
}

/// Every [unboundedLayoutOf] in the tree of [root].
List<UnboundedLayout> unboundedLayouts(LoomNode root) => [
  for (final n in root.descendants) ?unboundedLayoutOf(n),
];

/// The message of an [UnboundedLayout] for the problems panel.
String unboundedMessage(UnboundedLayout u) => trf(
  u.axis == 'width'
      ? '{0} não tem largura: está dentro de {1}, que não dá limite. Envolva-o em Expandir '
            'ou dê uma largura à caixa dele (ou exclua-o).'
      : '{0} não tem altura: está dentro de {1}, que não dá limite. Dê uma altura à caixa '
            'dele, use Expandir ou ative shrinkWrap (ou exclua-o).',
  [_name(u.node.type), _name(u.opener.type)],
);

/// [source] (a widget of [type]) as it has to go into [slot] of [parent]
/// to get the size it needs, or null when it goes as it is. In a Row it
/// takes the free width (or a fixed one where the Row has no end), and a
/// list gets a height too; under a Column or a scroll view a page view gets
/// a height. Without it the app breaks — and the preview, built without
/// Flutter's checks, could stop responding.
String? sizedSource(LoomNode parent, String slot, String type, String source) {
  final code = source.trim();
  // Scrolls sideways: it fills the width, and needs a height only as a list.
  final across = RegExp(r'scrollDirection:\s*Axis\.horizontal').hasMatch(code);
  final horizontal = (parent.type == 'Row' && slot == 'children') || _scrollsHorizontally(parent);
  if (horizontal && _fillsWidth.contains(type)) {
    final down = _scrollsDown.contains(type) && !across;
    if (parent.type == 'Row' && !flexIsUnbounded(parent)) {
      return down
          ? 'Expanded(child: SizedBox(height: 200, child: $code))'
          : 'Expanded(child: $code)';
    }
    return 'SizedBox(width: 300, ${down ? 'height: 200, ' : ''}child: $code)';
  }
  // A list under a Column or a scroll view takes the height of its items,
  // as FlutterFlow writes it.
  final vertical =
      (parent.type == 'Column' && slot == 'children') ||
      parent.type == 'SingleChildScrollView' && !_scrollsHorizontally(parent) ||
      parent.type.startsWith('ListView') && !_scrollsHorizontally(parent);
  if (across) {
    // A sideways list under a Column needs its height; a scroll view sizes
    // to its content.
    final list =
        type.startsWith('ListView') || type.startsWith('GridView') || type.startsWith('PageView');
    return vertical && list ? 'SizedBox(height: 200, child: $code)' : null;
  }
  if (vertical &&
      (type.startsWith('ListView') || type.startsWith('GridView')) &&
      !code.contains('shrinkWrap')) {
    final open = code.indexOf('(');
    return '${code.substring(0, open + 1)}shrinkWrap: true, ${code.substring(open + 1)}';
  }
  if (needsSizedBox(parent, type)) return 'SizedBox(height: 200, child: $code)';
  return null;
}
