import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/edits/action_flow.dart';
import '../../core/edits/action_outputs.dart';
import '../../core/codec/dart_writer.dart';
import '../../core/codec/material_names.dart' show materialColors;
import '../../core/edits/actions_codec.dart';
import '../../core/edits/extra_actions.dart';
import '../../core/edits/local_db_actions.dart';
import '../../core/database/local_db.dart' show LocalDbTable, localDbTypes;
import '../../core/project/stripe_payments.dart';
import '../../core/edits/params.dart';
import '../../core/edits/condition_codec.dart';
import '../../core/edits/data_binding.dart' show flatCode;
import '../../core/edits/text_combine.dart';
import '../../core/edits/date_format.dart';
import '../../core/edits/flow_vars.dart';
import '../../core/edits/typed_value.dart';
import '../../core/i18n/translations.dart' show languageName;
import '../../core/project/permissions.dart' show permissionLabel;
import '../../core/model/loom_expr.dart' show ExprConditional, ExprLiteral;
import 'date_format_dialog.dart';
import 'search_picker.dart';
import '../../core/api/api_codec.dart' show ApiCallDef;
import '../../core/model/loom_node.dart';
import '../../core/supabase/supabase_codec.dart';
import '../../core/parser/dart_parser.dart';
import '../editor/editor_controller.dart';
import '../editor/widgets.dart';
import '../properties/asset_sound_picker.dart';
import '../tree/tree_panel.dart' show nodeTitle;
import '../properties/color_picker.dart' show ColorChip, pickColor;
import '../properties/params_section.dart' show showAddParamDialog;

import '../../app/i18n.dart';

/// One trigger edited in the flow editor.
class FlowEntry {
  FlowEntry({
    required this.label,
    required this.flow,
    required this.onSave,
    this.onDelete,
    this.isNew = false,
    this.focus,
  });
  final String label;
  final ActionFlow flow;

  /// Block selected when the editor opens (the one with a problem).
  final FlowNode? focus;
  final void Function(ActionFlow flow) onSave;
  final VoidCallback? onDelete;
  bool isNew;
  bool dirty = false;
}

/// Opens the Action Flow Editor. [addable] lists triggers that can still be
/// created (label → entry factory).
Future<void> showFlowEditor(
  BuildContext context, {
  required String subtitle,
  required List<FlowEntry> entries,
  int initial = 0,
  Map<String, FlowEntry Function()> addable = const {},
}) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => Dialog(
    insetPadding: const EdgeInsets.all(36),
    child: _FlowEditor(subtitle: subtitle, entries: entries, initial: initial, addable: addable),
  ),
);

/// `_model.emailTextController` → `email` (how a field reads in a block).
String stateFieldLabel(String code) => code
    .replaceFirst('_model.', '')
    .replaceFirst(RegExp(r'(Text)?Controller\d*$|FocusNode\d*$'), '');

/// Where pages keep their Scaffold key (FlutterFlow's `scaffoldKey`).
const scaffoldKeyOwner = 'scaffoldKey.currentState!';

String stepKindLabel(StepKind k) => switch (k) {
  StepKind.navigate => tr('Navegar para'),
  StepKind.back => S.stepBack,
  StepKind.appState => tr('Atualizar estado do app'),
  StepKind.pageState => tr('Atualizar estado da página'),
  StepKind.bottomSheet => tr('Abrir Bottom Sheet'),
  StepKind.rebuild => tr('Atualizar tela'),
  StepKind.unfocus => tr('Fechar teclado'),
  StepKind.customAction => tr('Ação personalizada'),
  StepKind.cancelTimer => tr('Parar ação periódica'),
  StepKind.wait => tr('Esperar (delay)'),
  StepKind.supabase => tr('Consulta Supabase'),
  StepKind.apiCall => tr('Chamada de API'),
  StepKind.auth => tr('Autenticação'),
  StepKind.themeMode => tr('Modo claro / escuro'),
  StepKind.language => tr('Trocar idioma'),
  StepKind.permission => tr('Pedir permissão'),
  StepKind.validateForm => tr('Validar formulário'),
  StepKind.snackbar => S.stepSnackbar,
  StepKind.dialog => S.stepDialog,
  StepKind.openUrl => S.stepUrl,
  StepKind.print => S.stepPrint,
  StepKind.custom => S.stepCustom,
  StepKind.clipboard => tr('Copiar para a área de transferência'),
  StepKind.haptic => tr('Vibração'),
  StepKind.drawer => tr('Menu lateral (Drawer)'),
  StepKind.hideSnackbar => tr('Esconder SnackBar'),
  StepKind.confirmDialog => tr('Diálogo de confirmação'),
  StepKind.datePicker => tr('Escolher data / hora'),
  StepKind.focus => tr('Focar campo de texto'),
  StepKind.fieldText => tr('Definir / limpar texto do campo'),
  StepKind.resetForm => tr('Limpar formulário'),
  StepKind.contact => tr('E-mail / ligar / SMS'),
  StepKind.closeApp => tr('Fechar o app'),
  StepKind.timer => tr('Controlar cronômetro'),
  StepKind.stripe => tr('Pagamento com Stripe'),
  StepKind.push => tr('Notificação push'),
  StepKind.scroll => tr('Rolar a tela'),
  StepKind.goToIndex => tr('Mudar aba / slide'),
  StepKind.share => tr('Compartilhar'),
  StepKind.signature => tr('Limpar assinatura'),
  StepKind.pickImage => tr('Escolher imagem / tirar foto'),
  StepKind.uploadFile => tr('Enviar arquivo (Supabase Storage)'),
  StepKind.downloadFile => tr('Baixar arquivo'),
  StepKind.localDb => tr('Banco local (offline)'),
  StepKind.biometrics => tr('Confirmar com biometria (Face ID / digital)'),
  StepKind.location => tr('Pegar a localização'),
  StepKind.sound => tr('Tocar som'),
  StepKind.animate => tr('Animar widget'),
};

IconData _kindIcon(StepKind k) => switch (k) {
  StepKind.navigate => TablerIcons.external_link,
  StepKind.back => TablerIcons.arrow_left,
  StepKind.appState => TablerIcons.braces,
  StepKind.pageState => TablerIcons.app_window,
  StepKind.bottomSheet => TablerIcons.arrow_bar_to_up,
  StepKind.rebuild => TablerIcons.refresh,
  StepKind.unfocus => TablerIcons.keyboard_hide,
  StepKind.customAction => TablerIcons.bolt,
  StepKind.cancelTimer => TablerIcons.clock_off,
  StepKind.wait => TablerIcons.hourglass,
  StepKind.supabase => TablerIcons.database,
  StepKind.apiCall => TablerIcons.api,
  StepKind.auth => TablerIcons.key,
  StepKind.themeMode => TablerIcons.moon,
  StepKind.language => TablerIcons.language,
  StepKind.permission => TablerIcons.shield_check,
  StepKind.validateForm => TablerIcons.checklist,
  StepKind.snackbar => TablerIcons.message_circle,
  StepKind.dialog => TablerIcons.app_window,
  StepKind.openUrl => TablerIcons.link,
  StepKind.print => TablerIcons.terminal_2,
  StepKind.custom => TablerIcons.code,
  StepKind.clipboard => TablerIcons.copy,
  StepKind.haptic => TablerIcons.device_mobile_vibration,
  StepKind.drawer => TablerIcons.layout_sidebar_left_collapse,
  StepKind.hideSnackbar => TablerIcons.message_off,
  StepKind.confirmDialog => TablerIcons.help_circle,
  StepKind.datePicker => TablerIcons.calendar_event,
  StepKind.focus => TablerIcons.focus_centered,
  StepKind.fieldText => TablerIcons.notes,
  StepKind.resetForm => TablerIcons.reload,
  StepKind.contact => TablerIcons.address_book,
  StepKind.closeApp => TablerIcons.logout,
  StepKind.timer => TablerIcons.clock_hour_4,
  StepKind.stripe => TablerIcons.credit_card,
  StepKind.push => TablerIcons.bell_ringing,
  StepKind.scroll => TablerIcons.switch_vertical,
  StepKind.goToIndex => TablerIcons.browser,
  StepKind.share => TablerIcons.share,
  StepKind.signature => TablerIcons.writing,
  StepKind.pickImage => TablerIcons.camera_plus,
  StepKind.uploadFile => TablerIcons.cloud_upload,
  StepKind.downloadFile => TablerIcons.download,
  StepKind.localDb => TablerIcons.device_sd_card,
  StepKind.biometrics => TablerIcons.fingerprint,
  StepKind.location => TablerIcons.current_location,
  StepKind.sound => TablerIcons.volume,
  StepKind.animate => TablerIcons.wave_sine,
};

class _FlowEditor extends ConsumerStatefulWidget {
  const _FlowEditor({
    required this.subtitle,
    required this.entries,
    required this.initial,
    required this.addable,
  });
  final String subtitle;
  final List<FlowEntry> entries;
  final int initial;
  final Map<String, FlowEntry Function()> addable;

  @override
  ConsumerState<_FlowEditor> createState() => _FlowEditorState();
}

class _FlowEditorState extends ConsumerState<_FlowEditor> {
  late final List<FlowEntry> _entries = [...widget.entries];
  late int _index = widget.initial.clamp(0, (_entries.length - 1).clamp(0, 1 << 20));
  late FlowNode? _selected = _entry?.focus;
  String? _error;

  FlowEntry? get _entry => _entries.isEmpty ? null : _entries[_index];

  /// A new periodic block: FlutterFlow's InstantTimer kept in the model, or a
  /// plain Timer.periodic elsewhere.
  FlowPeriodic _newPeriodic() {
    final ff = ref.read(editorProvider.notifier).isFlutterFlowProject;
    return FlowPeriodic(
      target: ff ? '_model.instantTimer' : '',
      intervalMs: '1000',
      startImmediately: ff,
      flutterFlow: ff,
    );
  }

  /// A new action of [k] with FlutterFlow defaults when the project is one.
  ActionStep _newStep(StepKind k) {
    final ctrl = ref.read(editorProvider.notifier);
    return switch (k) {
      StepKind.navigate ||
      StepKind.back ||
      StepKind.rebuild => ActionStep(k, named: ctrl.isFlutterFlowProject),
      StepKind.appState => ActionStep(k, stateClass: ctrl.appStateClass ?? 'AppState'),
      StepKind.wait => ActionStep(k, title: 'milliseconds', value: '1000'),
      StepKind.auth => ActionStep(k, title: AuthOp.signIn.name, named: ctrl.isFlutterFlowProject),
      StepKind.themeMode => ActionStep(k, title: 'dark', named: ctrl.isFlutterFlowProject),
      StepKind.validateForm => ActionStep(k, field: ctrl.pageForms.firstOrNull?.$2 ?? ''),
      StepKind.permission => ActionStep(
        k,
        field: ctrl.requestablePermissions.firstOrNull?.$1 ?? '',
      ),
      StepKind.language => ActionStep(
        k,
        title: (ctrl.translations?.languages ?? const ['en']).skip(1).firstOrNull ?? 'en',
        named: ctrl.isFlutterFlowProject,
      ),
      StepKind.cancelTimer => ActionStep(
        k,
        field: ctrl.isFlutterFlowProject ? '_model.instantTimer' : '',
      ),
      StepKind.bottomSheet => ActionStep(
        StepKind.bottomSheet,
        named: ctrl.isFlutterFlowProject,
        options: const {
          'isScrollControlled': 'true',
          'backgroundColor': 'Colors.transparent',
          'enableDrag': 'false',
          'constraints': fullWidthSheet,
        },
      ),
      StepKind.haptic => ActionStep(k, title: 'lightImpact'),
      StepKind.sound => ActionStep(k, title: 'play'),
      StepKind.animate => ActionStep(
        k,
        title: 'play',
        field: ctrl.actionAnimations.firstOrNull?.$1 ?? '',
      ),
      StepKind.drawer => ActionStep(k, title: 'openDrawer', field: scaffoldKeyOwner),
      StepKind.confirmDialog => ActionStep(
        k,
        title: tr('Confirmar'),
        text: tr('Tem certeza?'),
        extra: tr('Cancelar'),
        code: tr('Confirmar'),
      ),
      StepKind.datePicker => ActionStep(k, title: 'date'),
      StepKind.focus => ActionStep(
        k,
        field: ctrl.pageTextFields.map((f) => f.focusNode).nonNulls.firstOrNull ?? '',
      ),
      StepKind.fieldText => ActionStep(
        k,
        title: 'set',
        field: ctrl.pageTextFields.firstOrNull?.controller ?? '',
      ),
      StepKind.resetForm => ActionStep(k, field: ctrl.pageForms.firstOrNull?.$2 ?? ''),
      StepKind.contact => ActionStep(k, title: 'mailto'),
      StepKind.push => ActionStep(k, title: 'permission'),
      StepKind.pickImage => ActionStep(k, title: 'gallery'),
      StepKind.biometrics => ActionStep(k, code: defaultBiometricReason),
      // FlutterFlow projects get FlutterFlow's LatLng (its maps use it).
      StepKind.location => ActionStep(k, title: ctrl.isFlutterFlowProject ? 'latlng' : ''),
      StepKind.signature => ActionStep(k, field: ctrl.pageSignatures.firstOrNull?.$2 ?? ''),
      StepKind.scroll => ActionStep(
        k,
        title: 'top',
        field: ctrl.pageScrollViews.firstOrNull?.code ?? '',
      ),
      StepKind.goToIndex => ActionStep(
        k,
        title: 'next',
        field: ctrl.pageIndexControllers.firstOrNull?.$2 ?? '',
      ),
      StepKind.stripe => ActionStep(k, field: ctrl.stripeConfig?.products.firstOrNull?.id ?? ''),
      StepKind.timer => ActionStep(k, title: 'start', field: ctrl.pageTimers.firstOrNull?.$2 ?? ''),
      _ => ActionStep(k),
    };
  }

  /// Outputs named in [flow] that are not saved in the model yet, so later
  /// steps can already use them.
  List<FlowVar> _pendingOutputs(ActionFlow flow) {
    final ctrl = ref.read(editorProvider.notifier);
    final returns = {for (final a in ctrl.customActions()) a.name: a.returnType};
    return [
      for (final st in outputSteps(flowSteps(flow.nodes)))
        FlowVar(
          VarGroup.output,
          outputFieldOf(st.value)!,
          outputType(st, actionReturns: returns),
          st.value.trim(),
          note: '// $actionOutputMarker [${outputSource(st)}] action.',
        ),
      // The current item of each loop block.
      for (final (item, type) in _loopItems(flow.nodes, ctrl.flowVariables()))
        FlowVar(VarGroup.item, trf('Item atual ({0})', [item]), type, item),
    ];
  }

  /// (variable, type) of every loop in [nodes]; the type comes from the
  /// list's own (`List<String>` → `String`).
  static List<(String, String)> _loopItems(List<FlowNode> nodes, List<FlowVar> vars) => [
    for (final n in nodes)
      ...switch (n) {
        FlowLoop() => [
          (
            n.item,
            RegExp(r'^List<(.+)>\??$').firstMatch(
                  vars.where((v) => v.code == n.list.trim()).firstOrNull?.type ?? '',
                )?[1] ??
                'dynamic',
          ),
          ..._loopItems(n.body, vars),
        ],
        FlowCondition() => [..._loopItems(n.then, vars), ..._loopItems(n.otherwise, vars)],
        FlowPeriodic() => _loopItems(n.body, vars),
        FlowParallel() => [for (final b in n.branches) ..._loopItems(b, vars)],
        _ => const <(String, String)>[],
      },
  ];

  void _changed() => setState(() {
    _entry?.dirty = true;
    _error = null;
  });

  void _save() {
    final e = _entry;
    if (e == null) return;
    final code = buildFlowClosure(e.flow);
    if (parseExpression(code) == null) {
      setState(
        () => _error = tr('O fluxo gerou código inválido. Confira os blocos de código/condições.'),
      );
      return;
    }
    e.onSave(e.flow);
    setState(() {
      e.dirty = false;
      e.isNew = false;
    });
  }

  Future<bool> _confirmClose() async {
    if (!_entries.any((e) => e.dirty)) return true;
    return confirm2(
      context,
      tr('Descartar alterações?'),
      tr('Há fluxos com alterações não salvas.'),
    );
  }

