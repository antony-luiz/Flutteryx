import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/database/firebase_codec.dart';
import '../editor/dialogs.dart';
import '../editor/editor_controller.dart';
import '../../app/links.dart';

/// Banco de dados › Firebase: configuration pasted from the console,
/// packages, and Firestore collections with generated code.
class FirebasePanel extends ConsumerStatefulWidget {
  const FirebasePanel({super.key});

  @override
  ConsumerState<FirebasePanel> createState() => _FirebasePanelState();
}

class _FirebasePanelState extends ConsumerState<FirebasePanel> {
  bool _busy = false;
  String? _error;
  bool _addPlatform = false;

  EditorController get _ctrl => ref.read(editorProvider.notifier);

  Future<void> _run(Future<String?> Function() job) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final e = await job();
    if (mounted) {
      setState(() {
        _busy = false;
        _error = e;
        if (e == null) _addPlatform = false;
      });
    }
  }

  Widget _card(LoomColors c, Widget child) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: c.surface,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: c.border),
    ),
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    ref.watch(editorProvider.select((s) => s.revision));
    ref.watch(editorProvider.select((s) => s.pubspec));
    final projectId = _ctrl.firebaseProjectId;
    final ff = _ctrl.isFlutterFlowFirebase;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                tr(
                  'Banco de documentos (Firestore), login e arquivos do Google. As coleções viram '
                  'classes prontas para ler e gravar.',
                ),
                style: TextStyle(color: c.textMuted),
              ),
            ),
            if (_busy)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
          ],
        ),
        const SizedBox(height: 16),
        if (ff)
          _card(
            c,
            Row(
              children: [
                const Icon(TablerIcons.circle_check, color: Loom.success),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    trf('Firebase configurado pelo FlutterFlow (projeto {0}).', [projectId]),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          )
        else if (projectId == null || _addPlatform)
          _card(
            c,
            _ConnectFirebase(
              busy: _busy,
              connected: projectId != null,
              onConnect: (configs, pkgs) => _run(() => _ctrl.connectFirebase(configs, pkgs)),
              onCancel: projectId == null ? null : () => setState(() => _addPlatform = false),
            ),
          )
        else
          _card(c, _connected(c, projectId)),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(_error!, style: const TextStyle(color: Loom.error)),
          ),
        if (projectId != null && !ff) ...[const SizedBox(height: 20), _collections(c)],
      ],
    );
  }

  Widget _connected(LoomColors c, String projectId) {
    final options = _ctrl.firebaseOptions;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(TablerIcons.circle_check, color: Loom.success),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    trf('Conectado ao projeto {0}', [projectId]),
                    style: const TextStyle(color: Loom.success, fontWeight: FontWeight.w600),
                  ),
                  Text(
                    'lib/firebase_options.dart · main.dart (Firebase.initializeApp)',
                    style: monoStyle(size: 11, color: c.textMuted),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: () => openUrl('https://console.firebase.google.com/project/$projectId'),
              child: Text(tr('Abrir console')),
            ),
            TextButton(
              onPressed: () => setState(() => _addPlatform = true),
              child: Text(tr('Adicionar plataforma')),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SectionLabel(tr('Plataformas')),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final pl in firebasePlatforms)
              Chip(
                avatar: StatusDot(color: options.containsKey(pl) ? Loom.success : c.textDim),
                label: Text(
                  options.containsKey(pl) ? pl : trf('{0} (usa a do Web)', [pl]),
                  style: const TextStyle(fontSize: 12),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        SectionLabel(tr('Pacotes')),
        const SizedBox(height: 6),
        for (final e in EditorController.firebasePackages.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: [
                StatusDot(color: _ctrl.hasPackage(e.key) ? Loom.success : c.textDim),
                const SizedBox(width: 10),
                SizedBox(width: 230, child: Text(tr(e.value))),
                Text(e.key, style: monoStyle(size: 11.5, color: c.textMuted)),
                const Spacer(),
                if (!_ctrl.hasPackage(e.key))
                  TextButton(
                    onPressed: _busy ? null : () => _run(() => _ctrl.addFirebasePackage(e.key)),
                    child: Text('+ ${tr('Instalar')}'),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _collections(LoomColors c) {
    final cols = _ctrl.firestoreCollections;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              tr('Coleções do Firestore'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const Spacer(),
            FilledButton.icon(
              onPressed: () => _edit(null),
              icon: const Icon(TablerIcons.plus, size: 16),
              label: Text(tr('Nova coleção')),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          tr(
            'Cada coleção vira uma classe em lib/database/firestore com ler (lista, em tempo '
            'real, por id) e gravar (adicionar, salvar, apagar). Crie o banco Firestore no '
            'console e ajuste as regras de segurança.',
          ),
          style: TextStyle(color: c.textMuted, fontSize: 12.5),
        ),
        const SizedBox(height: 12),
        if (cols.isEmpty)
          _card(
            c,
            Text(
              tr('Nenhuma coleção ainda. Use "Nova coleção" e defina os campos dos documentos.'),
              style: TextStyle(color: c.textMuted),
            ),
          ),
        for (final col in cols)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: c.border),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(TablerIcons.folder, size: 18, color: c.textMuted),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(col.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                          const SizedBox(width: 10),
                          Text(col.recordClass, style: monoStyle(size: 11.5, color: c.textMuted)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 14,
                        runSpacing: 4,
                        children: [
                          for (final f in col.fields)
                            Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: f.name,
                                    style: const TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                  TextSpan(
                                    text: '  ${f.type}',
                                    style: monoStyle(size: 11.5, color: c.textMuted),
                                  ),
                                ],
                              ),
                            ),
                          if (col.fields.isEmpty)
                            Text(tr('sem campos'), style: TextStyle(color: c.textMuted)),
                        ],
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: tr('Copiar exemplo de uso'),
                  icon: const Icon(TablerIcons.code_dots, size: 16),
                  onPressed: () =>
                      Clipboard.setData(ClipboardData(text: firestoreUsageExample(col))),
                ),
                IconButton(
                  tooltip: tr('Editar'),
                  icon: const Icon(TablerIcons.pencil, size: 16),
                  onPressed: () => _edit(col),
                ),
                IconButton(
                  tooltip: tr('Remover'),
                  icon: const Icon(TablerIcons.trash, size: 16),
                  onPressed: () async {
                    final ok = await confirm(
                      context,
                      trf('Remover a coleção {0}?', [col.name]),
                      tr(
                        'Apaga o arquivo da classe no projeto (dá para desfazer). Os dados no '
                        'Firebase não são apagados.',
                      ),
                    );
                    if (ok) _ctrl.deleteFirestoreCollection(col);
                  },
                ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _edit(FirestoreCollection? old) async {
    final r = await showDialog<FirestoreCollection>(
      context: context,
      builder: (_) => _CollectionDialog(initial: old),
    );
    if (r == null) return;
    final e = _ctrl.saveFirestoreCollection(r, old: old);
    setState(() => _error = e);
  }
}

/// Paste (or open) the configuration of the Firebase apps.
class _ConnectFirebase extends StatefulWidget {
  const _ConnectFirebase({
    required this.busy,
    required this.connected,
    required this.onConnect,
    this.onCancel,
  });
  final bool busy;
  final bool connected;
  final void Function(List<String> configs, Set<String> packages) onConnect;
  final VoidCallback? onCancel;

  @override
  State<_ConnectFirebase> createState() => _ConnectFirebaseState();
}

class _ConnectFirebaseState extends State<_ConnectFirebase> {
  final _web = TextEditingController();

  /// Files picked: platform → content.
  final _files = <String, String>{};
  final _packages = {'cloud_firestore', 'firebase_auth'};

  @override
  void dispose() {
    _web.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: tr('google-services.json ou GoogleService-Info.plist'),
      type: FileType.custom,
      allowedExtensions: const ['json', 'plist'],
    );
    for (final f in files) {
      final path = f.path;
      if (path == null) continue;
      final text = await File(path).readAsString();
      final r = parseFirebaseConfig(text);
      if (r != null) setState(() => _files[r.$1] = text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.connected
              ? tr('Adicionar configuração de plataforma')
              : tr('Conectar ao Firebase'),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          tr(
            '1. No console do Firebase, crie o projeto e adicione um app Web (</>).\n'
            '2. Copie o bloco "const firebaseConfig = {...}" e cole abaixo.\n'
            '3. Opcional: adicione o google-services.json (Android) e o GoogleService-Info.plist '
            '(iOS); sem eles, essas plataformas usam a configuração do Web.',
          ),
          style: TextStyle(color: c.textMuted, fontSize: 12, height: 1.45),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => openUrl('https://console.firebase.google.com'),
            icon: const Icon(TablerIcons.external_link, size: 14),
            label: Text(tr('Abrir o console do Firebase')),
          ),
        ),
        const SizedBox(height: 4),
        TextField(
          controller: _web,
          minLines: 4,
          maxLines: 8,
          style: monoStyle(size: 12),
          decoration: InputDecoration(
            labelText: tr('firebaseConfig do app Web'),
            hintText: 'const firebaseConfig = {\n  apiKey: "…",\n  projectId: "…",\n  …\n};',
            alignLabelWithHint: true,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: _pick,
              icon: const Icon(TablerIcons.file_upload, size: 16),
              label: Text(tr('Adicionar arquivo de Android/iOS')),
            ),
            const SizedBox(width: 10),
            for (final pl in _files.keys)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Chip(
                  avatar: const StatusDot(),
                  label: Text(pl, style: const TextStyle(fontSize: 12)),
                  onDeleted: () => setState(() => _files.remove(pl)),
                ),
              ),
          ],
        ),
        if (!widget.connected) ...[
          const SizedBox(height: 14),
          SectionLabel(tr('Recursos')),
          Material(
            type: MaterialType.transparency,
            child: Column(
              children: [
                for (final e in EditorController.firebasePackages.entries)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: _packages.contains(e.key),
                    title: Text(tr(e.value)),
                    subtitle: Text(e.key, style: monoStyle(size: 11, color: c.textMuted)),
                    onChanged: (v) =>
                        setState(() => v == true ? _packages.add(e.key) : _packages.remove(e.key)),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (widget.onCancel != null)
              TextButton(onPressed: widget.onCancel, child: Text(tr('Cancelar'))),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: widget.busy || (_web.text.trim().isEmpty && _files.isEmpty)
                  ? null
                  : () => widget.onConnect([_web.text, ..._files.values], _packages),
              icon: const Icon(TablerIcons.link, size: 16),
              label: Text(widget.connected ? tr('Salvar') : tr('Conectar')),
            ),
          ],
        ),
      ],
    );
  }
}

