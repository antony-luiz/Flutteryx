import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../core/theme/theme_codec.dart' show themeColorLabel, ThemeColorEntry;
import '../../core/i18n/translations.dart' show translatedKeyOf, languageName;
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/icons.dart';
import '../code/code_tabs.dart' show openSelectionInCode;
import '../../app/ui_kit.dart';
import '../../core/codec/dart_writer.dart';
import '../../core/codec/expr_eval.dart';
import '../../core/model/loom_expr.dart';
import '../../core/model/loom_node.dart';
import '../../core/parser/dart_parser.dart';
import '../../core/preview/theme_reader.dart';
import '../../core/project/flutter_project.dart';
import '../../core/schema/enum_labels.dart';
import '../../core/schema/widget_schema.dart';
import '../actions/page_query_panel.dart';
import '../actions/actions_panel.dart';
import '../actions/flow_editor.dart' show ConditionBuilder, ValuePickerField;
import 'animations_panel.dart';
import 'asset_image_picker.dart';
import 'params_section.dart';
import 'variants_section.dart';
import '../../core/edits/component_variants.dart' show variantBranchOf, editingVariantName;
import 'wrapper_sections.dart';
import '../../core/edits/wrappers.dart';
import '../../core/edits/app_widgets.dart';
import '../../core/edits/app_data_table_codec.dart' show stringListCode;
import '../editor/editor_controller.dart';
import '../editor/widgets.dart';
import '../flutter_sdk/project_sdk.dart';
import '../tree/tree_panel.dart' show nodeTitle;
import 'color_picker.dart';
import 'data_binding_ui.dart';
import 'icon_picker.dart';
import 'local_state_section.dart';
import 'size_field.dart';
import '../../core/edits/size_value.dart';
import '../../core/edits/theme_text_style.dart';

import '../canvas/canvas_view.dart' show canvasProvider;
import '../../app/i18n.dart';

/// Current value of a property as seen by the panel.
class PropValue {
  const PropValue(this.expr, this.value);
  final LoomExpr? expr;

  /// Evaluated value, or null when absent / not computable.
  final Object? value;

  bool get isSet => expr != null;

  /// Set but not editable as a fixed value (variable, call, Theme...).
  bool get isExpression => expr != null && value == null;
}

PropValue readProp(LoomNode n, PropSpec spec, ThemeData theme) {
  LoomExpr? e;
  if (spec.decoration && n.baseType == 'Container') {
    final deco = n.props['decoration']?.value;
    if (deco is ExprCall) {
      e = deco.named[spec.name];
    } else if (spec.name == 'color') {
      e = n.props['color']?.value;
    }
  } else if (spec.name.contains('.')) {
    final parts = spec.name.split('.');
    final outer = n.props[parts.first]?.value;
    if (outer is ExprCall) e = outer.named[parts[1]];
  } else {
    e = n.props[spec.key]?.value;
  }
  if (e == null) return const PropValue(null, null);
  // A value per variant: the one of the variant shown in the canvas.
  final branch = e is ExprUnknown ? variantBranchOf(e.source, editingVariantName.value) : null;
  if (branch != null) e = parseExpression(branch) ?? e;
  final v = evalExpr(
    e,
    EvalEnv(theme: theme),
    type: spec.enumType ?? expectedTypeFor(n.type, spec.name.split('.').last),
  );
  // A conditional value is never shown as the fixed value it gives now.
  final fixed =
      v != unknown &&
      e is! ExprInterpolation &&
      e is! ExprConditional &&
      !_dynamicSource(e.source, spec.type);
  return PropValue(e, fixed ? v : null);
}

/// Expressions that evaluate in the preview but depend on runtime context.
bool _dynamicSource(String src, PropType t) {
  if (t == PropType.color && RegExp(r'^Theme\.of\(context\)\.colorScheme\.\w+$').hasMatch(src)) {
    return false;
  }
  return src.contains('Theme.of') || src.contains('MediaQuery') || src.contains('widget.');
}

