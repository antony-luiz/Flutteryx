import '../model/loom_expr.dart';
import '../model/loom_node.dart';
import '../parser/dart_parser.dart';
import '../schema/widget_schema.dart';
import 'code_formatter.dart';
import 'const_fixer.dart';
import 'source_edit.dart';

import '../../app/i18n.dart';

/// Thrown when an operation can't be applied; [message] is user-facing
/// (pt-BR).
class EditException implements Exception {
  EditException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Result of an edit operation.
class EditResult {
  const EditResult(this.source, {this.selectId});
  final String source;

  /// Node to select after the edit (new structural id).
  final String? selectId;
}

/// One argument of a call.
class CallArg {
  const CallArg(this.name, this.argSpan, this.valueSpan);
  final String name;
  final SourceSpan argSpan;
  final SourceSpan valueSpan;
  bool get isPositional => name.startsWith('#');
}

/// The argument list of a widget node or of a nested value call
/// (`BoxDecoration(...)`, `TextStyle(...)`).
class CallSite {
  CallSite(this.argList, this.args);

  factory CallSite.ofNode(LoomNode n) {
    final args = <CallArg>[
      for (final p in n.props.values) CallArg(p.name, p.argSpan, p.valueSpan),
      for (final s in n.slots)
        if (s.argSpan != null) CallArg(s.name, s.argSpan!, s.valueSpan!),
    ]..sort((a, b) => a.argSpan.offset.compareTo(b.argSpan.offset));
    if (n.argListSpan == null) {
      throw EditException(tr('Este nó não é uma chamada de widget editável.'));
    }
    return CallSite(n.argListSpan!, args);
  }

  factory CallSite.ofExpr(ExprCall c) {
    final args = <CallArg>[];
    c.argSpans.forEach((name, span) {
      final LoomExpr v = name.startsWith('#')
          ? c.positional[int.parse(name.substring(1))]
          : c.named[name]!;
      args.add(CallArg(name, span, SourceSpan(v.offset, v.source.length)));
    });
    args.sort((a, b) => a.argSpan.offset.compareTo(b.argSpan.offset));
    return CallSite(c.argListSpan!, args);
  }

  final SourceSpan argList;
  final List<CallArg> args;

  CallArg? arg(String name) {
    for (final a in args) {
      if (a.name == name) return a;
    }
    return null;
  }

  SeparatedList list(TextLayout layout) => SeparatedList(
    open: argList.offset,
    close: argList.end - 1,
    items: [for (final a in args) a.argSpan],
    layout: layout,
  );

  /// Edit setting `name: value` (replacing or inserting).
  SourceEdit set(TextLayout layout, String name, String value) {
    final existing = arg(name);
    if (existing != null) {
      return SourceEdit(existing.valueSpan.offset, existing.valueSpan.length, value);
    }
    final l = list(layout);
    // Keep child/children last (sort_child_properties_last).
    var index = args.length;
    for (var i = 0; i < args.length; i++) {
      if (const {'child', 'children'}.contains(args[i].name)) {
        index = i;
        break;
      }
    }
    final text = name.startsWith('#') ? value : '$name: $value';
    return l.insert(index, text);
  }

  SourceEdit? remove(TextLayout layout, String name) {
    final i = args.indexWhere((a) => a.name == name);
    if (i < 0) return null;
    return list(layout).remove(i);
  }
}

/// Context of an edit on one file.
class EditContext {
  EditContext({
    required this.source,
    required this.file,
    CodeFormatter? formatter,
    bool? wasFormatted,
  }) : formatter = formatter ?? CodeFormatter(),
       layout = TextLayout(source) {
    this.wasFormatted = wasFormatted ?? this.formatter.isFormatted(source);
  }

  final String source;
  final ParsedFile file;
  final CodeFormatter formatter;
  final TextLayout layout;
  late final bool wasFormatted;

  LoomNode node(String id) {
    final n = file.findNode(id);
    if (n == null) throw EditException(trf('Widget não encontrado ({0}).', [id]));
    return n;
  }