/// Name and fields of a Firestore collection.
class _CollectionDialog extends StatefulWidget {
  const _CollectionDialog({this.initial});
  final FirestoreCollection? initial;

  @override
  State<_CollectionDialog> createState() => _CollectionDialogState();
}

class _CollectionDialogState extends State<_CollectionDialog> {
  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  late final _fields = [
    for (final f in widget.initial?.fields ?? const <FirestoreField>[])
      (TextEditingController(text: f.name), ValueNotifier(f.type)),
  ];

  @override
  void initState() {
    super.initState();
    if (_fields.isEmpty) _addField();
  }

  void _addField() => _fields.add((TextEditingController(), ValueNotifier('String')));

  @override
  void dispose() {
    _name.dispose();
    for (final (t, v) in _fields) {
      t.dispose();
      v.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return AlertDialog(
      title: Text(widget.initial == null ? tr('Nova coleção') : tr('Editar coleção')),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _name,
              autofocus: widget.initial == null,
              decoration: InputDecoration(
                labelText: tr('Nome da coleção'),
                hintText: tr('ex.: produtos'),
              ),
            ),
            const SizedBox(height: 14),
            SectionLabel(tr('Campos dos documentos'), count: _fields.length),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    for (final (i, (t, v)) in _fields.indexed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: t,
                                decoration: InputDecoration(
                                  hintText: tr('nome do campo'),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 150,
                              child: ValueListenableBuilder(
                                valueListenable: v,
                                builder: (context, type, _) => DropdownButtonFormField<String>(
                                  initialValue: type,
                                  isDense: true,
                                  items: [
                                    for (final ty in firestoreTypes)
                                      DropdownMenuItem(
                                        value: ty,
                                        child: Text(ty, style: monoStyle(size: 12)),
                                      ),
                                  ],
                                  onChanged: (x) => v.value = x ?? 'String',
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: tr('Remover campo'),
                              icon: Icon(TablerIcons.x, size: 16, color: c.textMuted),
                              onPressed: () => setState(() => _fields.removeAt(i)),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(_addField),
                child: Text('+ ${tr('Adicionar campo')}'),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancelar'))),
        FilledButton(
          onPressed: () {
            final name = _name.text.trim();
            if (name.isEmpty) return;
            Navigator.pop(
              context,
              FirestoreCollection(name, [
                for (final (t, v) in _fields)
                  if (firestoreFieldName(t.text).isNotEmpty)
                    FirestoreField(firestoreFieldName(t.text), v.value),
              ]),
            );
          },
          child: Text(tr('Salvar')),
        ),
      ],
    );
  }
}
