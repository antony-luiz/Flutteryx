import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/icons.dart';
import '../../app/ui_kit.dart';
import '../app_state/app_state_page.dart';
import '../editor/editor_controller.dart';
import 'data_types_page.dart';

/// "Dados": a page with sections (DESIGN.md › Pages with sections). The side
/// menu lists the app's variables and each data type and enum; the chosen one
/// opens on the right.
class DataArea extends ConsumerWidget {
  const DataArea({super.key, required this.view});

  /// [EditorView.appState] or [EditorView.dataTypes].
  final EditorView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(editorProvider.select((s) => s.revision));
    final ctrl = ref.read(editorProvider.notifier);
    final vars = ctrl.appState?.vars.length;
    final structs = ctrl.dataStructs;
    final enums = ctrl.dataEnums;
    return ValueListenableBuilder<DataTypeChoice?>(
      valueListenable: dataTypeChoice,
      builder: (context, choice, _) {
        bool open(String name, bool isEnum) =>
            view == EditorView.dataTypes && choice?.name == name && choice?.isEnum == isEnum;
        void pick(DataTypeChoice ch) {
          dataTypeChoice.value = ch;
          if (view != EditorView.dataTypes) ctrl.setView(EditorView.dataTypes);
        }

        return SideNavLayout(
          title: tr('Dados'),
          subtitle: tr('O que o app guarda e o formato desses dados'),
          sectionKey: view,
          nav: [
            SideNavSection(tr('ESTADO DO APP'), first: true),
            SideNavItem(
              icon: LoomIcons.data,
              label: tr('Variáveis do app'),
              trailing: vars == null ? null : '$vars',
              active: view == EditorView.appState,
              onTap: () => ctrl.setView(EditorView.appState),
            ),
            SideNavSection(tr('TIPOS DE DADOS')),
            for (final s in structs)
              SideNavItem(
                icon: TablerIcons.braces,
                label: s.name,
                monoLabel: true,
                trailing: '${s.fields.length}',
                active: open(s.name, false),
                onTap: () => pick(DataTypeChoice(s.name, isEnum: false)),
              ),
            SideNavAdd(
              tr('+ Adicionar tipo'),
              onTap: () => pick(DataTypeChoice(null, isEnum: false)),
            ),
            SideNavSection(tr('ENUMS')),
            for (final e in enums)
              SideNavItem(
                icon: TablerIcons.list,
                label: e.name,
                monoLabel: true,
                trailing: '${e.values.length}',
                active: open(e.name, true),
                onTap: () => pick(DataTypeChoice(e.name, isEnum: true)),
              ),
            SideNavAdd(
              tr('+ Adicionar enum'),
              onTap: () => pick(DataTypeChoice(null, isEnum: true)),
            ),
          ],
          child: view == EditorView.dataTypes ? const DataTypesPage() : const AppStatePage(),
        );
      },
    );
  }
}
