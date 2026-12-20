import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

import '../features/console/console_model.dart';
import '../features/flutter_sdk/flutter_base_dialog.dart';
import '../features/editor/editor_controller.dart';
import '../features/editor/editor_page.dart';
import '../features/home/home_page.dart';
import '../features/home/loading_view.dart';
import '../features/welcome/welcome_page.dart';
import '../features/console/live_check.dart';
import '../features/settings/settings_controller.dart';
import '../main.dart';
import 'i18n.dart';
import 'strings.dart';
import 'theme.dart';

class LoomApp extends ConsumerWidget {
  const LoomApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dark = ref.watch(settingsProvider.select((s) => s.darkTheme));
    // Ready before a project opens, so it checks from the first second.
    ref.watch(liveCheckProvider);
    return MaterialApp(
      title: S.appName,
      debugShowCheckedModeBanner: false,
      theme: buildLoomTheme(dark: dark),
      // Built-in texts (menus, dialogs, licenses page) in the app language.
      locale: appLanguage == AppLanguage.pt ? const Locale('pt', 'BR') : const Locale('en'),
      supportedLocales: const [Locale('pt', 'BR'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: const _Root(),
    );
  }
}

class _Root extends ConsumerStatefulWidget {
  const _Root();

  @override
  ConsumerState<_Root> createState() => _RootState();
}

class _RootState extends ConsumerState<_Root> with WindowListener {
  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref
          .read(consoleProvider)
          .info(
            trf('Inicialização até o primeiro quadro: {0} ms', [startupWatch.elapsedMilliseconds]),
          );
      // The Flutter this version recommends, offered a moment after the app
      // is up (installed builds only; after the first-launch welcome).
      if (!kDebugMode && ref.read(settingsProvider).welcomeDone) {
        Future<void>.delayed(const Duration(seconds: 3), () async {
          if (mounted) await offerFlutterBaseAtStartup(context, ref);
        });
      }
      // Startup measurement hook (see tool/measure_startup.ps1).
      final probe = Platform.environment['FLUTTERLOOM_STARTUP_PROBE'];
      if (probe != null) {
        File(probe).writeAsStringSync(
          '${DateTime.now().millisecondsSinceEpoch} ${startupWatch.elapsedMilliseconds}',
        );
        exit(0);
      }
    });
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  Future<void> onWindowClose() async {
    final editor = ref.read(editorProvider);
    if (editor.isDirty) {
      final choice = await confirmUnsaved(context);
      if (choice == null) return;
      if (choice) await ref.read(editorProvider.notifier).save();
    }
    await shutdownChildren();
    // Ends the process itself: nothing (a read still blocked inside Windows)
    // may keep it alive without its window, holding the single-instance lock
    // so Flutteryx would not open again.
    exit(0);
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(settingsProvider.select((s) => s.welcomeDone))) return const WelcomePage();
    final open = ref.watch(editorProvider.select((s) => s.isOpen));
    final loading = ref.watch(editorProvider.select((s) => s.loading));
    final name = ref.watch(editorProvider.select((s) => s.projectName));
    final root = ref.watch(editorProvider.select((s) => s.root));
    windowManager.setTitle(open ? '${S.appName} — $name' : S.appName).catchError((_) {});
    final ctrl = ref.read(editorProvider.notifier);
    return Stack(
      fit: StackFit.expand,
      children: [
        // While loading only the loading screen; afterwards it stays on top
        // until the editor has drawn its first frames.
        if (!loading) open ? const EditorPage() : const HomePage(),
        ValueListenableBuilder(
          valueListenable: ctrl.loadStatus,
          builder: (context, st, _) => st == null
              ? const SizedBox.shrink()
              : ProjectLoadingView(root: root, text: st.text, fraction: st.fraction),
        ),
      ],
    );
  }
}

/// true = save, false = discard, null = cancel.
Future<bool?> confirmUnsaved(BuildContext context) => showDialog<bool>(
  context: context,
  builder: (c) => AlertDialog(
    title: Text(S.unsavedChangesTitle),
    content: Text(S.unsavedChangesBody),
    actions: [
      TextButton(onPressed: () => Navigator.pop(c), child: Text(S.cancel)),
      TextButton(onPressed: () => Navigator.pop(c, false), child: Text(S.discard)),
      FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(S.save)),
    ],
  ),
);
