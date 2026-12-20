import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../editor/editor_controller.dart';
import 'auth_panel.dart';
import 'firebase_panel.dart';
import 'local_db_panel.dart';
import 'supabase_page.dart';

enum DatabaseProvider { supabase, firebase, local }

/// Banco de dados: connect the app to Supabase or Firebase, or keep data
/// in the device (Local), and use it.
class DatabasePage extends ConsumerStatefulWidget {
  const DatabasePage({super.key});

  @override
  ConsumerState<DatabasePage> createState() => _DatabasePageState();
}

class _DatabasePageState extends ConsumerState<DatabasePage> {
  DatabaseProvider? _provider;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    ref.watch(editorProvider.select((s) => s.revision));
    final ctrl = ref.read(editorProvider.notifier);
    final supa = ctrl.supabaseConfig != null;
    final fire = ctrl.firebaseProjectId != null;
    final local = ctrl.localDbSchema != null;
    // Opens on the one in use (Supabase when both or none).
    final provider =
        _provider ??
        (fire && !supa
            ? DatabaseProvider.firebase
            : (local && !supa ? DatabaseProvider.local : DatabaseProvider.supabase));

    Widget label(String text, bool connected) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        StatusDot(color: connected ? Loom.success : c.textDim),
        const SizedBox(width: 7),
        Text(text),
      ],
    );

    return Container(
      color: c.bg,
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
            children: [
              SectionPageHeader(
                icon: TablerIcons.database,
                title: tr('Banco de dados'),
                subtitle: provider == DatabaseProvider.local
                    ? tr(
                        'Dados guardados no próprio aparelho, que funcionam sem internet: '
                        'favoritos, carrinho, rascunhos, cache. Cada tabela tem colunas e cada '
                        'linha ganha um id. O Flutteryx gera o código e instala os pacotes.',
                      )
                    : tr(
                        'Conecte o app a um banco de dados na nuvem. O Flutteryx configura o '
                        'projeto, instala os pacotes e gera o código para ler e gravar os dados.',
                      ),
                actions: [
                  Segmented<DatabaseProvider>(
                    height: 30,
                    value: provider,
                    onChanged: (v) => setState(() => _provider = v),
                    items: [
                      Segment(DatabaseProvider.supabase, label('Supabase', supa)),
                      Segment(DatabaseProvider.firebase, label('Firebase', fire)),
                      Segment(DatabaseProvider.local, label(tr('Local (offline)'), local)),
                    ],
                  ),
                ],
              ),
              switch (provider) {
                DatabaseProvider.supabase => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [const SupabasePanel(), if (supa) const AuthPanel()],
                ),
                DatabaseProvider.firebase => const FirebasePanel(),
                DatabaseProvider.local => const LocalDbPanel(),
              },
            ],
          ),
        ),
      ),
    );
  }
}