  /// Applies [edits], fixes const and formats when the file was formatted.
  String finish(List<SourceEdit> edits) {
    final (applied, regions) = applyEdits(source, edits);
    var out = fixConst(applied, regions);
    if (wasFormatted) {
      out = formatter.tryFormat(out) ?? out;
    }
    return out;
  }
}

/// Pure edit operations: `(context, target, params) -> new source`.
abstract final class WidgetOps {
  // -------------------------------------------------------------- props

  /// Sets (or removes, when [value] is null) property [key] of node [id].
  ///
  /// [key] may be positional (`#0`), a plain argument name or a nested path
  /// (`decoration.labelText`, `style.fontSize`).
  static EditResult setProp(EditContext ctx, String id, String key, String? value) {
    final node = ctx.node(id);
    final spec = specFor(node.type);
    final propSpec = spec?.prop(key);
    if (node.baseType == 'Container' && (propSpec?.decoration ?? false)) {
      return _setContainerDecoration(ctx, node, key, value);
    }
    final site = CallSite.ofNode(node);
    final dot = key.indexOf('.');
    if (dot > 0) {
      final outer = key.substring(0, dot);
      final inner = key.substring(dot + 1);
      return EditResult(
        ctx.finish(_setNested(ctx, site, node.props[outer]?.value, node.type, outer, inner, value)),
        selectId: id,
      );
    }
    final edit = value == null ? site.remove(ctx.layout, key) : site.set(ctx.layout, key, value);
    if (edit == null) return EditResult(ctx.source, selectId: id);
    return EditResult(ctx.finish([edit]), selectId: id);
  }

  static const _nestedTypes = {
    'decoration': {
      'TextField': 'InputDecoration',
      'TextFormField': 'InputDecoration',
      'Container': 'BoxDecoration',
    },
    'style': {
      'Text': 'TextStyle',
      'ElevatedButton': 'ElevatedButton.styleFrom',
      'FilledButton': 'FilledButton.styleFrom',
      'OutlinedButton': 'OutlinedButton.styleFrom',
      'TextButton': 'TextButton.styleFrom',
      'FilledButton.icon': 'FilledButton.styleFrom',
      'OutlinedButton.icon': 'OutlinedButton.styleFrom',
      'ElevatedButton.icon': 'ElevatedButton.styleFrom',
      'TextButton.icon': 'TextButton.styleFrom',
    },
    'source': {'PaginatedDataTable': 'ListTableSource'},
  };

  static List<SourceEdit> _setNested(
    EditContext ctx,
    CallSite site,
    LoomExpr? outerValue,
    String widgetType,
    String outer,
    String inner,
    String? value,
  ) {
    if (outerValue is ExprCall && outerValue.argListSpan != null) {
      final nested = CallSite.ofExpr(outerValue);
      // A level deeper: `decoration.hintStyle.color`.
      final d = inner.indexOf('.');
      if (d > 0) {
        final o2 = inner.substring(0, d);
        return _setNested(
          ctx,
          nested,
          outerValue.named[o2],
          widgetType,
          o2,
          inner.substring(d + 1),
          value,
        );
      }
      if (value == null) {
        final e = nested.remove(ctx.layout, inner);
        return e == null ? [] : [e];
      }
      return [nested.set(ctx.layout, inner, value)];
    }
    if (value == null) return [];
    if (outerValue != null) {
      // e.g. style: Theme.of(context).textTheme.titleLarge -> ?.copyWith()
      final src = outerValue.source;
      // FlutterFlow theme styles change through their override().
      final arg = _nestedArg(inner, value, widgetType);
      if (RegExp(r'^FlutterFlowTheme\s*\.\s*of\(').hasMatch(src.trim())) {
        return [site.set(ctx.layout, outer, '$src.override($arg)')];
      }
      final copy = src.endsWith('?') || !src.contains('Theme.of')
          ? '$src.copyWith($arg)'
          : '$src?.copyWith($arg)';
      return [site.set(ctx.layout, outer, copy)];
    }
    return [
      site.set(
        ctx.layout,
        outer,
        '${_nestedType(outer, widgetType)}(${_nestedArg(inner, value, widgetType)})',
      ),
    ];
  }

