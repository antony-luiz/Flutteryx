import 'dart:async';

import 'package:flutter/material.dart';

import 'api_key_setup.dart';
import 'api_keys.dart';
import '../../core/ai/openrouter.dart' show imageDataUrl;

import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:path/path.dart' as p;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../app/i18n.dart';
import '../../app/icons.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/ai/cli_agent.dart';
import '../../core/ai/mentions.dart';
import '../../core/ai/key_store.dart';
import '../../core/ai/screen_import.dart';
import '../../core/ai/sandbox.dart';
import '../editor/editor_controller.dart';
import '../settings/settings_controller.dart';
import 'ai_account.dart';
import 'ai_controller.dart';
import 'ai_entries.dart';

/// `US$ 0,02` (pt) / `US$0.02` (en); tiny amounts read "< US$ 0,01".
String formatUsd(double v) {
  final pt = appLanguage == AppLanguage.pt;
  String f(double x) {
    final s = x.toStringAsFixed(2);
    return pt ? 'US\$ ${s.replaceAll('.', ',')}' : 'US\$$s';
  }

  if (v > 0 && v < 0.01) return '< ${f(0.01)}';
  return f(v);
}

String engineName(AiEngine e) => e.label;

/// The engine's name, with the API's provider ("Google Gemini").
String engineLabel(WidgetRef ref, AiEngine e) =>
    e == AiEngine.api ? ref.watch(apiKeysProvider).activeConnection?.label ?? tr('API') : e.label;

/// Whether [engine] can take a request now (an API needs a saved key,
/// OpenRouter a connected account).
bool engineReady(WidgetRef ref, AiEngine engine) => switch (engine) {
  AiEngine.api => ref.watch(apiKeysProvider).activeConnection != null,
  AiEngine.openRouter => ref.watch(aiAccountProvider).connected,
  _ => true,
};

/// Mark of each engine (neutral color, like every icon in the app).
Widget engineIcon(AiEngine e, {double size = 13, Color? color}) => switch (e) {
  AiEngine.api => Icon(TablerIcons.key, size: size + 1, color: color),
  AiEngine.openRouter => Icon(TablerIcons.topology_star_3, size: size + 1, color: color),
  AiEngine.claudeCode => FaIcon(FontAwesomeIcons.claude, size: size, color: color),
  AiEngine.codex => FaIcon(FontAwesomeIcons.openai, size: size, color: color),
  AiEngine.gemini => FaIcon(FontAwesomeIcons.google, size: size - 1, color: color),
};

/// IA: a chat about the open project (OpenRouter, Claude Code or Codex).
class AiPage extends ConsumerStatefulWidget {
  const AiPage({super.key});

  @override
  ConsumerState<AiPage> createState() => _AiPageState();
}