  static Future<bool> confirm2(BuildContext context, String title, String body) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(S.cancel)),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(S.discard)),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final e = _entry;
    return SizedBox(
      width: 1300,
      height: 760,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c.border)),
            ),
            child: Row(
              children: [
                const Icon(TablerIcons.hierarchy_2, size: 20),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Editor de fluxo de ações'),
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                    Text(widget.subtitle, style: TextStyle(fontSize: 11.5, color: c.textMuted)),
                  ],
                ),
                const Spacer(),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Text(_error!, style: const TextStyle(color: Loom.error, fontSize: 12)),
                  ),
                if (e != null && e.dirty)
                  FilledButton.icon(
                    key: const ValueKey('flow-save'),
                    onPressed: _save,
                    icon: const Icon(TablerIcons.check, size: 16),
                    label: Text(tr('Salvar')),
                  ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: () async {
                    if (await _confirmClose() && context.mounted) Navigator.pop(context);
                  },
                  child: Text(S.close),
                ),
              ],
            ),
          ),
          Expanded(
            child: _PendingOutputs(
              vars: e == null ? const [] : _pendingOutputs(e.flow),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _triggers(c),
                  Container(width: 1, color: c.border),
                  Expanded(
                    child: e == null
                        ? Center(
                            child: Text(
                              tr('Adicione um gatilho para começar.'),
                              style: TextStyle(color: c.textMuted),
                            ),
                          )
                        : Container(
                            color: c.bg,
                            child: _FlowCanvas(
                              key: ObjectKey(e),
                              flow: e.flow,
                              selected: _selected,
                              onSelect: (n) => setState(() => _selected = n),
                              onChanged: _changed,
                              newStep: _newStep,
                              newPeriodic: _newPeriodic,
                            ),
                          ),
                  ),
                  Container(width: 1, color: c.border),
                  SizedBox(width: 330, child: _properties(c)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _triggers(LoomColors c) {
    return SizedBox(
      width: 240,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 8, 8),
            child: Row(
              children: [
                Text(
                  tr('GATILHOS'),
                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: c.textMuted),
                ),
                const Spacer(),
                if (widget.addable.isNotEmpty)
                  PopupMenuButton<String>(
                    popUpAnimationStyle: LoomMotion.popupStyle,
                    tooltip: tr('Adicionar gatilho'),
                    icon: Icon(
                      TablerIcons.square_plus,
                      color: LoomColors.of(context).textSecondary,
                      size: 22,
                    ),
                    itemBuilder: (_) => [
                      for (final k in widget.addable.keys)
                        if (!_entries.any((x) => x.label == k))
                          PopupMenuItem(value: k, height: 30, child: Text(k)),
                    ],
                    onSelected: (k) => setState(() {
                      _entries.add(widget.addable[k]!());
                      _index = _entries.length - 1;
                      _selected = null;
                    }),
                  ),
              ],
            ),
          ),
          for (var i = 0; i < _entries.length; i++)
            InkWell(
              onTap: () => setState(() {
                _index = i;
                _selected = null;
              }),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                padding: const EdgeInsets.fromLTRB(10, 9, 4, 9),
                decoration: BoxDecoration(
                  color: i == _index ? c.surface2 : null,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  children: [
                    Icon(TablerIcons.bolt, size: 15, color: LoomColors.of(context).textMuted),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${_entries[i].label}${_entries[i].dirty ? ' •' : ''}',
                        style: TextStyle(
                          fontWeight: i == _index ? FontWeight.w700 : FontWeight.w400,
                        ),
                      ),
                    ),
                    if (_entries[i].onDelete != null && !_entries[i].isNew)
                      IconButton(
                        tooltip: S.removeAction,
                        icon: const Icon(TablerIcons.trash, size: 16),
                        onPressed: () {
                          _entries[i].onDelete!();
                          setState(() {
                            _entries.removeAt(i);
                            _index = 0;
                            _selected = null;
                          });
                        },
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _properties(LoomColors c) {
    final n = _selected;
    Widget title(String t, IconData icon) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Icon(icon, size: 16, color: LoomColors.of(context).textSecondary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(t, style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    return ListView(
      padding: const EdgeInsets.all(14),
      children: switch (n) {
        null => [
          Text(
            tr(
              'Clique num bloco para editar.\nUse os botões + entre os blocos para inserir ações, '
              'condições ou "parar".',
            ),
            style: TextStyle(color: c.textMuted),
          ),
        ],
        FlowStop() => [
          title(tr('Parar'), TablerIcons.player_stop),
          Text(tr('Encerra o fluxo aqui (return;).'), style: TextStyle(color: c.textMuted)),
        ],
        FlowPeriodic() => [
          title(tr('Ação periódica'), TablerIcons.clock_hour_4),
          _PeriodicFields(node: n, onChanged: _changed),
        ],
        FlowLoop() => [
          title(tr('Repetir para cada item'), TablerIcons.repeat),
          _LoopFields(node: n, onChanged: _changed),
        ],
        FlowParallel() => [
          title(tr('Ações em paralelo'), TablerIcons.hierarchy_2),
          Text(
            tr(
              'Os ramos rodam ao mesmo tempo e o fluxo segue quando todos terminam. '
              '"Parar" dentro de um ramo encerra só aquele ramo.',
            ),
            style: TextStyle(color: c.textMuted),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < n.branches.length; i++)
            Row(
              children: [
                const ListDot(active: false),
                const SizedBox(width: 8),
                Expanded(child: Text(trf('Ação {0}', [i + 1]))),
                Text(
                  n.branches[i].length == 1
                      ? tr('1 bloco')
                      : trf('{0} blocos', [n.branches[i].length]),
                  style: monoStyle(color: c.textMuted),
                ),
                IconButton(
                  tooltip: S.remove,
                  icon: const Icon(TablerIcons.x, size: 15),
                  onPressed: n.branches.length <= 2
                      ? null
                      : () {
                          n.branches.removeAt(i);
                          _changed();
                        },
                ),
              ],
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () {
                n.branches.add([]);
                _changed();
              },
              child: Text(tr('+ Adicionar ação paralela')),
            ),
          ),
        ],
        FlowCondition() => [
          title(tr('Definir condição'), TablerIcons.arrows_split_2),
          _ConditionEditor(
            read: () => n.condition,
            write: (v) => n.condition = v,
            identity: n,
            onChanged: _changed,
          ),
        ],
        FlowAction() => [
          title(tr('Definir ação'), _kindIcon(n.step.kind)),
          DropdownButtonFormField<StepKind>(
            key: ValueKey(n),
            initialValue: n.step.kind,
            isExpanded: true,
            decoration: InputDecoration(labelText: tr('Ação')),
            items: [
              for (final (_, kinds) in _kindGroups)
                for (final k in kinds)
                  if (k == n.step.kind ? null : unavailableReason(ref, k) case final why)
                    DropdownMenuItem(
                      value: k,
                      enabled: why == null,
                      child: Row(
                        children: [
                          Icon(_kindIcon(k), size: 15, color: why == null ? null : c.textDim),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  stepKindLabel(k),
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: why == null ? null : c.textDim),
                                ),
                                if (why != null)
                                  Text(
                                    why,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 10.5, color: c.textDim),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
            ],
            onChanged: (k) {
              if (k == null || k == n.step.kind) return;
              n.step = _newStep(k);
              _changed();
            },
          ),
          const SizedBox(height: 4),
          _StepFields(
            step: n.step,
            onChanged: (s) {
              n.step = s;
              _changed();
            },
          ),
        ],
      },
    );
  }
}

/// The block tree, drawn top-down with connected true/false branches.
/// Mouse wheel pans (Shift = horizontal), Ctrl + wheel zooms, drag pans.
class _FlowCanvas extends StatefulWidget {
  const _FlowCanvas({
    super.key,
    required this.flow,
    required this.selected,
    required this.onSelect,
    required this.onChanged,
    required this.newStep,
    required this.newPeriodic,
  });
  final ActionFlow flow;
  final FlowNode? selected;
  final ValueChanged<FlowNode?> onSelect;
  final VoidCallback onChanged;
  final ActionStep Function(StepKind kind) newStep;
  final FlowPeriodic Function() newPeriodic;

  @override
  State<_FlowCanvas> createState() => _FlowCanvasState();
}

class _FlowCanvasState extends State<_FlowCanvas> {
  final _view = TransformationController();
  final _contentKey = GlobalKey();
  Size _viewport = Size.zero;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _fit());
  }

  @override
  void dispose() {
    _view.dispose();
    super.dispose();
  }

  double get _scale => _view.value.getMaxScaleOnAxis();

  /// Top-centred, shrunk if the flow is wider than the view.
  void _fit() {
    if (!mounted) return;
    final size = (_contentKey.currentContext?.findRenderObject() as RenderBox?)?.size;
    if (size == null || _viewport == Size.zero) return;
    final s = (_viewport.width / size.width).clamp(0.4, 1.0);
    setState(() {
      _view.value = Matrix4.identity()
        ..translateByDouble((_viewport.width - size.width * s) / 2, 0, 0, 1)
        ..scaleByDouble(s, s, 1, 1);
    });
  }

  void _zoom(double factor, [Offset? focal]) {
    final f = focal ?? _viewport.center(Offset.zero);
    final s = (_scale * factor).clamp(0.3, 2.0) / _scale;
    setState(() {
      _view.value = Matrix4.identity()
        ..translateByDouble(f.dx, f.dy, 0, 1)
        ..scaleByDouble(s, s, 1, 1)
        ..translateByDouble(-f.dx, -f.dy, 0, 1)
        ..multiply(_view.value);
    });
  }

  void _pan(Offset d) => setState(() {
    _view.value = Matrix4.identity()
      ..translateByDouble(d.dx, d.dy, 0, 1)
      ..multiply(_view.value);
  });

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        _viewport = box.biggest;
        return Stack(
          children: [
            Positioned.fill(
              child: Listener(
                onPointerSignal: (e) {
                  if (e is! PointerScrollEvent) return;
                  // Wheel zooms around the cursor (drag pans); Shift/Ctrl
                  // + wheel scroll sideways / vertically.
                  if (HardwareKeyboard.instance.isShiftPressed) {
                    _pan(Offset(-e.scrollDelta.dy, 0));
                  } else if (HardwareKeyboard.instance.isControlPressed) {
                    _pan(Offset(0, -e.scrollDelta.dy));
                  } else if (e.scrollDelta.dy != 0) {
                    _zoom(e.scrollDelta.dy < 0 ? 1.1 : 1 / 1.1, e.localPosition);
                  }
                },
                child: InteractiveViewer(
                  transformationController: _view,
                  constrained: false,
                  scaleEnabled: false,
                  boundaryMargin: const EdgeInsets.all(double.infinity),
                  child: Padding(
                    key: _contentKey,
                    padding: const EdgeInsets.all(32),
                    child: _column(widget.flow.nodes, root: true),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 12,
              bottom: 12,
              child: Container(
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: c.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: tr('Diminuir zoom'),
                      icon: const Icon(TablerIcons.minus, size: 16),
                      onPressed: () => _zoom(1 / 1.2),
                    ),
                    SizedBox(
                      width: 44,
                      child: Text(
                        '${(_scale * 100).round()}%',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    IconButton(
                      tooltip: tr('Aumentar zoom'),
                      icon: const Icon(TablerIcons.plus, size: 16),
                      onPressed: () => _zoom(1.2),
                    ),
                    IconButton(
                      tooltip: tr('Centralizar'),
                      icon: const Icon(TablerIcons.focus_2, size: 16),
                      onPressed: _fit,
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// A vertical sequence: + block + block ... +. Branch columns stretch a
  /// line to their bottom so they meet the join bar.
  /// Key of each condition's VERDADEIRO branch (its width places the join bar).
  static final _leftKeys = Expando<GlobalKey>();

  /// Block numbers ("Ação 3"), counted in drawing order.
  int _actionNo = 0, _condNo = 0;

  Widget _column(List<FlowNode> list, {bool root = false}) {
    final children = <Widget>[];
    if (root) {
      _actionNo = 0;
      _condNo = 0;
      children.add(_startChip());
    }
    for (var i = 0; i < list.length; i++) {
      children.add(
        _AddButton(
          onAdd: (n) => _insert(list, i, n),
          newStep: widget.newStep,
          newPeriodic: widget.newPeriodic,
        ),
      );
      children.add(_block(list, i));
    }
    final ends = list.isNotEmpty && list.last is FlowStop;
    if (!ends) {
      children.add(
        _AddButton(
          onAdd: (n) => _insert(list, list.length, n),
          newStep: widget.newStep,
          newPeriodic: widget.newPeriodic,
        ),
      );
    }
    if (root && !ends) children.add(_endDot());
    return Column(mainAxisSize: MainAxisSize.min, children: children);
  }

  void _insert(List<FlowNode> list, int i, FlowNode n) {
    list.insert(i, n);
    widget.onSelect(n);
    widget.onChanged();
  }

  Widget _startChip() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
    decoration: BoxDecoration(
      color: Loom.violet.withValues(alpha: 0.2),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(
      tr('Início'),
      style: TextStyle(fontSize: 11.5, color: Loom.violet, fontWeight: FontWeight.w600),
    ),
  );

  Widget _endDot() => Container(
    width: 14,
    height: 14,
    decoration: BoxDecoration(color: Loom.error.withValues(alpha: 0.85), shape: BoxShape.circle),
    child: const Icon(TablerIcons.x, size: 10, color: Colors.white),
  );

  Widget _block(List<FlowNode> list, int i) {
    final n = list[i];
    void move(int d) {
      final j = i + d;
      if (j < 0 || j >= list.length) return;
      list.insert(j, list.removeAt(i));
      widget.onChanged();
    }

    final card = _BlockCard(
      node: n,
      number: switch (n) {
        FlowCondition() => ++_condNo,
        FlowAction() || FlowPeriodic() || FlowParallel() || FlowLoop() => ++_actionNo,
        FlowStop() => 0,
      },
      selected: identical(n, widget.selected),
      onTap: () => widget.onSelect(n),
      onUp: i > 0 ? () => move(-1) : null,
      onDown: i < list.length - 1 ? () => move(1) : null,
      onDelete: () {
        list.removeAt(i);
        widget.onSelect(null);
        widget.onChanged();
      },
    );
    if (n is FlowPeriodic) {
      // The repeated actions hang under the block, like a branch.
      final c = LoomColors.of(context);
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          card,
          const _Line(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: c.accent.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              trf('REPETE A CADA {0} ms', [n.intervalMs]),
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: c.accent),
            ),
          ),
          Container(
            margin: const EdgeInsets.only(top: 4),
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            decoration: BoxDecoration(
              border: Border.all(color: c.accent.withValues(alpha: 0.35)),
              borderRadius: BorderRadius.circular(10),
            ),
            child: _column(n.body),
          ),
        ],
      );
    }
    if (n is FlowLoop) {
      // The repeated actions hang under the block, like the periodic one.
      final c = LoomColors.of(context);
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          card,
          const _Line(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: c.accent.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              tr('PARA CADA ITEM'),
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: c.accent),
            ),
          ),
          Container(
            margin: const EdgeInsets.only(top: 4),
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            decoration: BoxDecoration(
              border: Border.all(color: c.accent.withValues(alpha: 0.35)),
              borderRadius: BorderRadius.circular(10),
            ),
            child: _column(n.body),
          ),
        ],
      );
    }
    if (n is FlowParallel) return _parallel(card, n);
    if (n is! FlowCondition) return card;
    bool stops(List<FlowNode> l) => l.isNotEmpty && l.last is FlowStop;
    final thenStops = stops(n.then), elseStops = stops(n.otherwise);
    Widget branch(String label, Color color, List<FlowNode> nodes, bool first, bool joins) =>
        CustomPaint(
          painter: _BranchPainter(first: first),
          child: Padding(
            key: first ? (_leftKeys[n] ??= GlobalKey()) : null,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Column(
              children: [
                const _Line(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color),
                  ),
                ),
                _column(nodes),
                // Runs down to the join bar (not after "Parar").
                if (joins) ...[
                  const Expanded(child: _Line(height: 0)),
                  const _Line(height: 12),
                ] else ...[
                  const Spacer(),
                  const SizedBox(height: 12),
                ],
              ],
            ),
          ),
        );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        card,
        const _Line(height: 10),
        IntrinsicHeight(
          child: CustomPaint(
            painter: _JoinPainter(
              left: _leftKeys[n] ??= GlobalKey(),
              thenJoins: !thenStops,
              elseJoins: !elseStops,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                branch(tr('VERDADEIRO'), Loom.success, n.then, true, !thenStops),
                branch(
                  tr('FALSO'),
                  LoomColors.of(context).textMuted,
                  n.otherwise,
                  false,
                  !elseStops,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// FlutterFlow-like parallel actions: the branches side by side, split
  /// under the block and joined again below them.
  Widget _parallel(Widget card, FlowParallel n) {
    final c = LoomColors.of(context);
    final count = n.branches.length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        card,
        const _Line(height: 10),
        IntrinsicHeight(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < count; i++)
                CustomPaint(
                  painter: _ParallelPainter(first: i == 0, last: i == count - 1),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Column(
                      children: [
                        const _Line(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: c.accent.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            trf('AÇÃO {0}', [i + 1]),
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: c.accent,
                            ),
                          ),
                        ),
                        _column(n.branches[i]),
                        const Expanded(child: _Line(height: 0)),
                        const _Line(height: 12),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Split and join bars of one parallel branch: from its centre towards its
/// siblings (full width for the middle ones).
class _ParallelPainter extends CustomPainter {
  _ParallelPainter({required this.first, required this.last});
  final bool first;
  final bool last;

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.width / 2;
    final a = first ? mid - 1 : 0.0, b = last ? mid + 1 : size.width;
    canvas.drawLine(Offset(a, 1), Offset(b, 1), _linePaint);
    canvas.drawLine(Offset(a, size.height - 1), Offset(b, size.height - 1), _linePaint);
  }

  @override
  bool shouldRepaint(_ParallelPainter old) => old.first != first || old.last != last;
}

/// Split bar at the top of a branch, from its centre towards its sibling.
class _BranchPainter extends CustomPainter {
  _BranchPainter({required this.first});
  final bool first;

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.width / 2;
    final (a, b) = first ? (mid - 1, size.width) : (0.0, mid + 1);
    canvas.drawLine(Offset(a, 1), Offset(b, 1), _linePaint);
  }

  @override
  bool shouldRepaint(_BranchPainter old) => old.first != first;
}

final _linePaint = Paint()
  ..color = Loom.violet.withValues(alpha: 0.8)
  ..strokeWidth = 2;

/// Join bar under both branches: links the branches that continue to the
/// point where the flow goes on (the centre of the pair).
class _JoinPainter extends CustomPainter {
  _JoinPainter({required this.left, required this.thenJoins, required this.elseJoins});
  final GlobalKey left;
  final bool thenJoins;
  final bool elseJoins;

  @override
  void paint(Canvas canvas, Size size) {
    if (!thenJoins && !elseJoins) return;
    final lw =
        (left.currentContext?.findRenderObject() as RenderBox?)?.size.width ?? size.width / 2;
    final c1 = lw / 2, c2 = lw + (size.width - lw) / 2, mid = size.width / 2;
    final a = thenJoins ? c1 - 1 : mid - 1;
    final b = elseJoins ? c2 + 1 : mid + 1;
    final y = size.height - 1;
    canvas.drawLine(Offset(a, y), Offset(b, y), _linePaint);
  }

  @override
  bool shouldRepaint(_JoinPainter old) => true;
}

class _Line extends StatelessWidget {
  const _Line({this.height = 12});
  final double height;

  @override
  Widget build(BuildContext context) =>
      Container(width: 2, height: height, color: Loom.violet.withValues(alpha: 0.8));
}

/// Action groups of the "+" menu, as in FlutterFlow's action list.
final _kindGroups = <(String, List<StepKind>)>[
  (tr('NAVEGAÇÃO'), [StepKind.navigate, StepKind.back]),
  (tr('ESTADO'), [StepKind.appState, StepKind.pageState, StepKind.rebuild]),
  (
    'INTERFACE',
    [
      StepKind.bottomSheet,
      StepKind.snackbar,
      StepKind.dialog,
      StepKind.unfocus,
      StepKind.themeMode,
      StepKind.language,
      StepKind.permission,
      StepKind.validateForm,
      StepKind.confirmDialog,
      StepKind.datePicker,
      StepKind.hideSnackbar,
      StepKind.drawer,
      StepKind.scroll,
      StepKind.goToIndex,
      StepKind.animate,
    ],
  ),
  (
    tr('CAMPOS E FORMULÁRIOS'),
    [StepKind.fieldText, StepKind.focus, StepKind.resetForm, StepKind.signature],
  ),
  (
    tr('APARELHO'),
    [
      StepKind.clipboard,
      StepKind.share,
      StepKind.haptic,
      StepKind.sound,
      StepKind.contact,
      StepKind.biometrics,
      StepKind.location,
      StepKind.closeApp,
    ],
  ),
  (
    tr('DADOS'),
    [
      StepKind.supabase,
      StepKind.localDb,
      StepKind.apiCall,
      StepKind.pickImage,
      StepKind.uploadFile,
      StepKind.downloadFile,
    ],
  ),
  (tr('NOTIFICAÇÕES'), [StepKind.push]),
  (tr('AUTENTICAÇÃO'), [StepKind.auth]),
  ('TEMPO', [StepKind.wait, StepKind.cancelTimer, StepKind.timer]),
  ('OUTROS', [StepKind.customAction, StepKind.openUrl, StepKind.print, StepKind.custom]),
];

/// Why an action can't be used in this project (shown dimmed in the menus),
/// or null when it can.
String? unavailableReason(WidgetRef ref, StepKind k) {
  final ctrl = ref.read(editorProvider.notifier);
  return switch (k) {
    StepKind.appState when (ctrl.appState?.vars ?? const []).isEmpty => tr(
      'Crie variáveis em Dados › Variáveis do app',
    ),
    StepKind.bottomSheet when ref.read(editorProvider).components.isEmpty => tr(
      'O projeto não tem componentes',
    ),
    StepKind.supabase when ctrl.supabaseConfig == null => tr(
      'Configure o Supabase na aba Banco de dados',
    ),
    StepKind.apiCall when ctrl.apiCalls.isEmpty => tr('Crie uma chamada na aba API'),
    StepKind.customAction when ctrl.customActions().isEmpty => tr(
      'O projeto não tem ações personalizadas',
    ),
    StepKind.auth when !ctrl.authEnabled => tr('Ative a autenticação na aba Banco de dados'),
    StepKind.themeMode when !ctrl.darkModeEnabled => tr('Ative o modo escuro na aba Tema'),
    StepKind.validateForm when ctrl.pageForms.isEmpty => tr(
      'Adicione um Formulário à tela (aba Adicionar)',
    ),
    StepKind.permission when ctrl.requestablePermissions.isEmpty => tr(
      'Ative permissões em Configurações do app › Permissões',
    ),
    StepKind.language when (ctrl.translations?.languages.length ?? 0) < 2 => tr(
      'Adicione idiomas em Configurações do app › Idiomas',
    ),
    StepKind.drawer when !ctrl.pageHasDrawer => tr(
      'A página não tem menu lateral (Drawer) no Scaffold',
    ),
    StepKind.focus ||
    StepKind.fieldText when ctrl.pageTextFields.isEmpty => tr('Adicione um campo de texto à tela'),
    StepKind.resetForm when ctrl.pageForms.isEmpty => tr(
      'Adicione um Formulário à tela (aba Adicionar)',
    ),
    StepKind.localDb when ctrl.localDbSchema == null => tr(
      'Crie o banco local na aba Banco de dados',
    ),
    StepKind.uploadFile when ctrl.supabaseConfig == null => tr(
      'Configure o Supabase na aba Banco de dados',
    ),
    StepKind.signature when ctrl.pageSignatures.isEmpty => tr(
      'Adicione uma Assinatura à tela (aba Adicionar)',
    ),
    StepKind.scroll when ctrl.pageScrollViews.isEmpty => tr('A tela não tem área com rolagem'),
    StepKind.goToIndex when ctrl.pageIndexControllers.isEmpty => tr(
      'Adicione Abas ou um Carrossel à tela (aba Adicionar)',
    ),
    StepKind.push when ctrl.pushConfig == null => tr(
      'Ative em Configurações do app › Notificações push',
    ),
    StepKind.timer when ctrl.pageTimers.isEmpty => tr(
      'Adicione um Cronômetro à tela (aba Adicionar)',
    ),
    _ => null,
  };
}

class _AddButton extends ConsumerWidget {
  const _AddButton({required this.onAdd, required this.newStep, required this.newPeriodic});
  final ValueChanged<FlowNode> onAdd;
  final ActionStep Function(StepKind kind) newStep;
  final FlowPeriodic Function() newPeriodic;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      const _Line(height: 8),
      Tooltip(
        message: tr('Inserir bloco'),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () async {
            final v = await showSearchPicker<Object>(
              context,
              title: tr('Inserir bloco'),
              hint: tr('Pesquisar ação'),
              sections: [
                for (final (group, kinds) in _kindGroups)
                  (
                    group,
                    [
                      for (final k in kinds)
                        if (k == StepKind.auth)
                          for (final o in AuthOp.values)
                            PickItem<Object>(
                              o,
                              o.label,
                              icon: _kindIcon(k),
                              unavailable: unavailableReason(ref, k),
                            )
                        else
                          PickItem<Object>(
                            k,
                            stepKindLabel(k),
                            icon: _kindIcon(k),
                            unavailable: unavailableReason(ref, k),
                          ),
                    ],
                  ),
                (
                  tr('Controle'),
                  [
                    PickItem<Object>(
                      'if',
                      tr('Condição (se / senão)'),
                      icon: TablerIcons.arrows_split_2,
                      iconColor: Loom.warning,
                      keywords: 'if else se',
                    ),
                    PickItem<Object>(
                      'periodic',
                      tr('Ação periódica (repetir)'),
                      icon: TablerIcons.clock_hour_4,
                      keywords: 'timer loop',
                    ),
                    PickItem<Object>(
                      'parallel',
                      tr('Ações em paralelo'),
                      icon: TablerIcons.hierarchy_2,
                      keywords: 'future wait',
                    ),
                    PickItem<Object>(
                      'loop',
                      tr('Repetir para cada item'),
                      icon: TablerIcons.repeat,
                      keywords: 'loop for lista laço',
                    ),
                    PickItem<Object>(
                      'stop',
                      tr('Parar fluxo'),
                      icon: TablerIcons.player_stop,
                      iconColor: Loom.error,
                      keywords: 'return',
                    ),
                  ],
                ),
              ],
            );
            if (v == null) return;
            onAdd(switch (v) {
              'if' => FlowCondition(''),
              'periodic' => newPeriodic(),
              'parallel' => FlowParallel(),
              'loop' => FlowLoop(),
              StepKind k => FlowAction(newStep(k)),
              AuthOp o => FlowAction(newStep(StepKind.auth).copyWith(title: o.name)),
              _ => FlowStop(),
            });
          },
          child: Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              color: LoomColors.of(context).surface2,
              shape: BoxShape.circle,
              border: Border.all(color: Loom.violet),
            ),
            child: const Icon(TablerIcons.plus, size: 13, color: Loom.violet),
          ),
        ),
      ),
      const _Line(height: 8),
    ],
  );
}

/// Accent text of an action card (`expirou`, `tela = 4`, `processo`).
String _stepDetail(ActionStep s) => switch (s.kind) {
  StepKind.navigate ||
  StepKind.bottomSheet => s.page == null ? 'escolha…' : widgetDisplayName(s.page!, '_widget.dart'),
  StepKind.appState || StepKind.pageState =>
    s.allUpdates.isEmpty
        ? tr('escolha a variável')
        : [
            for (final u in s.allUpdates)
              switch (u.mode) {
                UpdateMode.set => '${u.field} = ${prettyExpr(u.value)}',
                UpdateMode.increment => '${u.field} + ${prettyExpr(u.value)}',
                UpdateMode.decrement => '${u.field} − ${prettyExpr(u.value)}',
                UpdateMode.toggle => trf('alternar {0}', [u.field]),
                UpdateMode.addToList => trf('{0}: adicionar {1}', [u.field, prettyExpr(u.value)]),
                UpdateMode.removeFromList => trf('{0}: remover {1}', [
                  u.field,
                  prettyExpr(u.value),
                ]),
                UpdateMode.removeAtIndex => trf('{0}: remover a posição {1}', [
                  u.field,
                  prettyExpr(u.value),
                ]),
              },
          ].join(' · '),
  StepKind.cancelTimer => prettyExpr(s.field),
  StepKind.wait => waitLabel(s),
  StepKind.custom => s.code.trim().split('\n').first,
  StepKind.dialog => s.title,
  StepKind.customAction => s.field.isEmpty ? tr('escolha a ação') : s.field,
  StepKind.apiCall => s.field.isEmpty ? tr('escolha a API') : apiCallLabel(s.field),
  StepKind.supabase =>
    '${SupaOp.of(s.title).label} · ${s.field.isNotEmpty ? s.field : (s.page ?? 'escolha a tabela')}',
  StepKind.auth => AuthOp.of(s.title).label,
  StepKind.themeMode => themeModeLabel(s.title),
  StepKind.language => languageName(s.title),
  StepKind.permission => permissionLabel(s.field),
  StepKind.validateForm => s.field.replaceFirst('_model.', ''),
  StepKind.back || StepKind.rebuild || StepKind.unfocus => '',
  StepKind.clipboard => prettyExpr(s.code),
  StepKind.haptic =>
    '${tr(hapticKinds[s.title] ?? 'Leve')}${s.extra == motorHaptic ? ' · ${tr('motor')}' : ''}',
  StepKind.sound => s.title == 'stop' ? tr('parar a música') : s.text.split('/').last,
  StepKind.animate => tr(animateOps[s.title] ?? 'Tocar a animação'),
  StepKind.drawer => tr(drawerOps[s.title] ?? 'Abrir o menu lateral'),
  StepKind.hideSnackbar || StepKind.closeApp => '',
  StepKind.confirmDialog => s.title,
  StepKind.datePicker => s.title == 'time' ? tr('Hora') : tr('Data'),
  StepKind.focus || StepKind.resetForm => stateFieldLabel(s.field),
  StepKind.fieldText =>
    s.title == 'clear'
        ? trf('limpar {0}', [stateFieldLabel(s.field)])
        : '${stateFieldLabel(s.field)} = ${prettyExpr(s.code)}',
  StepKind.contact => '${tr(contactSchemes[s.title] ?? 'Enviar e-mail')} ${s.text}',
  StepKind.scroll =>
    '${s.title == 'bottom' ? tr('fim') : tr('topo')} · ${stateFieldLabel(s.field)}',
  StepKind.goToIndex =>
    '${tr(indexOps[s.title] ?? '')}${s.title == 'go' ? ' ${prettyExpr(s.code)}' : ''}',
  StepKind.share => prettyExpr(s.code),
  StepKind.signature => stateFieldLabel(s.field),
  StepKind.pickImage => s.title == 'camera' ? tr('câmera') : tr('galeria'),
  StepKind.uploadFile => '${s.text} · ${prettyExpr(s.code)}',
  StepKind.downloadFile => prettyExpr(s.code),
  StepKind.localDb => '${localDbOps[s.title] ?? s.title} · ${s.field}',
  StepKind.biometrics => prettyExpr(s.code),
  StepKind.location => s.value.trim().isEmpty ? '' : '→ ${stateFieldLabel(s.value)}',
  StepKind.push => s.text.isEmpty ? tr(pushOps[s.title] ?? '') : s.text,
  StepKind.stripe => s.title == 'portal' ? tr('portal do cliente') : s.field,
  StepKind.timer => '${tr(timerOps[s.title] ?? 'Iniciar')} · ${stateFieldLabel(s.field)}',
  _ => s.text,
};

class _BlockCard extends StatelessWidget {
  const _BlockCard({
    required this.node,
    required this.number,
    required this.selected,
    required this.onTap,
    required this.onDelete,
    this.onUp,
    this.onDown,
  });
  final FlowNode node;
  final int number;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final VoidCallback? onUp;
  final VoidCallback? onDown;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final (caption, kind, icon, color, detail) = switch (node) {
      FlowAction(:final step) => (
        trf('Ação {0}', [number]),
        stepKindLabel(step.kind),
        _kindIcon(step.kind),
        step.kind == StepKind.custom ? c.textMuted : LoomColors.of(context).textSecondary,
        _stepDetail(step),
      ),
      FlowCondition(:final condition) => (
        trf('Ação condicional {0}', [number]),
        condition.trim().isEmpty ? tr('defina a condição') : prettyExpr(condition),
        TablerIcons.arrows_split_2,
        Loom.warning,
        '',
      ),
      FlowStop() => (tr('Fim'), tr('Parar fluxo'), TablerIcons.player_stop, Loom.error, ''),
      FlowParallel(:final branches) => (
        trf('Ação {0}', [number]),
        tr('Ações em paralelo'),
        TablerIcons.hierarchy_2,
        LoomColors.of(context).accent,
        trf('{0} ramos ao mesmo tempo', [branches.length]),
      ),
      FlowLoop(:final list) => (
        trf('Ação {0}', [number]),
        tr('Repetir para cada item'),
        TablerIcons.repeat,
        LoomColors.of(context).accent,
        prettyExpr(list),
      ),
      FlowPeriodic() => (
        trf('Ação {0}', [number]),
        tr('Ação periódica'),
        TablerIcons.clock_hour_4,
        LoomColors.of(context).accent,
        'a cada ${(node as FlowPeriodic).intervalMs} ms',
      ),
    };
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 230,
        padding: const EdgeInsets.fromLTRB(10, 6, 2, 7),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: selected ? LoomColors.of(context).accent : c.borderStrong,
            width: 1,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(caption, style: TextStyle(fontSize: 10, color: c.textMuted)),
                  Text(
                    kind,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  if (detail.isNotEmpty)
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color:
                            node is FlowAction && (node as FlowAction).step.kind == StepKind.custom
                            ? c.textMuted
                            : LoomColors.of(context).accent,
                        fontFamily:
                            node is FlowAction && (node as FlowAction).step.kind == StepKind.custom
                            ? loomMono
                            : null,
                      ),
                    ),
                ],
              ),
            ),
            PopupMenuButton<int>(
              popUpAnimationStyle: LoomMotion.popupStyle,
              icon: const Icon(TablerIcons.dots_vertical, size: 15),
              padding: EdgeInsets.zero,
              itemBuilder: (_) => [
                PopupMenuItem(value: -1, enabled: onUp != null, height: 30, child: Text(S.moveUp)),
                PopupMenuItem(
                  value: 1,
                  enabled: onDown != null,
                  height: 30,
                  child: Text(S.moveDown),
                ),
                PopupMenuItem(value: 0, height: 30, child: Text(S.remove)),
              ],
              onSelected: (v) => switch (v) {
                -1 => onUp?.call(),
                1 => onDown?.call(),
                _ => onDelete(),
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Value picker: variables, functions or a fixed value instead of typing code.

IconData _groupIcon(VarGroup g) => switch (g) {
  VarGroup.item => TablerIcons.list,
  VarGroup.appState => TablerIcons.braces,
  VarGroup.page => TablerIcons.app_window,
  VarGroup.output => TablerIcons.logout,
  VarGroup.query => TablerIcons.database,
  VarGroup.api => TablerIcons.cloud_download,
  VarGroup.auth => TablerIcons.key,
  VarGroup.widget => TablerIcons.typography,
  VarGroup.param || VarGroup.componentParam => TablerIcons.login_2,
  VarGroup.global => TablerIcons.world,
  VarGroup.function => TablerIcons.math_function,
};

/// Shows a value as a chip (`App State › online`); click to pick another
/// variable, a function, a fixed value or to write code.
class _ValuePicker extends ConsumerWidget {
  const _ValuePicker({
    required this.value,
    required this.onChanged,
    this.hint = 'Escolher valor',
    this.groups = VarGroup.values,
    this.targetType,
    this.iconOnly = false,
    this.choices = const [],
  });
  final String value;
  final ValueChanged<String> onChanged;
  final String hint;
  final List<VarGroup> groups;
  final bool iconOnly;

  /// Fixed values offered by name (an enum's: `TextAlign.center` →
  /// "Centro"), each `(code, label)`.
  final List<(String, String)> choices;

  /// Type of what receives the value (`bool` → items read with `!`).
  final String? targetType;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LoomColors.of(context);
    final saved = ref.read(editorProvider.notifier).flowVariables();
    final vars = [
      ...saved,
      for (final o in _PendingOutputs.of(context))
        if (!saved.any((v) => v.code == o.code)) o,
    ];
    final t = value.trim();
    // Code split over lines (`row` then `?.campo`) matches as written in one.
    const flat = flatCode;
    final ft = flat(t);
    final match = vars.where((v) => flat(v.code) == ft).firstOrNull;
    // `_model.lista?.firstOrNull?.nome` → "Saídas de ações › lista › primeiro item › nome".
    final base =
        match ??
        vars
            .where(
              (v) => ft.startsWith(flat(v.code)) && _isAccess(ft.substring(flat(v.code).length)),
            )
            .firstOrNull;
    final date = readDateFormat(t);
    final dateVar = date == null ? null : vars.where((v) => v.code == date.date).firstOrNull;
    final type = targetType ?? '';
    final kind = valueKindOf(type);
    final clear = clearValueCode(type);
    final literalText = _stringOf(t);
    // What receives the value is a date: dates go in as they are (no text
    // format), plus "in N days" and a fixed day.
    final dateTarget = RegExp(r'^DateTime\??$').hasMatch(type.replaceAll(' ', ''));
    final shown = dateTarget
        ? [
            for (final v in vars)
              if (RegExp(r'^DateTime\??$').hasMatch(v.type)) v,
          ]
        : [
            // Only what fits (no texts for a chart's numbers).
            for (final v in vars)
              if (varFitsType(v.type, type)) v,
          ];
    final dateLabel = dateTarget ? _dateValueLabel(t, vars) : null;
    // FlutterFlow's "Combine Text": texts and values in one string.
    final combined = t.isEmpty ? null : combinedTextOf(t);
    // FlutterFlow's "Conditional Value": `cond ? a : b`.
    final cond = t.isEmpty ? null : conditionalValueOf(t);
    String partLabel(TextPart p) => p.isValue
        ? '[${vars.where((v) => flat(v.code) == flat(p.code!)).firstOrNull?.name ?? prettyExpr(p.code!)}]'
        : p.text;
    String valueLabel(String code) {
      final v = vars.where((v) => flat(v.code) == flat(code)).firstOrNull;
      final ch = choices.where((c) => flat(c.$1) == flat(code)).firstOrNull;
      return v?.name ?? ch?.$2 ?? _stringOf(code) ?? prettyExpr(code);
    }

    final choice = choices.where((c) => flat(c.$1) == ft).firstOrNull;
    final (icon, label) = choice != null
        ? (TablerIcons.pencil, choice.$2)
        : cond != null
        ? (
            TablerIcons.arrows_split_2,
            trf('Se {0}: {1}, senão {2}', [
              prettyExpr(cond.condition),
              valueLabel(cond.then),
              valueLabel(cond.otherwise),
            ]),
          )
        : combined != null
        ? (TablerIcons.arrows_join, combined.map(partLabel).join())
        : dateLabel != null
        ? (TablerIcons.calendar_event, dateLabel)
        : date != null
        ? (TablerIcons.calendar_event, '${dateVar?.name ?? prettyExpr(date.date)} · ${date.format}')
        : match != null
        ? (_groupIcon(match.group), match.label)
        : base != null
        ? (
            _groupIcon(base.group),
            '${base.label} › ${_accessLabel(ft.substring(flat(base.code).length))}',
          )
        : t.isEmpty
        ? (TablerIcons.plus, tr(hint))
        : clear != null && t == clear
        ? (TablerIcons.backspace, tr('Vazio (limpar)'))
        : literalText != null
        ? (TablerIcons.typography, literalText.isEmpty ? tr('(texto vazio)') : literalText)
        : RegExp(r'''^(-?\d+(\.\d+)?|'.*'|".*"|true|false|null)$''').hasMatch(t)
        ? (TablerIcons.pencil, t)
        : (TablerIcons.code, prettyExpr(t));
    Future<Object?> pick() => showSearchPicker<Object>(
      context,
      title: tr(hint),
      hint: tr('Pesquisar variável, campo ou valor'),
      sections: [
        if (choices.isNotEmpty)
          (
            tr('Valores'),
            [
              for (final ch in choices)
                PickItem<Object>(
                  'choice:${ch.$1}',
                  ch.$2,
                  icon: TablerIcons.pencil,
                  trailing: ch.$1,
                ),
            ],
          ),
        if (date != null)
          (
            '',
            [
              PickItem<Object>(
                'date',
                tr('Editar formato da data…'),
                icon: TablerIcons.calendar_event,
                keywords: 'data formato',
              ),
            ],
          ),
        for (final g in groups)
          // One section per query table: its name once, the columns below.
          for (final sub in {
            for (final v in shown)
              if (v.group == g) v.sub,
          })
            (
              sub.isEmpty ? g.label : '${g.label} › $sub',
              [
                for (final v in shown.where((v) => v.group == g && v.sub == sub))
                  PickItem<Object>(v, v.name, icon: _groupIcon(g), trailing: v.type, keywords: sub),
              ],
            ),
        if (dateTarget)
          (
            tr('Datas'),
            [
              PickItem<Object>(
                'days',
                tr('Daqui a N dias…'),
                icon: TablerIcons.rotate_clockwise,
                keywords: 'hoje amanha dias depois antes',
              ),
              PickItem<Object>(
                'day',
                tr('Data fixa…'),
                icon: TablerIcons.calendar_month,
                keywords: 'dia calendario',
              ),
            ],
          ),
        (
          tr('Outros'),
          [
            if (type.isEmpty || kind == ValueKind.boolean) ...[
              PickItem<Object>('true', 'true (verdadeiro)', icon: TablerIcons.square_check),
              PickItem<Object>('false', 'false (falso)', icon: TablerIcons.square),
            ],
            if (clear != null)
              PickItem<Object>(
                'clear',
                tr('Vazio (limpar)'),
                icon: TablerIcons.backspace,
                trailing: clear,
                keywords: 'limpar apagar vazio clear',
              ),
            if (!dateTarget && (type.isEmpty || kind == ValueKind.text))
              PickItem<Object>(
                'combine',
                tr('Combinar texto…'),
                icon: TablerIcons.arrows_join,
                keywords: 'juntar concatenar combinar texto combine',
              ),
            PickItem<Object>(
              'conditional',
              tr('Valor condicional…'),
              icon: TablerIcons.arrows_split_2,
              keywords: 'condicao condicional se senao if else conditional',
            ),
            PickItem<Object>(
              'expression',
              tr('Expressão…'),
              icon: TablerIcons.code,
              keywords: 'expressao codigo dart code expression',
            ),
            if (!dateTarget)
              PickItem<Object>(
                'fixed',
                switch (kind) {
                  ValueKind.text => tr('Texto fixo…'),
                  ValueKind.integer || ValueKind.decimal => tr('Número fixo…'),
                  _ => tr('Valor fixo / código…'),
                },
                icon: TablerIcons.pencil,
                keywords: 'texto numero codigo',
              ),
          ],
        ),
      ],
    );

    Future<void> onSelected(Object? v) async {
      final ctrl = ref.read(editorProvider.notifier);
      Future<void> pickFormat(String code, String label, String type, DateFormatValue? cur) async {
        final r = await showDateFormatDialog(
          context,
          date: code,
          dateLabel: label,
          nullable: type.endsWith('?') || type.isEmpty,
          ff: ctrl.isFlutterFlowProject,
          initial: cur,
        );
        if (r == null) return;
        onChanged(r);
        if (r != code) await ctrl.ensureIntl();
      }

      if (v is String && v.startsWith('choice:')) {
        onChanged(v.substring(7));
      } else if (v == 'date' && date != null) {
        await pickFormat(
          date.date,
          dateVar?.name ?? prettyExpr(date.date),
          dateVar?.type ?? (date.nullable ? 'DateTime?' : 'DateTime'),
          date,
        );
      } else if (v is FlowVar && dateTarget) {
        onChanged(v.code);
      } else if (v == 'days') {
        final now = ctrl.isFlutterFlowProject ? 'getCurrentTimestamp' : 'DateTime.now()';
        final n = await _askValue(context, '1', type: 'int');
        final days = int.tryParse(n ?? '');
        if (days != null) {
          onChanged(days == 0 ? now : '$now.add(const Duration(days: $days))');
        }
      } else if (v == 'day') {
        final d = await showDatePicker(
          context: context,
          initialDate: DateTime.now(),
          firstDate: DateTime(1900),
          lastDate: DateTime(2200),
        );
        if (d != null) onChanged('DateTime(${d.year}, ${d.month}, ${d.day})');
      } else if (v is FlowVar && RegExp(r'^DateTime\??$').hasMatch(v.type)) {
        // A date: shown as text in a format (dd/MM/yyyy…).
        await pickFormat(v.code, v.name, v.type, null);
      } else if (v is FlowVar) {
        if (_canAccess(v)) {
          final r = await _askAccess(context, ref, v, nonNull: needsNonNull(targetType));
          if (r != null) onChanged(r);
        } else {
          onChanged(nonNullCode(v.code, v.type, targetType));
        }
      } else if (v == 'combine') {
        // Starts from what the field has: its pieces, a text or a value.
        final start =
            combined ??
            (t.isEmpty
                ? const <TextPart>[]
                : literalText != null
                ? [TextPart.text(literalText)]
                : [TextPart.value(t)]);
        final r = await showDialog<List<TextPart>>(
          context: context,
          builder: (_) => _CombineTextDialog(initial: start),
        );
        if (r != null) onChanged(r.isEmpty ? "''" : combinedTextCode(r));
      } else if (v == 'conditional') {
        final r = await showDialog<String>(
          context: context,
          builder: (_) => _ConditionalValueDialog(
            initial: cond,
            targetType: targetType ?? '',
            choices: choices,
          ),
        );
        if (r != null) onChanged(r);
      } else if (v == 'clear' && clear != null) {
        onChanged(clear);
      } else if (v == 'fixed') {
        final r = await _askValue(context, t, type: targetType ?? '');
        if (r != null) onChanged(r);
      } else if (v == 'expression') {
        final r = await showExpressionDialog(context, literalText == null ? t : '');
        if (r != null) onChanged(r);
      } else if (v is String) {
        onChanged(v);
      }
    }

    if (iconOnly) {
      return IconButton(
        tooltip: tr('Usar variável ou valor condicional (estado do app, banco de dados…)'),
        visualDensity: VisualDensity.compact,
        icon: Icon(TablerIcons.braces, size: 16, color: c.textMuted),
        onPressed: () async => onSelected(await pick()),
      );
    }
    return Tooltip(
      message: t.isEmpty ? tr(hint) : t,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () async => onSelected(await pick()),
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
          decoration: BoxDecoration(
            color: c.bg,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: c.border),
          ),
          child: Row(
            children: [
              Icon(icon, size: 15, color: t.isEmpty ? c.textMuted : LoomColors.of(context).accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: t.isEmpty ? c.textMuted : LoomColors.of(context).accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Icon(TablerIcons.chevron_down, size: 16, color: c.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fixed value or Dart expression. Plain text becomes a string literal.
/// Arguments of a custom action, one value picker per parameter (with
/// its type), or as code.
class _ActionArguments extends StatefulWidget {
  const _ActionArguments({
    super.key,
    required this.info,
    required this.code,
    required this.onChanged,
  });
  final CustomActionInfo? info;
  final String code;
  final ValueChanged<String> onChanged;

  @override
  State<_ActionArguments> createState() => _ActionArgumentsState();
}

class _ActionArgumentsState extends State<_ActionArguments> {
  late bool _asCode = widget.info == null;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final info = widget.info;
    final header = Row(
      children: [
        Expanded(
          child: _label(
            context,
            info == null || info.params.isEmpty ? tr('Argumentos') : tr('Argumentos da ação'),
          ),
        ),
        if (info != null && info.params.isNotEmpty)
          TextButton.icon(
            onPressed: () => setState(() => _asCode = !_asCode),
            icon: Icon(_asCode ? TablerIcons.adjustments_horizontal : TablerIcons.code, size: 14),
            label: Text(_asCode ? tr('Campos') : tr('Código')),
          ),
      ],
    );
    if (info != null && info.params.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Text(tr('Esta ação não recebe argumentos.'), style: TextStyle(color: c.textMuted)),
        ],
      );
    }
    if (_asCode || info == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          SyncedTextField(
            value: widget.code,
            monospace: true,
            maxLines: 4,
            hint: tr("widget!.cliente, 'texto'"),
            onChanged: widget.onChanged,
          ),
        ],
      );
    }
    final values = actionArguments(info, widget.code);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        for (var i = 0; i < info.params.length; i++)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.fromLTRB(10, 8, 8, 10),
            decoration: BoxDecoration(
              color: c.surface2,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: c.cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        info.params[i],
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (info.types[i].isNotEmpty)
                      Text(info.types[i], style: monoStyle(color: c.textMuted)),
                  ],
                ),
                const SizedBox(height: 6),
                if (info.types[i] == 'BuildContext')
                  Text(
                    tr('Preenchido automaticamente (context).'),
                    style: TextStyle(fontSize: 11.5, color: c.textMuted),
                  )
                else
                  _ValuePicker(
                    value: values[info.params[i]] ?? '',
                    targetType: info.types[i],
                    onChanged: (v) =>
                        widget.onChanged(actionArgumentsCode(info, {...values, info.params[i]: v})),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The text of a string literal (`'Entregue'` → `Entregue`), or null.
String? _stringOf(String code) {
  final e = code.trim().isEmpty ? null : parseExpression(code);
  return e is ExprLiteral && e.value is String ? e.value! as String : null;
}

/// A date value in words: `Data e hora atual + 7 dias`, `07/03/2026`, or
/// the variable it is (null when it's none of those).
String? _dateValueLabel(String code, List<FlowVar> vars) {
  final t = code.trim();
  if (t.isEmpty) return null;
  final v = vars.where((v) => v.code == t).firstOrNull;
  if (v != null) return v.label;
  final add = RegExp(r'^(.+?)\.add\(\s*(?:const\s+)?Duration\(\s*days:\s*(-?\d+)\s*\)\s*\)$')
      .firstMatch(t);
  if (add != null) {
    final base = vars.where((v) => v.code == add[1]!.trim()).firstOrNull?.name ?? add[1]!;
    return trf('{0} + {1} dia(s)', [base, add[2]]);
  }
  final day = RegExp(r'^DateTime\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*\)$').firstMatch(t);
  if (day != null) {
    String two(String x) => x.padLeft(2, '0');
    return '${two(day[3]!)}/${two(day[2]!)}/${day[1]}';
  }
  return null;
}

/// A value picker for a property of the panel (dates of a calendar…):
/// variables of the page and app, by the [type] of the property.
class ValuePickerField extends StatelessWidget {
  const ValuePickerField({
    super.key,
    required this.value,
    required this.onChanged,
    required this.type,
    this.iconOnly = false,
    this.choices = const [],
  });
  final String value;
  final ValueChanged<String> onChanged;
  final String type;

  /// Fixed values offered by name (`(code, label)`), e.g. an enum's.
  final List<(String, String)> choices;

  /// Just a button that opens the picker (beside a field with a fixed value).
  final bool iconOnly;

  @override
  Widget build(BuildContext context) => _ValuePicker(
    value: value,
    targetType: type,
    onChanged: onChanged,
    iconOnly: iconOnly,
    choices: choices,
  );
}

/// A Dart expression written by hand (`AppState().total * 2`), checked
/// before it's accepted. Returns the code, or null when cancelled.
Future<String?> showExpressionDialog(BuildContext context, String initial) =>
    showDialog<String>(context: context, builder: (_) => _ExpressionDialog(initial));

class _ExpressionDialog extends StatefulWidget {
  const _ExpressionDialog(this.initial);
  final String initial;

  @override
  State<_ExpressionDialog> createState() => _ExpressionDialogState();
}

class _ExpressionDialogState extends State<_ExpressionDialog> {
  late final _ctrl = TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _ok() {
    final t = _ctrl.text.trim();
    if (t.isEmpty || parseExpression(t) == null) {
      setState(() => _error = S.invalidCode);
      return;
    }
    Navigator.pop(context, t);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr('Expressão')),
    content: SizedBox(
      width: 460,
      child: TextField(
        key: const ValueKey('expression-field'),
        controller: _ctrl,
        autofocus: true,
        minLines: 2,
        maxLines: 6,
        style: const TextStyle(fontFamily: loomMono, fontSize: 13),
        decoration: InputDecoration(
          hintText: tr("AppState().total * 2, 'Olá ' + nome"),
          helperText: tr('Código Dart que gera o valor.'),
          errorText: _error,
        ),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: Text(S.cancel)),
      FilledButton(onPressed: _ok, child: Text(tr('OK'))),
    ],
  );
}

/// Fixed value or Dart expression, asked by the type of what receives it
/// ([type]): a text without quotes, true/false, numbers only; anything else
/// as code (plain text can still become a string).
Future<String?> _askValue(BuildContext context, String initial, {String type = ''}) async {
  final kind = valueKindOf(type);
  final initialText = _stringOf(initial);
  // Texts are typed without quotes unless the value is code already.
  var asText = kind == ValueKind.text && (initial.trim().isEmpty || initialText != null);
  final ctrl = TextEditingController(text: asText ? initialText ?? '' : initial);
  final r = await showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        String result() {
          final t = ctrl.text.trim();
          return switch (kind) {
            _ when asText => DartWriter.string(ctrl.text),
            ValueKind.integer || ValueKind.decimal => t.replaceAll(',', '.'),
            _ => t,
          };
        }

        final numeric = kind == ValueKind.integer || kind == ValueKind.decimal;
        final numberOk =
            !numeric ||
            (kind == ValueKind.integer
                ? int.tryParse(ctrl.text.trim()) != null
                : double.tryParse(ctrl.text.trim().replaceAll(',', '.')) != null);
        return AlertDialog(
          title: Text(tr('Valor')),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (kind == ValueKind.boolean)
                  Row(
                    children: [
                      for (final b in ['true', 'false']) ...[
                        Expanded(
                          child: (ctrl.text.trim() == b ? FilledButton.new : OutlinedButton.new)(
                            onPressed: () => Navigator.pop(c, b),
                            child: Text(b == 'true' ? 'true (verdadeiro)' : 'false (falso)'),
                          ),
                        ),
                        if (b == 'true') const SizedBox(width: 8),
                      ],
                    ],
                  )
                else ...[
                  TextField(
                    controller: ctrl,
                    autofocus: true,
                    maxLines: numeric ? 1 : 3,
                    minLines: 1,
                    keyboardType: numeric ? TextInputType.number : null,
                    inputFormatters: [
                      if (kind == ValueKind.integer)
                        FilteringTextInputFormatter.allow(RegExp(r'^-?\d*')),
                      if (kind == ValueKind.decimal)
                        FilteringTextInputFormatter.allow(RegExp(r'^-?\d*[.,]?\d*')),
                    ],
                    style: TextStyle(fontFamily: asText ? null : loomMono, fontSize: 13),
                    decoration: InputDecoration(
                      hintText: switch (kind) {
                        _ when asText => tr('Olá mundo'),
                        ValueKind.integer => '0',
                        ValueKind.decimal => '0.5',
                        _ => tr("3, 'texto', AppState().x + 1"),
                      },
                    ),
                    onChanged: (_) => set(() {}),
                    onSubmitted: (_) {
                      if (numberOk) Navigator.pop(c, result());
                    },
                  ),
                  if (!numeric)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: asText,
                      title: Text(
                        kind == ValueKind.text
                            ? tr('Texto (desmarque para escrever código)')
                            : tr('É um texto (coloca as aspas para mim)'),
                      ),
                      onChanged: (v) => set(() {
                        // Switching keeps what is written meaningful.
                        final now = v ?? false;
                        if (now && !asText) {
                          ctrl.text = _stringOf(ctrl.text) ?? ctrl.text;
                        } else if (!now && asText) {
                          ctrl.text = DartWriter.string(ctrl.text);
                        }
                        asText = now;
                      }),
                    ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: Text(S.cancel)),
            if (kind != ValueKind.boolean)
              FilledButton(
                onPressed: numberOk ? () => Navigator.pop(c, result()) : null,
                child: Text(tr('OK')),
              ),
          ],
        );
      },
    ),
  );
  ctrl.dispose();
  if (r == null || r.isEmpty) return r;
  return parseExpression(r) == null ? null : r;
}