class PropertiesPanel extends ConsumerWidget {
  const PropertiesPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(editorProvider.select((s) => (s.revision, s.selectedId, s.currentClass)));
    final s = ref.read(editorProvider);
    final n = s.selected;
    final ctrl = ref.read(editorProvider.notifier);
    if (n == null) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(S.noSelection, textAlign: TextAlign.center),
        ),
      );
    }
    // The theme the canvas shows now: the dark one in the dark preview.
    final dark = ref.watch(canvasProvider.select((c) => c.dark)) && ctrl.darkModeEnabled;
    final entry = findAppEntry(s.parsed.values);
    final theme = !dark
        ? readProjectTheme(entry.themeSource)
        : ctrl.isFlutterFlowProject
        ? ThemeData(brightness: Brightness.dark, useMaterial3: false)
        : readProjectTheme(
            entry.darkThemeSource,
            appColors: {
              for (final c in ctrl.appColors?.colors ?? const <ThemeColorEntry>[])
                c.name: Color(c.value),
            },
          );
    final spec = specFor(n.type);
    final hasErrors = s.currentFile?.hasErrors ?? false;
    final supportsSpacing = ref.watch(projectSdkProvider).value?.supportsFlexSpacing ?? true;

    final sections = <PropSection, List<Widget>>{};
    final known = <String>{};
    for (final ps in spec?.props ?? const <PropSpec>[]) {
      if (ps.name == 'spacing' && (n.type == 'Row' || n.type == 'Column') && !supportsSpacing) {
        continue;
      }
      // FlutterFlow's spacing: `[...].divide(SizedBox(height: 24.0))`.
      if (ps.name == 'spacing' && ctrl.usesDivideSpacing(n.id)) {
        known.add(ps.key);
        (sections[ps.section] ??= []).add(
          FieldRow(
            key: ValueKey('${n.id}:divide'),
            label: tr(ps.label),
            child: NumberField(
              value: ctrl.divideSpacing(n.id),
              onChanged: (v) => ctrl.setDivideSpacing(n.id, v),
            ),
          ),
        );
        continue;
      }
      // A button may show only its icon: a switch for the text.
      if (ps.name == 'text' && n.type == 'AppButton') {
        final hasText = ctrl.appButtonHasText(n.id);
        (sections[ps.section] ??= []).add(
          FieldRow(
            key: ValueKey('${n.id}:textShown'),
            label: tr('Mostrar texto'),
            child: Align(
              alignment: Alignment.centerLeft,
              child: LoomSwitch(
                value: hasText,
                onChanged: (v) => ctrl.setAppButtonTextShown(n.id, v),
              ),
            ),
          ),
        );
        if (!hasText) {
          known.add(ps.key);
          continue;
        }
      }
      // One image widget: its address is a URL or a file of the app.
      if (ps.type == PropType.image && n.type.startsWith('Image.')) {
        (sections[ps.section] ??= []).add(
          FieldRow(
            key: ValueKey('${n.id}:imageSource'),
            label: tr('Origem da imagem'),
            child: Segmented<bool>(
              expand: true,
              value: n.type == 'Image.asset',
              onChanged: (asset) async {
                if (!asset) return ctrl.setImageSource(n.id, asset: false);
                // A file of the app: chosen (or imported) right away.
                final path = await showAssetImagePicker(context);
                if (path != null) ctrl.setImageSource(n.id, asset: true, path: path);
              },
              items: [
                Segment(false, Text(tr('Internet (URL)'))),
                Segment(true, Text(tr('Arquivo do app'))),
              ],
            ),
          ),
        );
        (sections[ps.section] ??= []).add(
          FieldRow(
            key: ValueKey('${n.id}:imageCircle'),
            label: tr('Circular'),
            child: Align(
              alignment: Alignment.centerLeft,
              child: LoomSwitch(
                value: ctrl.imageIsCircle(n.id),
                onChanged: (v) => ctrl.setImageCircle(n.id, v),
              ),
            ),
          ),
        );
      }
      // A checkbox / switch / slider tied to its page value: the panel
      // edits the value it starts with.
      if (nativeValueWidgets[n.type]?.prop == ps.name) {
        if (ctrl.valueStart(n.id) case final start?) {
          known.add(ps.key);
          final number = double.tryParse(start);
          (sections[ps.section] ??= []).add(
            FieldRow(
              key: ValueKey('${n.id}:valueStart'),
              label: tr('Valor inicial'),
              child: number != null
                  ? NumberField(
                      value: number,
                      onChanged: (v) =>
                          ctrl.setValueStart(n.id, DartWriter.number((v ?? 0).toDouble())),
                    )
                  : Align(
                      alignment: Alignment.centerLeft,
                      child: LoomSwitch(
                        value: start == 'true',
                        onChanged: (v) => ctrl.setValueStart(n.id, '$v'),
                      ),
                    ),
            ),
          );
          continue;
        }
      }
      // The button's icon lives in the button: show it, pick it, size it.
      if (ps.name == 'iconSize' && n.type == 'AppButton') {
        known
          ..add(ps.key)
          ..add('icon');
        (sections[ps.section] ??= []).addAll(_appButtonIconRows(context, ctrl, n));
        continue;
      }
      // A list built from data counts its items itself.
      if (ps.name == 'itemCount' && ctrl.boundListSource(n.id) != null) continue;
      known.add(ps.key);
      if (ps.name.contains('.')) known.add(ps.name.split('.').first);
      if (ps.decoration) known.add('decoration');
      (sections[ps.section] ??= []).add(
        PropEditor(
          key: ValueKey('${n.id}:${ps.key}'),
          node: n,
          spec: ps,
          value: readProp(n, ps, theme),
          theme: theme,
          assets: s.pubspec?.assets ?? const [],
          onSet: (src) =>
              ctrl.setProp(n.id, ps.name.contains('.') || ps.decoration ? ps.name : ps.key, src),
          onSetNested: (k, src) => ctrl.setProp(n.id, '${ps.name}.$k', src),
        ),
      );
    }
    final events = {
      ...?spec?.events,
      'onTap',
      'onPressed',
      'onDoubleTap',
      'onLongPress',
      'onChanged',
    };
    final others = [
      for (final p in n.props.values)
        if (!known.contains(p.name) && !events.contains(p.name)) p,
    ];
    final cls = n.kind == LoomNodeKind.customWidget ? s.classes[n.baseType] : null;
    // The widget shown as the page/component itself (top of the tree).
    final viewRoot = isViewRoot(n);
    final widgetNode = n.kind == LoomNodeKind.widget || n.kind == LoomNodeKind.customWidget;

    final items = <Widget>[
      if (widgetNode && !viewRoot)
        Section(
          title: tr('Nome do widget'),
          tab: InspectorTab.advanced,
          children: [
            _WidgetNameField(
              key: ValueKey('name:${n.id}:${ctrl.widgetName(n.id)}'),
              name: ctrl.widgetName(n.id) ?? '',
              onSet: (v) => ctrl.setWidgetName(n.id, v),
            ),
          ],
        ),
      if (n.kind == LoomNodeKind.conditional && n.conditionSpan != null)
        Section(
          title: tr('Condição'),
          tab: InspectorTab.layout,
          children: [
            ConditionBuilder(
              identity: n.id,
              value: n.label ?? '',
              onChanged: (v) => ctrl.setNodeCondition(n.id, v),
            ),
            const SizedBox(height: 6),
            Text(
              n.type == 'if'
                  ? tr('Mostra o widget de "então" só quando a condição é verdadeira.')
                  : tr('Verdadeira: mostra "então"; falsa: mostra "senão".'),
              style: TextStyle(fontSize: 11.5, color: LoomColors.of(context).textMuted),
            ),
          ],
        ),
      if (n.kind == LoomNodeKind.conditional && n.conditionSpan != null)
        Section(
          key: ValueKey('code-section:${n.id}'),
          title: tr('Código'),
          tab: InspectorTab.advanced,
          initiallyOpen: false,
          children: [_CodeNodeEditor(node: n, source: s.buffers[n.file] ?? '')],
        )
      else if (n.kind == LoomNodeKind.opaque ||
          n.kind == LoomNodeKind.conditional ||
          n.kind == LoomNodeKind.loop ||
          n.kind == LoomNodeKind.helperCall)
        _CodeNodeEditor(node: n, source: s.buffers[n.file] ?? ''),
      if (viewRoot && n.baseType == 'Scaffold')
        Section(title: tr('Página'), children: [PageSettings()]),
      if (viewRoot && s.currentClass != null)
        Section(
          key: ValueKey('params:${s.currentClass}'),
          title: tr('Parâmetros'),
          tab: InspectorTab.data,
          children: [ParamsSection(className: s.currentClass!)],
        ),
      if (viewRoot && s.current != null && !s.current!.isPage)
        Section(
          key: ValueKey('variants:${s.currentClass}'),
          title: tr('Variantes'),
          tab: InspectorTab.style,
          initiallyOpen: false,
          children: [VariantsSection(className: s.currentClass!)],
        ),
      if (viewRoot && s.current != null)
        Section(
          key: ValueKey('state:${s.currentClass}'),
          title: s.current!.isPage ? tr('Estado da página') : tr('Estado do componente'),
          tab: InspectorTab.data,
          children: const [LocalStateSection()],
        ),
      for (final sec in PropSection.values)
        if (sections[sec]?.isNotEmpty ?? false)
          Section(title: _sectionLabel(sec), tab: _sectionTab(sec), children: sections[sec]!),
      if (widgetNode && !viewRoot) ...wrapperSections(context, ref, n),
      if (viewRoot && (s.current?.isPage ?? false))
        Section(
          title: tr('Consulta (banco ou API)'),
          tab: InspectorTab.data,
          children: const [PageQueryPanel()],
        )
      else if (widgetNode && !viewRoot && ctrl.boundListSource(n.id) == null)
        Section(
          key: ValueKey('query:${n.id}'),
          title: tr('Consulta (banco ou API)'),
          tab: InspectorTab.data,
          initiallyOpen: ctrl.widgetQuery(n.id) != null || ctrl.apiQueryAt(n.id) != null,
          children: [PageQueryPanel(nodeId: n.id)],
        ),
      if (cls != null)
        Section(
          title: S.customWidgetParams,
          children: [
            for (final param in cls.params)
              _ExprPropRow(
                key: ValueKey('${n.id}:param:${param.name}'),
                label: param.name,
                source: n
                    .props[param.isNamed
                        ? param.name
                        : '#${cls.params.where((x) => !x.isNamed).toList().indexOf(param)}']
                    ?.source,
                hint: param.defaultSource,
                onSet: (src) => ctrl.setProp(n.id, param.isNamed ? param.name : '#0', src),
              ),
          ],
        ),
      if (n.animations.isNotEmpty || (widgetNode && !viewRoot))
        Section(
          title: tr('Animações'),
          tab: InspectorTab.style,
          children: [AnimationsPanel(node: n)],
        ),
      // The page has no click actions (only "ao carregar").
      if (widgetNode && !viewRoot)
        Section(
          title: S.actions,
          tab: InspectorTab.actions,
          children: [ActionsPanel(node: n)],
        ),
      if (others.isNotEmpty && cls == null)
        Section(
          title: S.otherProps,
          tab: InspectorTab.advanced,
          initiallyOpen: spec == null,
          children: [
            for (final p in others)
              _ExprPropRow(
                key: ValueKey('${n.id}:other:${p.name}'),
                label: p.isPositional ? 'posicional ${p.name.substring(1)}' : p.name,
                source: p.source,
                onSet: (src) => ctrl.setProp(n.id, p.name, src),
              ),
          ],
        ),
      if (viewRoot)
        Section(
          title: s.current?.isPage ?? true
              ? tr('Ao carregar a página')
              : tr('Ao carregar o componente'),
          tab: InspectorTab.actions,
          children: const [PageLoadPanel()],
        ),
      if (viewRoot)
        Section(
          title: S.pageShortcuts,
          tab: InspectorTab.actions,
          children: const [ShortcutsPanel()],
        ),
    ];
    // One category at a time (DESIGN.md › Side panels); a category with
    // nothing for this widget is not offered.
    InspectorTab tabOf(Widget w) => w is Section ? w.tab : InspectorTab.advanced;
    final present = {for (final w in items) tabOf(w)};
    final chosen = ref.watch(inspectorTabProvider);
    final tab = present.contains(chosen)
        ? chosen
        : InspectorTab.values.firstWhere(present.contains, orElse: () => chosen);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelToolbar(
          leading: Segmented<InspectorTab>(
            padding: 7,
            value: tab,
            onChanged: (t) => ref.read(inspectorTabProvider.notifier).set(t),
            items: iconSegments(tab, [
              for (final t in InspectorTab.values)
                if (present.contains(t)) (t, inspectorTabIcon(t), inspectorTabLabel(t)),
            ]),
          ),
          actions: [
            PanelIconButton(
              icon: TablerIcons.code,
              tooltip: S.editCode,
              onPressed: () => openSelectionInCode(ref),
            ),
            PopupMenuButton<String>(
              popUpAnimationStyle: LoomMotion.popupStyle,
              tooltip: tr('Mais'),
              position: PopupMenuPosition.under,
              onSelected: (v) => v == 'parent' ? ctrl.selectParent() : ctrl.removeSelected(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'parent',
                  height: 30,
                  enabled: !viewRoot,
                  child: Text('${S.selectParent} (Esc)'),
                ),
                PopupMenuItem(
                  value: 'remove',
                  height: 30,
                  enabled: !viewRoot,
                  child: Text('${S.remove} (Delete)'),
                ),
              ],
              child: const PanelIconBox(icon: TablerIcons.dots),
            ),
          ],
        ),
        PanelDivider(
          nodeTitle(n),
          detail: s.currentClass,
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 2),
        ),
        Expanded(
          child: AbsorbPointer(
            absorbing: hasErrors,
            child: Opacity(
              opacity: hasErrors ? 0.5 : 1,
              child: TabFade(
                tabKey: tab,
                child: ListView(
                  key: const ValueKey('properties-list'),
                  padding: const EdgeInsets.only(bottom: 16),
                  children: [
                    for (final w in items)
                      if (tabOf(w) == tab) w,
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  static InspectorTab _sectionTab(PropSection s) => switch (s) {
    PropSection.layout => InspectorTab.layout,
    PropSection.style || PropSection.text => InspectorTab.style,
    PropSection.actions => InspectorTab.actions,
  };

  static String _sectionLabel(PropSection s) => switch (s) {
    PropSection.layout => S.layout,
    PropSection.style => S.style,
    PropSection.text => S.text,
    PropSection.actions => S.actions,
  };
}

/// Debounces rapid edits (typing) into one commit.
/// How a text option reads in the panel (`type: 'bar'` → Barras).
String choiceLabel(String prop, String value) => switch (value) {
  'bar' => tr('Barras'),
  'line' => tr('Linha'),
  'pie' => tr('Pizza'),
  _ => value,
};

/// Ícone of an AppButton: on/off, which icon and its size (the Icon itself
/// is not listed in the tree).
List<Widget> _appButtonIconRows(BuildContext context, EditorController ctrl, LoomNode n) {
  final shown = n.slot('icon') != null;
  final icon = ctrl.appButtonIcon(n.id);
  final value = icon == null
      ? null
      : evalExpr(icon.props['#0']?.value, const EvalEnv(), type: 'IconData');
  return [
    FieldRow(
      key: ValueKey('${n.id}:iconShown'),
      label: tr('Ícone'),
      child: Align(
        alignment: Alignment.centerLeft,
        child: LoomSwitch(value: shown, onChanged: (v) => ctrl.setAppButtonIconShown(n.id, v)),
      ),
    ),
    if (shown) ...[
      FieldRow(
        key: ValueKey('${n.id}:iconPick'),
        label: tr('Qual ícone'),
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(alignment: Alignment.centerLeft),
          onPressed: () async {
            final r = await pickIcon(
              context,
              fontAwesome: ctrl.hasFontAwesome,
              startOnFontAwesome: icon?.baseType == 'FaIcon',
              packs: ctrl.iconPacks,
              startOnClass: iconClassOf(iconName(value)),
            );
            if (r != null) ctrl.setAppButtonIcon(n.id, r);
          },
          icon: iconPreview(value, size: 16),
          label: Text(iconName(value) ?? S.pickIcon, style: const TextStyle(fontSize: 12)),
        ),
      ),
      FieldRow(
        key: ValueKey('${n.id}:iconSize'),
        label: tr('Tamanho do ícone'),
        child: NumberField(
          value: ctrl.appButtonIconSize(n.id),
          hint: '18',
          onChanged: (v) => ctrl.setAppButtonIconSize(n.id, v),
        ),
      ),
    ],
  ];
}

class _Debounce {
  Timer? _t;
  void call(VoidCallback f, [int ms = 140]) {
    _t?.cancel();
    _t = Timer(Duration(milliseconds: ms), f);
  }

  void dispose() => _t?.cancel();
}

/// One property editor chosen by [PropSpec.type].
class PropEditor extends StatefulWidget {
  const PropEditor({
    super.key,
    required this.node,
    required this.spec,
    required this.value,
    required this.theme,
    required this.onSet,
    this.onSetNested,
    this.assets = const [],
  });

  final LoomNode node;
  final PropSpec spec;
  final PropValue value;
  final ThemeData theme;
  final List<String> assets;

  /// Source to write, or null to remove the argument.
  final ValueChanged<String?> onSet;

  /// Nested field of a value (`style.fontSize`).
  final void Function(String key, String? src)? onSetNested;

  @override
  State<PropEditor> createState() => _PropEditorState();
}

class _PropEditorState extends State<PropEditor> {
  final _debounce = _Debounce();
  bool _forceFixed = false;

  @override
  void dispose() {
    _debounce.dispose();
    super.dispose();
  }

  void _set(String? src, {bool debounce = false}) {
    // A positional argument is required (`Icon(<icon>)`, `Text(<text>)`):
    // removing it would break the code.
    if (src == null && widget.spec.positionalIndex != null) return;
    if (debounce) {
      _debounce(() => widget.onSet(src));
    } else {
      widget.onSet(src);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sp = widget.spec;
    final v = widget.value;
    final reset = v.isSet && sp.nullable && sp.positionalIndex == null ? () => _set(null) : null;
    // A translated text (`getText('key')`): its text in each language.
    if (sp.type == PropType.text && v.isExpression && translatedKeyOf(v.expr!.source) != null) {
      final key = translatedKeyOf(v.expr!.source)!;
      return Consumer(
        builder: (context, ref, _) {
          final ctrl = ref.read(editorProvider.notifier);
          final t = ctrl.translations;
          final x = t?.text(key);
          return FieldRow(
            label: tr(sp.label),
            onReset: reset,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (t == null || x == null)
                  Text(trf('Texto traduzível {0}', [key]), style: monoStyle(size: 11.5))
                else
                  for (final l in t.languages)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 30,
                            child: Text(
                              l.toUpperCase(),
                              style: monoStyle(size: 11, color: LoomColors.of(context).textMuted),
                            ),
                          ),
                          Expanded(
                            child: SyncedTextField(
                              key: ValueKey('trtext:$key:$l'),
                              value: x.values[l] ?? '',
                              hint: languageName(l),
                              onChanged: (s) => ctrl.setTranslation(key, l, s),
                            ),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          );
        },
      );
    }
    if (sp.type == PropType.text && v.isExpression && !_forceFixed) {
      final src = v.expr!.source;
      return Consumer(
        builder: (context, ref, _) {
          final bound =
              textBindingOf(src, ref.read(editorProvider.notifier).flowVariables()) != null;
          // A condition, combined texts or an expression: read as words and
          // changed in the value picker (fixed text, variable, expression…);
          // the {} button stays lit while something is set.
          return FieldRow(
            label: tr(sp.label),
            onReset: reset,
            child: bound
                ? TextBindingChip(source: src, onSet: _set)
                : Row(
                    children: [
                      Expanded(
                        child: ValuePickerField(
                          value: src,
                          type: 'String',
                          onChanged: (code) => _set(code.trim().isEmpty ? null : code),
                        ),
                      ),
                      TextBindButton(source: src, onSet: _set),
                    ],
                  ),
          );
        },
      );
    }
    // Width/height: pixels, % of the screen or all the space.
    if ((sp.name == 'width' || sp.name == 'height') && sp.type == PropType.number) {
      if (readSizeValue(v.expr?.source, sp.name) case final size?) {
        return FieldRow(
          label: tr(sp.label),
          onReset: reset,
          child: SizeField(
            axis: sp.name,
            value: size,
            onSet: (src, {typing = false}) => _set(src, debounce: typing),
          ),
        );
      }
    }
    // Theme colors (`FlutterFlowTheme.of(context).primary`): a color chip
    // that keeps the theme reference.
    if (sp.type == PropType.color && v.isExpression && !_forceFixed) {
      final colors = _panelColors(context);
      final src = v.expr!.source.replaceAll(RegExp(r'\s'), '');
      if (colors[src] case final col?) {
        return FieldRow(
          label: tr(sp.label),
          onReset: reset,
          child: ColorChip(
            color: col,
            label: themeColorLabel(src),
            onTap: () async {
              final r = await pickColor(context, initial: col, projectTheme: widget.theme);
              if (r != null) _set(r);
            },
          ),
        );
      }
    }
    // Theme text styles (`FlutterFlowTheme.of(context).bodyMedium.override(…)`):
    // edited field by field, keeping the theme style.
    if (sp.type == PropType.textStyle && v.isExpression && !_forceFixed) {
      if (readThemeTextStyle(v.expr!) case final ts?) {
        // Full width: the style fields are rows of their own.
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    tr(sp.label),
                    style: TextStyle(fontSize: 12, color: LoomColors.of(context).textMuted),
                  ),
                ),
                if (reset != null)
                  IconButton(
                    tooltip: S.remove,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(TablerIcons.x, size: 14),
                    onPressed: reset,
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 6),
              child: _TextStyleEditor(
                style: _themeStyleValue(context, ts),
                expr: ts.override,
                theme: widget.theme,
                themeStyle: ts,
                onBase: (name) => _set(ts.withBase(name)),
                onField: (k, src) => _debounce(() => widget.onSetNested?.call(k, src)),
              ),
            ),
          ],
        );
      }
      // `TextStyle(color: AppTheme.of(context).secondaryText)`: still the
      // style fields (the theme color shown as a color), not code.
      if (v.expr case final ExprCall call when call.qualifiedName == 'TextStyle') {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _styleHeader(context, reset),
            Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 6),
              child: _TextStyleEditor(
                style: _styleOfArgs(context, call.named, 'height'),
                expr: call,
                theme: widget.theme,
                onField: (k, src) => _debounce(() => widget.onSetNested?.call(k, src)),
              ),
            ),
          ],
        );
      }
    }
    // Dates: today, in N days, App State, page state, the calendar's day…
    if (sp.type == PropType.dateTime) {
      return FieldRow(
        label: tr(sp.label),
        onReset: reset,
        child: ValuePickerField(
          value: v.expr?.source ?? '',
          type: 'DateTime?',
          onChanged: (code) => _set(code.trim() == 'null' || code.trim().isEmpty ? null : code),
        ),
      );
    }
    // A value from a variable (App State, page state, a query, a
    // parameter…) or a conditional value: shown and changed by name.
    final bindType = _bindType();
    // A list from a variable (`AppState().cartItems`) may evaluate in the
    // preview, yet it's still a variable: shown by name, not as code.
    final boundList =
        (sp.type == PropType.stringList || sp.type == PropType.numberList) &&
        v.expr != null &&
        !_isPlainList(v.expr!);
    if (bindType != null && (v.isExpression || boundList) && !_forceFixed) {
      return FieldRow(
        label: tr(sp.label),
        onReset: reset,
        child: Row(
          children: [
            Expanded(
              child: ValuePickerField(
                value: v.expr!.source,
                type: bindType,
                choices: _choices(),
                onChanged: (code) => _set(code.trim().isEmpty ? null : code),
              ),
            ),
            IconButton(
              tooltip: tr('Usar um valor fixo'),
              visualDensity: VisualDensity.compact,
              icon: const Icon(TablerIcons.pencil, size: 15),
              onPressed: boundList
                  ? () => _set('const []')
                  : () => setState(() => _forceFixed = true),
            ),
          ],
        ),
      );
    }
    if (v.isExpression && !_forceFixed) {
      return FieldRow(
        label: tr(sp.label),
        onReset: reset,
        child: _ExpressionField(
          source: v.expr!.source,
          onSubmit: (s) => _set(s),
          onUseFixed: () => setState(() => _forceFixed = true),
        ),
      );
    }
    // A text style is several rows: the label above, the fields full width.
    if (sp.type == PropType.textStyle) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr(sp.label),
                  style: TextStyle(fontSize: 12, color: LoomColors.of(context).textMuted),
                ),
              ),
              if (reset != null)
                IconButton(
                  tooltip: S.remove,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(TablerIcons.x, size: 14),
                  onPressed: reset,
                ),
            ],
          ),
          Padding(padding: const EdgeInsets.only(left: 8, bottom: 6), child: _editor(context)),
        ],
      );
    }
    final editor = _editor(context);
    return FieldRow(
      label: tr(sp.label),
      onReset: reset,
      child: bindType == null
          ? editor
          : Row(
              children: [
                Expanded(child: editor),
                // Fixed now: a variable or a conditional value instead.
                ValuePickerField(
                  value: '',
                  type: bindType,
                  iconOnly: true,
                  choices: _choices(),
                  onChanged: (code) {
                    _forceFixed = false;
                    _set(code.trim().isEmpty ? null : code);
                  },
                ),
              ],
            ),
    );
  }

  /// `const ['a', 'b']` / `[1, 2]`: typed in the field one per line.
  static bool _isPlainList(LoomExpr e) =>
      e is ExprList && e.elements.every((x) => x is ExprLiteral && x.value != null);

  Widget _styleHeader(BuildContext context, VoidCallback? reset) => Row(
    children: [
      Expanded(
        child: Text(
          tr(widget.spec.label),
          style: TextStyle(fontSize: 12, color: LoomColors.of(context).textMuted),
        ),
      ),
      if (reset != null)
        IconButton(
          tooltip: S.remove,
          visualDensity: VisualDensity.compact,
          icon: const Icon(TablerIcons.x, size: 14),
          onPressed: reset,
        ),
    ],
  );

  /// The Dart type a variable needs to fill this property, or null when the
  /// property only takes fixed values here.
  String? _bindType() {
    final sp = widget.spec;
    if (sp.decoration && sp.type != PropType.color) return null;
    return switch (sp.type) {
      PropType.number => 'double',
      PropType.integer => 'int',
      PropType.boolean => 'bool',
      PropType.color => 'Color',
      PropType.numberList => 'List<double>',
      PropType.stringList => 'List<String>',
      PropType.image => 'String',
      // Fixed options too can come from a condition (`vip ? Alignment.center
      // : Alignment.topLeft`), picked by name in the value picker.
      PropType.enumeration when sp.enumType != null => sp.enumType,
      PropType.choice => 'String',
      PropType.alignment => 'Alignment',
      PropType.icon => 'IconData',
      PropType.edgeInsets => 'EdgeInsets',
      PropType.borderRadius => 'BorderRadius',
      _ => null,
    };
  }

  /// The fixed values offered by name in the value picker (`(code, label)`).
  List<(String, String)> _choices() {
    final sp = widget.spec;
    return switch (sp.type) {
      PropType.enumeration when sp.enumType != null => [
        for (final x in sp.enumValues)
          (DartWriter.enumValue(sp.enumType!, x), enumValueLabel(sp.enumType, x)),
      ],
      PropType.choice => [
        for (final x in sp.enumValues) (DartWriter.string(x), choiceLabel(sp.name, x)),
      ],
      PropType.alignment => [
        for (final x in const [
          'topLeft',
          'topCenter',
          'topRight',
          'centerLeft',
          'center',
          'centerRight',
          'bottomLeft',
          'bottomCenter',
          'bottomRight',
        ])
          ('Alignment.$x', enumValueLabel('Alignment', x)),
      ],
      _ => const [],
    };
  }

  Widget _editor(BuildContext context) {
    final sp = widget.spec;
    final val = widget.value.value;
    switch (sp.type) {
      case PropType.text:
      case PropType.image:
        final text = val is String ? val : '';
        final field = SyncedTextField(
          value: text,
          hint: sp.type == PropType.image ? S.imageUrl : null,
          onChanged: (t) => _set(DartWriter.string(t), debounce: true),
        );
        if (sp.type == PropType.text) {
          return Row(
            children: [
              Expanded(child: field),
              TextBindButton(
                source: widget.value.expr?.source ?? '',
                onSet: (s) {
                  _forceFixed = false;
                  _set(s);
                },
              ),
            ],
          );
        }
        // A file of the app: picked among the project's pictures (or
        // brought from the computer), not typed.
        if (sp.type == PropType.image && widget.node.type == 'Image.asset') {
          return InkWell(
            key: const ValueKey('image-asset-pick'),
            borderRadius: BorderRadius.circular(6),
            onTap: () async {
              final r = await showAssetImagePicker(context, current: text);
              if (r != null) _set(DartWriter.string(r));
            },
            child: InputDecorator(
              decoration: const InputDecoration(
                isDense: true,
                suffixIcon: Icon(TablerIcons.photo, size: 16),
              ),
              child: Text(
                text.isEmpty ? tr('Escolher imagem…') : text,
                overflow: TextOverflow.ellipsis,
                style: text.isEmpty ? null : monoStyle(size: 11.5),
              ),
            ),
          );
        }
        return field;
      case PropType.number:
      case PropType.integer:
        return NumberField(
          value: val is num ? val : null,
          integer: sp.type == PropType.integer,
          onChanged: (n) => _set(n == null ? null : DartWriter.number(n), debounce: true),
        );
      case PropType.boolean:
        return Align(
          alignment: Alignment.centerLeft,
          child: LoomSwitch(value: val == true, onChanged: (b) => _set(b ? 'true' : 'false')),
        );
      case PropType.enumeration:
        String? current;
        final src = widget.value.expr?.source;
        if (src != null) current = src.split('.').last;
        return _Dropdown(
          value: sp.enumValues.contains(current) ? current : null,
          items: sp.enumValues,
          label: (x) => enumValueLabel(sp.enumType, x),
          onChanged: (x) => _set(x == null ? null : DartWriter.enumValue(sp.enumType!, x)),
        );
      case PropType.color:
        final src = widget.value.expr?.source;
        return ColorChip(
          color: val is Color ? val : null,
          label: src ?? '—',
          onTap: () async {
            final r = await pickColor(
              context,
              initial: val is Color ? val : null,
              projectTheme: widget.theme,
            );
            if (r != null) _set(r);
          },
        );
      case PropType.edgeInsets:
        return EdgeInsetsEditor(
          value: val is EdgeInsets ? val : null,
          onChanged: (e) => _set(e == null ? null : DartWriter.edgeInsets(e), debounce: true),
        );
      case PropType.borderRadius:
        final br = val is BorderRadius ? val : null;
        return NumberField(
          value: br?.topLeft.x,
          hint: '0',
          onChanged: (n) => _set(
            n == null ? null : DartWriter.borderRadius(BorderRadius.circular(n.toDouble())),
            debounce: true,
          ),
        );
      case PropType.alignment:
        return AlignmentEditor(
          value: val is Alignment ? val : null,
          onChanged: (a) => _set(DartWriter.alignment(a)),
        );
      case PropType.icon:
        final name =
            iconName(val) ??
            (widget.value.expr is ExprRef ? (widget.value.expr! as ExprRef).last : null);
        return OutlinedButton.icon(
          style: OutlinedButton.styleFrom(alignment: Alignment.centerLeft),
          onPressed: () async {
            final ctrl = ProviderScope.containerOf(
              context,
              listen: false,
            ).read(editorProvider.notifier);
            // A named IconData argument (`onIcon: Icons.favorite`) takes
            // Material icons; an Icon widget also takes Font Awesome.
            final named = sp.positionalIndex == null;
            final r = await pickIcon(
              context,
              fontAwesome: !named && ctrl.hasFontAwesome,
              startOnFontAwesome: widget.node.baseType == 'FaIcon',
              packs: ctrl.iconPacks,
              startOnClass: iconClassOf(name),
            );
            if (r == null) return;
            if (named) {
              _set(r);
              ctrl.ensureIconImport(r);
            } else {
              ctrl.setIcon(widget.node.id, r);
            }
          },
          icon: iconPreview(val, size: 16),
          label: Text(name ?? S.pickIcon, style: const TextStyle(fontSize: 12)),
        );
      case PropType.textStyle:
        return _TextStyleEditor(
          style: val is TextStyle ? val : null,
          expr: widget.value.expr,
          theme: widget.theme,
          onField: (k, src) => _debounce(() => widget.onSetNested?.call(k, src)),
        );
      case PropType.border:
        final b = val is Border ? val : null;
        return _BorderEditor(
          color: b?.top.color,
          width: b?.top.width,
          theme: widget.theme,
          onChanged: (col, w) => _set(DartWriter.border(col, w), debounce: true),
        );
      case PropType.boxShadow:
        final list = val is List ? val.whereType<BoxShadow>().toList() : const <BoxShadow>[];
        final sh = list.isEmpty ? null : list.first;
        return _ShadowEditor(
          shadow: sh,
          theme: widget.theme,
          onChanged: (s) =>
              _set(DartWriter.boxShadow(s.color, s.blurRadius, s.offset), debounce: true),
        );
      case PropType.gradient:
        final g = val is LinearGradient ? val : null;
        return _GradientEditor(
          gradient: g,
          theme: widget.theme,
          onChanged: (cols, begin, end) => _set(DartWriter.linearGradient(cols, begin, end)),
        );
      case PropType.expression:
      // (Dates are drawn by build() with a value picker.)
      case PropType.dateTime:
        return _ExpressionField(source: widget.value.expr?.source ?? '', onSubmit: (s) => _set(s));
      case PropType.shapeRadius:
        final r = val is RoundedRectangleBorder && val.borderRadius is BorderRadius
            ? (val.borderRadius as BorderRadius).topLeft.x
            : null;
        return NumberField(
          value: r,
          onChanged: (n) => _set(
            n == null
                ? null
                : 'RoundedRectangleBorder(borderRadius: BorderRadius.circular(${DartWriter.number(n)}))',
            debounce: true,
          ),
        );
      case PropType.borderSide:
        final b = val is BorderSide ? val : null;
        return _BorderEditor(
          color: b?.color,
          width: b?.width,
          theme: widget.theme,
          onChanged: (col, w) => _set(
            'BorderSide(color: ${DartWriter.color(col)}, width: ${DartWriter.number(w)})',
            debounce: true,
          ),
        );
      case PropType.choice:
        // One of a few texts (`type: 'bar'`).
        final e = widget.value.expr;
        final current = e is ExprLiteral && e.value is String ? e.value! as String : null;
        return _Dropdown(
          value: sp.enumValues.contains(current) ? current : null,
          items: sp.enumValues,
          label: (x) => choiceLabel(sp.name, x),
          onChanged: (x) => _set(x == null ? null : DartWriter.string(x)),
        );
      case PropType.numberList:
        final e = widget.value.expr;
        final numbers = e is ExprList && e.elements.every((x) => x is ExprLiteral && x.value is num)
            ? [for (final x in e.elements) (x as ExprLiteral).value! as num]
            : null;
        if (e != null && numbers == null) {
          return _ExpressionField(
            source: e.source,
            onSubmit: (s) => _set(s),
            onUseFixed: () => _set('const []'),
          );
        }
        return SyncedTextField(
          value: (numbers ?? const <num>[]).map((n) => DartWriter.number(n)).join('\n'),
          maxLines: 8,
          hint: tr('Um por linha'),
          onChanged: (t) => _set(
            'const [${[for (final l in t.split(RegExp(r'[\n;]')))
              if (num.tryParse(l.trim().replaceAll(',', '.')) case final n?) DartWriter.number(n)].join(', ')}]',
            debounce: true,
          ),
        );
      case PropType.stringList:
        // Texts typed one per line; a list that isn't plain texts (translated
        // or from a variable) is edited as code.
        final e = widget.value.expr;
        final items =
            e is ExprList && e.elements.every((x) => x is ExprLiteral && x.value is String)
            ? [for (final x in e.elements) (x as ExprLiteral).value! as String]
            : null;
        if (e != null && items == null) {
          return _ExpressionField(
            source: e.source,
            onSubmit: (s) => _set(s),
            onUseFixed: () => _set('const []'),
          );
        }
        return SyncedTextField(
          value: (items ?? const <String>[]).join('\n'),
          maxLines: 6,
          hint: tr('Uma por linha'),
          onChanged: (t) => _set(
            stringListCode([
              for (final l in t.split('\n'))
                if (l.trim().isNotEmpty) l.trim(),
            ]),
            debounce: true,
          ),
        );
      case PropType.size:
        final sz = val is Size ? val : null;
        String code(num? w, num? h) =>
            'Size(${DartWriter.number(w ?? 0)}, ${DartWriter.number(h ?? 0)})';
        return Row(
          children: [
            Expanded(
              child: NumberField(
                value: sz?.width,
                hint: S.width,
                onChanged: (w) => _set(code(w, sz?.height), debounce: true),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: NumberField(
                value: sz?.height,
                hint: tr('Altura'),
                onChanged: (h) => _set(code(sz?.width, h), debounce: true),
              ),
            ),
          ],
        );
      case PropType.blur:
        final src = widget.value.expr?.source ?? '';
        double sigma(String axis) =>
            double.tryParse(RegExp('$axis:\\s*([\\d.]+)').firstMatch(src)?[1] ?? '') ?? 0;
        final x = sigma('sigmaX'), y = sigma('sigmaY');
        String code(double a, double b) =>
            'ImageFilter.blur(sigmaX: ${DartWriter.number(a)}, sigmaY: ${DartWriter.number(b)})';
        return Row(
          children: [
            Text('X', style: TextStyle(fontSize: 12, color: LoomColors.of(context).textMuted)),
            const SizedBox(width: 6),
            Expanded(
              child: NumberField(
                value: x,
                onChanged: (v) => _set(code((v ?? 0).toDouble(), y), debounce: true),
              ),
            ),
            const SizedBox(width: 10),
            Text('Y', style: TextStyle(fontSize: 12, color: LoomColors.of(context).textMuted)),
            const SizedBox(width: 6),
            Expanded(
              child: NumberField(
                value: y,
                onChanged: (v) => _set(code(x, (v ?? 0).toDouble()), debounce: true),
              ),
            ),
          ],
        );
    }
  }
}