class _AiPageState extends ConsumerState<AiPage> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _input.addListener(_onInput);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(aiProvider.notifier).markSeen();
      _focus.requestFocus();
      _toBottom();
      _runRequest();
    });
  }

  /// Runs what another screen handed to this tab (a model, Figma…).
  Future<void> _runRequest() async {
    final r = ref.read(aiRequestProvider.notifier).take();
    if (r == null || !mounted) return;
    switch (r.kind) {
      case AiRequestKind.figma:
        await _importFigma(presetName: r.name, component: r.component);
      case AiRequestKind.image:
        await _importImage(presetName: r.name, component: r.component);
      case AiRequestKind.send:
        await _sendWith(r.text, r.attachments);
      case AiRequestKind.draft:
        _input
          ..text = r.text
          ..selection = TextSelection.collapsed(offset: r.text.length);
        _focus.requestFocus();
    }
  }

  /// Sends [text] with [attachments] when the AI is ready (else the setup
  /// card above says what is missing and the text waits in the box).
  Future<void> _sendWith(String text, List<String> attachments) async {
    final engine = effectiveEngine(
      AiEngine.tryId(ref.read(settingsProvider).aiEngine),
      ref.read(aiEnginesProvider).value,
    );
    if (ref.read(aiProvider).busy || !engineReady(ref, engine)) {
      setState(() {
        _input.text = text;
        _files.addAll(attachments);
      });
      return;
    }
    await ref.read(aiProvider.notifier).send(text, attachments: attachments);
  }

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toBottom() {
    if (!_scroll.hasClients) return;
    _scroll.jumpTo(_scroll.position.maxScrollExtent);
  }

  /// Files picked for the next message.
  final _files = <String>[];

  /// The `@…` being typed, what matches it and the highlighted one.
  ({int start, String query})? _mention;
  List<MentionItem> _matches = const [];
  int _mentionIndex = 0;

  /// Pages, components and files of the project, for `@`.
  List<MentionItem> _mentionItems() {
    final s = ref.read(editorProvider);
    final root = s.root;
    if (root == null) return const [];
    String rel(String f) => p.relative(f, from: root).replaceAll(r'\', '/');
    return mentionItems(
      pages: {for (final c in s.pages) c.name: rel(c.file)},
      components: {for (final c in s.components) c.name: rel(c.file)},
      files: [
        for (final e in s.buffers.entries)
          if (e.value != deletedFile) rel(e.key),
        for (final g in s.codeFiles.values)
          for (final f in g) rel(f),
      ],
    );
  }

  void _onInput() {
    final sel = _input.selection;
    final m = sel.isValid && sel.isCollapsed ? mentionAt(_input.text, sel.baseOffset) : null;
    final matches = m == null
        ? const <MentionItem>[]
        : withSelectedWidget(filterMentions(_mentionItems(), m.query), m.query, _selectedItem());
    if (m == _mention && matches.length == _matches.length) return;
    setState(() {
      _mention = m;
      _matches = matches;
      _mentionIndex = 0;
    });
  }

  void _pickMention(MentionItem item) {
    final m = _mention;
    if (m == null) return;
    final r = insertMention(_input.text, m.start, _input.selection.baseOffset, item.token);
    _input.value = TextEditingValue(
      text: r.text,
      selection: TextSelection.collapsed(offset: r.cursor),
    );
    setState(() {
      _mention = null;
      _matches = const [];
    });
    _focus.requestFocus();
  }

  void _moveMention(int delta) {
    if (_matches.isEmpty) return;
    setState(() => _mentionIndex = (_mentionIndex + delta) % _matches.length);
  }

  void _closeMention() => setState(() {
    _mention = null;
    _matches = const [];
  });

  /// The "@" button: an `@` at the cursor, which opens the list.
  void _startMention() {
    final v = _input.value;
    final at = v.selection.isValid ? v.selection.baseOffset : v.text.length;
    final before = v.text.substring(0, at);
    final insert = before.isEmpty || before.endsWith(' ') || before.endsWith('\n') ? '@' : ' @';
    _input.value = TextEditingValue(
      text: '$before$insert${v.text.substring(at)}',
      selection: TextSelection.collapsed(offset: at + insert.length),
    );
    _focus.requestFocus();
  }

  /// The selected widget: where it is and its code.
  WidgetContext? _widgetContext() {
    final s = ref.read(editorProvider);
    final sel = s.selected;
    final cls = s.current;
    final root = s.root;
    if (sel == null || cls == null || root == null) return null;
    final src = s.buffers[cls.file];
    if (src == null || sel.span.end > src.length) return null;
    int lineOf(int offset) => '\n'.allMatches(src.substring(0, offset)).length + 1;
    return WidgetContext(
      type: sel.type,
      owner: cls.name,
      path: p.relative(cls.file, from: root).replaceAll(r'\', '/'),
      startLine: lineOf(sel.span.offset),
      endLine: lineOf(sel.span.end),
      code: sel.span.of(src),
    );
  }

  /// The selected widget as the first item of the `@` list.
  MentionItem? _selectedItem() {
    final w = _widgetContext();
    if (w == null) return null;
    // `?:` and `</>` can't follow an `@`.
    final token = RegExp(r'^[\w.]+$').hasMatch(w.type) ? w.type : 'widget';
    return MentionItem(token, w.path, MentionKind.widget);
  }

  Future<void> _attach() async {
    final r = await FilePicker.pickFiles(dialogTitle: tr('Anexar arquivos'));
    final paths = r.map((f) => f.path).whereType<String>().toList();
    if (paths.isNotEmpty) setState(() => _files.addAll(paths));
  }

  /// Asks the AI for a page like [image] (a screenshot or a Figma frame).
  Future<void> _sendImport(String prompt, String image) async {
    if (ref.read(aiProvider).busy) return;
    final engine = effectiveEngine(
      AiEngine.tryId(ref.read(settingsProvider).aiEngine),
      ref.read(aiEnginesProvider).value,
    );
    if (!engineReady(ref, engine)) return;
    await ref
        .read(aiProvider.notifier)
        .send('$prompt\n\n[${tr('Imagem de referência')}: $image]', attachments: [image]);
  }

  /// "Criar tela a partir de uma imagem": pick the picture, name the page.
  Future<void> _importImage({String presetName = '', bool component = false}) async {
    final r = await FilePicker.pickFiles(dialogTitle: tr('Imagem da tela'), type: FileType.image);
    final path = r.map((f) => f.path).whereType<String>().firstOrNull;
    if (path == null || !mounted) return;
    await _sendImport(screenFromImagePrompt(presetName, component: component), path);
  }

  /// "Criar tela a partir do Figma": the frame's link and the user's token
  /// (kept encrypted on this computer, like the AI keys).
  Future<void> _importFigma({String presetName = '', bool component = false}) async {
    final store = AiKeyStore.named(ref.read(appDataDirProvider), 'figma');
    final url = TextEditingController();
    final token = TextEditingController(text: store.read() ?? '');
    final name = TextEditingController(text: presetName);
    String? error;
    var busy = false;
    final frame = await showDialog<FigmaFrame>(
      context: context,
      barrierDismissible: false,
      builder: (d) => DisposeWith(
        notifiers: [url, token, name],
        child: StatefulBuilder(
          builder: (d, set) {
            Future<void> go() async {
              if (url.text.trim().isEmpty || token.text.trim().isEmpty) {
                return set(() => error = tr('Cole o link do quadro e o token do Figma.'));
              }
              set(() {
                busy = true;
                error = null;
              });
              try {
                store.write(token.text.trim());
                final f = await fetchFigmaFrame(
                  url.text,
                  token.text.trim(),
                  p.join(ref.read(appDataDirProvider), 'figma'),
                );
                if (d.mounted) Navigator.pop(d, f);
              } on FigmaException catch (e) {
                set(() {
                  busy = false;
                  error = e.message;
                });
              } catch (e) {
                set(() {
                  busy = false;
                  error = trf('Não consegui ler o Figma: {0}', ['$e']);
                });
              }
            }

            return AlertDialog(
              title: Text(
                component
                    ? tr('Criar componente a partir do Figma')
                    : tr('Criar tela a partir do Figma'),
              ),
              content: SizedBox(
                width: 460,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: url,
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: tr('Link do quadro'),
                        hintText: 'https://www.figma.com/design/…?node-id=…',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: token,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: tr('Token de acesso do Figma'),
                        helperText: tr(
                          'No Figma: Configurações › Segurança › Tokens de acesso pessoal. Fica '
                          'guardado só neste computador.',
                        ),
                        helperMaxLines: 2,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: name,
                      decoration: InputDecoration(
                        labelText: component
                            ? tr('Nome do componente (opcional)')
                            : tr('Nome da página (opcional)'),
                      ),
                    ),
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          error!,
                          style: const TextStyle(color: Loom.error, fontSize: 12.5),
                        ),
                      ),
                    if (busy)
                      const Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: LinearProgressIndicator(minHeight: 2),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: busy ? null : () => Navigator.pop(d),
                  child: Text(tr('Cancelar')),
                ),
                FilledButton(onPressed: busy ? null : go, child: Text(tr('Importar'))),
              ],
            );
          },
        ),
      ),
    );
    if (frame == null) return;
    final page = name.text.trim().isEmpty ? frame.name : name.text.trim();
    await _sendImport(
      screenFromFigmaPrompt(page, frame.outline, component: component),
      frame.imagePath,
    );
  }

  Future<void> _send() async {
    var text = _input.text.trim();
    if ((text.isEmpty && _files.isEmpty) || ref.read(aiProvider).busy) return;
    final engine = effectiveEngine(
      AiEngine.tryId(ref.read(settingsProvider).aiEngine),
      ref.read(aiEnginesProvider).value,
    );
    if (!engineReady(ref, engine)) return;
    // The files the `@` mentions name and the selected widget, when it is one
    // of them: for the AI only, the chat shows what was typed.
    final selected = _selectedItem();
    final full = withMentionContext(
      text,
      _mentionItems(),
      widget: selected != null && mentionsIn(text, [selected]).isNotEmpty ? _widgetContext() : null,
    );
    final extra = full.substring(text.length);
    _input.clear();
    final files = [..._files];
    setState(() {
      _files.clear();
    });
    var attachments = const <String>[];
    if (files.isNotEmpty) {
      // Into the project (assets/…, declared in pubspec.yaml), so the AI and
      // the app can use them.
      final ctrl = ref.read(editorProvider.notifier);
      final added = await ctrl.addAssets(files);
      final root = ref.read(editorProvider).root ?? '';
      attachments = [for (final a in added) p.join(root, a)];
      text =
          '${text.isEmpty ? tr('Veja os arquivos anexados.') : text}\n\n'
          '[${tr('Arquivos anexados, já copiados para o projeto')}: ${added.join(', ')}]';
    }
    await ref.read(aiProvider.notifier).send(text, attachments: attachments, context: extra);
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final chat = ref.watch(aiProvider);
    final engine = effectiveEngine(
      AiEngine.tryId(ref.watch(settingsProvider.select((s) => s.aiEngine))),
      ref.watch(aiEnginesProvider).value,
    );
    final root = ref.watch(editorProvider.select((s) => s.root)) ?? '';
    // A request handed over while this tab is open.
    ref.listen(aiRequestProvider, (_, r) {
      if (r != null) WidgetsBinding.instance.addPostFrameCallback((_) => _runRequest());
    });
    // Follow the conversation while it grows (unless the user scrolled up).
    ref.listen(aiProvider.select((s) => s.entries), (_, _) {
      if (!_scroll.hasClients) return;
      final pos = _scroll.position;
      if (pos.maxScrollExtent - pos.pixels < 160) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _toBottom());
      }
    });

    return Container(
      color: c.bg,
      child: Column(
        children: [
          _Header(engine: engine, root: root),
          Divider(height: 1, color: c.border),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 860),
                child: ListView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(28, 18, 28, 18),
                  children: [
                    _Setup(engine: engine),
                    if (chat.entries.isEmpty)
                      _Empty(engine: engine, onPick: (t) => _input.text = t),
                    for (final e in chat.entries) _EntryView(e, engine: engine),
                  ],
                ),
              ),
            ),
          ),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 860),
              child: _Composer(
                controller: _input,
                focus: _focus,
                chat: chat,
                engine: engine,
                onSend: _send,
                files: _files,
                onAttach: _attach,
                onRemoveFile: (f) => setState(() => _files.remove(f)),
                mentions: _matches,
                mentionIndex: _mentionIndex,
                onMention: _pickMention,
                onMentionMove: _moveMention,
                onMentionClose: _closeMention,
                onStartMention: _startMention,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header({required this.engine, required this.root});
  final AiEngine engine;
  final String root;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LoomColors.of(context);
    final busy = ref.watch(aiProvider.select((s) => s.busy));
    final ask = ref.watch(settingsProvider.select((s) => s.aiAskBeforeEdit));
    // Only what this computer has: OpenRouter plus the installed CLIs.
    final engines = ref.watch(aiEnginesProvider).value ?? const <AiEngine>[];
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 16, 14),
      child: Row(
        children: [
          Icon(LoomIcons.ai, size: 18, color: c.textSecondary),
          const SizedBox(width: 8),
          Text(tr('IA'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          const SizedBox(width: 14),
          Expanded(
            child: Tooltip(
              message: tr('A IA só lê e grava dentro da pasta deste projeto.'),
              child: Text(
                root,
                overflow: TextOverflow.ellipsis,
                style: monoStyle(size: 11, color: c.textDim),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Tooltip(
            message: tr('Muda em Configurações › IA'),
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => ref.read(editorProvider.notifier).setView(EditorView.settings),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Row(
                  children: [
                    StatusDot(color: ask ? Loom.success : Loom.warning),
                    const SizedBox(width: 6),
                    Text(
                      ask ? tr('Pergunta antes de editar') : tr('Edita direto'),
                      style: TextStyle(fontSize: 12, color: c.textMuted),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          // Only the AIs that are set up (OpenRouter shows once connected).
          if (engines.isNotEmpty)
            IgnorePointer(
              ignoring: busy,
              child: Opacity(
                opacity: busy ? 0.5 : 1,
                child: Segmented<AiEngine>(
                  // Icons only; the name shows on the selected one.
                  items: [
                    for (final e in engines)
                      Segment(
                        e,
                        e == engine
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [engineIcon(e), const SizedBox(width: 6), Text(e.label)],
                              )
                            : engineIcon(e),
                        tooltip: e.label,
                      ),
                  ],
                  value: engine,
                  onChanged: (e) =>
                      ref.read(settingsProvider.notifier).update((s) => s.copyWith(aiEngine: e.id)),
                ),
              ),
            ),
          const SizedBox(width: 8),
          TextButton.icon(
            onPressed: busy ? null : () => ref.read(aiProvider.notifier).newConversation(),
            icon: const Icon(TablerIcons.plus, size: 15),
            label: Text(tr('Nova conversa')),
          ),
        ],
      ),
    );
  }
}

/// Connect / install / sign-in card when the chosen engine is not ready.
class _Setup extends ConsumerStatefulWidget {
  const _Setup({required this.engine});
  final AiEngine engine;

  @override
  ConsumerState<_Setup> createState() => _SetupState();
}

class _SetupState extends ConsumerState<_Setup> {
  Timer? _poll;

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  /// Opens the CLI's own sign-in window and checks every few seconds until
  /// it is done (5 minutes at most).
  Future<void> _login(AiEngine engine, String exe) async {
    await openCliLogin(engine, exe);
    _poll?.cancel();
    final started = DateTime.now();
    var checking = false;
    _poll = Timer.periodic(const Duration(seconds: 3), (t) async {
      if (checking) return;
      checking = true;
      final ok = await cliLoggedIn(engine, exe);
      checking = false;
      if (!mounted) {
        t.cancel();
        return;
      }
      if (ok == true || DateTime.now().difference(started).inMinutes >= 5) {
        t.cancel();
        setState(() => _poll = null);
        ref.invalidate(cliLoginProvider(engine));
      }
    });
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final engine = widget.engine;
    final c = LoomColors.of(context);
    Widget card(String title, String text, List<Widget> actions, {String? mono}) => Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: LoomCard(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                engineIcon(engine, color: c.textSecondary),
                const SizedBox(width: 8),
                Text(title, style: Theme.of(context).textTheme.titleSmall),
              ],
            ),
            const SizedBox(height: 4),
            Text(text, style: TextStyle(fontSize: 12, color: c.textMuted)),
            if (mono != null) ...[
              const SizedBox(height: 8),
              SelectableText(mono, style: monoStyle(size: 12, color: c.text)),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: actions,
            ),
          ],
        ),
      ),
    );

    if (engine == AiEngine.api) {
      if (ref.watch(apiKeysProvider).activeConnection != null) return const SizedBox.shrink();
      return const Padding(padding: EdgeInsets.only(bottom: 16), child: ApiKeySetupCard());
    }
    if (engine == AiEngine.openRouter) {
      final account = ref.watch(aiAccountProvider);
      if (account.connected) return const SizedBox.shrink();
      return card(
        tr('Conecte o OpenRouter'),
        tr(
          'Uma conta, muitos modelos. Você entra pelo navegador e a chave fica só neste '
          'computador, protegida pelo Windows. O Flutteryx escolhe o modelo e o esforço de cada pedido.',
        ),
        [
          FilledButton(
            onPressed: account.connecting
                ? ref.read(aiAccountProvider.notifier).cancelConnect
                : ref.read(aiAccountProvider.notifier).connect,
            child: Text(account.connecting ? tr('Cancelar') : tr('Conectar OpenRouter')),
          ),
          if (account.connecting)
            Text(
              tr('Autorize no navegador que abriu…'),
              style: TextStyle(fontSize: 12, color: c.textMuted),
            ),
          if (account.error != null)
            Text(account.error!, style: const TextStyle(fontSize: 12, color: Loom.error)),
        ],
      );
    }
    final path = ref.watch(cliPathProvider(engine));
    final exe = path.value;
    if (exe == null) {
      if (path.isLoading) return const SizedBox.shrink();
      return card(
        trf('{0} não está instalado', [engine.label]),
        trf(
          'Instale no terminal (precisa do Node.js) e entre com a sua conta do {0} uma vez; '
          'depois volte aqui.',
          [engine.label],
        ),
        [
          OutlinedButton.icon(
            onPressed: () => Clipboard.setData(ClipboardData(text: engine.installCommand)),
            icon: const Icon(TablerIcons.copy, size: 14),
            label: Text(tr('Copiar comando')),
          ),
          TextButton(
            onPressed: () => ref.invalidate(cliPathProvider(engine)),
            child: Text(tr('Procurar de novo')),
          ),
        ],
        mono: engine.installCommand,
      );
    }
    // Signed in, or no way to tell: nothing to show.
    if (ref.watch(cliLoginProvider(engine)).value != false) return const SizedBox.shrink();
    final waiting = _poll != null;
    return card(
      trf('Entre no {0}', [engine.label]),
      engine == AiEngine.gemini
          ? tr(
              'Abre uma janela do Gemini CLI: escolha como entrar (conta Google ou chave) e '
              'feche quando terminar.',
            )
          : trf(
              'Abre a janela de login do {0} e o navegador. Use a sua assinatura; o Flutteryx não '
              'guarda nada dessa conta.',
              [engine.label],
            ),
      [
        FilledButton(
          onPressed: waiting ? null : () => _login(engine, exe),
          child: Text(tr('Entrar')),
        ),
        if (waiting) ...[
          SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(strokeWidth: 1.6, color: c.accent),
          ),
          Text(
            tr('Esperando o login terminar…'),
            style: TextStyle(fontSize: 12, color: c.textMuted),
          ),
        ],
        TextButton(
          onPressed: () => ref.invalidate(cliLoginProvider(engine)),
          child: Text(tr('Já entrei')),
        ),
      ],
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.engine, required this.onPick});
  final AiEngine engine;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final ideas = [
      tr('Explique como esta página funciona'),
      tr('Crie uma página de login com e-mail e senha'),
      tr('Por que o projeto não compila?'),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 40),
      child: Column(
        children: [
          Icon(TablerIcons.sparkles, size: 28, color: c.textDim),
          const SizedBox(height: 10),
          Text(tr('Peça algo sobre este projeto'), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            engine == AiEngine.openRouter || engine == AiEngine.api
                ? tr(
                    'A IA lê o código, propõe mudanças e confere se tudo continua abrindo no editor.',
                  )
                : trf('O {0} trabalha na pasta do projeto; no fim dá para desfazer a tarefa.', [
                    engineName(engine),
                  ]),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: c.textMuted),
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              for (final i in ideas) OutlinedButton(onPressed: () => onPick(i), child: Text(i)),
            ],
          ),
        ],
      ),
    );
  }
}

