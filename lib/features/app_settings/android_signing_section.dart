import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:path/path.dart' as p;

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/project/android_signing.dart';
import '../../core/project/app_config.dart';
import '../editor/dialogs.dart';
import '../editor/editor_controller.dart';
import '../editor/run_controller.dart';

/// Configurações do app › Build › Assinatura Android: the upload key of the
/// stores (create one or use one the user has), wired into the project, and
/// the signed App Bundle / APK in one click.
class AndroidSigningSection extends ConsumerStatefulWidget {
  const AndroidSigningSection({super.key});

  @override
  ConsumerState<AndroidSigningSection> createState() => _AndroidSigningSectionState();
}

class _AndroidSigningSectionState extends ConsumerState<AndroidSigningSection> {
  SigningState _state = SigningState.noAndroid;
  AndroidSigning? _props;
  KeyFingerprints? _prints;
  String? _error;

  String? get _root => ref.read(editorProvider).root;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final root = _root;
    if (root == null) return;
    setState(() {
      _state = AndroidSigning.state(root);
      _props = AndroidSigning.read(root);
      _prints = null;
    });
    final props = _props;
    final tool = Keytool.find();
    if (_state != SigningState.ready || props == null || tool == null) return;
    try {
      final f = await tool.fingerprints(
        props.keystorePath(root),
        props.keyAlias,
        props.storePassword,
      );
      if (mounted) setState(() => _prints = f);
    } on SigningException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {}
  }

  /// Saves key.properties and wires build.gradle with [props].
  void _apply(AndroidSigning props) {
    final root = _root!;
    props.write(root);
    AndroidSigning.wireProject(root);
    _error = null;
    _refresh();
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(tr('Pronto: o build de produção sai assinado com a sua chave.'))),
    );
  }

  Future<void> _create() async {
    final root = _root;
    if (root == null) return;
    final id = AppConfig.read(root).packageId ?? ref.read(editorProvider).projectName;
    final props = await showDialog<AndroidSigning>(
      context: context,
      builder: (_) => _CreateKeyDialog(path: AndroidSigning.newKeystorePath(id)),
    );
    if (props != null && mounted) _guard(() => _apply(props));
  }

  Future<void> _useExisting() async {
    final props = await showDialog<AndroidSigning>(
      context: context,
      builder: (_) => _ExistingKeyDialog(initial: _props),
    );
    if (props != null && mounted) _guard(() => _apply(props));
  }

  void _guard(void Function() job) {
    try {
      job();
    } on SigningException catch (e) {
      setState(() => _error = e.message);
    } on FileSystemException catch (e) {
      setState(() => _error = e.message);
    }
  }

  Future<void> _remove() async {
    final ok = await confirm(
      context,
      tr('Remover a assinatura?'),
      tr(
        'O android/key.properties é apagado e o build volta a sair com a chave de teste. '
        'O arquivo da chave continua onde está.',
      ),
    );
    if (!ok || _root == null) return;
    AndroidSigning.remove(_root!);
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final root = _root;
    final run = ref.read(runProvider.notifier);
    final busy = ref.watch(runProvider.select((s) => s.busy)) != null;
    Widget note(String t) => Text(t, style: TextStyle(fontSize: 12, color: c.textMuted));
    Widget status(Color color, String text) => Row(
      children: [
        StatusDot(color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text, style: TextStyle(color: c.textStrong)),
        ),
      ],
    );
    Widget info(String label, String value, {bool copy = false}) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          SizedBox(
            width: 70,
            child: Text(label, style: TextStyle(fontSize: 12, color: c.textMuted)),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: monoStyle(size: copy ? 11 : 12, color: c.text2),
            ),
          ),
          if (copy && value.isNotEmpty)
            IconButton(
              tooltip: tr('Copiar'),
              visualDensity: VisualDensity.compact,
              icon: const Icon(TablerIcons.copy, size: 14),
              onPressed: () => Clipboard.setData(ClipboardData(text: value)),
            ),
        ],
      ),
    );

    final children = <Widget>[SectionLabel(tr('Assinatura Android')), const SizedBox(height: 12)];
    switch (_state) {
      case SigningState.noAndroid:
        children.addAll([
          note(tr('O app ainda não tem a plataforma Android.')),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              onPressed: () => appSettingsSectionRequest.value = 'platforms',
              child: Text(tr('Abrir Plataformas')),
            ),
          ),
        ]);
      case SigningState.debugKey:
        children.addAll([
          status(Loom.warning, tr('O build sai com a chave de teste, que a Play Store recusa.')),
          const SizedBox(height: 6),
          note(
            tr(
              'Crie a sua chave de envio uma vez e use-a em todas as versões do app. O Flutteryx '
              'guarda a chave fora do projeto e configura o build.gradle.',
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(onPressed: _create, child: Text(tr('Criar minha chave'))),
              OutlinedButton(
                onPressed: _useExisting,
                child: Text(tr('Usar uma chave que já tenho')),
              ),
            ],
          ),
        ]);
      case SigningState.missingKeystore:
        children.addAll([
          status(
            Loom.error,
            tr('A chave configurada não está neste computador: o build vai falhar.'),
          ),
          info(tr('Chave'), _props?.keystorePath(root!) ?? ''),
          const SizedBox(height: 8),
          note(tr('Copie o arquivo da chave para esse caminho ou escolha onde ele está.')),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(onPressed: _useExisting, child: Text(tr('Escolher a chave…'))),
              TextButton(onPressed: _remove, child: Text(tr('Remover a assinatura'))),
            ],
          ),
        ]);
      case SigningState.ready:
        final props = _props!;
        children.addAll([
          status(Loom.success, tr('O build de produção sai assinado com a sua chave.')),
          const SizedBox(height: 4),
          info(tr('Chave'), props.keystorePath(root!)),
          info(tr('Alias'), props.keyAlias),
          info('SHA-1', _prints?.sha1 ?? '…', copy: true),
          info('SHA-256', _prints?.sha256 ?? '…', copy: true),
          const SizedBox(height: 8),
          note(
            tr(
              'Guarde uma cópia do arquivo da chave e da senha em lugar seguro: sem eles não dá '
              'para enviar atualizações do app na Play Store. O SHA-1 e o SHA-256 são pedidos '
              'pelo Firebase e pelo login com Google.',
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: () => Process.run('explorer', ['/select,', props.keystorePath(root)]),
                child: Text(tr('Abrir a pasta da chave')),
              ),
              TextButton(onPressed: _useExisting, child: Text(tr('Trocar a chave'))),
              TextButton(onPressed: _remove, child: Text(tr('Remover a assinatura'))),
            ],
          ),
        ]);
    }
    if (_error != null) {
      children.addAll([
        const SizedBox(height: 10),
        SelectableText(_error!, style: const TextStyle(fontSize: 12.5, color: Loom.error)),
      ]);
    }

    final cfg = root == null ? null : AppConfig.read(root);
    final card = Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
    if (_state == SigningState.noAndroid || cfg == null) return card;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        card,
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          decoration: BoxDecoration(
            color: c.surface,
            border: Border.all(color: c.border),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionLabel(tr('Gerar para a loja')),
              const SizedBox(height: 12),
              Row(
                children: [
                  Text(tr('Versão'), style: TextStyle(fontSize: 12, color: c.textMuted)),
                  const SizedBox(width: 8),
                  Text(
                    '${cfg.version} (build ${cfg.build})',
                    style: monoStyle(size: 12.5, color: c.accent),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () => appSettingsSectionRequest.value = 'details',
                    child: Text(tr('Mudar')),
                  ),
                ],
              ),
              note(
                tr(
                  'A Play Store só aceita um envio com o número de build maior que o do anterior.',
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: busy ? null : () => run.buildTarget('appbundle'),
                    icon: const Icon(TablerIcons.building_store, size: 16),
                    label: Text(tr('Gerar App Bundle (Play Store)')),
                  ),
                  OutlinedButton.icon(
                    onPressed: busy ? null : () => run.buildTarget('apk'),
                    icon: const Icon(TablerIcons.brand_android, size: 16),
                    label: Text(tr('Gerar APK')),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              note(
                _state == SigningState.ready
                    ? tr(
                        'O arquivo .aab fica em build/app/outputs/bundle/release: envie-o no Google Play Console (Produção ou Teste interno).',
                      )
                    : tr('Sem a sua chave, o arquivo sai com a chave de teste (só para testar).'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Dialog frame of the program (as "Importar de outro projeto").
class _KeyDialog extends StatelessWidget {
  const _KeyDialog({
    required this.title,
    required this.help,
    required this.children,
    required this.action,
    required this.onAction,
    this.error,
    this.busy = false,
  });
  final String title;
  final String help;
  final List<Widget> children;
  final String action;
  final VoidCallback? onAction;
  final String? error;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(help, style: TextStyle(fontSize: 12, color: c.textMuted)),
              const SizedBox(height: 14),
              ...children,
              if (error != null) ...[
                const SizedBox(height: 10),
                SelectableText(error!, style: const TextStyle(fontSize: 12.5, color: Loom.error)),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  if (busy)
                    const SizedBox.square(
                      dimension: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  const Spacer(),
                  TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancelar'))),
                  const SizedBox(width: 8),
                  FilledButton(onPressed: busy ? null : onAction, child: Text(action)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CreateKeyDialog extends StatefulWidget {
  const _CreateKeyDialog({required this.path});
  final String path;

  @override
  State<_CreateKeyDialog> createState() => _CreateKeyDialogState();
}

class _CreateKeyDialogState extends State<_CreateKeyDialog> {
  final _name = TextEditingController();
  final _org = TextEditingController();
  final _country = TextEditingController(text: 'BR');
  final _pass = TextEditingController();
  final _pass2 = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_name, _org, _country, _pass, _pass2]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _ok() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _error = tr('Diga seu nome ou o da empresa.'));
      return;
    }
    if (_pass.text.length < 6) {
      setState(() => _error = tr('A senha precisa de pelo menos 6 caracteres.'));
      return;
    }
    if (_pass.text != _pass2.text) {
      setState(() => _error = tr('As senhas não são iguais.'));
      return;
    }
    final tool = Keytool.find();
    if (tool == null) {
      setState(
        () => _error = tr(
          'Não achei o keytool (vem com o Java do Android Studio). Instale o Android Studio ou defina JAVA_HOME.',
        ),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await tool.create(
        path: widget.path,
        alias: 'upload',
        password: _pass.text,
        name: _name.text,
        organization: _org.text,
        country: _country.text,
      );
      if (!mounted) return;
      Navigator.pop(
        context,
        AndroidSigning(
          storeFile: widget.path,
          storePassword: _pass.text,
          keyAlias: 'upload',
          keyPassword: _pass.text,
        ),
      );
    } on SigningException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return _KeyDialog(
      title: tr('Criar a chave do app'),
      help: tr(
        'A chave assina o app para a Play Store. Ela vale por 27 anos e todas as atualizações '
        'precisam dela.',
      ),
      action: tr('Criar chave'),
      onAction: _ok,
      error: _error,
      busy: _busy,
      children: [
        TextField(
          controller: _name,
          autofocus: true,
          decoration: InputDecoration(labelText: tr('Seu nome ou da empresa')),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _org,
                decoration: InputDecoration(labelText: tr('Empresa (opcional)')),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 90,
              child: TextField(
                controller: _country,
                maxLength: 2,
                decoration: InputDecoration(labelText: tr('País'), counterText: ''),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _pass,
          obscureText: true,
          decoration: InputDecoration(labelText: tr('Senha da chave')),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _pass2,
          obscureText: true,
          decoration: InputDecoration(labelText: tr('Repita a senha')),
          onSubmitted: (_) => _ok(),
        ),
        const SizedBox(height: 12),
        Text(tr('A chave fica em:'), style: TextStyle(fontSize: 12, color: c.textMuted)),
        const SizedBox(height: 2),
        SelectableText(widget.path, style: monoStyle(size: 12, color: c.text2)),
      ],
    );
  }
}

class _ExistingKeyDialog extends StatefulWidget {
  const _ExistingKeyDialog({this.initial});
  final AndroidSigning? initial;

  @override
  State<_ExistingKeyDialog> createState() => _ExistingKeyDialogState();
}

class _ExistingKeyDialogState extends State<_ExistingKeyDialog> {
  String? _path;
  late final _alias = TextEditingController(text: widget.initial?.keyAlias ?? '');
  final _pass = TextEditingController();
  final _keyPass = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _alias.dispose();
    _pass.dispose();
    _keyPass.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final r = await FilePicker.pickFiles(
      dialogTitle: tr('Arquivo da chave (.jks ou .keystore)'),
      type: FileType.custom,
      allowedExtensions: ['jks', 'keystore', 'p12'],
    );
    if (r.isEmpty || r.first.path == null) return;
    setState(() => _path = r.first.path);
  }

  Future<void> _ok() async {
    final path = _path;
    if (path == null) {
      setState(() => _error = tr('Escolha o arquivo da chave.'));
      return;
    }
    final tool = Keytool.find();
    if (tool == null) {
      setState(
        () => _error = tr(
          'Não achei o keytool (vem com o Java do Android Studio). Instale o Android Studio ou defina JAVA_HOME.',
        ),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final names = await tool.aliases(path, _pass.text);
      var alias = _alias.text.trim();
      if (alias.isEmpty && names.isNotEmpty) alias = names.first;
      if (!names.contains(alias)) {
        throw SigningException(
          trf('Esse nome (alias) não existe na chave. Nomes nela: {0}', [names.join(', ')]),
        );
      }
      if (!mounted) return;
      Navigator.pop(
        context,
        AndroidSigning(
          storeFile: path,
          storePassword: _pass.text,
          keyAlias: alias,
          keyPassword: _keyPass.text.isEmpty ? _pass.text : _keyPass.text,
        ),
      );
    } on SigningException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return _KeyDialog(
      title: tr('Usar uma chave que já tenho'),
      help: tr(
        'Escolha a chave com que o app já foi publicado (ou a que você criou no Android Studio).',
      ),
      action: tr('Usar esta chave'),
      onAction: _ok,
      error: _error,
      busy: _busy,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _path == null ? tr('Nenhum arquivo escolhido') : p.normalize(_path!),
                overflow: TextOverflow.ellipsis,
                style: monoStyle(size: 12, color: _path == null ? c.textMuted : c.text2),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(onPressed: _pick, child: Text(tr('Escolher arquivo…'))),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _pass,
          obscureText: true,
          decoration: InputDecoration(labelText: tr('Senha da chave')),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _alias,
          decoration: InputDecoration(
            labelText: tr('Nome da chave (alias)'),
            hintText: tr('vazio: usa o único que houver'),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _keyPass,
          obscureText: true,
          decoration: InputDecoration(labelText: tr('Senha do alias (só se for diferente)')),
          onSubmitted: (_) => _ok(),
        ),
      ],
    );
  }
}