class _Dropdown extends StatelessWidget {
  const _Dropdown({required this.value, required this.items, required this.onChanged, this.label});
  final String? value;
  final List<String> items;

  /// Name shown for an item (Portuguese/English, not the Dart name).
  final String Function(String)? label;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
    initialValue: value,
    isDense: true,
    isExpanded: true,
    style: Theme.of(context).textTheme.bodyMedium!.copyWith(fontSize: 12),
    decoration: const InputDecoration(),
    hint: Text(tr('padrão'), style: TextStyle(fontSize: 12)),
    items: [for (final i in items) DropdownMenuItem(value: i, child: Text(label?.call(i) ?? i))],
    onChanged: onChanged,
  );
}

class _ExpressionField extends StatefulWidget {
  const _ExpressionField({required this.source, required this.onSubmit, this.onUseFixed});
  final String source;
  final ValueChanged<String> onSubmit;
  final VoidCallback? onUseFixed;

  @override
  State<_ExpressionField> createState() => _ExpressionFieldState();
}

class _ExpressionFieldState extends State<_ExpressionField> {
  String? _error;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: SyncedTextField(
            value: widget.source,
            monospace: true,
            maxLines: 3,
            errorText: _error,
            onChanged: (_) {},
            onSubmitted: (t) {
              if (parseExpression(t) == null) {
                setState(() => _error = S.invalidCode);
                return;
              }
              setState(() => _error = null);
              widget.onSubmit(t.trim());
            },
          ),
        ),
        if (widget.onUseFixed != null)
          IconButton(
            tooltip: tr('Usar um valor fixo'),
            visualDensity: VisualDensity.compact,
            icon: const Icon(TablerIcons.pencil, size: 15),
            onPressed: widget.onUseFixed,
          ),
      ],
    );
  }
}