Widget _label(BuildContext context, String t) => Padding(
  padding: const EdgeInsets.only(top: 12, bottom: 6),
  child: Text(t, style: TextStyle(fontSize: 11.5, color: LoomColors.of(context).textMuted)),
);

Widget _switch(String title, bool value, ValueChanged<bool> onChanged, {String? help}) => Material(
  type: MaterialType.transparency,
  child: LoomSwitchTile(
    contentPadding: EdgeInsets.zero,
    dense: true,
    title: Text(title, style: const TextStyle(fontSize: 12.5)),
    subtitle: help == null ? null : Text(help, style: const TextStyle(fontSize: 11)),
    value: value,
    onChanged: onChanged,
  ),
);

// ---------------------------------------------------------------------------
// Condition editor (FlutterFlow "Set Condition for Action").

/// Visual condition builder (first value · comparison · second value,
/// opposite, several clauses) with a code mode. Used by condition blocks
/// and by conditional widgets in the tree.
class ConditionBuilder extends StatelessWidget {
  const ConditionBuilder({
    super.key,
    required this.value,
    required this.onChanged,
    required this.identity,
  });
  final String value;

  /// Called with each new valid condition.
  final ValueChanged<String> onChanged;

  /// Reloads the editor when it changes (another node selected).
  final Object identity;