class _EntryView extends ConsumerWidget {
  const _EntryView(this.entry, {required this.engine});
  final AiEntry entry;
  final AiEngine engine;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LoomColors.of(context);
    final ctrl = ref.read(aiProvider.notifier);
    final e = entry;
    switch (e) {
      case AiUserEntry():
        return Align(
          alignment: Alignment.centerRight,
          child: Container(
            margin: const EdgeInsets.only(top: 14, bottom: 6, left: 80),
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
            decoration: BoxDecoration(
              color: c.surface2,
              border: Border.all(color: c.cardBorder),
              borderRadius: BorderRadius.circular(10),
            ),
            child: SelectableText(e.text, style: TextStyle(color: c.textStrong, height: 1.4)),
          ),
        );
      case AiReplyEntry():
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: _Markdownish(e.text),
        );
      case AiStepEntry():
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              Icon(_stepIcon(e.kind), size: 13, color: e.failed ? Loom.error : c.textDim),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  AiController.stepText(e.kind, e.target),
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: c.textMuted),
                ),
              ),
            ],
          ),
        );
      case AiEditEntry():
        return _EditCard(e, onDecide: (ok) => ctrl.decide(e.id, ok));
      case AiCommandEntry():
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: LoomCard(
            child: Row(
              children: [
                Icon(TablerIcons.terminal_2, size: 14, color: c.textSecondary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(e.command, style: monoStyle(size: 12, color: c.text)),
                ),
                ..._decision(context, e.status, (ok) => ctrl.decide(e.id, ok), tr('Rodar')),
              ],
            ),
          ),
        );
      case AiDoneEntry():
        return _DoneView(e, engine: engine);
      case AiErrorEntry():
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const StatusDot(color: Loom.error, size: 7),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(e.text, style: TextStyle(color: c.textStrong)),
                  ),
                ],
              ),
              if (e.detail != null && e.detail!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 15, top: 4),
                  child: SelectableText(e.detail!, style: monoStyle(size: 11, color: c.textDim)),
                ),
            ],
          ),
        );
      case AiNoticeEntry():
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(e.text, style: TextStyle(fontSize: 12, color: c.textDim)),
        );
    }
  }

  static IconData _stepIcon(String kind) => switch (kind) {
    'read' || 'read_file' => TablerIcons.file_text,
    'list' || 'list_files' => TablerIcons.folder,
    'search' => TablerIcons.search,
    'edit' || 'edit_file' || 'create_file' => TablerIcons.pencil,
    'check' || 'check_project' => TablerIcons.circle_check,
    'command' || 'run_command' => TablerIcons.terminal_2,
    _ => TablerIcons.dots,
  };
}