/// Free expression editing for props outside the schema.
class _ExprPropRow extends StatelessWidget {
  const _ExprPropRow({
    super.key,
    required this.label,
    required this.source,
    required this.onSet,
    this.hint,
  });
  final String label;
  final String? source;
  final String? hint;
  final ValueChanged<String?> onSet;

  @override
  Widget build(BuildContext context) => FieldRow(
    label: label,
    onReset: source == null ? null : () => onSet(null),
    child: _ExpressionField(source: source ?? hint ?? '', onSubmit: onSet),
  );
}

class EdgeInsetsEditor extends StatefulWidget {
  const EdgeInsetsEditor({super.key, required this.value, required this.onChanged});
  final EdgeInsets? value;
  final ValueChanged<EdgeInsets?> onChanged;

  @override
  State<EdgeInsetsEditor> createState() => _EdgeInsetsEditorState();
}

class _EdgeInsetsEditorState extends State<EdgeInsetsEditor> {
  late int _mode = _detect(widget.value);

  static int _detect(EdgeInsets? e) {
    if (e == null) return 0;
    if (e.left == e.right && e.top == e.bottom && e.left == e.top) return 0;
    if (e.left == e.right && e.top == e.bottom) return 1;
    return 2;
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.value ?? EdgeInsets.zero;
    Widget num(String hint, double v, EdgeInsets Function(double) f) => Expanded(
      child: Padding(
        padding: const EdgeInsets.only(right: 4),
        child: NumberField(
          value: v,
          hint: hint,
          onChanged: (n) => widget.onChanged(f((n ?? 0).toDouble())),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<int>(
          segments: [
            ButtonSegment(
              value: 0,
              label: Text(S.all, style: TextStyle(fontSize: 10.5)),
              tooltip: S.all,
            ),
            ButtonSegment(
              value: 1,
              label: Text('H / V', style: TextStyle(fontSize: 10.5)),
              tooltip: S.symmetric,
            ),
            ButtonSegment(
              value: 2,
              label: Text(tr('4 lados'), style: TextStyle(fontSize: 10.5)),
              tooltip: S.individual,
            ),
          ],
          selected: {_mode},
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity(horizontal: -4, vertical: -4)),
          onSelectionChanged: (s) => setState(() => _mode = s.first),
        ),
        const SizedBox(height: 4),
        Row(
          children: switch (_mode) {
            0 => [num(S.all, e.left, (v) => EdgeInsets.all(v))],
            1 => [
              num('H', e.left, (v) => EdgeInsets.symmetric(horizontal: v, vertical: e.top)),
              num('V', e.top, (v) => EdgeInsets.symmetric(horizontal: e.left, vertical: v)),
            ],
            _ => [
              num(tr('E'), e.left, (v) => e.copyWith(left: v)),
              num(tr('T'), e.top, (v) => e.copyWith(top: v)),
              num(tr('D'), e.right, (v) => e.copyWith(right: v)),
              num(tr('B'), e.bottom, (v) => e.copyWith(bottom: v)),
            ],
          },
        ),
      ],
    );
  }
}