  @override
  Widget build(BuildContext context) =>
      _ConditionEditor(read: () => value, write: onChanged, identity: identity, onChanged: () {});
}

class _ConditionEditor extends StatefulWidget {
  const _ConditionEditor({
    required this.read,
    required this.write,
    required this.identity,
    required this.onChanged,
  });
  final String Function() read;
  final void Function(String) write;
  final Object identity;
  final VoidCallback onChanged;

  @override
  State<_ConditionEditor> createState() => _ConditionEditorState();
}

class _ConditionEditorState extends State<_ConditionEditor> {
  ConditionModel? _model;
  bool _code = false;
  late final _text = TextEditingController(text: widget.read());
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _model = parseCondition(widget.read());
    _code = _model == null;
    _text.text = widget.read();
    _error = null;
  }

  @override
  void didUpdateWidget(covariant _ConditionEditor old) {
    super.didUpdateWidget(old);
    if (old.identity != widget.identity) _load();
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _commit() {
    final m = _model;
    if (m == null) return;
    widget.write(m.toDart());
    _text.text = m.toDart();
    setState(() {});
    widget.onChanged();
  }

  void _setCode(String t) {
    final ok = t.trim().isEmpty || parseExpression(t) != null;
    setState(() => _error = ok ? null : S.invalidCode);
    if (ok) widget.write(t);
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final m = _model;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _code ? tr('Expressão Dart') : tr('Condições'),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            TextButton.icon(
              onPressed: () => setState(() {
                if (_code) {
                  final parsed = parseCondition(_text.text);
                  if (parsed == null) {
                    _error = tr('Esta expressão não cabe no editor visual.');
                    return;
                  }
                  _model = parsed;
                  _code = false;
                } else {
                  _text.text = widget.read();
                  _code = true;
                }
              }),
              icon: Icon(_code ? TablerIcons.adjustments_horizontal : TablerIcons.code, size: 15),
              label: Text(_code ? tr('Visual') : tr('Código')),
            ),
          ],
        ),
        if (_code || m == null) ...[
          TextField(
            controller: _text,
            maxLines: 5,
            minLines: 2,
            style: const TextStyle(
              fontFamily: loomMono,
              fontFamilyFallback: loomMonoFallback,
              fontSize: 12.5,
            ),
            decoration: InputDecoration(hintText: 'AppState().online', errorText: _error),
            onChanged: _setCode,
          ),
        ] else ...[
          if (m.clauses.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: SegmentedButton<bool>(
                segments: [
                  ButtonSegment(value: false, label: Text(tr('Todas (E)'))),
                  ButtonSegment(value: true, label: Text(tr('Qualquer uma (OU)'))),
                ],
                selected: {m.any},
                onSelectionChanged: (v) {
                  m.any = v.first;
                  _commit();
                },
              ),
            ),
          for (var i = 0; i < m.clauses.length; i++) _clause(context, c, m, i),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () {
                m.clauses.add(CondClause());
                _commit();
              },
              icon: const Icon(TablerIcons.plus, size: 15),
              label: Text(tr('Adicionar condição')),
            ),
          ),
        ],
      ],
    );
  }

  Widget _clause(BuildContext context, LoomColors c, ConditionModel m, int i) {
    final cl = m.clauses[i];
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                trf('Condição {0}', [i + 1]),
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              if (m.clauses.length > 1)
                IconButton(
                  tooltip: tr('Remover condição'),
                  icon: const Icon(TablerIcons.circle_minus, size: 16),
                  onPressed: () {
                    m.clauses.removeAt(i);
                    _commit();
                  },
                ),
            ],
          ),
          _label(context, tr('Primeiro valor')),
          _ValuePicker(
            value: cl.left,
            onChanged: (v) {
              cl.left = v;
              _commit();
            },
          ),
          _label(context, tr('Comparação')),
          DropdownButtonFormField<CondOp>(
            initialValue: cl.op,
            isExpanded: true,
            isDense: true,
            items: [
              for (final o in CondOp.values)
                DropdownMenuItem(
                  value: o,
                  child: Text(o.label, style: const TextStyle(fontSize: 12.5)),
                ),
            ],
            onChanged: (o) {
              cl.op = o ?? cl.op;
              _commit();
            },
          ),
          if (cl.op.hasRight) ...[
            _label(context, tr('Segundo valor')),
            _ValuePicker(
              value: cl.right,
              onChanged: (v) {
                cl.right = v;
                _commit();
              },
            ),
          ],
          _switch(tr('Aplicar condição oposta'), cl.negate, (v) {
            cl.negate = v;
            _commit();
          }, help: tr('Verdadeiro quando a condição NÃO for atendida (!).')),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Fields of an action block (FlutterFlow "Define Action").