  /// The class that holds [outer] of [widgetType] (`decoration` of a
  /// TextField → InputDecoration; `hintStyle` → TextStyle).
  static String _nestedType(String outer, String widgetType) {
    final type =
        _nestedTypes[outer]?[widgetType] ??
        _nestedTypes[outer]?[widgetType.split('.').first] ??
        (outer == 'style' || outer.endsWith('Style') ? 'TextStyle' : null);
    if (type == null) {
      throw EditException(trf('Não sei criar "{0}" para {1}.', [outer, widgetType]));
    }
    return type;
  }

  /// `inner: value`, creating the levels of a deeper path
  /// (`hintStyle.color` → `hintStyle: TextStyle(color: value)`).
  static String _nestedArg(String inner, String value, String widgetType) {
    final d = inner.indexOf('.');
    if (d < 0) return '$inner: $value';
    final o2 = inner.substring(0, d);
    return '$o2: ${_nestedType(o2, widgetType)}(${_nestedArg(inner.substring(d + 1), value, widgetType)})';
  }

  /// Container: `color` and `decoration` can't coexist. Decoration props
  /// are written into `decoration: BoxDecoration(...)`, moving `color` in.
  static EditResult _setContainerDecoration(
    EditContext ctx,
    LoomNode node,
    String key,
    String? value,
  ) {
    final site = CallSite.ofNode(node);
    final deco = node.props['decoration']?.value;
    if (deco is ExprCall && deco.type == 'BoxDecoration') {
      final nested = CallSite.ofExpr(deco);
      final e = value == null ? nested.remove(ctx.layout, key) : nested.set(ctx.layout, key, value);
      if (e == null) return EditResult(ctx.source, selectId: node.id);
      return EditResult(ctx.finish([e]), selectId: node.id);
    }
    if (deco != null) {
      throw EditException(tr('A decoração deste Container é uma expressão; edite pelo código.'));
    }
    if (key == 'color') {
      final e = value == null
          ? site.remove(ctx.layout, 'color')
          : site.set(ctx.layout, 'color', value);
      if (e == null) return EditResult(ctx.source, selectId: node.id);
      return EditResult(ctx.finish([e]), selectId: node.id);
    }
    if (value == null) return EditResult(ctx.source, selectId: node.id);
    final color = site.arg('color');
    final parts = [if (color != null) 'color: ${color.valueSpan.of(ctx.source)}', '$key: $value'];
    final decoText = 'decoration: BoxDecoration(${parts.join(', ')})';
    final SourceEdit edit;
    if (color != null) {
      edit = SourceEdit(color.argSpan.offset, color.argSpan.length, decoText);
    } else {
      edit = site.set(ctx.layout, 'decoration', 'BoxDecoration($key: $value)');
    }
    return EditResult(ctx.finish([edit]), selectId: node.id);
  }

  // ------------------------------------------------------------ structure

  /// Inserts [widgetSource] into [slotName] of [parentId] at [index]
  /// (null = append).
  static EditResult insert(
    EditContext ctx,
    String parentId,
    String slotName,
    String widgetSource, {
    int? index,
  }) {
    final parent = ctx.node(parentId);
    final edit = _insertEdit(ctx, parent, slotName, widgetSource, index: index);
    return EditResult(ctx.finish([edit.$1]), selectId: edit.$2);
  }

