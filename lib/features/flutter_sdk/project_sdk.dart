import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/flutter_cli/flutter_sdk.dart';
import '../../core/flutter_cli/flutter_updates.dart';
import '../../core/flutter_cli/flutter_versions.dart';
import '../editor/editor_controller.dart';
import '../settings/settings_controller.dart';

/// Folder of the Flutter versions pinned by projects (replaced in tests).
final flutterVersionsDirProvider = Provider<String>((ref) => defaultFlutterVersionsDir);

/// The general SDK, the open project's choice and the SDK that results.
class ProjectSdkInfo {
  const ProjectSdkInfo({
    required this.general,
    required this.pin,
    required this.sdk,
    required this.pinnedMissing,
  });

  /// The SDK of the main menu's Flutter tab.
  final FlutterSdk? general;
  final ProjectFlutter pin;

  /// What the project runs, analyzes and builds with.
  final FlutterSdk? sdk;

  /// The pinned version is not installed: [sdk] is the general one.
  final bool pinnedMissing;
}

final projectSdkInfoProvider = FutureProvider<ProjectSdkInfo>((ref) async {
  final root = ref.watch(editorProvider.select((s) => s.root));
  final base = ref.watch(flutterVersionsDirProvider);
  final general = await ref.watch(sdkProvider.future);
  final pin = root == null ? const ProjectFlutter() : ProjectFlutter.read(root);
  final r = resolveProjectSdk(general, pin, base: base);
  return ProjectSdkInfo(general: general, pin: pin, sdk: r.sdk, pinnedMissing: r.missing);
});

/// The SDK for the open project: use this, not [sdkProvider], for anything
/// that runs on the project.
final projectSdkProvider = FutureProvider<FlutterSdk?>(
  (ref) async => (await ref.watch(projectSdkInfoProvider.future)).sdk,
);

/// What a command run on the SDK is doing, for its progress bar.
String flutterStepLabel(SdkCommand c) => switch (c.args.first) {
  'fetch' => tr('baixando a lista de versões'),
  'checkout' => tr('trocando de versão'),
  'channel' => tr('trocando de canal'),
  'upgrade' => tr('baixando a atualização'),
  _ => tr('baixando o Dart e as ferramentas'),
};

String flutterCompatLabel(FlutterCompat c) => switch (c) {
  FlutterCompat.tested => tr('Recomendada: testada com o Flutteryx'),
  FlutterCompat.newer => trf('Não testada: mais nova que a recomendada ({0})', [
    recommendedFlutterVersion,
  ]),
  FlutterCompat.older => trf('Não testada: mais antiga que a recomendada ({0})', [
    recommendedFlutterVersion,
  ]),
  FlutterCompat.tooOld => trf('Abaixo do mínimo ({0}): o código gerado pode não compilar', [
    minimumFlutterVersion,
  ]),
  FlutterCompat.unknown => tr('Versão desconhecida'),
};

/// What may go wrong on a version Flutteryx was not tested with.
List<String> flutterCompatRisks(FlutterCompat c) {
  final canvas = trf(
    'O canvas usa o Flutter {0}: widgets podem aparecer ou se comportar diferente no app rodando.',
    [recommendedFlutterVersion],
  );
  final packages = tr(
    'Pacotes do projeto podem não ser compatíveis e falhar no "flutter pub get".',
  );
  return switch (c) {
    FlutterCompat.tested || FlutterCompat.unknown => const [],
    FlutterCompat.newer => [
      canvas,
      tr(
        'Widgets e ações gerados pelo Flutteryx podem dar erro ao compilar ou mudar de aparência.',
      ),
      packages,
    ],
    FlutterCompat.older => [
      canvas,
      tr(
        'Widgets e propriedades mais novos podem não existir nessa versão e dar erro ao compilar.',
      ),
      packages,
    ],
    FlutterCompat.tooOld => [
      tr('O código gerado usa recursos que não existem nessa versão: o app pode não compilar.'),
      canvas,
      packages,
    ],
  };
}

/// Status dot and text telling how [version] relates to the tested one; with
/// [risks], also what may happen when it was not tested.
class FlutterCompatBadge extends StatelessWidget {
  const FlutterCompatBadge(this.version, {super.key, this.risks = false});
  final String? version;
  final bool risks;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final compat = flutterCompat(version);
    final color = switch (compat) {
      FlutterCompat.tested => Loom.success,
      FlutterCompat.newer || FlutterCompat.older => Loom.warning,
      FlutterCompat.tooOld => Loom.error,
      FlutterCompat.unknown => c.textDim,
    };
    final badge = Row(
      children: [
        StatusDot(color: color, size: 8),
        const SizedBox(width: 8),
        Expanded(
          child: Text(flutterCompatLabel(compat), style: TextStyle(fontSize: 12.5, color: c.text2)),
        ),
      ],
    );
    final items = risks ? flutterCompatRisks(compat) : const <String>[];
    if (items.isEmpty) return badge;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        badge,
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            border: Border.all(color: color.withValues(alpha: 0.45)),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('O que pode acontecer'),
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: color),
              ),
              for (final r in items)
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Text('•  $r', style: TextStyle(fontSize: 12, color: c.text2)),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