class _StepFields extends ConsumerWidget {
  const _StepFields({required this.step, required this.onChanged});
  final ActionStep step;
  final ValueChanged<ActionStep> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LoomColors.of(context);
    final ctrl = ref.read(editorProvider.notifier);
    final s = ref.read(editorProvider);
    switch (step.kind) {
      case StepKind.navigate:
        final pages = s.pages;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _label(context, tr('Página')),
            DropdownButtonFormField<String>(
              key: ValueKey(step.page),
              initialValue: pages.any((p) => p.name == step.page) ? step.page : null,
              isExpanded: true,
              hint: Text(tr('Escolha a página')),
              items: [
                for (final p in pages) DropdownMenuItem(value: p.name, child: Text(p.displayName)),
              ],
              onChanged: (p) {
                // Parameters are optional, like FlutterFlow's; the ones that
                // can't be (no default) start filled, so the code compiles.
                if (p != null && !step.named) ctrl.makeParamsOptional(p);
                final params = p == null
                    ? const <WidgetParam>[]
                    : ref.read(editorProvider).classes[p]?.params ?? const [];
                final code = step.named ? step.code : _requiredArgs(params);
                onChanged(step.copyWith(page: p, code: code));
              },
            ),
            if (!step.named && step.page != null)
              _PageArgs(
                owner: step.page!,
                params: s.classes[step.page]?.params ?? const [],
                code: step.code,
                onChanged: (code) => onChanged(step.copyWith(code: code)),
              ),
            // FlutterFlow: the values go in the route's queryParameters.
            if (step.named && step.page != null)
              _PageArgs(
                owner: step.page!,
                params: [
                  for (final w in s.classes[step.page]?.params ?? const <WidgetParam>[])
                    if (w.isNamed) w,
                ],
                code: ffQueryArgs(step.extra),
                onChanged: (code) {
                  final types = {
                    for (final w in s.classes[step.page]?.params ?? const <WidgetParam>[])
                      w.name: w.type,
                  };
                  final args = [
                    for (final (n, v) in splitArgs(code))
                      if (n != null) (n, v),
                  ];
                  onChanged(step.copyWith(extra: ffSetQueryArgs(step.extra, args, types)));
                },
              ),
            _switch(
              tr('Permitir voltar'),
              !step.replace,
              (v) => onChanged(step.copyWith(replace: !v)),
              help: step.named
                  ? (step.replace ? 'context.goNamed' : 'context.pushNamed')
                  : (step.replace ? 'Navigator.pushReplacement' : 'Navigator.push'),
            ),
            if (step.named && (ctrl.authEnabled || step.field == 'auth'))
              _switch(
                tr('Navegação de login/logout'),
                step.field == 'auth',
                (v) => onChanged(step.copyWith(field: v ? 'auth' : '')),
                help: tr('Use logo depois de entrar ou sair (goNamedAuth).'),
              ),
            if (step.named) ...[
              _label(context, tr('Outros argumentos (código, opcional)')),
              SyncedTextField(
                value: step.extra,
                monospace: true,
                maxLines: 6,
                hint: "queryParameters: {...}, extra: {...}",
                onChanged: (t) => onChanged(step.copyWith(extra: t)),
              ),
            ],
          ],
        );
      case StepKind.back:
        return Text(
          trf('Volta para a tela anterior ({0}).', [
            step.named ? 'context.safePop()' : 'Navigator.pop',
          ]),
          style: TextStyle(color: c.textMuted),
        );
      case StepKind.rebuild:
        return Text(
          tr('Redesenha a página com os valores atuais (safeSetState).'),
          style: TextStyle(color: c.textMuted),
        );
      case StepKind.unfocus:
        return Text(
          tr('Tira o foco do campo de texto e fecha o teclado.'),
          style: TextStyle(color: c.textMuted),
        );
      case StepKind.wait:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr(
                'Pausa a ação pelo tempo escolhido antes de seguir para o próximo bloco '
                '(await Future.delayed).',
              ),
              style: TextStyle(color: c.textMuted),
            ),
            _label(context, tr('Duração')),
            Row(
              children: [
                Expanded(
                  child: SyncedTextField(
                    value: step.value,
                    hint: '1000',
                    monospace: true,
                    onChanged: (t) => onChanged(step.copyWith(value: t.trim())),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 150,
                  child: DropdownButtonFormField<String>(
                    initialValue: step.title.isEmpty ? 'milliseconds' : step.title,
                    items: const [
                      DropdownMenuItem(value: 'milliseconds', child: Text('milissegundos')),
                      DropdownMenuItem(value: 'seconds', child: Text('segundos')),
                      DropdownMenuItem(value: 'minutes', child: Text('minutos')),
                    ],
                    onChanged: (u) => onChanged(step.copyWith(title: u)),
                  ),
                ),
              ],
            ),
          ],
        );
      case StepKind.cancelTimer:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr('Para uma ação periódica iniciada antes.'),
              style: TextStyle(color: c.textMuted),
            ),
            _label(context, tr('Timer')),
            SyncedTextField(
              value: step.field,
              hint: '_model.instantTimer',
              monospace: true,
              onChanged: (t) => onChanged(step.copyWith(field: t)),
            ),
          ],
        );
      case StepKind.supabase:
        return _SupabaseFields(step: step, onChanged: onChanged);
      case StepKind.validateForm:
        final forms = ctrl.pageForms;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (forms.isEmpty)
              Text(
                tr('Adicione um Formulário à tela (aba Adicionar).'),
                style: const TextStyle(color: Loom.warning, fontSize: 12),
              ),
            _label(context, tr('Formulário')),
            DropdownButtonFormField<String>(
              key: ValueKey('form:${step.field}'),
              initialValue: forms.any((f) => f.$2 == step.field) ? step.field : null,
              isExpanded: true,
              hint: Text(step.field),
              items: [
                for (final (label, key) in forms) DropdownMenuItem(value: key, child: Text(label)),
              ],
              onChanged: (v) {
                if (v != null) onChanged(step.copyWith(field: v));
              },
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                tr(
                  'Confere os campos do formulário: se algum for recusado, mostra a mensagem '
                  'dele e para o fluxo aqui.',
                ),
                style: TextStyle(fontSize: 11.5, color: c.textMuted),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(step.toDart(), style: monoStyle(size: 11, color: c.textDim)),
            ),
          ],
        );
      case StepKind.permission:
        final perms = ctrl.requestablePermissions;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (perms.isEmpty)
              Text(
                tr('Ative permissões em Configurações do app › Permissões.'),
                style: const TextStyle(color: Loom.warning, fontSize: 12),
              ),
            _label(context, tr('Permissão')),
            DropdownButtonFormField<String>(
              key: ValueKey('perm:${step.field}'),
              initialValue: perms.any((x) => x.$1 == step.field) ? step.field : null,
              isExpanded: true,
              hint: Text(step.field),
              items: [for (final (v, name) in perms) DropdownMenuItem(value: v, child: Text(name))],
              onChanged: (v) {
                if (v != null) onChanged(step.copyWith(field: v));
              },
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                tr('Mostra o pedido do sistema; se já foi aceita, não pergunta de novo.'),
                style: TextStyle(fontSize: 11.5, color: c.textMuted),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(step.toDart(), style: monoStyle(size: 11, color: c.textDim)),
            ),
          ],
        );
      case StepKind.language:
        final langs = ctrl.translations?.languages ?? const <String>[];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (langs.length < 2)
              Text(
                tr('Adicione idiomas em Configurações do app › Idiomas.'),
                style: const TextStyle(color: Loom.warning, fontSize: 12),
              ),
            _label(context, tr('Mudar o app para')),
            DropdownButtonFormField<String>(
              key: ValueKey('lang:${step.title}'),
              initialValue: langs.contains(step.title) ? step.title : null,
              isExpanded: true,
              hint: Text(step.title),
              items: [
                for (final l in langs)
                  DropdownMenuItem(value: l, child: Text('${languageName(l)} ($l)')),
              ],
              onChanged: (v) {
                if (v != null) onChanged(step.copyWith(title: v));
              },
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(step.toDart(), style: monoStyle(size: 11, color: c.textDim)),
            ),
          ],
        );
      case StepKind.themeMode:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!ctrl.darkModeEnabled)
              Text(
                tr('Ative o modo escuro na aba Tema.'),
                style: const TextStyle(color: Loom.warning, fontSize: 12),
              ),
            _label(context, tr('Mudar o app para')),
            Segmented<String>(
              expand: true,
              value: step.title.isEmpty ? 'dark' : step.title,
              onChanged: (v) => onChanged(step.copyWith(title: v)),
              items: [
                Segment('light', Text(tr('Claro'))),
                Segment('dark', Text(tr('Escuro'))),
                Segment('system', Text(tr('Sistema'))),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(step.toDart(), style: monoStyle(size: 11, color: c.textDim)),
            ),
          ],
        );
      case StepKind.auth:
        final op = AuthOp.of(step.title);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!ctrl.authEnabled)
              Text(
                tr('Ative a autenticação na aba Banco de dados.'),
                style: const TextStyle(color: Loom.warning, fontSize: 12),
              ),
            _label(context, tr('Ação de autenticação')),
            DropdownButtonFormField<AuthOp>(
              key: ValueKey('auth:${op.name}'),
              initialValue: op,
              isExpanded: true,
              items: [
                for (final o in AuthOp.values) DropdownMenuItem(value: o, child: Text(o.label)),
              ],
              onChanged: (o) => onChanged(step.copyWith(title: o?.name)),
            ),
            if (op.hasText) ...[
              _label(context, op == AuthOp.updatePassword ? tr('Nova senha') : tr('E-mail')),
              _ValuePicker(
                value: step.text,
                targetType: 'String',
                onChanged: (v) => onChanged(step.copyWith(text: v)),
              ),
            ],
            if (op.hasPassword) ...[
              _label(context, tr('Senha')),
              _ValuePicker(
                value: step.code,
                targetType: 'String',
                onChanged: (v) => onChanged(step.copyWith(code: v)),
              ),
            ],
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(switch (op) {
                AuthOp.signIn || AuthOp.createAccount => tr(
                  'Se falhar, mostra o motivo e para o fluxo aqui. Depois, use "Navegar para" '
                  'a página de quem entrou.',
                ),
                AuthOp.signOut => tr('Depois, use "Navegar para" a página de entrada.'),
                _ => tr('Mostra uma mensagem com o resultado.'),
              }, style: TextStyle(fontSize: 11, color: c.textDim)),
            ),
          ],
        );
      case StepKind.apiCall:
        final calls = ctrl.apiCalls;
        final info = calls.where((a) => a.className == step.field).firstOrNull;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (calls.isEmpty)
              Text(
                tr('Este projeto não tem chamadas de API. Crie uma na aba API (lateral).'),
                style: TextStyle(color: c.textMuted),
              ),
            _label(context, tr('API')),
            DropdownButtonFormField<String>(
              key: ValueKey('api:${step.field}'),
              initialValue: info?.className,
              isExpanded: true,
              hint: Text(step.field.isEmpty ? tr('Escolha a API') : apiCallLabel(step.field)),
              items: [
                for (final a in calls)
                  DropdownMenuItem(
                    value: a.className,
                    child: Text('${a.method}  ${a.name}', overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (n) {
                final a = calls.firstWhere((x) => x.className == n);
                // Every variable listed, ready to fill (FlutterFlow's "Variables").
                final args = [
                  for (final v in a.variables)
                    '${v.name}: ${v.type == 'String' ? "''" : (v.type == 'bool' ? 'false' : '0')}',
                ].join(', ');
                onChanged(step.copyWith(field: n, code: args));
              },
            ),
            if (info != null && info.variables.isNotEmpty)
              ApiArgsEditor(
                api: info,
                code: step.code,
                onChanged: (t) => onChanged(step.copyWith(code: t)),
              )
            else ...[
              _label(context, tr('Variáveis (código)')),
              SyncedTextField(
                value: step.code,
                monospace: true,
                maxLines: 4,
                hint: "search: widget!.busca, token: currentJwtToken",
                onChanged: (t) => onChanged(step.copyWith(code: t)),
              ),
            ],
            _OutputTarget(step: step, onChanged: onChanged),
            if (info != null && info.paths.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                trf('Campos da resposta: {0}', [
                  info.paths
                      .map((x) => '${info.className}.${x.name}(resposta.jsonBody)')
                      .join(', '),
                ]),
                style: TextStyle(color: c.textMuted, fontSize: 11.5),
              ),
            ],
          ],
        );
      case StepKind.customAction:
        final acts = ctrl.customActions();
        final info = acts.where((a) => a.name == step.field).firstOrNull;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (acts.isEmpty)
              Text(
                tr('Este projeto não tem ações personalizadas (lib/custom_code/actions).'),
                style: TextStyle(color: c.textMuted),
              ),
            _label(context, tr('Ação')),
            DropdownButtonFormField<String>(
              key: ValueKey('act:${step.field}'),
              initialValue: info?.name,
              isExpanded: true,
              hint: Text(step.field.isEmpty ? tr('Escolha a ação') : step.field),
              items: [for (final a in acts) DropdownMenuItem(value: a.name, child: Text(a.name))],
              onChanged: (n) {
                final a = acts.firstWhere((x) => x.name == n);
                // `BuildContext context` parameters get `context`; the rest
                // are picked below.
                onChanged(
                  step.copyWith(
                    field: n,
                    code: step.code.isEmpty
                        ? actionArgumentsCode(a, {
                            for (var i = 0; i < a.params.length; i++)
                              if (a.types[i] == 'BuildContext') a.params[i]: 'context',
                          })
                        : null,
                  ),
                );
              },
            ),
            _ActionArguments(
              key: ValueKey('args:${step.field}'),
              info: info,
              code: step.code,
              onChanged: (code) => onChanged(step.copyWith(code: code)),
            ),
            _OutputTarget(step: step, onChanged: onChanged),
          ],
        );
      case StepKind.appState:
      case StepKind.pageState:
        final group = step.kind == StepKind.appState ? VarGroup.appState : VarGroup.page;
        final vars = ctrl.flowVariables().where((v) => v.group == group).toList();
        final updates = step.allUpdates.isEmpty ? [const StateUpdate('')] : step.allUpdates;
        void setUpdates(List<StateUpdate> u) =>
            onChanged(step.copyWith(updates: u, field: '', value: ''));
        Widget fieldCard(int i) {
          final u = updates[i];
          final type = vars.where((v) => v.name == u.field).firstOrNull?.type ?? '';
          final isBool = type.startsWith('bool');
          final isNum = type.startsWith('int') || type.startsWith('double');
          final item = RegExp(r'^List<(.+)>\??$').firstMatch(type.trim())?[1];
          final isList = item != null;
          final listMode = listUpdateModes.contains(u.mode);
          // The value a mode takes: the item for add/remove, a position for
          // "remove at", the field's own type otherwise.
          final valueType = switch (u.mode) {
            UpdateMode.addToList || UpdateMode.removeFromList => item ?? '',
            UpdateMode.removeAtIndex => 'int',
            _ => type,
          };
          void set(StateUpdate n) => setUpdates([...updates]..[i] = n);
          return Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.fromLTRB(10, 6, 6, 10),
            decoration: BoxDecoration(
              color: c.surface2,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: c.cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        key: ValueKey('${step.kind}:$i:${u.field}'),
                        initialValue: vars.any((v) => v.name == u.field) ? u.field : null,
                        isExpanded: true,
                        isDense: true,
                        hint: Text(u.field.isEmpty ? tr('Escolha a variável') : u.field),
                        items: [
                          for (final v in vars)
                            DropdownMenuItem(value: v.name, child: Text('${v.name}  (${v.type})')),
                        ],
                        onChanged: (f) => set(u.copyWith(field: f)),
                      ),
                    ),
                    if (updates.length > 1)
                      IconButton(
                        tooltip: tr('Remover campo'),
                        icon: const Icon(TablerIcons.x, size: 14),
                        onPressed: () => setUpdates([...updates]..removeAt(i)),
                      ),
                  ],
                ),
                _label(context, tr('Tipo de atualização')),
                DropdownButtonFormField<UpdateMode>(
                  key: ValueKey('mode:$i:${u.mode}'),
                  initialValue: u.mode,
                  isExpanded: true,
                  isDense: true,
                  items: [
                    DropdownMenuItem(value: UpdateMode.set, child: Text(tr('Definir valor'))),
                    if (isList || listMode) ...[
                      DropdownMenuItem(
                        value: UpdateMode.addToList,
                        child: Text(tr('Adicionar à lista')),
                      ),
                      DropdownMenuItem(
                        value: UpdateMode.removeFromList,
                        child: Text(tr('Remover da lista')),
                      ),
                      DropdownMenuItem(
                        value: UpdateMode.removeAtIndex,
                        child: Text(tr('Remover da lista na posição')),
                      ),
                    ],
                    if ((isNum || (!isBool && !isList)) || u.mode == UpdateMode.increment)
                      DropdownMenuItem(value: UpdateMode.increment, child: Text(tr('Incrementar'))),
                    if ((isNum || (!isBool && !isList)) || u.mode == UpdateMode.decrement)
                      DropdownMenuItem(value: UpdateMode.decrement, child: Text(tr('Decrementar'))),
                    if (isBool || type.isEmpty || u.mode == UpdateMode.toggle)
                      DropdownMenuItem(
                        value: UpdateMode.toggle,
                        child: Text(tr('Alternar (true/false)')),
                      ),
                  ],
                  onChanged: (m) => set(
                    u.copyWith(
                      mode: m,
                      // FlutterFlow models have addToX/removeFromX for each list.
                      helper: ctrl.isFlutterFlowProject,
                      value: listUpdateModes.contains(m) != listMode ? '' : null,
                    ),
                  ),
                ),
                if (u.mode != UpdateMode.toggle) ...[
                  _label(context, switch (u.mode) {
                    UpdateMode.set => tr('Valor para definir'),
                    UpdateMode.addToList => tr('Item para adicionar'),
                    UpdateMode.removeFromList => tr('Item para remover'),
                    UpdateMode.removeAtIndex => tr('Posição (começa em 0)'),
                    _ => tr('Quantidade'),
                  }),
                  _ValuePicker(
                    value: u.value,
                    hint: u.mode == UpdateMode.set || listMode ? tr('Escolher valor') : '1',
                    targetType: valueType,
                    onChanged: (v) => set(u.copyWith(value: v)),
                  ),
                ],
              ],
            ),
          );
        }

        // How the screen is rebuilt (FlutterFlow "Update Type").
        final app = step.kind == StepKind.appState;
        final current = !step.rebuild
            ? 'none'
            : (step.rebuildCall.isEmpty ? (app ? 'update' : 'safe') : step.rebuildCall);
        final rebuildOptions = <String, String>{
          if (app) 'update': tr('Reconstruir todas as páginas'),
          'safe': tr('Reconstruir a página atual'),
          if (current == 'set') 'set': tr('Reconstruir (setState)'),
          if (!app || current == 'updatePage')
            'updatePage': tr('Reconstruir a página pai (componente)'),
          'none': tr('Não reconstruir'),
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (vars.isEmpty)
              Text(
                app
                    ? tr('Este projeto não tem variáveis do estado do app (lib/app_state.dart).')
                    : tr('Esta página não tem variáveis de estado (arquivo *_model.dart).'),
                style: TextStyle(color: c.textMuted),
              ),
            _label(context, tr('Campos')),
            for (var i = 0; i < updates.length; i++) fieldCard(i),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setUpdates([...updates, const StateUpdate('')]),
                icon: const Icon(TablerIcons.plus, size: 15),
                label: Text(tr('Adicionar campo')),
              ),
            ),
            _label(context, tr('Atualização da tela')),
            DropdownButtonFormField<String>(
              key: ValueKey('rebuild:$current'),
              initialValue: current,
              isExpanded: true,
              items: [
                for (final e in rebuildOptions.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => onChanged(
                v == 'none'
                    ? step.copyWith(rebuild: false)
                    : step.copyWith(rebuild: true, rebuildCall: v),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                step.rebuild ? step.rebuildDart : tr('sem reconstrução'),
                style: monoStyle(size: 11, color: c.textDim),
              ),
            ),
          ],
        );
      case StepKind.bottomSheet:
        final comps = s.components;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _label(context, tr('Componente')),
            DropdownButtonFormField<String>(
              key: ValueKey(step.page),
              initialValue: comps.any((p) => p.name == step.page) ? step.page : null,
              isExpanded: true,
              hint: Text(step.page ?? tr('Escolha o componente')),
              items: [
                for (final p in comps) DropdownMenuItem(value: p.name, child: Text(p.displayName)),
              ],
              onChanged: (p) {
                // Optional parameters, like FlutterFlow's (see navigate).
                if (p != null) ctrl.makeParamsOptional(p);
                final params = p == null
                    ? const <WidgetParam>[]
                    : ref.read(editorProvider).classes[p]?.params ?? const [];
                onChanged(step.copyWith(page: p, code: _requiredArgs(params)));
              },
            ),
            if (step.page != null)
              _PageArgs(
                owner: step.page!,
                title: tr('Parâmetros do componente'),
                params: s.classes[step.page]?.params ?? const [],
                code: step.code,
                onChanged: (code) => onChanged(step.copyWith(code: code)),
              ),
            _switch(
              tr('Animação do app'),
              (step.options.isEmpty ? defaultSheetOptions : step.options)['sheetAnimationStyle'] ==
                  'loomSheetAnimation',
              (v) {
                final o = {...(step.options.isEmpty ? defaultSheetOptions : step.options)};
                if (v) {
                  o['sheetAnimationStyle'] = 'loomSheetAnimation';
                } else {
                  o.remove('sheetAnimationStyle');
                }
                onChanged(step.copyWith(options: o));
              },
              help: tr('Configurações do app › Animações'),
            ),
            _label(context, tr('Cor de fundo')),
            Builder(
              builder: (context) {
                final code =
                    (step.options.isEmpty
                        ? defaultSheetOptions
                        : step.options)['backgroundColor'] ??
                    '';
                return ColorChip(
                  color: _colorOfCode(code, ctrl.projectColors),
                  label: code.isEmpty ? 'Colors.transparent' : prettyExpr(code),
                  onTap: () async {
                    final r = await pickColor(
                      context,
                      initial: _colorOfCode(code, ctrl.projectColors),
                    );
                    if (r == null) return;
                    onChanged(
                      step.copyWith(
                        options: {
                          ...(step.options.isEmpty ? defaultSheetOptions : step.options),
                          'backgroundColor': r,
                        },
                      ),
                    );
                  },
                );
              },
            ),
            _switch(
              tr('Arrastar para fechar'),
              step.options['enableDrag'] == 'true',
              (v) => onChanged(
                step.copyWith(
                  options: {
                    ...(step.options.isEmpty ? defaultSheetOptions : step.options),
                    'enableDrag': '$v',
                  },
                ),
              ),
            ),
            _switch(
              tr('Atualizar a página ao fechar'),
              step.rebuild,
              (v) => onChanged(step.copyWith(rebuild: v)),
            ),
          ],
        );
      case StepKind.openUrl:
        // A fixed address, or one built from values (App State, fields…).
        final urlCode = step.code.trim().isNotEmpty
            ? step.code.trim()
            : step.text.isEmpty
            ? ''
            : DartWriter.string(step.text);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _label(context, tr('Endereço')),
            _ValuePicker(
              value: urlCode,
              hint: 'https://…',
              targetType: 'String',
              onChanged: (v) {
                final fixed = _stringOf(v);
                onChanged(
                  fixed != null
                      ? step.copyWith(text: fixed, code: '')
                      : step.copyWith(text: '', code: v),
                );
              },
            ),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                tr(
                  'Use "Combinar texto" para montar o endereço com valores '
                  '(ex.: https://wa.me/ + o telefone do App State).',
                ),
                style: TextStyle(fontSize: 11, color: LoomColors.of(context).textMuted),
              ),
            ),
          ],
        );
      case StepKind.snackbar:
      case StepKind.print:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _label(context, S.message),
            SyncedTextField(
              value: step.text,
              hint: S.message,
              onChanged: (t) => onChanged(step.copyWith(text: t)),
            ),
          ],
        );
      case StepKind.dialog:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _label(context, S.title),
            SyncedTextField(
              value: step.title,
              hint: S.title,
              onChanged: (t) => onChanged(step.copyWith(title: t)),
            ),
            _label(context, S.message),
            SyncedTextField(
              value: step.text,
              hint: S.message,
              onChanged: (t) => onChanged(step.copyWith(text: t)),
            ),
          ],
        );
      case StepKind.clipboard:
      case StepKind.haptic:
      case StepKind.drawer:
      case StepKind.hideSnackbar:
      case StepKind.confirmDialog:
      case StepKind.datePicker:
      case StepKind.focus:
      case StepKind.fieldText:
      case StepKind.resetForm:
      case StepKind.contact:
      case StepKind.closeApp:
      case StepKind.timer:
      case StepKind.stripe:
      case StepKind.push:
      case StepKind.scroll:
      case StepKind.goToIndex:
      case StepKind.share:
      case StepKind.signature:
      case StepKind.pickImage:
      case StepKind.uploadFile:
      case StepKind.downloadFile:
      case StepKind.localDb:
      case StepKind.biometrics:
      case StepKind.location:
      case StepKind.sound:
      case StepKind.animate:
        return _ExtraStepFields(step: step, onChanged: onChanged);
      case StepKind.custom:
        return SyncedTextField(
          value: step.code,
          monospace: true,
          maxLines: 16,
          hint: tr("debugPrint('olá');"),
          onChanged: (t) => onChanged(step.copyWith(code: t)),
        );
    }
  }
}