  static (SourceEdit, String) _insertEdit(
    EditContext ctx,
    LoomNode parent,
    String slotName,
    String text, {
    int? index,
    String? fromIndent,
  }) {
    final spec = specFor(parent.type);
    final slotSpec = spec?.slot(slotName);
    final existing = parent.slot(slotName);
    final multi = existing?.multi ?? slotSpec?.multi ?? genericMultiSlots.contains(slotName);
    if (parent.kind == LoomNodeKind.conditional ||
        parent.kind == LoomNodeKind.loop ||
        parent.kind == LoomNodeKind.helperCall ||
        parent.kind == LoomNodeKind.opaque) {
      throw EditException(trf('Não é possível inserir dentro de {0}.', [parent.type]));
    }
    if (slotSpec?.builder ?? false) {
      throw EditException(tr('Edite o item modelo do builder diretamente.'));
    }
    if (multi) {
      if (existing?.listSpan != null) {
        final listSpan = existing!.listSpan!;
        final items = [for (final c in existing.children) c.span];
        final l = SeparatedList(
          open: listSpan.offset + ctx.source.substring(listSpan.offset, listSpan.end).indexOf('['),
          close: listSpan.end - 1,
          items: items,
          layout: ctx.layout,
        );
        final i = (index ?? items.length).clamp(0, items.length);
        return (l.insert(i, text, fromIndent: fromIndent), '${parent.id}/$slotName.$i');
      }
      if (existing != null) {
        throw EditException(trf('A lista "{0}" é uma expressão; edite pelo código.', [slotName]));
      }
      final site = CallSite.ofNode(parent);
      return (site.set(ctx.layout, slotName, '[$text]'), '${parent.id}/$slotName.0');
    }
    if (existing != null && existing.children.isNotEmpty) {
      throw EditException(trf('O slot "{0}" de {1} já está ocupado.', [slotName, parent.type]));
    }
    final site = CallSite.ofNode(parent);
    return (site.set(ctx.layout, slotName, text), '${parent.id}/$slotName');
  }

  /// Removes node [id].
  static EditResult remove(EditContext ctx, String id) {
    final node = ctx.node(id);
    final parentId = node.parent?.id;
    return EditResult(ctx.finish([_removeEdit(ctx, node)]), selectId: parentId);
  }

  static SourceEdit _removeEdit(EditContext ctx, LoomNode node) {
    final parent = node.parent;
    if (parent == null) {
      throw EditException(tr('Não é possível remover a raiz do build.'));
    }
    final slot = parent.slot(node.parentSlot!)!;
    if (slot.multi && slot.listSpan != null) {
      final listSpan = slot.listSpan!;
      final l = SeparatedList(
        open: listSpan.offset + ctx.source.substring(listSpan.offset, listSpan.end).indexOf('['),
        close: listSpan.end - 1,
        items: [for (final c in slot.children) c.span],
        layout: ctx.layout,
      );
      return l.remove(slot.children.indexOf(node));
    }
    if (slot.argSpan != null &&
        parent.kind != LoomNodeKind.conditional &&
        parent.kind != LoomNodeKind.helperCall) {
      final site = CallSite.ofNode(parent);
      if (_requiredSlot(parent, slot.name)) {
        return SourceEdit(node.span.offset, node.span.length, 'const SizedBox()');
      }
      return site.remove(ctx.layout, slot.name)!;
    }
    // Conditional branch, helper body, builder template: keep code valid.
    return SourceEdit(node.span.offset, node.span.length, 'const SizedBox()');
  }

  static bool _requiredSlot(LoomNode parent, String slot) {
    const required = {
      'Expanded': 'child',
      'Flexible': 'child',
      'Positioned': 'child',
      'SafeArea': 'child',
      'Visibility': 'child',
      'Opacity': '',
      'ElevatedButton': 'child',
      'FilledButton': 'child',
      'OutlinedButton': 'child',
      'TextButton': 'child',
      'IconButton': 'icon',
      'GestureDetector': '',
      'CallbackShortcuts': 'child',
      'Focus': 'child',
      'SnackBar': 'content',
      'Chip': 'label',
    };
    return required[parent.type] == slot;
  }

