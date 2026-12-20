import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/core/ai/model_router.dart';
import 'package:flutterloom/features/ai/ai_account.dart';
import 'package:flutterloom/features/ai/ai_controller.dart';
import 'package:flutterloom/features/ai/ai_entries.dart';
import 'package:flutterloom/features/ai/ai_page.dart';
import 'package:flutterloom/features/ai/ai_settings.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// The IA tab on a temp copy of a fixture: the saved conversation comes
/// back, the OpenRouter connect card shows without a key, and Nova conversa
/// clears the chat.
void main() {
  testWidgets('IA tab shows the saved conversation and the setup card', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final project = copyFixture('nav_app');
    final appData = Directory.systemTemp.createTempSync('loom_ai_');
    File(p.join(project.path, '.flutteryx', 'ai', 'chat.json'))
      ..createSync(recursive: true)
      ..writeAsStringSync(
        jsonEncode({
          'entries': [
            const AiUserEntry('Crie um botão').toJson(),
            const AiStepEntry('read_file', 'lib/main.dart').toJson(),
            const AiReplyEntry('Pronto: adicionei `ElevatedButton`.').toJson(),
            const AiDoneEntry(taskId: '1', cost: 0.02, files: ['lib/main.dart']).toJson(),
          ],
          'messages': [],
        }),
      );

    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(appData.path),
        sdkProvider.overrideWith((ref) async => null),
        cliPathProvider.overrideWith((ref, engine) async => null),
      ],
    );
    addTearDown(c.dispose);
    await tester.runAsync(() => c.read(editorProvider.notifier).openProject(project.path));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: buildLoomTheme(dark: true),
          home: const Scaffold(body: AiPage()),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Crie um botão'), findsOneWidget);
    expect(find.textContaining('Lendo lib/main.dart'), findsOneWidget);
    // No AI set up: an API key first (Google recommended); OpenRouter only
    // shows once connected, and nothing can be typed yet.
    expect(find.text('Configure uma chave de API'), findsOneWidget);
    expect(find.textContaining('Google'), findsWidgets);
    expect(find.text('OpenRouter'), findsNothing);
    expect(find.text('US\$ 0,02'), findsOneWidget);

    await tester.tap(find.text('Nova conversa'));
    await tester.pump();
    expect(c.read(aiProvider).entries, isEmpty);
    expect(find.text('Peça algo sobre este projeto'), findsOneWidget);

    // Settings › IA renders on its own (account, engine, permission, models).
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: buildLoomTheme(dark: false),
          home: const Scaffold(body: SingleChildScrollView(child: AiSettingsBody())),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('OpenRouter não conectado'), findsOneWidget);
    expect(find.text('Perguntar antes de editar'), findsOneWidget);
    await tester.tap(find.text('Perguntar antes de editar'));
    await tester.pump();
    expect(c.read(settingsProvider).aiAskBeforeEdit, isFalse);
  });

  testWidgets('@ lists pages, components and files; the selected widget can go along', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final project = copyFixture('nav_app');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(manualSaveAppData('loom_ai_at_')),
        sdkProvider.overrideWith((ref) async => null),
        cliPathProvider.overrideWith((ref, engine) async => null),
      ],
    );
    addTearDown(c.dispose);
    await tester.runAsync(() => c.read(editorProvider.notifier).openProject(project.path));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: buildLoomTheme(dark: true),
          home: const Scaffold(body: AiPage()),
        ),
      ),
    );
    await tester.pump();
    final field = tester.widget<TextField>(find.byType(TextField).last);
    field.controller!.value = const TextEditingValue(
      text: 'mude a cor em @Ho',
      selection: TextSelection.collapsed(offset: 17),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('ai-mentions')), findsOneWidget);
    expect(find.text('HomePage'), findsOneWidget);
    await tester.tap(find.text('HomePage'));
    await tester.pump();
    expect(field.controller!.text, 'mude a cor em @HomePage ');
    expect(find.byKey(const ValueKey('ai-mentions')), findsNothing);

    // The field is off with no AI set up: the `@` goes in through its controller.
    void typeAt() {
      final text = '${field.controller!.text}@';
      field.controller!.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }

    // With a widget selected, it is the first item of the `@` list.
    final ctrl = c.read(editorProvider.notifier);
    ctrl.openClass('HomePage');
    ctrl.select('HomePage/body');
    await tester.pump();
    typeAt();
    await tester.pump();
    final type = c.read(editorProvider).selected!.type;
    final rows = find.descendant(
      of: find.byKey(const ValueKey('ai-mentions')),
      matching: find.byType(InkWell),
    );
    expect(find.descendant(of: rows.first, matching: find.text(type)), findsOneWidget);
    expect(
      find.descendant(of: rows.first, matching: find.textContaining('widget selecionado · ')),
      findsOneWidget,
    );
    expect(find.text('HomePage'), findsOneWidget);
    await tester.tap(rows.first);
    await tester.pump();
    // In the text like a page.
    expect(field.controller!.text, 'mude a cor em @HomePage @$type ');
    expect(find.byKey(const ValueKey('ai-mentions')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => ctrl.closeProject());
  });

  testWidgets('the code of the selected widget goes only when it is mentioned', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final project = copyFixture('nav_app');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(manualSaveAppData('loom_ai_send_')),
        sdkProvider.overrideWith((ref) async => null),
        aiProvider.overrideWith(_SentAi.new),
        cliPathProvider.overrideWith((ref, engine) async => r'C:\claude\claude.exe'),
        cliLoginProvider.overrideWith((ref, engine) async => true),
      ],
    );
    addTearDown(c.dispose);
    final ctrl = c.read(editorProvider.notifier);
    await tester.runAsync(() => ctrl.openProject(project.path));
    c.read(settingsProvider.notifier).update((s) => s.copyWith(aiEngine: 'claude'));
    ctrl.openClass('HomePage');
    ctrl.select('HomePage/body');
    final type = c.read(editorProvider).selected!.type;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: buildLoomTheme(dark: true),
          home: const Scaffold(body: AiPage()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final sent = (c.read(aiProvider.notifier) as _SentAi).sent;
    Future<void> send(String text) async {
      await tester.enterText(find.byType(TextField).last, text);
      await tester.pump();
      await tester.tap(find.byIcon(TablerIcons.arrow_up));
      await tester.pump();
    }

    await send('mude a cor');
    expect(sent.last, (text: 'mude a cor', context: ''));
    await send('mude a cor do @$type agora');
    expect(sent.last.text, 'mude a cor do @$type agora');
    expect(sent.last.context, contains('$type (HomePage)'));
    expect(sent.last.context, contains('```dart'));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => ctrl.closeProject());
  });
}

/// Keeps what would be sent to the AI.
class _SentAi extends AiController {
  final sent = <({String text, String context})>[];

  @override
  Future<void> send(
    String text, {
    ModelTier? forceTier,
    List<String> attachments = const [],
    String context = '',
  }) async => sent.add((text: text, context: context));
}