// ---------------------------------------------------------------------------
// Supabase query (FlutterFlow "Backend Call › Supabase").

class _SupabaseFields extends ConsumerWidget {
  const _SupabaseFields({required this.step, required this.onChanged});
  final ActionStep step;
  final ValueChanged<ActionStep> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LoomColors.of(context);
    final ctrl = ref.read(editorProvider.notifier);
    final tables = ctrl.supabaseTables.value;
    final ff = ctrl.supabaseConfig?.kind == SupabaseConfigKind.flutterFlow;
    final table = tables
        .where(
          (t) =>
              (step.field.isNotEmpty && t.name == step.field) ||
              (step.page != null && t.className == step.page),
        )
        .firstOrNull;
    final cols = table?.columns.map((x) => x.name).toList() ?? const <String>[];
    final op = SupaOp.of(step.title);

    Widget colDropdown(String value, ValueChanged<String> set, {String hint = 'coluna'}) =>
        cols.isEmpty
        ? SyncedTextField(value: value, hint: hint, onChanged: set)
        : DropdownButtonFormField<String>(
            key: ValueKey('col:$value:${cols.length}'),
            initialValue: cols.contains(value) ? value : null,
            isExpanded: true,
            isDense: true,
            hint: Text(value.isEmpty ? hint : value, style: const TextStyle(fontSize: 12.5)),
            items: [
              for (final x in cols)
                DropdownMenuItem(
                  value: x,
                  child: Text(x, style: const TextStyle(fontSize: 12.5)),
                ),
            ],
            onChanged: (v) => set(v ?? value),
          );

    Widget box(List<Widget> children, VoidCallback onRemove) => Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(8, 4, 4, 8),
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: IconButton(
              visualDensity: VisualDensity.compact,
              icon: const Icon(TablerIcons.x, size: 14),
              onPressed: onRemove,
            ),
          ),
          ...children,
        ],
      ),
    );

    final filters = step.filters;
    final data = step.options.entries.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (tables.isEmpty)
          Text(
            tr(
              'Carregue as tabelas na aba Banco de dados (lateral) para escolher tabela e colunas numa lista.',
            ),
            style: TextStyle(color: c.textMuted, fontSize: 12),
          ),
        _label(context, tr('Tabela')),
        if (tables.isEmpty)
          SyncedTextField(
            value: step.field.isNotEmpty ? step.field : (step.page ?? ''),
            hint: 'nome_da_tabela',
            onChanged: (t) => onChanged(step.copyWith(field: t)),
          )
        else
          DropdownButtonFormField<String>(
            key: ValueKey('table:${table?.name}'),
            initialValue: table?.name,
            isExpanded: true,
            hint: Text(tr('Escolha a tabela')),
            items: [for (final t in tables) DropdownMenuItem(value: t.name, child: Text(t.name))],
            onChanged: (n) {
              final t = tables.firstWhere((x) => x.name == n);
              // FlutterFlow projects use the generated table classes.
              onChanged(
                ActionStep(
                  StepKind.supabase,
                  title: step.title,
                  field: t.name,
                  page: ff ? t.className : null,
                  value: step.value,
                ),
              );
            },
          ),
        _label(context, tr('Operação')),
        DropdownButtonFormField<SupaOp>(
          key: ValueKey('op:${op.name}'),
          initialValue: op,
          isExpanded: true,
          items: [for (final o in SupaOp.values) DropdownMenuItem(value: o, child: Text(o.label))],
          onChanged: (o) => onChanged(step.copyWith(title: (o ?? op).name)),
        ),
        if (op == SupaOp.insert || op == SupaOp.update) ...[
          _label(
            context,
            op == SupaOp.insert ? tr('Campos da nova linha') : tr('Campos a alterar'),
          ),
          for (var i = 0; i < data.length; i++)
            box([
              colDropdown(data[i].key, (k) {
                final m = <String, String>{
                  for (var j = 0; j < data.length; j++) (j == i ? k : data[j].key): data[j].value,
                };
                onChanged(step.copyWith(options: m));
              }),
              const SizedBox(height: 6),
              _ValuePicker(
                value: data[i].value,
                onChanged: (v) =>
                    onChanged(step.copyWith(options: {...step.options, data[i].key: v})),
              ),
            ], () => onChanged(step.copyWith(options: {...step.options}..remove(data[i].key)))),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () {
                final next =
                    cols.where((x) => !step.options.containsKey(x)).firstOrNull ?? tr('coluna');
                onChanged(step.copyWith(options: {...step.options, next: ''}));
              },
              icon: const Icon(TablerIcons.plus, size: 15),
              label: Text(tr('Adicionar campo')),
            ),
          ),
        ],
        if (op != SupaOp.insert) ...[
          _label(
            context,
            op == SupaOp.select ? tr('Filtros (opcional)') : tr('Quais linhas (filtros)'),
          ),
          if (filters.isEmpty && op != SupaOp.select)
            Text(
              tr(
                'Sem filtro o Supabase recusa (ou afeta todas as linhas). Adicione pelo menos um.',
              ),
              style: TextStyle(color: Loom.warning, fontSize: 12),
            ),
          for (var i = 0; i < filters.length; i++)
            box([
              colDropdown(
                filters[i].column,
                (v) => onChanged(
                  step.copyWith(filters: [...filters]..[i] = filters[i].copyWith(column: v)),
                ),
              ),
              const SizedBox(height: 6),
              DropdownButtonFormField<FilterOp>(
                key: ValueKey('fop:$i:${filters[i].op}'),
                initialValue: filters[i].op,
                isExpanded: true,
                isDense: true,
                items: [
                  for (final o in FilterOp.values)
                    DropdownMenuItem(
                      value: o,
                      child: Text(o.label, style: const TextStyle(fontSize: 12.5)),
                    ),
                ],
                onChanged: (o) => onChanged(
                  step.copyWith(filters: [...filters]..[i] = filters[i].copyWith(op: o)),
                ),
              ),
              const SizedBox(height: 6),
              _ValuePicker(
                value: filters[i].value,
                onChanged: (v) => onChanged(
                  step.copyWith(filters: [...filters]..[i] = filters[i].copyWith(value: v)),
                ),
              ),
            ], () => onChanged(step.copyWith(filters: [...filters]..removeAt(i)))),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => onChanged(
                step.copyWith(
                  filters: [
                    ...filters,
                    QueryFilter(
                      cols.contains('id') ? 'id' : (cols.firstOrNull ?? ''),
                      FilterOp.eq,
                      '',
                    ),
                  ],
                ),
              ),
              icon: const Icon(TablerIcons.filter, size: 15),
              label: Text(tr('Adicionar filtro')),
            ),
          ),
        ],
        if (op == SupaOp.select) ...[
          _label(context, tr('Ordenar por (opcional)')),
          Row(
            children: [
              Expanded(
                child: colDropdown(
                  step.text,
                  (v) => onChanged(step.copyWith(text: v)),
                  hint: tr('sem ordem'),
                ),
              ),
              if (step.text.isNotEmpty)
                IconButton(
                  tooltip: tr('Sem ordenação'),
                  icon: const Icon(TablerIcons.x, size: 15),
                  onPressed: () => onChanged(step.copyWith(text: '')),
                ),
            ],
          ),
          if (step.text.isNotEmpty)
            _switch(
              tr('Crescente (A→Z, 1→9)'),
              step.replace,
              (v) => onChanged(step.copyWith(replace: v)),
            ),
        ],
        _OutputTarget(step: step, onChanged: onChanged),
      ],
    );
  }
}

/// Fields of a loop block (FlutterFlow "Loop"): the list and the name of
/// the current item.
class _LoopFields extends ConsumerWidget {
  const _LoopFields({required this.node, required this.onChanged});
  final FlowLoop node;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LoomColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr(
            'As ações dentro do bloco rodam uma vez para cada item da lista, em ordem. Dentro '
            'dele, o item atual aparece em "Escolher valor" com o nome abaixo.',
          ),
          style: TextStyle(fontSize: 12, color: c.textMuted),
        ),
        _label(context, tr('Lista')),
        _ValuePicker(
          value: node.list,
          onChanged: (v) {
            node.list = v;
            onChanged();
          },
        ),
        _label(context, tr('Nome do item atual')),
        SyncedTextField(
          value: node.item,
          hint: 'item',
          monospace: true,
          onChanged: (t) {
            final n = t.trim().replaceAll(RegExp(r'\W'), '').replaceFirst(RegExp(r'^\d+'), '');
            node.item = n.isEmpty ? 'item' : n;
            onChanged();
          },
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            'for (final ${node.item} in ${node.list.isEmpty ? '…' : node.list}) { … }',
            style: monoStyle(size: 11, color: c.textDim),
          ),
        ),
      ],
    );
  }
}

/// Fields of a periodic block (FlutterFlow "Start Periodic Action").
class _PeriodicFields extends StatelessWidget {
  const _PeriodicFields({required this.node, required this.onChanged});
  final FlowPeriodic node;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final name = RegExp(r'^_model\.(\w+)$').firstMatch(node.target.trim())?.group(1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr(
            'As ações dentro do bloco se repetem no intervalo escolhido até a página fechar '
            'ou um bloco "Parar ação periódica".',
          ),
          style: TextStyle(fontSize: 12, color: c.textMuted),
        ),
        _label(context, tr('Intervalo (ms)')),
        SyncedTextField(
          value: node.intervalMs,
          hint: '3000',
          monospace: true,
          onChanged: (t) {
            node.intervalMs = t;
            onChanged();
          },
        ),
        if (node.flutterFlow) ...[
          _switch(tr('Executar já ao iniciar'), node.startImmediately, (v) {
            node.startImmediately = v;
            onChanged();
          }),
          _label(context, tr('Nome do timer (no model da página)')),
          SyncedTextField(
            value: name ?? node.target,
            hint: 'instantTimer',
            monospace: true,
            onChanged: (t) {
              final n = t.trim();
              node.target = RegExp(r'^\w+$').hasMatch(n) ? '_model.$n' : n;
              onChanged();
            },
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              tr('O campo InstantTimer? é criado no *_model.dart e cancelado no dispose().'),
              style: TextStyle(fontSize: 11, color: c.textDim),
            ),
          ),
        ],
      ],
    );
  }
}

/// One field per constructor parameter of the destination page/component
/// (Dart code for each value). Only required ones must be filled, and they
/// can be made optional in that class (like FlutterFlow's parameters).
/// Arguments for the parameters that are still required (filled with a
/// placeholder so the code compiles).
String _requiredArgs(List<WidgetParam> params) => [
  for (final w in params.where((w) => w.isRequired))
    '${w.isNamed ? '${w.name}: ' : ''}${placeholderFor(w.type)}',
].join(', ');

/// The variables of API call [api] ([code] its arguments, `id: x`), each
/// picked like any value of the screen.
class ApiArgsEditor extends StatelessWidget {
  const ApiArgsEditor({super.key, required this.api, required this.code, required this.onChanged});
  final ApiCallDef api;
  final String code;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => _PageArgs(
    owner: api.className,
    params: [
      for (final v in api.variables)
        WidgetParam(
          v.name,
          type: v.type,
          defaultSource: v.defaultValue.isEmpty ? null : v.defaultValue,
        ),
    ],
    code: code,
    onChanged: onChanged,
    title: 'Variáveis da API',
    canAddParam: false,
  );
}

class _PageArgs extends ConsumerWidget {
  const _PageArgs({
    required this.owner,
    required this.params,
    required this.code,
    required this.onChanged,
    this.title = 'Parâmetros da página',
    this.canAddParam = true,
  });

  /// "+ Adicionar parâmetro" to the class (not for an API's variables).
  final bool canAddParam;

  /// Class that declares [params] (page or component).
  final String owner;
  final List<WidgetParam> params;
  final String code;
  final ValueChanged<String> onChanged;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LoomColors.of(context);
    // Live: "Tornar opcional" changes the class while this dialog is open.
    final params = ref.watch(editorProvider.select((s) => s.classes[owner]?.params)) ?? this.params;
    final args = splitArgs(code);
    final named = {for (final (n, v) in args) ?n: v};
    final positional = [
      for (final (n, v) in args)
        if (n == null) v,
    ];
    final positionalParams = params.where((w) => !w.isNamed).toList();
    String valueOf(WidgetParam w) {
      if (w.isNamed) return named[w.name] ?? '';
      final i = positionalParams.indexOf(w);
      return i < positional.length ? positional[i] : '';
    }

    String build(Map<WidgetParam, String> values) => [
      for (final x in params)
        if (values[x]!.isNotEmpty) '${x.isNamed ? '${x.name}: ' : ''}${values[x]}',
    ].join(', ');

    void set(WidgetParam w, String value) {
      final values = {for (final x in params) x: valueOf(x)};
      values[w] = value.trim();
      onChanged(build(values));
    }

    // Code the class doesn't accept (a typo, a removed parameter…).
    final extra = [
      for (final (n, v) in args)
        if (n != null && !params.any((w) => w.isNamed && w.name == n)) '$n: $v',
      ...positional.skip(positionalParams.length),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label(context, tr(title)),
        for (final w in params)
          Builder(
            builder: (context) {
              final v = valueOf(w);
              final missing = w.isRequired && v.isEmpty;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 120,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${w.name}${w.isRequired ? ' *' : ''}',
                              style: monoStyle(size: 12, color: missing ? Loom.error : c.text),
                            ),
                            if (w.type != null)
                              Text(w.type!, style: monoStyle(size: 10.5, color: c.textDim)),
                            if (w.isRequired && w.isNamed)
                              InkWell(
                                onTap: () => ref
                                    .read(editorProvider.notifier)
                                    .makeParamOptional(owner, w.name),
                                borderRadius: BorderRadius.circular(6),
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(4, 2, 4, 2),
                                  child: Text(
                                    tr('Tornar opcional'),
                                    style: TextStyle(fontSize: 11, color: c.accent),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    // Picked like any value (page state, a query's row, the
                    // list item, this page's parameters…) or typed.
                    Expanded(
                      child: ValuePickerField(
                        key: ValueKey('arg:$owner:${w.name}'),
                        value: v,
                        type: w.type ?? '',
                        onChanged: (t) => set(w, t),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        if (params.any((w) => w.isRequired && valueOf(w).isEmpty))
          Text(
            tr('Preencha os parâmetros obrigatórios (*).'),
            style: TextStyle(fontSize: 12, color: Loom.error),
          ),
        if (extra.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    trf('{0} não recebe: {1}', [owner, extra.join(', ')]),
                    style: const TextStyle(fontSize: 12, color: Loom.error),
                  ),
                ),
                TextButton(
                  onPressed: () => onChanged(build({for (final x in params) x: valueOf(x)})),
                  child: Text(tr('Remover')),
                ),
              ],
            ),
          ),
        if (params.isNotEmpty)
          Text(
            tr(
              'Escolha um valor da tela (parâmetros, consultas, item da lista, estado) ou '
              'digite código. Deixe vazio para não enviar.',
            ),
            style: TextStyle(fontSize: 11.5, color: c.textMuted),
          ),
        if (canAddParam)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => showAddParamDialog(context, ref, owner),
              child: Text(trf('+ Adicionar parâmetro em {0}', [owner])),
            ),
          ),
      ],
    );
  }
}

