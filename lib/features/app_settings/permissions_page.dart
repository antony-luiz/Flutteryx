import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/project/permissions.dart';
import '../editor/dialogs.dart';
import '../editor/editor_controller.dart';
import '../../app/links.dart';

/// Configurações do app › Permissões: what the app may ask for (camera,
/// location…) and the message iOS shows, as FlutterFlow's Permissions. The
/// action "Pedir permissão" asks for one of them in a flow. Others can be
/// added ([CustomPermission]); the ones written by hand show up too.
class PermissionsPage extends ConsumerStatefulWidget {
  const PermissionsPage({super.key});

  @override
  ConsumerState<PermissionsPage> createState() => _PermissionsPageState();
}

class _PermissionsPageState extends ConsumerState<PermissionsPage> {
  late final _ctrl = ref.read(editorProvider.notifier);
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _ctrl.appConfigRevision.addListener(_changed);
  }

  @override
  void dispose() {
    _ctrl.appConfigRevision.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _run(Future<void> Function() job) async {
    setState(() => _busy = true);
    try {
      await job();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Adds a permission, or changes [old].
  Future<void> _edit([CustomPermission? old]) async {
    final r = await showDialog<(CustomPermission, String)>(
      context: context,
      builder: (_) => _CustomPermissionDialog(
        old: old,
        message: old == null ? '' : _ctrl.customPermissionMessage(old),
        problem: (next) => _ctrl.customPermissionProblem(old, next),
      ),
    );
    if (r == null) return;
    await _set(old, r.$1, on: old?.enabled ?? true, message: r.$2);
  }

  Future<void> _delete(CustomPermission x) async {
    final ok = await confirm(
      context,
      '${S.delete} ${x.name}?',
      tr('Sai do AndroidManifest.xml, do Info.plist e do código do app.'),
    );
    if (ok) await _set(x, null);
  }

  Future<void> _set(
    CustomPermission? old,
    CustomPermission? next, {
    bool on = true,
    String? message,
  }) => _run(() async {
    final problem = await _ctrl.setCustomPermission(old, next, on: on, message: message);
    if (problem != null) _ctrl.notify(problem);
  });

  @override
  Widget build(BuildContext context) {
    ref.watch(editorProvider.select((s) => s.revision));
    final c = LoomColors.of(context);
    final on = _ctrl.permissions;
    final custom = _ctrl.customPermissionList;
    return Container(
      color: c.bg,
      child: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 28),
            child: Align(
              alignment: Alignment.topLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 920),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SectionPageHeader(
                      icon: TablerIcons.lock,
                      title: tr('Permissões'),
                      subtitle: tr(
                        'Escolha o que o app pode pedir ao usuário. A mensagem aparece no pedido do '
                        'iOS (a App Store exige uma para cada permissão). Para pedir, use a ação '
                        '"Pedir permissão" no fluxo de ações.',
                      ),
                      actions: [
                        OutlinedButton.icon(
                          onPressed: () => openUrl(
                            'https://developer.apple.com/design/human-interface-guidelines/privacy',
                          ),
                          icon: const Icon(TablerIcons.book, size: 14),
                          label: Text(tr('Regras do iOS')),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => openUrl(
                            'https://support.google.com/googleplay/android-developer/answer/9888170',
                          ),
                          icon: const Icon(TablerIcons.book, size: 14),
                          label: Text(tr('Regras da Play Store')),
                        ),
                      ],
                    ),
                    Container(
                      decoration: BoxDecoration(
                        color: c.surface,
                        border: Border.all(color: c.border),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                            decoration: BoxDecoration(
                              color: c.surface2,
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
                            ),
                            child: Row(
                              children: [
                                const SizedBox(width: 72),
                                SizedBox(
                                  width: 180,
                                  child: Text(
                                    tr('Permissão'),
                                    style: TextStyle(fontSize: 12.5, color: c.text2),
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    tr('Mensagem da permissão (iOS)'),
                                    style: TextStyle(fontSize: 12.5, color: c.text2),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          for (final x in AppPermission.values)
                            _PermissionRow(
                              key: ValueKey('perm:${x.name}'),
                              label: tr(x.label),
                              hasMessage: x.ios.isNotEmpty,
                              enabled: on.contains(x),
                              message: _ctrl.permissionMessage(x),
                              onToggle: (v) => _run(() => _ctrl.setPermission(x, v)),
                              onMessage: (m) => _run(() => _ctrl.setPermissionMessage(x, m)),
                            ),
                          for (final x in custom)
                            _PermissionRow(
                              key: ValueKey('perm:${[x.type, ...x.android, ...x.ios].join(',')}'),
                              label: x.name,
                              detail: [...x.android, ...x.ios].join(', '),
                              hasMessage: x.ios.isNotEmpty,
                              enabled: x.enabled,
                              message: _ctrl.customPermissionMessage(x),
                              onToggle: (v) => _set(x, x, on: v),
                              onMessage: (m) => _run(() => _ctrl.setCustomPermissionMessage(x, m)),
                              onEdit: () => _edit(x),
                              onDelete: () => _delete(x),
                            ),
                          Container(
                            padding: const EdgeInsets.fromLTRB(8, 6, 16, 6),
                            decoration: BoxDecoration(
                              border: Border(top: BorderSide(color: c.border)),
                            ),
                            child: AddLink(
                              tr('Adicionar permissão'),
                              key: const ValueKey('perm-add'),
                              onPressed: _busy ? null : _edit,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _ctrl.isFlutterFlowProject
                          ? tr(
                              'Fica em lib/flutter_flow/permissions_util.dart, no AndroidManifest.xml '
                              'e no Info.plist, como o FlutterFlow escreve.',
                            )
                          : tr(
                              'Fica em lib/widgets/app_permissions.dart (pacote permission_handler, '
                              'o único jeito de pedir permissão no celular), no AndroidManifest.xml e '
                              'no Info.plist.',
                            ),
                      style: TextStyle(fontSize: 12, color: c.textMuted),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_busy) const LinearProgressIndicator(minHeight: 2),
        ],
      ),
    );
  }
}

class _PermissionRow extends StatefulWidget {
  const _PermissionRow({
    super.key,
    required this.label,
    this.detail = '',
    required this.hasMessage,
    required this.enabled,
    required this.message,
    required this.onToggle,
    required this.onMessage,
    this.onEdit,
    this.onDelete,
  });

  final String label;

  /// What a custom one declares (`VIBRATE`), under the name.
  final String detail;

  /// Whether iOS shows a message when asking for it.
  final bool hasMessage;
  final bool enabled;
  final String message;
  final ValueChanged<bool> onToggle;
  final ValueChanged<String> onMessage;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  State<_PermissionRow> createState() => _PermissionRowState();
}

class _PermissionRowState extends State<_PermissionRow> {
  late final _t = TextEditingController(text: widget.message);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(covariant _PermissionRow old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && widget.message != _t.text) _t.text = widget.message;
  }

  @override
  void dispose() {
    _t.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _commit() {
    if (widget.enabled && _t.text != widget.message) widget.onMessage(_t.text);
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 72,
            child: Align(
              alignment: Alignment.centerLeft,
              child: LoomSwitch(value: widget.enabled, onChanged: widget.onToggle),
            ),
          ),
          SizedBox(
            width: 180,
            child: Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: widget.enabled ? FontWeight.w600 : FontWeight.w400,
                      color: widget.enabled ? c.textStrong : c.text2,
                    ),
                  ),
                  if (widget.detail.isNotEmpty && widget.detail != widget.label)
                    Tooltip(
                      message: widget.detail,
                      child: Text(
                        widget.detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: monoStyle(size: 11, color: c.textMuted),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: !widget.hasMessage
                ? Text(
                    tr('Sem mensagem no iOS'),
                    style: TextStyle(fontSize: 12, color: c.textMuted),
                  )
                : TextField(
                    controller: _t,
                    focusNode: _focus,
                    enabled: widget.enabled,
                    style: const TextStyle(fontSize: 13),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: tr('Escreva a mensagem da permissão'),
                    ),
                    onSubmitted: (_) => _commit(),
                  ),
          ),
          if (widget.onEdit != null) ...[
            const SizedBox(width: 8),
            PanelIconButton(
              icon: TablerIcons.pencil,
              tooltip: tr('Editar'),
              onPressed: widget.onEdit,
            ),
            PanelIconButton(icon: TablerIcons.trash, tooltip: S.delete, onPressed: widget.onDelete),
          ],
        ],
      ),
    );
  }
}

/// A new custom permission, or [old] being changed. Gives it and the message
/// iOS shows.
class _CustomPermissionDialog extends StatefulWidget {
  const _CustomPermissionDialog({this.old, required this.message, required this.problem});
  final CustomPermission? old;
  final String message;

  /// Why it can't be saved, or null.
  final String? Function(CustomPermission next) problem;

  @override
  State<_CustomPermissionDialog> createState() => _CustomPermissionDialogState();
}

class _CustomPermissionDialogState extends State<_CustomPermissionDialog> {
  late String? _type = widget.old?.type;
  late final _name = TextEditingController(text: widget.old?.name);
  late final _android = TextEditingController(text: widget.old?.android.join(', '));
  late final _ios = TextEditingController(text: widget.old?.ios.join(', '));
  late final _message = TextEditingController(text: widget.message);
  String? _error;

  @override
  void dispose() {
    for (final t in [_name, _android, _ios, _message]) {
      t.dispose();
    }
    super.dispose();
  }

  /// Fills what the type usually needs, over what is empty or came from the
  /// type before.
  void _pick(String? type) {
    final before = PermissionType.of(_type);
    final now = PermissionType.of(type);
    void fill(TextEditingController t, String? was, String? value) {
      if (t.text.trim().isEmpty || t.text == was) t.text = value ?? '';
    }

    setState(() {
      _type = type;
      _error = null;
      fill(_name, before == null ? null : tr(before.label), now == null ? null : tr(now.label));
      fill(_android, before?.android.join(', '), now?.android.join(', '));
      fill(_ios, before?.ios.join(', '), now?.ios.join(', '));
    });
  }

  void _submit() {
    final android = permissionNames(_android.text);
    final ios = permissionNames(_ios.text);
    final name = _name.text.trim();
    final next = CustomPermission(
      name: name.isNotEmpty ? name : [...android, ...ios, ?_type].firstOrNull ?? '',
      type: _type,
      android: android,
      ios: ios,
    );
    final error = widget.problem(next);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, (next, _message.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final types = [for (final t in permissionTypes) (t.type, tr(t.label))]
      ..sort((a, b) => a.$2.toLowerCase().compareTo(b.$2.toLowerCase()));
    return AlertDialog(
      title: Text(widget.old == null ? tr('Adicionar permissão') : tr('Editar permissão')),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 6),
              DropdownButtonFormField<String?>(
                key: const ValueKey('perm-type'),
                initialValue: _type,
                isExpanded: true,
                decoration: InputDecoration(labelText: tr('Tipo')),
                items: [
                  DropdownMenuItem(value: null, child: Text(tr('Outra (só declarar)'))),
                  for (final (type, label) in types)
                    DropdownMenuItem(value: type, child: Text(label)),
                  // Written by hand, not in the list.
                  if (_type != null && PermissionType.of(_type) == null)
                    DropdownMenuItem(value: _type, child: Text(_type!)),
                ],
                onChanged: _pick,
              ),
              const SizedBox(height: 4),
              Text(
                _type == null
                    ? tr('Fica declarada no app, sem mostrar um pedido. Ex.: VIBRATE.')
                    : tr('Aparece na ação "Pedir permissão".'),
                style: TextStyle(fontSize: 12, color: c.textMuted),
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('perm-name'),
                controller: _name,
                decoration: InputDecoration(labelText: tr('Nome')),
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('perm-android'),
                controller: _android,
                style: monoStyle(size: 13),
                decoration: InputDecoration(
                  labelText: tr('Permissões do Android (separe com vírgula)'),
                  hintText: 'VIBRATE, WAKE_LOCK',
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('perm-ios'),
                controller: _ios,
                style: monoStyle(size: 13),
                decoration: InputDecoration(
                  labelText: tr('Chaves do iOS no Info.plist (separe com vírgula)'),
                  hintText: 'NSMotionUsageDescription',
                ),
                onChanged: (_) => setState(() {}),
              ),
              if (_ios.text.trim().isNotEmpty) ...[
                const SizedBox(height: 14),
                TextField(
                  key: const ValueKey('perm-message'),
                  controller: _message,
                  decoration: InputDecoration(
                    labelText: tr('Mensagem da permissão (iOS)'),
                    hintText: tr('Escreva a mensagem da permissão'),
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: Loom.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(S.cancel)),
        FilledButton(
          onPressed: _submit,
          child: Text(widget.old == null ? tr('Adicionar') : S.save),
        ),
      ],
    );
  }
}
