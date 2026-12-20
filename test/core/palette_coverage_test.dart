import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/features/editor/command_palette.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';

void main() {
  testWidgets('the search reaches the tabs and sections (AGENTS.md rule 19)', (tester) async {
    late WidgetRef ref;
    await tester.pumpWidget(
      ProviderScope(
        child: Consumer(
          builder: (context, r, _) {
            ref = r;
            return const SizedBox();
          },
        ),
      ),
    );
    final all = buildPaletteCommands(ref);
    PaletteCommand one(String q) => filterPalette(all, q).first;

    for (final q in ['Depurar', 'Tipos de dados', 'breakpoints', 'Idiomas', 'Permissões']) {
      expect(filterPalette(all, q), isNotEmpty, reason: q);
    }

    final ctx = tester.element(find.byType(SizedBox));
    await one('Depurar').run(ctx, ref);
    expect(ref.read(editorProvider).view, EditorView.preview);
    await one('Tipos de dados').run(ctx, ref);
    expect(ref.read(editorProvider).view, EditorView.dataTypes);

    await one('Notificações push').run(ctx, ref);
    expect(ref.read(editorProvider).view, EditorView.appSettings);
    expect(appSettingsSectionRequest.value, 'push');
    appSettingsSectionRequest.value = null;

    await one('Sobre').run(ctx, ref);
    expect(ref.read(editorProvider).view, EditorView.settings);
    expect(settingsTabRequest.value, 'about');
    // The credits are found by the author's name too.
    expect(filterPalette(all, 'antony').map((c) => c.label), contains('Sobre'));
    settingsTabRequest.value = null;
  });
}