List<Widget> _decision(
  BuildContext context,
  AiDecision status,
  ValueChanged<bool> onDecide,
  String acceptLabel,
) {
  final c = LoomColors.of(context);
  return switch (status) {
    AiDecision.pending => [
      OutlinedButton(onPressed: () => onDecide(false), child: Text(tr('Recusar'))),
      const SizedBox(width: 8),
      FilledButton(onPressed: () => onDecide(true), child: Text(acceptLabel)),
    ],
    AiDecision.accepted => [
      const StatusDot(),
      const SizedBox(width: 6),
      Text(tr('Aplicado'), style: TextStyle(fontSize: 12, color: c.textMuted)),
    ],
    AiDecision.rejected => [
      const StatusDot(color: Loom.error),
      const SizedBox(width: 6),
      Text(tr('Recusado'), style: TextStyle(fontSize: 12, color: c.textMuted)),
    ],
  };
}

class _EditCard extends StatefulWidget {
  const _EditCard(this.entry, {required this.onDecide});
  final AiEditEntry entry;
  final ValueChanged<bool> onDecide;

  @override
  State<_EditCard> createState() => _EditCardState();
}

class _EditCardState extends State<_EditCard> {
  static const _collapsed = 24;
  late bool _open = widget.entry.status == AiDecision.pending;
  var _all = false;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final e = widget.entry;
    final hasDiff = e.after != null;
    final diff = hasDiff ? lineDiff(e.before ?? '', e.after!) : const <DiffLine>[];
    final added = diff.where((d) => d.kind == '+').length;
    final removed = diff.where((d) => d.kind == '-').length;
    final shown = _all ? diff : diff.take(_collapsed).toList();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: LoomCard(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: hasDiff ? () => setState(() => _open = !_open) : null,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
                child: Row(
                  children: [
                    const ListDot(active: false, square: true),
                    const SizedBox(width: 8),
                    Text(
                      e.before == null && hasDiff ? tr('Novo arquivo') : tr('Editar'),
                      style: TextStyle(fontSize: 12, color: c.textMuted),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        e.path,
                        overflow: TextOverflow.ellipsis,
                        style: monoStyle(size: 12, color: c.textStrong),
                      ),
                    ),
                    if (hasDiff) ...[
                      Text('+$added', style: monoStyle(size: 11, color: Loom.success)),
                      const SizedBox(width: 6),
                      Text('−$removed', style: monoStyle(size: 11, color: Loom.error)),
                      const SizedBox(width: 10),
                    ],
                    ..._decision(context, e.status, widget.onDecide, tr('Aplicar')),
                  ],
                ),
              ),
            ),
            if (_open && hasDiff) ...[
              Divider(height: 1, color: c.border),
              Container(
                color: c.code,
                padding: const EdgeInsets.symmetric(vertical: 6),
                // Lines fill the card width (their background marks +/−) and
                // scroll sideways when longer.
                child: LayoutBuilder(
                  builder: (context, box) => SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minWidth: box.maxWidth),
                      child: IntrinsicWidth(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final d in shown)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                                color: switch (d.kind) {
                                  '+' => Loom.success.withValues(alpha: 0.08),
                                  '-' => Loom.error.withValues(alpha: 0.08),
                                  _ => null,
                                },
                                child: Text(
                                  '${d.kind} ${d.text}',
                                  style: monoStyle(
                                    size: 11.5,
                                    color: switch (d.kind) {
                                      '+' => Loom.success,
                                      '-' => Loom.error,
                                      _ => c.textMuted,
                                    },
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (diff.length > _collapsed && !_all)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setState(() => _all = true),
                    child: Text(trf('Ver tudo ({0} linhas)', [diff.length])),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DoneView extends ConsumerStatefulWidget {
  const _DoneView(this.entry, {required this.engine});
  final AiDoneEntry entry;
  final AiEngine engine;

  @override
  ConsumerState<_DoneView> createState() => _DoneViewState();
}

class _DoneViewState extends ConsumerState<_DoneView> {
  var _details = false;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final e = widget.entry;
    final ctrl = ref.read(aiProvider.notifier);
    final files = e.files.length;
    final summary = Row(
      children: [
        StatusDot(color: e.undone ? c.textDim : Loom.success, size: 7),
        const SizedBox(width: 8),
        Text(
          e.undone ? tr('Desfeito') : tr('Pronto'),
          style: TextStyle(fontSize: 12, color: c.textStrong, fontWeight: FontWeight.w500),
        ),
        if (e.cost != null) ...[
          Text('  ·  ', style: TextStyle(fontSize: 12, color: c.textDim)),
          Text(formatUsd(e.cost!), style: monoStyle(size: 12, color: c.accent)),
        ],
        if (files > 0) ...[
          Text('  ·  ', style: TextStyle(fontSize: 12, color: c.textDim)),
          Text(trf('{0} arquivo(s)', [files]), style: monoStyle(size: 12, color: c.textMuted)),
        ],
        const Spacer(),
        if (e.detail != null || files > 0)
          TextButton(
            onPressed: () => setState(() => _details = !_details),
            child: Text(_details ? tr('Ocultar detalhes') : tr('Detalhes')),
          ),
        if (e.canUndo && !e.undone && !e.review)
          TextButton.icon(
            onPressed: () => ctrl.undo(e.taskId),
            icon: const Icon(TablerIcons.arrow_back_up, size: 14),
            label: Text(tr('Desfazer')),
          ),
      ],
    );
    final details = Padding(
      padding: const EdgeInsets.only(left: 15, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (e.detail != null) Text(e.detail!, style: monoStyle(size: 11, color: c.textDim)),
          for (final f in e.files) Text(f, style: monoStyle(size: 11, color: c.textMuted)),
        ],
      ),
    );
    if (e.review && !e.undone) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: LoomCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                trf('{0} mudou {1} arquivo(s). Manter as mudanças?', [
                  engineName(widget.engine),
                  files,
                ]),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 6),
              for (final f in e.files.take(12))
                Text(f, style: monoStyle(size: 11.5, color: c.textMuted)),
              if (files > 12)
                Text(
                  trf('… e mais {0}', [files - 12]),
                  style: TextStyle(fontSize: 11, color: c.textDim),
                ),
              const SizedBox(height: 10),
              Row(
                children: [
                  if (e.cost != null)
                    Text(formatUsd(e.cost!), style: monoStyle(size: 12, color: c.accent)),
                  const Spacer(),
                  OutlinedButton(onPressed: () => ctrl.undo(e.taskId), child: Text(tr('Desfazer'))),
                  const SizedBox(width: 8),
                  FilledButton(onPressed: () => ctrl.keep(e.taskId), child: Text(tr('Manter'))),
                ],
              ),
            ],
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [summary, if (_details) details],
      ),
    );
  }
}