/// The color a Dart color expression shows (`Color(0x…)`, `Colors.x`, a
/// project color), or null when it can't be told without running it.
Color? _colorOfCode(String code, Map<String, Color> project) {
  final t = code.trim();
  if (t.isEmpty || t == 'Colors.transparent') return const Color(0x00000000);
  final known = project[t] ?? (t.startsWith('Colors.') ? materialColors[t.substring(7)] : null);
  if (known != null) return known;
  final m = RegExp(r'0x([0-9a-fA-F]{8})').firstMatch(t);
  if (m != null) return Color(int.parse(m.group(1)!, radix: 16));
  return null;
}

// ---------------------------------------------------------------------------
// Action outputs (FlutterFlow "Action Output Variable Name").

/// Outputs named in the flow being edited, before it is saved.
class _PendingOutputs extends InheritedWidget {
  const _PendingOutputs({required this.vars, required super.child});
  final List<FlowVar> vars;

  static List<FlowVar> of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PendingOutputs>()?.vars ?? const [];

  @override
  bool updateShouldNotify(_PendingOutputs old) =>
      old.vars.map((v) => '${v.code}:${v.type}').join(',') !=
      vars.map((v) => '${v.code}:${v.type}').join(',');
}

enum _OutMode { none, output, app, page }

/// Where the result of an action goes (FlutterFlow "Action Output Variable
/// Name"): an output variable (a field of the page model or State, named
/// here and used later in the page), an App State variable, or nowhere.
class _OutputTarget extends ConsumerStatefulWidget {
  const _OutputTarget({required this.step, required this.onChanged});
  final ActionStep step;
  final ValueChanged<ActionStep> onChanged;

  @override
  ConsumerState<_OutputTarget> createState() => _OutputTargetState();
}

class _OutputTargetState extends ConsumerState<_OutputTarget> {
  /// The mode picked while there is no value yet.
  _OutMode? _picked;

  @override
  void didUpdateWidget(covariant _OutputTarget old) {
    super.didUpdateWidget(old);
    if (old.step.kind != widget.step.kind || old.step.field != widget.step.field) _picked = null;
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final ctrl = ref.read(editorProvider.notifier);
    final step = widget.step;
    final v = step.value.trim();
    final field = outputFieldOf(v);
    final pageVars = ctrl.flowVariables().where((x) => x.group == VarGroup.page);
    final component = !(ref.read(editorProvider).current?.isPage ?? true);
    final stateLabel = component ? tr('Estado do componente') : tr('Estado da página');
    final inferred = v.isEmpty
        ? _OutMode.none
        : pageVars.any((x) => x.code == v)
        ? _OutMode.page
        : field != null
        ? _OutMode.output
        : _OutMode.app;
    final mode = v.isEmpty ? (_picked ?? _OutMode.none) : inferred;
    void set(String value) => widget.onChanged(step.copyWith(value: value));
    final returns = {for (final a in ctrl.customActions()) a.name: a.returnType};
    final type = outputType(step, actionReturns: returns);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label(context, tr('Saída da ação')),
        Segmented<_OutMode>(
          value: mode,
          items: [
            Segment(
              _OutMode.none,
              const Icon(TablerIcons.ban),
              tooltip: tr('Não guardar o resultado'),
            ),
            Segment(
              _OutMode.output,
              Text(tr('Variável')),
              tooltip: tr('Variável de saída, usada depois na página'),
            ),
            const Segment(_OutMode.app, Text('Estado do app')),
            Segment(
              _OutMode.page,
              Text(component ? tr('Componente') : tr('Página')),
              tooltip: stateLabel,
            ),
          ],
          onChanged: (m) {
            if (m == mode) return;
            setState(() => _picked = m);
            if (v.isNotEmpty) set('');
          },
        ),
        if (mode == _OutMode.output) ...[
          _label(context, tr('Nome da variável de saída')),
          SyncedTextField(
            value: field ?? '',
            hint: 'resultado',
            monospace: true,
            onChanged: (t) {
              final n = t.trim().replaceAll(RegExp(r'\W'), '').replaceFirst(RegExp(r'^\d+'), '');
              set(n.isEmpty ? '' : (ctrl.isFlutterFlowProject ? '_model.$n' : n));
            },
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              trf(
                'Tipo {0}. Ao salvar, vira um campo {1}; use depois em "Saídas de ações" '
                '(condições, valores, outras ações).',
                [
                  type,
                  ctrl.isFlutterFlowProject ? tr('do *_model.dart') : tr('do State da página'),
                ],
              ),
              style: TextStyle(fontSize: 11, color: c.textDim),
            ),
          ),
        ] else if (mode == _OutMode.app) ...[
          const SizedBox(height: 8),
          _ValuePicker(
            value: v,
            hint: tr('Escolha a variável'),
            groups: const [VarGroup.appState],
            onChanged: set,
          ),
        ] else if (mode == _OutMode.page) ...[
          const SizedBox(height: 8),
          if (pageVars.isEmpty)
            Text(
              trf('Sem variáveis em {0}. Crie no painel da página (clique na raiz).', [stateLabel]),
              style: TextStyle(fontSize: 11.5, color: c.textMuted),
            )
          else
            _ValuePicker(
              value: v,
              hint: tr('Escolha a variável'),
              groups: const [VarGroup.page],
              onChanged: set,
            ),
        ],
      ],
    );
  }
}

final _accessRe = RegExp(
  r'''^([?!]?\.(?:length|firstOrNull|lastOrNull|elementAtOrNull\(\d+\))!?)?(\??\.\w+!?|\??\['\w+'\])?!?$''',
);

/// The tail after a variable is a list/item access built by [_askAccess].
bool _isAccess(String tail) => tail.isNotEmpty && _accessRe.hasMatch(tail);

/// `?.firstOrNull?.nome` → "primeiro item › nome".
String _accessLabel(String tail) {
  final m = _accessRe.firstMatch(tail)!;
  final a = (m[1] ?? '').replaceAll(RegExp('[?!]'), '');
  final f = m[2]?.replaceAll(RegExp(r'''[?!.\[\]']'''), '');
  return [
    if (a == '.length') tr('quantidade'),
    if (a == '.firstOrNull') tr('primeiro item'),
    if (a == '.lastOrNull') tr('último item'),
    if (a.startsWith('.elementAtOrNull')) trf('item {0}', [RegExp(r'\d+').firstMatch(a)![0]]),
    if (f != null && f.isNotEmpty) f,
  ].join(' › ');
}

/// Lists (rows of a query…) and single rows get the item/field dialog.
bool _canAccess(FlowVar v) =>
    listItemType(v.type) != null || v.type.trim().replaceFirst(RegExp(r'\?$'), '').endsWith('Row');

/// FlutterFlow's "Available Options": the whole list, its length or an item
/// (first, last, at an index), and one field of the item.
Future<String?> _askAccess(BuildContext context, WidgetRef ref, FlowVar v, {bool nonNull = false}) {
  final item = listItemType(v.type);
  final isList = item != null;
  final itemType = (item ?? v.type.trim()).replaceFirst(RegExp(r'\?$'), '');
  final tables = ref.read(editorProvider.notifier).supabaseTables.value;
  var mapItem = false;
  SupaTable? table;
  if (itemType.endsWith('Row')) {
    final cls = '${itemType.substring(0, itemType.length - 3)}Table';
    table = tables.where((t) => t.className == cls).firstOrNull;
  } else if (itemType.startsWith('Map')) {
    final name = outputTableOf(v.note);
    table = tables.where((t) => t.name == name).firstOrNull;
    mapItem = true;
  }
  final fields = [
    for (final col in table?.columns ?? const <SupaColumn>[])
      mapItem ? col.name : (col.dartName ?? col.name),
  ];
  var access = isList ? ListAccess.first : ListAccess.whole;
  var index = 0;
  var field = '';
  String code() => isList
      ? listAccessDart(
          v.code,
          v.type,
          access: access,
          index: index,
          field: field,
          mapItem: mapItem,
          nonNull: nonNull,
        )
      : field.isEmpty
      ? v.code
      : nonNull
      ? '${v.code}${v.type.trim().endsWith('?') ? '!' : ''}.$field!'
      : '${v.code}${v.type.trim().endsWith('?') ? '?' : ''}.$field';
  final accessLabels = {
    ListAccess.whole: tr('Lista inteira'),
    ListAccess.length: tr('Quantidade de itens'),
    ListAccess.first: tr('Primeiro item'),
    ListAccess.last: tr('Último item'),
    ListAccess.at: tr('Item no índice…'),
  };
  return showDialog<String>(
    context: context,
    builder: (dc) => StatefulBuilder(
      builder: (dc, setD) {
        final c = LoomColors.of(dc);
        final hasItem = !isList || (access != ListAccess.whole && access != ListAccess.length);
        return AlertDialog(
          title: Text(v.name),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(v.type, style: monoStyle(size: 11.5, color: c.textMuted)),
                if (isList) ...[
                  _label(dc, tr('Opções disponíveis')),
                  DropdownButtonFormField<ListAccess>(
                    initialValue: access,
                    isExpanded: true,
                    items: [
                      for (final e in accessLabels.entries)
                        DropdownMenuItem(value: e.key, child: Text(e.value)),
                    ],
                    onChanged: (a) => setD(() => access = a ?? access),
                  ),
                  if (access == ListAccess.at) ...[
                    _label(dc, tr('Índice (começa em 0)')),
                    TextFormField(
                      initialValue: '$index',
                      style: monoStyle(size: 13),
                      keyboardType: TextInputType.number,
                      onChanged: (t) => setD(() => index = int.tryParse(t.trim()) ?? 0),
                    ),
                  ],
                ],
                if (hasItem && fields.isNotEmpty) ...[
                  _label(dc, tr('Campo do item')),
                  DropdownButtonFormField<String>(
                    initialValue: field,
                    isExpanded: true,
                    items: [
                      DropdownMenuItem(value: '', child: Text(tr('(o item inteiro)'))),
                      for (final f in fields) DropdownMenuItem(value: f, child: Text(f)),
                    ],
                    onChanged: (f) => setD(() => field = f ?? ''),
                  ),
                ] else if (hasItem && mapItem) ...[
                  _label(dc, tr('Coluna do item (opcional)')),
                  TextFormField(
                    initialValue: field,
                    style: monoStyle(size: 13),
                    onChanged: (t) => setD(() => field = t.trim()),
                  ),
                ],
                const SizedBox(height: 14),
                Text(code(), style: monoStyle(size: 12, color: c.accent)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dc), child: Text(S.cancel)),
            FilledButton(onPressed: () => Navigator.pop(dc, code()), child: Text(tr('Usar'))),
          ],
        );
      },
    ),
  );
}

/// FlutterFlow's "Combine Text": fixed texts and values of the screen, in
/// order, joined in one text.
class _CombineTextDialog extends StatefulWidget {
  const _CombineTextDialog({required this.initial});
  final List<TextPart> initial;

  @override
  State<_CombineTextDialog> createState() => _CombineTextDialogState();
}

class _CombineTextDialogState extends State<_CombineTextDialog> {
  late final List<TextPart> _parts = [...widget.initial];
  late final List<TextEditingController> _texts = [
    for (final p in widget.initial) TextEditingController(text: p.text),
  ];

  @override
  void dispose() {
    for (final t in _texts) {
      t.dispose();
    }
    super.dispose();
  }

  void _add(TextPart p) => setState(() {
    _parts.add(p);
    _texts.add(TextEditingController(text: p.text));
  });