  /// Moves [id] into [slotName] of [newParentId] before the item currently
  /// at [index] (indices refer to the list before the move).
  static EditResult move(
    EditContext ctx,
    String id,
    String newParentId,
    String slotName,
    int? index,
  ) {
    final node = ctx.node(id);
    final target = ctx.node(newParentId);
    if (target.id == node.id || target.id.startsWith('${node.id}/')) {
      throw EditException(tr('Não é possível mover um widget para dentro dele mesmo.'));
    }
    final targetSlot = target.slot(slotName);
    final targetMulti =
        targetSlot?.multi ??
        specFor(target.type)?.slot(slotName)?.multi ??
        genericMultiSlots.contains(slotName);
    if (node.isCollectionElement && !targetMulti) {
      throw EditException(
        trf('Um "{0}" de lista só pode ir para outra lista (children).', [node.type]),
      );
    }
    final text = node.span.of(ctx.source);
    final fromIndent = ctx.layout.indentAt(node.span.offset);
    final remove = _removeEdit(ctx, node);
    final (insert, newId) = _insertEdit(
      ctx,
      target,
      slotName,
      text,
      index: index,
      fromIndent: fromIndent,
    );
    // Same list: removal shifts later indices.
    if (node.parent?.id == target.id && node.parentSlot == slotName) {
      final old = node.indexInParent;
      final i = index ?? target.slot(slotName)!.children.length;
      if (i == old || i == old + 1) return EditResult(ctx.source, selectId: id);
      final finalIndex = i > old ? i - 1 : i;
      return EditResult(
        ctx.finish([remove, insert]),
        selectId: '${target.id}/$slotName.$finalIndex',
      );
    }
    return EditResult(ctx.finish([remove, insert]), selectId: _adjustId(newId, node));
  }

  /// When the removed node precedes the target in the same list, ids under
  /// that list shift by one. Re-selection by id is best-effort; callers
  /// fall back to selecting by type near the location.
  static String _adjustId(String newId, LoomNode removed) {
    final parent = removed.parent;
    if (parent == null) return newId;
    final prefix = '${parent.id}/${removed.parentSlot}.';
    if (!newId.startsWith(prefix)) return newId;
    final rest = newId.substring(prefix.length);
    final seg = rest.split('/');
    final idx = int.tryParse(seg.first);
    if (idx == null) return newId;
    if (idx > removed.indexInParent && parent.slot(removed.parentSlot!)!.multi) {
      seg[0] = '${idx - 1}';
      return prefix + seg.join('/');
    }
    return newId;
  }

  /// Wraps [id] with [wrapper] (`Padding`, `Row`, ...).
  static EditResult wrap(EditContext ctx, String id, String wrapper, {String? args}) {
    final node = ctx.node(id);
    if (node.isCollectionElement) {
      throw EditException(
        trf('Não é possível envolver um "{0}" de lista; selecione o widget de dentro.', [
          node.type,
        ]),
      );
    }
    final slot = wrapperSlots[wrapper] ?? 'child';
    final defaults = args ?? wrapperDefaults[wrapper];
    final src = node.span.of(ctx.source);
    final indent = ctx.layout.indentAt(node.span.offset);
    final unit = ctx.layout.indentUnit;
    final eol = ctx.layout.eol;
    final String text;
    if (src.contains('\n')) {
      final inner = ctx.layout.reindent(src, indent, '$indent$unit');
      final innerList = ctx.layout.reindent(src, indent, '$indent$unit$unit');
      final body = slot == 'children'
          ? 'children: [$eol$indent$unit$unit$innerList,$eol$indent$unit],'
          : 'child: $inner,';
      text =
          '$wrapper($eol'
          '${defaults == null ? '' : '$indent$unit$defaults,$eol'}'
          '$indent$unit$body$eol$indent)';
    } else {
      final body = slot == 'children' ? 'children: [$src]' : 'child: $src';
      text = '$wrapper(${defaults == null ? '' : '$defaults, '}$body)';
    }
    final edit = SourceEdit(node.span.offset, node.span.length, text);
    return EditResult(ctx.finish([edit]), selectId: id);
  }

