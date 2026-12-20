import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/project/build_options.dart';
import '../editor/editor_controller.dart';
import 'android_signing_section.dart';

/// Configurações do app › Build: Android signing for the stores (key.properties)
/// and options of the production builds (Build › APK, App Bundle, Windows…),
/// kept in `.flutteryx/build.json`.
class BuildOptionsPage extends ConsumerStatefulWidget {
  const BuildOptionsPage({super.key});

  @override
  ConsumerState<BuildOptionsPage> createState() => _BuildOptionsPageState();
}

class _BuildOptionsPageState extends ConsumerState<BuildOptionsPage> {
  BuildOptions _opts = const BuildOptions();

  String? get _root => ref.read(editorProvider).root;

  @override
  void initState() {
    super.initState();
    final root = _root;
    if (root != null) _opts = BuildOptions.read(root);
  }

  void _set(BuildOptions next) {
    final root = _root;
    if (root == null) return;
    next.write(root);
    setState(() => _opts = next);
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    Widget note(String t) => Text(t, style: TextStyle(fontSize: 12, color: c.textMuted));
    return Container(
      color: c.bg,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(28, 24, 28, 28),
        child: Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionPageHeader(
                  icon: TablerIcons.tool,
                  title: 'Build',
                  subtitle: tr(
                    'Como o app é compilado no build de produção (Build › APK, App Bundle, Windows…).',
                  ),
                ),
                const AndroidSigningSection(),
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
                      SectionLabel(tr('Ofuscação')),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          LoomSwitch(
                            key: const ValueKey('build-obfuscate'),
                            value: _opts.obfuscate,
                            onChanged: (v) => _set(BuildOptions(obfuscate: v)),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              tr('Ofuscar o código no build de produção'),
                              style: TextStyle(color: c.textStrong),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '--obfuscate --split-debug-info=build/debug-info/…',
                        style: monoStyle(size: 12, color: _opts.obfuscate ? c.accent : c.textMuted),
                      ),
                      const SizedBox(height: 8),
                      note(
                        tr(
                          'Troca os nomes de classes e funções no app compilado, o que dificulta '
                          'copiar o código do APK ou do .exe. Os símbolos vão para '
                          'build/debug-info/<plataforma>: guarde os de cada versão publicada, '
                          'porque sem eles não dá para ler os erros (stack traces) do app.',
                        ),
                      ),
                      const SizedBox(height: 6),
                      note(tr('A Web não aceita ofuscação: o build web sai como sempre.')),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