  List<TextPart> get _result => [
    for (var i = 0; i < _parts.length; i++)
      if (_parts[i].isValue) _parts[i] else TextPart.text(_texts[i].text),
  ];

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final preview = _result.map((p) => p.isValue ? '[${prettyExpr(p.code!)}]' : p.text).join();
    return AlertDialog(
      title: Text(tr('Combinar texto')),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr('Junte textos fixos e valores da tela, na ordem, num texto só.'),
                style: TextStyle(fontSize: 12, color: c.textMuted),
              ),
              const SizedBox(height: 12),
              for (var i = 0; i < _parts.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 64,
                        child: Text(
                          trf('Texto {0}', [i + 1]),
                          style: TextStyle(fontSize: 12, color: c.textSecondary),
                        ),
                      ),
                      Expanded(
                        child: _parts[i].isValue
                            ? ValuePickerField(
                                key: ValueKey('combine:$i:${_parts[i].code}'),
                                value: _parts[i].code!,
                                type: 'String',
                                onChanged: (v) => setState(() => _parts[i] = TextPart.value(v)),
                              )
                            : TextField(
                                controller: _texts[i],
                                decoration: InputDecoration(
                                  isDense: true,
                                  hintText: tr('texto fixo'),
                                ),
                                onChanged: (_) => setState(() {}),
                              ),
                      ),
                      IconButton(
                        tooltip: tr('Subir'),
                        iconSize: 16,
                        visualDensity: VisualDensity.compact,
                        onPressed: i == 0
                            ? null
                            : () => setState(() {
                                _parts.insert(i - 1, _parts.removeAt(i));
                                _texts.insert(i - 1, _texts.removeAt(i));
                              }),
                        icon: const Icon(TablerIcons.arrow_up),
                      ),
                      IconButton(
                        tooltip: tr('Remover'),
                        iconSize: 16,
                        visualDensity: VisualDensity.compact,
                        onPressed: () => setState(() {
                          _parts.removeAt(i);
                          _texts.removeAt(i).dispose();
                        }),
                        icon: const Icon(TablerIcons.trash),
                      ),
                    ],
                  ),
                ),
              Row(
                children: [
                  TextButton(
                    onPressed: () => _add(const TextPart.text('')),
                    child: Text(tr('+ Texto fixo')),
                  ),
                  TextButton(
                    onPressed: () => _add(const TextPart.value('')),
                    child: Text(tr('+ Valor da tela')),
                  ),
                ],
              ),
              if (preview.isNotEmpty) ...[
                const SizedBox(height: 8),
                SectionLabel(tr('Resultado')),
                const SizedBox(height: 4),
                Text(preview, style: monoStyle(size: 12, color: c.accent)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancelar'))),
        FilledButton(onPressed: () => Navigator.pop(context, _result), child: Text(tr('OK'))),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// More blocks (core/edits/extra_actions.dart).

/// Settings of the extra blocks: clipboard, haptic feedback, drawer, confirm
/// dialog, date/time picker, fields, forms, contact, timer.
class _ExtraStepFields extends ConsumerWidget {
  const _ExtraStepFields({required this.step, required this.onChanged});
  final ActionStep step;
  final ValueChanged<ActionStep> onChanged;

  Widget _pick<T>(
    BuildContext context,
    String label,
    T? value,
    List<(String, T)> items,
    ValueChanged<T> set, {
    String? empty,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (items.isEmpty && empty != null)
        Text(empty, style: const TextStyle(color: Loom.warning, fontSize: 12)),
      _label(context, label),
      DropdownButtonFormField<T>(
        key: ValueKey('extra:$label:$value'),
        initialValue: items.any((i) => i.$2 == value) ? value : null,
        isExpanded: true,
        hint: Text('${value ?? ''}'),
        items: [for (final (l, v) in items) DropdownMenuItem(value: v, child: Text(l))],
        onChanged: (v) {
          if (v != null) set(v);
        },
      ),
    ],
  );

  Widget _text(
    BuildContext context,
    String label,
    String value,
    ValueChanged<String> set, {
    String? hint,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _label(context, label),
      SyncedTextField(value: value, hint: hint ?? label, onChanged: set),
    ],
  );

  /// "Banco local": the operation, the table, the row id and the values.
  List<Widget> _localDbFields(
    BuildContext context,
    EditorController ctrl,
    Widget Function(String) help,
  ) {
    final tables = ctrl.localDbSchema?.tables ?? const <LocalDbTable>[];
    final table = tables.where((t) => t.name == step.field).firstOrNull;
    final op = localDbOps.containsKey(step.title) ? step.title : 'insert';
    final needsId = const {'get', 'update', 'delete'}.contains(op);
    final hasValues = op == 'insert' || op == 'update';
    return [
      _pick<String>(context, tr('O que fazer'), op, [
        for (final e in localDbOps.entries) (e.value, e.key),
      ], (v) => onChanged(step.copyWith(title: v))),
      _pick<String>(
        context,
        tr('Tabela'),
        step.field,
        [for (final t in tables) (t.name, t.name)],
        (v) => onChanged(step.copyWith(field: v, options: const {})),
        empty: tr('Crie uma tabela em Banco de dados › Local.'),
      ),
      if (needsId) ...[
        _label(context, tr('Id da linha')),
        _ValuePicker(
          value: step.extra,
          targetType: 'int',
          onChanged: (v) => onChanged(step.copyWith(extra: v)),
        ),
      ],
      if (hasValues && table != null)
        for (final f in table.fields) ...[
          _label(context, '${f.name} (${tr(localDbTypes[f.type] ?? f.type)})'),
          _ValuePicker(
            value: step.options[f.name] ?? '',
            targetType: f.type,
            onChanged: (v) => onChanged(step.copyWith(options: {...step.options, f.name: v})),
          ),
        ],
      help(switch (op) {
        'insert' => tr('Adiciona a linha e devolve o id dela.'),
        'list' => tr(
          'Devolve a lista de linhas (cada uma com id e as colunas). Use-a numa Lista da tela.',
        ),
        'get' => tr('Devolve a linha com esse id (vazia quando não existe).'),
        'update' => tr('Muda só as colunas preenchidas da linha com esse id.'),
        'delete' => tr('Exclui a linha com esse id.'),
        _ => tr('Apaga todas as linhas da tabela.'),
      }),
      if (const {'insert', 'list', 'get'}.contains(op))
        _OutputTarget(step: step, onChanged: onChanged),
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LoomColors.of(context);
    final ctrl = ref.read(editorProvider.notifier);
    Widget help(String t) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(t, style: TextStyle(fontSize: 11.5, color: c.textMuted)),
    );
    final code = Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(step.toDart(), style: monoStyle(size: 11, color: c.textDim)),
    );
    final fields = ctrl.pageTextFields;
    final children = switch (step.kind) {
      StepKind.clipboard => [
        _label(context, tr('Texto a copiar')),
        _ValuePicker(
          value: step.code,
          targetType: 'String',
          onChanged: (v) => onChanged(step.copyWith(code: v)),
        ),
        help(tr('Copia o texto para a área de transferência do aparelho.')),
      ],
      StepKind.haptic => [
        _pick<String>(
          context,
          tr('Tipo de vibração'),
          hapticKinds.containsKey(step.title) ? step.title : 'lightImpact',
          [
            for (final e in hapticKinds.entries)
              // The motor has no "selection click": a light one does it.
              if (step.extra != motorHaptic || e.key != 'selectionClick') (tr(e.value), e.key),
          ],
          (v) => onChanged(step.copyWith(title: v)),
        ),
        const SizedBox(height: 8),
        _switch(
          tr('Usar o motor do celular'),
          step.extra == motorHaptic,
          (on) => onChanged(
            step.copyWith(
              extra: on ? motorHaptic : '',
              title: on && step.title == 'selectionClick' ? 'lightImpact' : step.title,
            ),
          ),
          help: tr('Vibra mesmo com a vibração ao toque desligada no aparelho.'),
        ),
        help(
          step.extra == motorHaptic
              ? tr(
                  'Vibra usando o motor do celular (pacote vibration): funciona em todo '
                  'celular. Não faz nada no computador nem na web.',
                )
              : tr(
                  'Uma vibração curta no celular (não faz nada no computador). Alguns '
                  'aparelhos só vibram com a vibração ao toque ligada; se não vibrar, ligue '
                  '"Usar o motor do celular".',
                ),
        ),
      ],
      StepKind.drawer => [
        _pick<String>(
          context,
          tr('O que fazer'),
          drawerOps.containsKey(step.title) ? step.title : 'openDrawer',
          [for (final e in drawerOps.entries) (tr(e.value), e.key)],
          (v) => onChanged(step.copyWith(title: v)),
        ),
        help(tr('Usa o menu lateral (Drawer) do Scaffold desta página.')),
      ],
      StepKind.hideSnackbar => [help(tr('Esconde o SnackBar que estiver na tela.'))],
      StepKind.closeApp => [help(tr('Fecha o aplicativo (no iOS a Apple não recomenda).'))],
      StepKind.confirmDialog => [
        _text(context, S.title, step.title, (t) => onChanged(step.copyWith(title: t))),
        _text(context, S.message, step.text, (t) => onChanged(step.copyWith(text: t))),
        _text(
          context,
          tr('Texto do botão de cancelar'),
          step.extra,
          (t) => onChanged(step.copyWith(extra: t)),
        ),
        _text(
          context,
          tr('Texto do botão de confirmar'),
          step.code,
          (t) => onChanged(step.copyWith(code: t)),
        ),
        help(
          tr(
            'Mostra a pergunta e espera a resposta: a saída é verdadeiro quando a pessoa '
            'confirma. Use-a numa condição logo depois.',
          ),
        ),
        _OutputTarget(step: step, onChanged: onChanged),
      ],
      StepKind.datePicker => [
        _label(context, tr('O que escolher')),
        Segmented<String>(
          expand: true,
          value: step.title == 'time' ? 'time' : 'date',
          onChanged: (v) => onChanged(step.copyWith(title: v)),
          items: [Segment('date', Text(tr('Data'))), Segment('time', Text(tr('Hora')))],
        ),
        help(
          tr(
            'Abre o seletor do aparelho, no idioma do app. A saída fica vazia quando a pessoa '
            'cancela.',
          ),
        ),
        _OutputTarget(step: step, onChanged: onChanged),
      ],
      StepKind.focus => [
        _pick<String>(
          context,
          tr('Campo de texto'),
          step.field,
          [
            for (final f in fields)
              if (f.focusNode != null) (f.label, f.focusNode!),
          ],
          (v) => onChanged(step.copyWith(field: v)),
          empty: tr('Adicione um campo de texto à tela (aba Adicionar).'),
        ),
        help(tr('Coloca o cursor no campo e abre o teclado.')),
      ],
      StepKind.fieldText => [
        _pick<String>(
          context,
          tr('Campo de texto'),
          step.field,
          [for (final f in fields) (f.label, f.controller)],
          (v) => onChanged(step.copyWith(field: v)),
          empty: tr('Adicione um campo de texto à tela (aba Adicionar).'),
        ),
        _label(context, tr('O que fazer')),
        Segmented<String>(
          expand: true,
          value: step.title == 'clear' ? 'clear' : 'set',
          onChanged: (v) => onChanged(step.copyWith(title: v)),
          items: [Segment('set', Text(tr('Definir texto'))), Segment('clear', Text(tr('Limpar')))],
        ),
        if (step.title != 'clear') ...[
          _label(context, tr('Novo texto')),
          _ValuePicker(
            value: step.code,
            targetType: 'String',
            onChanged: (v) => onChanged(step.copyWith(code: v)),
          ),
        ],
      ],
      StepKind.resetForm => [
        _pick<String>(
          context,
          tr('Formulário'),
          step.field,
          [for (final (label, key) in ctrl.pageForms) (label, key)],
          (v) => onChanged(step.copyWith(field: v)),
          empty: tr('Adicione um Formulário à tela (aba Adicionar).'),
        ),
        help(tr('Volta os campos do formulário ao valor inicial e tira os avisos de erro.')),
      ],
      StepKind.contact => [
        _label(context, tr('O que fazer')),
        Segmented<String>(
          expand: true,
          value: contactSchemes.containsKey(step.title) ? step.title : 'mailto',
          onChanged: (v) => onChanged(step.copyWith(title: v)),
          items: [
            Segment('mailto', Text(tr('E-mail'))),
            Segment('tel', Text(tr('Ligar'))),
            Segment('sms', const Text('SMS')),
          ],
        ),
        _text(
          context,
          step.title == 'mailto' || step.title.isEmpty ? tr('E-mail de destino') : tr('Telefone'),
          step.text,
          (t) => onChanged(step.copyWith(text: t)),
          hint: step.title == 'mailto' || step.title.isEmpty ? 'nome@email.com' : '+5511999999999',
        ),
        help(tr('Abre o app de e-mail, telefone ou mensagens do aparelho.')),
      ],
      StepKind.scroll => [
        _pick<String>(
          context,
          tr('Área que rola'),
          step.field,
          [for (final v in ctrl.pageScrollViews) (v.label, v.code)],
          (v) => onChanged(step.copyWith(field: v)),
          empty: tr('A tela não tem área com rolagem.'),
        ),
        _label(context, tr('Para onde')),
        Segmented<String>(
          expand: true,
          value: step.title == 'bottom' ? 'bottom' : 'top',
          onChanged: (v) => onChanged(step.copyWith(title: v)),
          items: [Segment('top', Text(tr('Topo'))), Segment('bottom', Text(tr('Fim')))],
        ),
      ],
      StepKind.goToIndex => [
        _pick<String>(
          context,
          tr('Abas ou carrossel'),
          step.field,
          ctrl.pageIndexControllers,
          (v) => onChanged(step.copyWith(field: v)),
          empty: tr('Adicione Abas ou um Carrossel à tela (aba Adicionar).'),
        ),
        _pick<String>(
          context,
          tr('O que fazer'),
          indexOps.containsKey(step.title) ? step.title : 'next',
          [for (final e in indexOps.entries) (tr(e.value), e.key)],
          (v) => onChanged(step.copyWith(title: v)),
        ),
        if (step.title == 'go') ...[
          _label(context, tr('Posição (começa em 0)')),
          _ValuePicker(
            value: step.code,
            targetType: 'int',
            onChanged: (v) => onChanged(step.copyWith(code: v)),
          ),
        ],
      ],
      StepKind.pickImage => [
        _label(context, tr('De onde')),
        Segmented<String>(
          expand: true,
          value: step.title == 'camera' ? 'camera' : 'gallery',
          onChanged: (v) => onChanged(step.copyWith(title: v)),
          items: [Segment('gallery', Text(tr('Galeria'))), Segment('camera', Text(tr('Câmera')))],
        ),
        help(
          tr(
            'A saída é o caminho da imagem no aparelho (vazia quando a pessoa cancela). Use-a '
            'no bloco "Enviar arquivo" ou mostre com uma Imagem de arquivo.',
          ),
        ),
        _OutputTarget(step: step, onChanged: onChanged),
      ],
      StepKind.uploadFile => [
        _text(
          context,
          tr('Bucket do Supabase Storage'),
          step.text,
          (t) => onChanged(step.copyWith(text: t.trim())),
          hint: 'fotos',
        ),
        _label(context, tr('Arquivo (caminho no aparelho)')),
        _ValuePicker(
          value: step.code,
          targetType: 'String',
          onChanged: (v) => onChanged(step.copyWith(code: v)),
        ),
        _text(
          context,
          tr('Pasta dentro do bucket (opcional)'),
          step.extra,
          (t) => onChanged(step.copyWith(extra: t.trim())),
          hint: 'usuarios',
        ),
        help(
          tr(
            'Envia o arquivo e devolve o endereço público dele (vazio se falhar). O bucket '
            'precisa existir no Supabase e permitir o envio.',
          ),
        ),
        _OutputTarget(step: step, onChanged: onChanged),
      ],
      StepKind.biometrics => [
        _label(context, tr('Mensagem mostrada ao pedir a biometria')),
        _ValuePicker(
          value: step.code,
          targetType: 'String',
          onChanged: (v) => onChanged(step.copyWith(code: v)),
        ),
        help(
          tr(
            'Pede o Face ID ou a digital (no computador, o Windows Hello). Devolve true quando '
            'a pessoa confirmou e false quando cancelou, errou ou o aparelho não tem biometria '
            '(e na web). Guarde o resultado e use numa condição: se true, continue; se false, '
            'mostre um aviso. No editor ele conta como confirmado.',
          ),
        ),
        _OutputTarget(step: step, onChanged: onChanged),
      ],
      StepKind.location => [
        help(
          step.title == 'latlng'
              ? tr(
                  'Pega onde o aparelho está agora e devolve um LatLng (latitude e longitude), '
                  'o mesmo que os mapas do FlutterFlow usam. Pede a permissão de localização na '
                  'primeira vez. Vem vazio (null) se a localização estiver desligada, se a '
                  'pessoa negar a permissão ou se falhar.',
                )
              : tr(
                  'Pega onde o aparelho está agora e devolve um Position: latitude, longitude, '
                  'precisão em metros, altitude e velocidade. Pede a permissão de localização na '
                  'primeira vez. Vem vazio (null) se a localização estiver desligada, se a '
                  'pessoa negar a permissão ou se falhar.',
                ),
        ),
        _OutputTarget(step: step, onChanged: onChanged),
      ],
      StepKind.downloadFile => [
        _label(context, tr('Endereço do arquivo (URL)')),
        _ValuePicker(
          value: step.code,
          targetType: 'String',
          onChanged: (v) => onChanged(step.copyWith(code: v)),
        ),
        _text(
          context,
          tr('Nome do arquivo (opcional)'),
          step.text,
          (t) => onChanged(step.copyWith(text: t.trim())),
          hint: 'relatorio.pdf',
        ),
        help(
          tr(
            'Baixa o arquivo e devolve onde ele ficou: a pasta Downloads no computador, a '
            'pasta temporária do app no celular (vazia se falhar). Use o caminho para '
            'compartilhar, enviar ou mostrar o arquivo. Não funciona na web.',
          ),
        ),
        _OutputTarget(step: step, onChanged: onChanged),
      ],
      StepKind.signature => [
        _pick<String>(
          context,
          tr('Assinatura'),
          step.field,
          ctrl.pageSignatures,
          (v) => onChanged(step.copyWith(field: v)),
          empty: tr('Adicione uma Assinatura à tela (aba Adicionar).'),
        ),
        help(tr('Apaga o que foi desenhado.')),
      ],
      StepKind.sound => [
        _pick<String>(
          context,
          tr('O que fazer'),
          soundOps.containsKey(step.title) ? step.title : 'play',
          [for (final e in soundOps.entries) (tr(e.value), e.key)],
          (v) => onChanged(step.copyWith(title: v)),
        ),
        if (step.title != 'stop') ...[
          _label(context, tr('Arquivo de som')),
          Row(
            children: [
              Expanded(
                child: Text(
                  step.text.isEmpty ? tr('Nenhum som escolhido') : step.text,
                  overflow: TextOverflow.ellipsis,
                  style: step.text.isEmpty
                      ? TextStyle(fontSize: 12, color: Loom.warning)
                      : monoStyle(size: 11.5),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  final path = await showAssetSoundPicker(context, current: step.text);
                  if (path != null) onChanged(step.copyWith(text: path));
                },
                icon: const Icon(TablerIcons.music, size: 14),
                label: Text(tr('Escolher som')),
              ),
            ],
          ),
          _pick<String>(
            context,
            tr('Volume'),
            const {'1', '0.75', '0.5', '0.25'}.contains(step.extra) ? step.extra : '1',
            const [('100%', '1'), ('75%', '0.75'), ('50%', '0.5'), ('25%', '0.25')],
            (v) => onChanged(step.copyWith(extra: v == '1' ? '' : v)),
          ),
        ],
        help(switch (step.title) {
          'loop' => tr(
            'Toca o som sem parar, como música de fundo. Uma música nova troca a anterior; '
            'use "Parar a música" para desligar.',
          ),
          'stop' => tr('Para a música que está tocando em repetição.'),
          _ => tr(
            'Toca o som uma vez, sem esperar ele acabar: bom para toques, acertos e erros. '
            'O som fica dentro do app (pasta assets) e funciona sem internet.',
          ),
        }),
      ],
      StepKind.animate => [
        _pick<String>(
          context,
          tr('Widget'),
          step.field,
          [for (final (key, n) in ctrl.actionAnimations) (nodeTitle(n), key)],
          (v) => onChanged(step.copyWith(field: v)),
          empty: tr(
            'Nenhuma animação "Por ação" nesta página. Escolha um widget, adicione uma animação '
            'em Estilo › Animações e mude "Quando tocar" para "Por ação".',
          ),
        ),
        _pick<String>(
          context,
          tr('O que fazer'),
          animateOps.containsKey(step.title) ? step.title : 'play',
          [for (final e in animateOps.entries) (tr(e.value), e.key)],
          (v) => onChanged(step.copyWith(title: v)),
        ),
        help(switch (step.title) {
          'reverse' => tr('Toca a animação de trás para frente, voltando o widget ao início.'),
          'loop' => tr('Toca a animação sem parar, até um bloco "Parar".'),
          'stop' => tr('Para a animação onde ela estiver.'),
          _ => tr(
            'Toca a animação do início, a cada vez que a ação roda (um toque, um acerto…). '
            'Os blocos seguintes esperam ela acabar.',
          ),
        }),
      ],
      StepKind.share => [
        _label(context, tr('Texto ou link a compartilhar')),
        _ValuePicker(
          value: step.code,
          targetType: 'String',
          onChanged: (v) => onChanged(step.copyWith(code: v)),
        ),
        help(tr('Abre o compartilhar do aparelho (WhatsApp, e-mail, copiar…).')),
      ],
      StepKind.push => [
        _pick<String>(
          context,
          tr('O que fazer'),
          pushOps.containsKey(step.title) ? step.title : 'permission',
          [for (final e in pushOps.entries) (tr(e.value), e.key)],
          (v) => onChanged(step.copyWith(title: v, value: '')),
        ),
        if (step.title == 'subscribe' || step.title == 'unsubscribe')
          _text(
            context,
            tr('Tópico'),
            step.text,
            (t) => onChanged(step.copyWith(text: t.trim())),
            hint: 'promocoes',
          )
        else ...[
          help(
            step.title == 'token'
                ? tr(
                    'A saída é o endereço deste aparelho: guarde-o junto do usuário (no banco) '
                    'para enviar notificações a ele depois.',
                  )
                : tr('Mostra o pedido do sistema. A saída é verdadeiro quando a pessoa permite.'),
          ),
          _OutputTarget(step: step, onChanged: onChanged),
        ],
      ],
      StepKind.stripe => [
        _label(context, tr('O que fazer')),
        Segmented<String>(
          expand: true,
          value: step.title == 'portal' ? 'portal' : 'pay',
          onChanged: (v) => onChanged(step.copyWith(title: v == 'portal' ? 'portal' : '')),
          items: [
            Segment('pay', Text(tr('Pagar um produto'))),
            Segment('portal', Text(tr('Portal do cliente'))),
          ],
        ),
        if (step.title != 'portal')
          _pick<String>(
            context,
            tr('Produto'),
            step.field,
            [
              for (final p in ctrl.stripeConfig?.products ?? const <StripeProduct>[])
                (p.name, p.id),
            ],
            (v) => onChanged(step.copyWith(field: v)),
            empty: tr('O projeto não tem produtos do Stripe.'),
          ),
        _label(context, tr('E-mail do cliente (opcional)')),
        _ValuePicker(
          value: step.code,
          targetType: 'String',
          onChanged: (v) => onChanged(step.copyWith(code: v)),
        ),
        if (step.title != 'portal') ...[
          _label(context, tr('Referência de quem paga (opcional)')),
          _ValuePicker(
            value: step.extra,
            targetType: 'String',
            onChanged: (v) => onChanged(step.copyWith(extra: v)),
          ),
          help(
            tr(
              'Abre a página de pagamento do Stripe no navegador. A referência (o id do '
              'usuário, por exemplo) volta no pagamento, para saber quem pagou. Quem confirma '
              'que foi pago é o Stripe (webhook), nunca o app.',
            ),
          ),
          _OutputTarget(step: step, onChanged: onChanged),
        ] else
          help(tr('Abre a página onde o cliente vê e cancela a assinatura.')),
      ],
      StepKind.timer => [
        _pick<String>(
          context,
          tr('Cronômetro'),
          step.field,
          ctrl.pageTimers,
          (v) => onChanged(step.copyWith(field: v)),
          empty: tr('Adicione um Cronômetro à tela (aba Adicionar).'),
        ),
        _label(context, tr('O que fazer')),
        Segmented<String>(
          expand: true,
          value: timerOps.containsKey(step.title) ? step.title : 'start',
          onChanged: (v) => onChanged(step.copyWith(title: v)),
          items: [for (final e in timerOps.entries) Segment(e.key, Text(tr(e.value)))],
        ),
      ],
      StepKind.localDb => _localDbFields(context, ctrl, help),
      _ => const <Widget>[],
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...children, code]);
  }
}

/// `cond ? a : b` read back (the condition, the value when true and when
/// false), or null when [code] is something else.
({String condition, String then, String otherwise})? conditionalValueOf(String code) {
  final e = parseExpression(code.trim());
  if (e is! ExprConditional || e.source.trim() != code.trim()) return null;
  // A plain comparison is parsed as a conditional too: it needs both arms.
  final c = e.condition.source.trim();
  final a = e.then.source.trim();
  final b = e.otherwise.source.trim();
  if (c.isEmpty || a.isEmpty || b.isEmpty || !code.contains('?')) return null;
  return (condition: c, then: a, otherwise: b);
}

/// Opens the "Valor condicional" dialog (starting from [code] when it is a
/// conditional already) for a value of [type]; the new Dart, or null.
Future<String?> showConditionalValueDialog(
  BuildContext context, {
  String code = '',
  String type = '',
}) => showDialog<String>(
  context: context,
  builder: (_) => _ConditionalValueDialog(
    initial: code.trim().isEmpty ? null : conditionalValueOf(code),
    targetType: type,
  ),
);

/// "Valor condicional": a condition and the value shown when it is true or
/// false (FlutterFlow's "Conditional Value"), written `cond ? a : b`.
class _ConditionalValueDialog extends StatefulWidget {
  const _ConditionalValueDialog({
    required this.initial,
    required this.targetType,
    this.choices = const [],
  });
  final ({String condition, String then, String otherwise})? initial;
  final String targetType;
  final List<(String, String)> choices;

  @override
  State<_ConditionalValueDialog> createState() => _ConditionalValueDialogState();
}

class _ConditionalValueDialogState extends State<_ConditionalValueDialog> {
  late String _cond = widget.initial?.condition ?? '';
  late String _then = widget.initial?.then ?? '';
  late String _else = widget.initial?.otherwise ?? '';
  final _identity = Object();

  @override
  Widget build(BuildContext context) {
    final ok = _cond.trim().isNotEmpty && _then.trim().isNotEmpty && _else.trim().isNotEmpty;
    String wrap(String x) => parseExpression(x) is ExprConditional ? '($x)' : x;
    return AlertDialog(
      title: Text(tr('Valor condicional')),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _label(context, tr('Condição')),
              ConditionBuilder(
                value: _cond,
                identity: _identity,
                onChanged: (v) => setState(() => _cond = v),
              ),
              _label(context, tr('Valor quando for verdadeira')),
              _ValuePicker(
                value: _then,
                targetType: widget.targetType,
                choices: widget.choices,
                onChanged: (v) => setState(() => _then = v),
              ),
              _label(context, tr('Valor quando for falsa (senão)')),
              _ValuePicker(
                value: _else,
                targetType: widget.targetType,
                choices: widget.choices,
                onChanged: (v) => setState(() => _else = v),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(S.cancel)),
        FilledButton(
          onPressed: ok
              ? () => Navigator.pop(context, '${wrap(_cond)} ? ${wrap(_then)} : ${wrap(_else)}')
              : null,
          child: Text(tr('OK')),
        ),
      ],
    );
  }
}