/// 3×3 grid of the nine alignments.
class AlignmentEditor extends StatelessWidget {
  const AlignmentEditor({super.key, required this.value, required this.onChanged});
  final Alignment? value;
  final ValueChanged<Alignment> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final names = DartWriter.alignments;
    final list = names.values.toList();
    return Align(
      alignment: Alignment.centerLeft,
      child: SizedBox(
        width: 78,
        height: 78,
        child: GridView.count(
          crossAxisCount: 3,
          mainAxisSpacing: 3,
          crossAxisSpacing: 3,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (var i = 0; i < 9; i++)
              Tooltip(
                message: names.keys.elementAt(i),
                child: InkWell(
                  onTap: () => onChanged(list[i]),
                  child: Container(
                    decoration: BoxDecoration(
                      color: value == list[i] ? LoomColors.of(context).accent : c.bg,
                      borderRadius: BorderRadius.circular(3),
                      border: Border.all(color: c.border),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Values of a theme text style for the editor: what its `.override(…)`
/// sets (theme colors resolved from the project palette).
TextStyle _themeStyleValue(BuildContext context, ThemeTextStyle ts) =>
    _styleOfArgs(context, ts.override?.named ?? const <String, LoomExpr>{}, 'lineHeight');

/// A `TextStyle(...)` whose fields can't all be evaluated (a theme color like
/// `AppTheme.of(context).secondaryText`): each field read on its own.
TextStyle _styleOfArgs(BuildContext context, Map<String, LoomExpr> named, String heightKey) {
  final colors = _panelColors(context);
  double? numOf(String k) => switch (named[k]) {
    final e? => switch (evalExpr(e, EvalEnv())) {
      final num n => n.toDouble(),
      _ => null,
    },
    null => null,
  };
  final colorSrc = named['color']?.source.replaceAll(RegExp(r'\s'), '');
  final color = colorSrc == null
      ? null
      : colors[colorSrc] ?? evalAs<Color>(named['color'], EvalEnv());
  return TextStyle(
    fontSize: numOf('fontSize'),
    letterSpacing: numOf('letterSpacing'),
    height: numOf(heightKey),
    color: color,
    fontStyle: (named['fontStyle']?.source ?? '').contains('FontStyle.italic')
        ? FontStyle.italic
        : null,
  );
}

/// `AppTheme.of(context).primary`, `AppColors.primary`: a theme color.
final _themeColorRef = RegExp(r'^\w+\.of\(context\)\.\w+$|^AppColors\.\w+$');

class _TextStyleEditor extends StatelessWidget {
  const _TextStyleEditor({
    required this.style,
    required this.expr,
    required this.theme,
    required this.onField,
    this.themeStyle,
    this.onBase,
  });
  final TextStyle? style;
  final LoomExpr? expr;
  final ThemeData theme;
  final void Function(String key, String? src) onField;

  /// FlutterFlow theme style being edited (fields go into `.override`).
  final ThemeTextStyle? themeStyle;
  final ValueChanged<String>? onBase;

  @override
  Widget build(BuildContext context) {
    final named = expr is ExprCall ? (expr! as ExprCall).named : const <String, LoomExpr>{};
    final ts = themeStyle;
    String? weightName;
    final w = named['fontWeight']?.source;
    if (w != null && RegExp(r'^FontWeight\.\w+$').hasMatch(w.trim())) {
      weightName = w.split('.').last;
    }
    final heightKey = ts != null ? 'lineHeight' : 'height';
    // A field that holds a variable or a condition (`AppState().tamanho`)
    // is shown by name; a fixed one keeps its editor and the {} button.
    Widget field(
      String label,
      String key,
      String type,
      Widget fixed, {
      required bool bound,
      List<(String, String)> choices = const [],
    }) {
      void set(String code) => onField(key, code.trim().isEmpty ? null : code);
      return FieldRow(
        label: label,
        labelWidth: 70,
        onReset: bound ? () => onField(key, null) : null,
        child: bound
            ? ValuePickerField(
                value: named[key]!.source,
                type: type,
                choices: choices,
                onChanged: set,
              )
            : Row(
                children: [
                  Expanded(child: fixed),
                  ValuePickerField(
                    value: '',
                    type: type,
                    iconOnly: true,
                    choices: choices,
                    onChanged: set,
                  ),
                ],
              ),
      );
    }

    bool numBound(String key, double? value) => named[key] != null && value == null;
    final colorSrc = named['color']?.source.replaceAll(RegExp(r'\s'), '');
    final italicSrc = named['fontStyle']?.source.trim();
    const weights = ['w100', 'w200', 'w300', 'normal', 'w500', 'w600', 'bold', 'w800', 'w900'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (ts != null)
          FieldRow(
            label: tr('Estilo do tema'),
            labelWidth: 70,
            child: _Dropdown(
              value: ts.base,
              items: [if (!themeTextStyleNames.contains(ts.base)) ts.base, ...themeTextStyleNames],
              onChanged: (x) {
                if (x != null && x != ts.base) onBase?.call(x);
              },
            ),
          ),
        if (ts == null && expr != null && expr is! ExprCall)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              expr!.source,
              style: const TextStyle(
                fontSize: 10.5,
                fontFamily: loomMono,
                fontFamilyFallback: loomMonoFallback,
                color: Loom.violet,
              ),
            ),
          ),
        field(
          S.fontSize,
          'fontSize',
          'double',
          NumberField(
            value: style?.fontSize,
            onChanged: (n) => onField('fontSize', n == null ? null : DartWriter.number(n)),
          ),
          bound: numBound('fontSize', style?.fontSize),
        ),
        field(
          S.fontWeight,
          'fontWeight',
          'FontWeight',
          _Dropdown(
            value: weightName,
            items: weights,
            label: (x) => enumValueLabel('FontWeight', x),
            onChanged: (x) => onField('fontWeight', x == null ? null : 'FontWeight.$x'),
          ),
          bound: w != null && weightName == null,
          choices: [for (final x in weights) ('FontWeight.$x', enumValueLabel('FontWeight', x))],
        ),
        field(
          S.color,
          'color',
          'Color',
          // Not set: the color the text inherits from the theme.
          Consumer(
            builder: (context, ref, _) {
              final inherited = colorSrc == null ? _inheritedTextColor(theme) : null;
              return ColorChip(
                color: style?.color ?? inherited,
                label: switch (colorSrc) {
                  null => tr('padrão do tema'),
                  final c when ts != null || _themeColorRef.hasMatch(c) => themeColorLabel(c),
                  final c => c,
                },
                onTap: () async {
                  final r = await pickColor(
                    context,
                    initial: style?.color ?? inherited,
                    projectTheme: theme,
                  );
                  if (r != null) onField('color', r);
                },
              );
            },
          ),
          bound: colorSrc != null && style?.color == null,
        ),
        field(
          S.italic,
          'fontStyle',
          'FontStyle',
          Align(
            alignment: Alignment.centerLeft,
            child: LoomSwitch(
              value: style?.fontStyle == FontStyle.italic,
              onChanged: (b) => onField('fontStyle', b ? 'FontStyle.italic' : null),
            ),
          ),
          bound: italicSrc != null && !RegExp(r'^FontStyle\.(italic|normal)$').hasMatch(italicSrc),
          choices: [('FontStyle.normal', tr('Normal')), ('FontStyle.italic', S.italic)],
        ),
        field(
          S.lineHeight,
          heightKey,
          'double',
          NumberField(
            value: style?.height,
            // FlutterFlow's override() calls it lineHeight.
            onChanged: (n) => onField(heightKey, n == null ? null : DartWriter.number(n)),
          ),
          bound: numBound(heightKey, style?.height),
        ),
        field(
          S.letterSpacing,
          'letterSpacing',
          'double',
          NumberField(
            value: style?.letterSpacing,
            onChanged: (n) => onField('letterSpacing', n == null ? null : DartWriter.number(n)),
          ),
          bound: numBound('letterSpacing', style?.letterSpacing),
        ),
      ],
    );
  }
}

/// The color a text without its own color takes: the body text color of
/// [t], the theme the canvas shows (the dark one in the dark preview).
Color? _inheritedTextColor(ThemeData t) => t.textTheme.bodyMedium?.color ?? t.colorScheme.onSurface;

/// The project's theme colors as the canvas shows them now: their dark
/// values in the dark preview, the light ones otherwise.
Map<String, Color> _panelColors(BuildContext context) {
  final c = ProviderScope.containerOf(context, listen: false);
  final ctrl = c.read(editorProvider.notifier);
  final colors = ctrl.projectColors;
  if (!(c.read(canvasProvider).dark && ctrl.darkModeEnabled)) return colors;
  return {...colors, ...ctrl.projectDarkColors};
}

class _BorderEditor extends StatelessWidget {
  const _BorderEditor({
    required this.color,
    required this.width,
    required this.theme,
    required this.onChanged,
  });
  final Color? color;
  final double? width;
  final ThemeData theme;
  final void Function(Color, double) onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: ColorChip(
          color: color,
          label: color == null ? '—' : DartWriter.color(color!),
          onTap: () async {
            final r = await pickColor(context, initial: color, projectTheme: theme);
            final col = r == null ? null : evalAs<Color>(parseExpression(r), EvalEnv(theme: theme));
            if (col != null) onChanged(col, width ?? 1);
          },
        ),
      ),
      const SizedBox(width: 4),
      SizedBox(
        width: 52,
        child: NumberField(
          value: width,
          hint: S.width,
          onChanged: (n) => onChanged(color ?? Colors.black, (n ?? 1).toDouble()),
        ),
      ),
    ],
  );
}

class _ShadowEditor extends StatelessWidget {
  const _ShadowEditor({required this.shadow, required this.theme, required this.onChanged});
  final BoxShadow? shadow;
  final ThemeData theme;
  final ValueChanged<BoxShadow> onChanged;

  @override
  Widget build(BuildContext context) {
    final s =
        shadow ?? const BoxShadow(color: Color(0x33000000), blurRadius: 8, offset: Offset(0, 2));
    return Row(
      children: [
        Expanded(
          child: ColorChip(
            color: shadow?.color,
            label: shadow == null ? '—' : DartWriter.color(s.color),
            onTap: () async {
              final r = await pickColor(context, initial: s.color, projectTheme: theme);
              final col = r == null
                  ? null
                  : evalAs<Color>(parseExpression(r), EvalEnv(theme: theme));
              if (col != null) {
                onChanged(BoxShadow(color: col, blurRadius: s.blurRadius, offset: s.offset));
              }
            },
          ),
        ),
        const SizedBox(width: 4),
        SizedBox(
          width: 44,
          child: NumberField(
            value: shadow?.blurRadius,
            hint: S.blur,
            onChanged: (n) => onChanged(
              BoxShadow(color: s.color, blurRadius: (n ?? 0).toDouble(), offset: s.offset),
            ),
          ),
        ),
        const SizedBox(width: 4),
        SizedBox(
          width: 40,
          child: NumberField(
            value: shadow?.offset.dy,
            hint: 'Y',
            onChanged: (n) => onChanged(
              BoxShadow(
                color: s.color,
                blurRadius: s.blurRadius,
                offset: Offset(0, (n ?? 0).toDouble()),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _GradientEditor extends StatelessWidget {
  const _GradientEditor({required this.gradient, required this.theme, required this.onChanged});
  final LinearGradient? gradient;
  final ThemeData theme;
  final void Function(List<Color>, Alignment, Alignment) onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = gradient?.colors ?? const [Color(0xFF22D3EE), Color(0xFF2563EB)];
    final begin = gradient?.begin is Alignment
        ? gradient!.begin as Alignment
        : Alignment.centerLeft;
    final end = gradient?.end is Alignment ? gradient!.end as Alignment : Alignment.centerRight;
    final vertical = begin == Alignment.topCenter;
    Future<void> pick(int i) async {
      final r = await pickColor(context, initial: colors[i], projectTheme: theme);
      final col = r == null ? null : evalAs<Color>(parseExpression(r), EvalEnv(theme: theme));
      if (col == null) return;
      final next = [...colors]..[i] = col;
      onChanged(next, begin, end);
    }

    return Row(
      children: [
        for (var i = 0; i < colors.length && i < 2; i++) ...[
          Expanded(
            child: ColorChip(
              color: gradient == null ? null : colors[i],
              label: i == 0 ? S.begin : S.end,
              onTap: () => pick(i),
            ),
          ),
          const SizedBox(width: 4),
        ],
        Tooltip(
          message: vertical ? S.vertical : S.horizontal,
          child: IconButton(
            icon: Icon(
              vertical ? TablerIcons.switch_vertical : TablerIcons.arrows_left_right,
              size: 16,
            ),
            onPressed: () => onChanged(
              colors,
              vertical ? Alignment.centerLeft : Alignment.topCenter,
              vertical ? Alignment.centerRight : Alignment.bottomCenter,
            ),
          ),
        ),
      ],
    );
  }
}

/// Code of an opaque / structural node: shown here, edited in the code
/// window (the whole widget, with highlighting and room to work).
class _CodeNodeEditor extends ConsumerWidget {
  const _CodeNodeEditor({required this.node, required this.source});
  final LoomNode node;
  final String source;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LoomColors.of(context);
    final code = node.span.of(source);
    final lines = code.split('\n');
    final preview = lines.length > 12 ? '${lines.take(12).join('\n')}\n…' : code;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(S.opaqueCode, style: TextStyle(fontSize: 11, color: c.textMuted)),
          const SizedBox(height: 6),
          InkWell(
            onTap: () => _open(context, ref),
            borderRadius: BorderRadius.circular(6),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: c.surface2,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: c.border),
              ),
              child: Text(
                preview,
                style: monoStyle(size: 11.5, color: c.text),
                maxLines: 13,
                overflow: TextOverflow.fade,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              onPressed: () => _open(context, ref),
              icon: const Icon(TablerIcons.code, size: 16),
              label: Text(tr('Abrir no editor de código')),
            ),
          ),
        ],
      ),
    );
  }

  void _open(BuildContext context, WidgetRef ref) {
    final ctrl = ref.read(editorProvider.notifier);
    if (ref.read(editorProvider).selectedId != node.id) ctrl.select(node.id);
    openSelectionInCode(ref);
  }
}

/// The inspector category shown (kept while the selection changes).
final inspectorTabProvider = NotifierProvider<InspectorTabNotifier, InspectorTab>(
  InspectorTabNotifier.new,
);

class InspectorTabNotifier extends Notifier<InspectorTab> {
  @override
  InspectorTab build() => InspectorTab.style;

  void set(InspectorTab tab) => state = tab;
}

IconData inspectorTabIcon(InspectorTab t) => switch (t) {
  InspectorTab.layout => LoomIcons.layoutTab,
  InspectorTab.style => LoomIcons.style,
  InspectorTab.data => LoomIcons.data,
  InspectorTab.actions => LoomIcons.actions,
  InspectorTab.advanced => LoomIcons.advanced,
};

String inspectorTabLabel(InspectorTab t) => switch (t) {
  InspectorTab.layout => S.layout,
  InspectorTab.style => S.style,
  InspectorTab.data => tr('Dados'),
  InspectorTab.actions => S.actions,
  InspectorTab.advanced => tr('Avançado'),
};

/// The widget's custom name (FlutterFlow's widget name), shown in the tree
/// and in the state it keeps (`emailTextController`).
class _WidgetNameField extends StatefulWidget {
  const _WidgetNameField({super.key, required this.name, required this.onSet});
  final String name;
  final ValueChanged<String> onSet;

  @override
  State<_WidgetNameField> createState() => _WidgetNameFieldState();
}

class _WidgetNameFieldState extends State<_WidgetNameField> {
  late final _text = TextEditingController(text: widget.name);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _save();
    });
  }

  void _save() {
    if (_text.text.trim() != widget.name) widget.onSet(_text.text.trim());
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: TextField(
        controller: _text,
        focusNode: _focus,
        style: monoStyle(size: 12),
        decoration: InputDecoration(
          isDense: true,
          hintText: tr('Nome do widget'),
          prefixIcon: Icon(TablerIcons.tag, size: 16, color: c.textMuted),
          prefixIconConstraints: const BoxConstraints(minWidth: 30),
        ),
        onSubmitted: (_) => _save(),
      ),
    );
  }
}