  /// Replaces [id] by its only child (or splices its children into the
  /// parent list).
  static EditResult unwrap(EditContext ctx, String id) {
    final node = ctx.node(id);
    final kids = node.slots.where((s) => s.argSpan != null).expand((s) => s.children).toList();
    final indent = ctx.layout.indentAt(node.span.offset);
    if (kids.length == 1) {
      final c = kids.single;
      final text = ctx.layout.reindent(
        c.span.of(ctx.source),
        ctx.layout.indentAt(c.span.offset),
        indent,
      );
      final edit = SourceEdit(node.span.offset, node.span.length, text);
      return EditResult(ctx.finish([edit]), selectId: id);
    }
    final parentSlot = node.parent?.slot(node.parentSlot ?? '');
    if (kids.length > 1 && (parentSlot?.multi ?? false)) {
      final eol = ctx.layout.eol;
      final text = [
        for (final c in kids)
          ctx.layout.reindent(c.span.of(ctx.source), ctx.layout.indentAt(c.span.offset), indent),
      ].join(',$eol$indent');
      final edit = SourceEdit(node.span.offset, node.span.length, text);
      return EditResult(ctx.finish([edit]), selectId: id);
    }
    if (kids.isEmpty) {
      throw EditException(trf('{0} não tem filhos para desembrulhar.', [node.type]));
    }
    throw EditException(
      trf('Só é possível desembrulhar {0} com vários filhos dentro de uma lista.', [node.type]),
    );
  }

  /// Duplicates [id] right after itself (must be in a list).
  static EditResult duplicate(EditContext ctx, String id) {
    final node = ctx.node(id);
    final parent = node.parent;
    final slot = parent?.slot(node.parentSlot ?? '');
    if (parent == null || slot == null || !slot.multi || slot.listSpan == null) {
      throw EditException(tr('Só é possível duplicar widgets que estão numa lista (children).'));
    }
    final i = node.indexInParent;
    final (edit, newId) = _insertEdit(
      ctx,
      parent,
      slot.name,
      node.span.of(ctx.source),
      index: i + 1,
      fromIndent: ctx.layout.indentAt(node.span.offset),
    );
    return EditResult(ctx.finish([edit]), selectId: newId);
  }

  /// Replaces the source of [id] with [code] (validated as an expression).
  static EditResult replaceSource(EditContext ctx, String id, String code) {
    final node = ctx.node(id);
    if (parseExpression(code) == null) {
      throw EditException(tr('O código não é uma expressão Dart válida.'));
    }
    final edit = SourceEdit(node.span.offset, node.span.length, code.trim());
    return EditResult(ctx.finish([edit]), selectId: id);
  }

  /// Sets the source of a callback argument (actions).
  static EditResult setCallback(EditContext ctx, String id, String event, String? closureSource) {
    return setProp(ctx, id, event, closureSource);
  }
}

/// Adds `import '<uri>';` (or `import '<uri>' as <prefix>;`) if missing.
/// Returns the (possibly) new source.
String ensureImport(String source, String uri, {String? prefix}) {
  final directive = prefix == null ? "import '$uri';" : "import '$uri' as $prefix;";
  final quoted = RegExp("import\\s+['\"]${RegExp.escape(uri)}['\"]");
  if (quoted.hasMatch(source)) return source;
  final eol = source.contains('\r\n') ? '\r\n' : '\n';
  final imports = RegExp(r'^import\s+[^;]+;[^\n]*\n?', multiLine: true).allMatches(source).toList();
  if (imports.isEmpty) {
    return '$directive$eol$eol$source';
  }
  // Keep `package:` imports before relative ones (directives_ordering).
  final isPackage = uri.startsWith('package:') || uri.startsWith('dart:');
  RegExpMatch? anchor;
  for (final m in imports) {
    final text = m.group(0)!;
    final mPackage =
        text.contains("'package:") ||
        text.contains('"package:') ||
        text.contains("'dart:") ||
        text.contains('"dart:');
    if (isPackage && !mPackage) break;
    anchor = m;
  }
  if (anchor == null) {
    final first = imports.first;
    return '${source.substring(0, first.start)}$directive$eol${source.substring(first.start)}';
  }
  var at = anchor.end;
  final needsEol = !anchor.group(0)!.endsWith('\n');
  return '${source.substring(0, at)}${needsEol ? eol : ''}$directive$eol${source.substring(at)}';
}