/// Plain text with ``` code blocks and `inline code` in mono.
class _Markdownish extends StatelessWidget {
  const _Markdownish(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final parts = text.split('```');
    final children = <Widget>[];
    for (var i = 0; i < parts.length; i++) {
      final part = parts[i];
      if (i.isOdd) {
        // Drop the language tag on the fence line.
        final nl = part.indexOf('\n');
        final code = (nl == -1 ? part : part.substring(nl + 1)).trimRight();
        children.add(
          Container(
            width: double.infinity,
            margin: const EdgeInsets.symmetric(vertical: 6),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: c.code,
              border: Border.all(color: c.border),
              borderRadius: BorderRadius.circular(8),
            ),
            child: SelectableText(code, style: monoStyle(size: 12, color: c.text)),
          ),
        );
      } else if (part.trim().isNotEmpty) {
        children.add(SelectableText.rich(_inline(part.trim(), c)));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
  }

  TextSpan _inline(String s, LoomColors c) {
    final spans = <InlineSpan>[];
    final re = RegExp(r'`([^`\n]+)`|\*\*([^*\n]+)\*\*');
    var at = 0;
    for (final m in re.allMatches(s)) {
      if (m.start > at) spans.add(TextSpan(text: s.substring(at, m.start)));
      spans.add(
        m[1] != null
            ? TextSpan(
                text: m[1],
                style: monoStyle(size: 12, color: c.textStrong),
              )
            : TextSpan(
                text: m[2],
                style: TextStyle(fontWeight: FontWeight.w600, color: c.textStrong),
              ),
      );
      at = m.end;
    }
    if (at < s.length) spans.add(TextSpan(text: s.substring(at)));
    return TextSpan(
      style: TextStyle(color: c.text, height: 1.5),
      children: spans,
    );
  }
}

class _Composer extends ConsumerWidget {
  const _Composer({
    required this.controller,
    required this.focus,
    required this.chat,
    required this.engine,
    required this.onSend,
    this.files = const [],
    this.onAttach,
    this.onRemoveFile,
    this.mentions = const [],
    this.mentionIndex = 0,
    this.onMention,
    this.onMentionMove,
    this.onMentionClose,
    this.onStartMention,
  });

  /// What matches the `@…` being typed (the list over the box).
  final List<MentionItem> mentions;
  final int mentionIndex;
  final ValueChanged<MentionItem>? onMention;
  final ValueChanged<int>? onMentionMove;
  final VoidCallback? onMentionClose;
  final VoidCallback? onStartMention;

  final TextEditingController controller;
  final FocusNode focus;
  final AiChatState chat;
  final AiEngine engine;
  final VoidCallback onSend;
  final List<String> files;
  final VoidCallback? onAttach;

  final ValueChanged<String>? onRemoveFile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LoomColors.of(context);
    final ctrl = ref.read(aiProvider.notifier);
    // No AI set up: nothing can be asked until an API key is saved.
    final ready = engineReady(ref, engine);
    final balance = engine == AiEngine.openRouter ? ref.watch(aiAccountProvider).balance : null;
    final canRetry =
        engine == AiEngine.openRouter &&
        !chat.busy &&
        (chat.status == AiStatus.done || chat.status == AiStatus.failed) &&
        chat.entries.any((e) => e is AiUserEntry);
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 6, 28, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 28,
            child: Row(
              children: [
                if (chat.busy) ...[
                  SizedBox(
                    width: 12,
                    height: 12,
                    child: chat.status == AiStatus.waiting
                        ? const StatusDot(color: Loom.warning, size: 8)
                        : CircularProgressIndicator(strokeWidth: 1.6, color: c.accent),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      chat.statusText ?? tr('Trabalhando…'),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: c.textMuted),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: ctrl.stop,
                    icon: const Icon(TablerIcons.player_stop, size: 14),
                    label: Text(tr('Parar')),
                  ),
                ] else ...[
                  if (canRetry)
                    Tooltip(
                      message: tr('Repete o último pedido com um modelo mais forte'),
                      child: TextButton.icon(
                        onPressed: ctrl.retry,
                        icon: const Icon(TablerIcons.rotate, size: 14),
                        label: Text(tr('Tentar de novo')),
                      ),
                    ),
                  const Spacer(),
                  if (balance?.remaining != null)
                    Text(
                      trf('Saldo {0}', [formatUsd(balance!.remaining!)]),
                      style: monoStyle(size: 11, color: c.textDim),
                    ),
                ],
              ],
            ),
          ),
          if (files.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final f in files)
                    InputChip(
                      avatar: Icon(
                        imageDataUrl(f) != null ? TablerIcons.photo : TablerIcons.paperclip,
                        size: 14,
                      ),
                      label: Text(p.basename(f), style: const TextStyle(fontSize: 12)),
                      onDeleted: () => onRemoveFile?.call(f),
                    ),
                ],
              ),
            ),
          // `@`: the selected widget, pages, components and files to mention.
          if (mentions.isNotEmpty)
            Container(
              key: const ValueKey('ai-mentions'),
              margin: const EdgeInsets.only(bottom: 6),
              constraints: const BoxConstraints(maxHeight: 260),
              decoration: BoxDecoration(
                color: c.surface2,
                border: Border.all(color: c.borderStrong),
                borderRadius: BorderRadius.circular(8),
              ),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 4),
                children: [
                  for (var i = 0; i < mentions.length; i++)
                    InkWell(
                      onTap: () => onMention?.call(mentions[i]),
                      child: Container(
                        color: i == mentionIndex ? c.selected : null,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        child: Row(
                          children: [
                            switch (mentions[i].kind) {
                              MentionKind.page => ListDot(active: i == mentionIndex),
                              MentionKind.component => ListDot(
                                active: i == mentionIndex,
                                square: true,
                              ),
                              MentionKind.file => Icon(
                                TablerIcons.file_text,
                                size: 13,
                                color: c.textMuted,
                              ),
                              MentionKind.widget => Icon(
                                TablerIcons.components,
                                size: 13,
                                color: c.textMuted,
                              ),
                            },
                            const SizedBox(width: 8),
                            Text(
                              mentions[i].token,
                              style: monoStyle(
                                size: 12,
                                color: i == mentionIndex ? c.textStrong : c.text,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                mentions[i].kind == MentionKind.file
                                    ? mentions[i].kindLabel
                                    : '${mentions[i].kindLabel} · ${mentions[i].path}',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11, color: c.textMuted),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          Container(
            decoration: BoxDecoration(
              color: c.surface2,
              border: Border.all(color: c.borderStrong),
              borderRadius: BorderRadius.circular(10),
            ),
            padding: const EdgeInsets.fromLTRB(4, 4, 6, 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: tr('Anexar imagens ou arquivos'),
                  onPressed: chat.busy || !ready ? null : onAttach,
                  icon: Icon(TablerIcons.paperclip, size: 18, color: c.textSecondary),
                ),
                IconButton(
                  key: const ValueKey('ai-mention-button'),
                  tooltip: tr('Citar o widget selecionado, uma página, componente ou arquivo (@)'),
                  onPressed: chat.busy || !ready ? null : onStartMention,
                  icon: Icon(TablerIcons.at, size: 18, color: c.textSecondary),
                ),
                Expanded(
                  child: CallbackShortcuts(
                    // With the `@` list open, the keys move in it and pick.
                    bindings: mentions.isNotEmpty
                        ? {
                            const SingleActivator(LogicalKeyboardKey.enter): () =>
                                onMention?.call(mentions[mentionIndex]),
                            const SingleActivator(LogicalKeyboardKey.tab): () =>
                                onMention?.call(mentions[mentionIndex]),
                            const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                                onMentionMove?.call(1),
                            const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                                onMentionMove?.call(-1),
                            const SingleActivator(LogicalKeyboardKey.escape): () =>
                                onMentionClose?.call(),
                          }
                        : {const SingleActivator(LogicalKeyboardKey.enter): onSend},
                    child: TextField(
                      controller: controller,
                      focusNode: focus,
                      enabled: ready,
                      minLines: 1,
                      maxLines: 8,
                      keyboardType: TextInputType.multiline,
                      decoration: InputDecoration(
                        hintText: ready
                            ? trf('Peça para o {0}…', [engineLabel(ref, engine)])
                            : tr('Configure uma chave de API acima para começar.'),
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: tr('Enviar'),
                  onPressed: chat.busy || !ready ? null : onSend,
                  icon: Icon(TablerIcons.arrow_up, color: chat.busy ? c.textDim : c.textStrong),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              _ModelBar(engine: engine, enabled: !chat.busy),
              const Spacer(),
              const KbdHint('Enter'),
              const SizedBox(width: 6),
              Text(tr('envia'), style: TextStyle(fontSize: 11, color: c.textDim)),
              const SizedBox(width: 12),
              const KbdHint('Shift+Enter'),
              const SizedBox(width: 6),
              Text(tr('quebra linha'), style: TextStyle(fontSize: 11, color: c.textDim)),
            ],
          ),
        ],
      ),
    );
  }
}

/// Model and effort of the coding CLI, under the message box (like Claude
/// Code). OpenRouter only says it chooses both on its own.
class _ModelBar extends ConsumerWidget {
  const _ModelBar({required this.engine, required this.enabled});
  final AiEngine engine;
  final bool enabled;

  static String modelLabel(String m) => m.isEmpty
      ? tr('Modelo padrão')
      : m.contains('-') && m.contains(RegExp(r'\d'))
      ? m // a full id (gpt-5.5) stays as it is
      : m.split('-').map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}').join(' ');

  static String effortLabel(String e) => switch (e) {
    '' => tr('Esforço padrão'),
    'minimal' => tr('Esforço mínimo'),
    'low' => tr('Esforço baixo'),
    'medium' => tr('Esforço médio'),
    'high' => tr('Esforço alto'),
    'xhigh' => tr('Esforço muito alto'),
    'max' => tr('Esforço máximo'),
    _ => e,
  };

  Future<void> _customModel(BuildContext context, WidgetRef ref, String current) async {
    final ctrl = TextEditingController(text: current);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(trf('Modelo do {0}', [engine.label])),
        content: SizedBox(
          width: 360,
          child: TextField(
            controller: ctrl,
            autofocus: true,
            style: monoStyle(size: 12.5),
            decoration: InputDecoration(hintText: engine.models.firstOrNull),
            onSubmitted: (v) => Navigator.pop(ctx, v),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancelar'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: Text(tr('Usar'))),
        ],
      ),
    );
    ctrl.dispose();
    if (name != null) _set(ref, model: name.trim());
  }

  void _set(WidgetRef ref, {String? model, String? effort}) =>
      ref.read(settingsProvider.notifier).update((s) {
        Map<String, String> put(Map<String, String> m, String v) =>
            {...m, engine.id: v}..removeWhere((_, x) => x.isEmpty);
        return s.copyWith(
          aiCliModels: model == null ? null : put(s.aiCliModels, model),
          aiCliEfforts: effort == null ? null : put(s.aiCliEfforts, effort),
        );
      });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LoomColors.of(context);
    if (engine == AiEngine.openRouter) {
      return Tooltip(
        message: tr(
          'Um modelo barato classifica cada pedido como simples, médio ou complexo; isso escolhe '
          'o modelo e o esforço. Erros seguidos sobem um nível; sem saldo, usa os modelos grátis.',
        ),
        child: Row(
          children: [
            engineIcon(engine, size: 11, color: c.textDim),
            const SizedBox(width: 6),
            Text(
              tr('Modelo e esforço automáticos'),
              style: TextStyle(fontSize: 11.5, color: c.textMuted),
            ),
          ],
        ),
      );
    }
    final s = ref.watch(settingsProvider);
    final model = s.aiCliModels[engine.id] ?? '';
    final effort = s.aiCliEfforts[engine.id] ?? '';
    const custom = '\u0000custom';
    return Row(
      children: [
        _Chip(
          enabled: enabled,
          icon: engineIcon(engine, size: 11, color: c.textSecondary),
          label: modelLabel(model),
          tooltip: tr('Modelo'),
          selected: model,
          items: [
            ('', modelLabel('')),
            for (final m in engine.models) (m, modelLabel(m)),
            if (model.isNotEmpty && !engine.models.contains(model)) (model, model),
            (custom, tr('Outro…')),
          ],
          onSelected: (v) => v == custom ? _customModel(context, ref, model) : _set(ref, model: v),
        ),
        if (engine.efforts.isNotEmpty) ...[
          const SizedBox(width: 4),
          _Chip(
            enabled: enabled,
            label: effortLabel(effort),
            tooltip: tr('Esforço de raciocínio'),
            selected: effort,
            items: [('', effortLabel('')), for (final e in engine.efforts) (e, effortLabel(e))],
            onSelected: (v) => _set(ref, effort: v),
          ),
        ],
      ],
    );
  }
}

/// Small text menu button ("Opus ⌄") under the message box.
class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.items,
    required this.selected,
    required this.onSelected,
    required this.tooltip,
    this.icon,
    this.enabled = true,
  });

  final String label;
  final List<(String, String)> items;
  final String selected;
  final ValueChanged<String> onSelected;
  final String tooltip;
  final Widget? icon;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return PopupMenuButton<String>(
      popUpAnimationStyle: LoomMotion.popupStyle,
      tooltip: tooltip,
      enabled: enabled,
      position: PopupMenuPosition.over,
      onSelected: onSelected,
      itemBuilder: (_) => [
        for (final (v, l) in items)
          PopupMenuItem(
            value: v,
            height: 30,
            child: Row(
              children: [
                SizedBox(
                  width: 18,
                  child: v == selected ? Icon(TablerIcons.check, size: 14, color: c.accent) : null,
                ),
                Text(l),
              ],
            ),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[icon!, const SizedBox(width: 6)],
            Text(label, style: TextStyle(fontSize: 11.5, color: c.textSecondary)),
            Icon(TablerIcons.chevron_down, size: 14, color: c.textDim),
          ],
        ),
      ),
    );
  }
}
