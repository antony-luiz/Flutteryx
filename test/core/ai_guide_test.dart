import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/check/project_check.dart';
import 'package:flutterloom/core/project/ai_guide.dart';

void main() {
  const info = AiGuideInfo(
    projectName: 'loja',
    pages: [('HomePage', 'lib/pages/home_page.dart')],
    components: [('Cartao', 'lib/components/cartao.dart')],
    appStateClass: 'AppState',
    appState: [('usuario', 'String')],
    colorsClass: 'AppColors',
    colors: ['primaria'],
    checkExe: r'C:\Program Files\Flutteryx\flutteryx-check.exe',
    iconPacks: [('TablerIcons', 'package:flutter_tabler_icons/flutter_tabler_icons.dart')],
  );

  test('Flutteryx projects: own conventions, no FlutterFlow', () {
    final g = buildGuide(info);
    expect(g, contains('lib/pages/<nome>_page.dart'));
    expect(g, contains('`HomePage` — `lib/pages/home_page.dart`'));
    expect(g, contains('`usuario`: `String`'));
    expect(g, contains('`primaria`'));
    expect(g, contains(r'.flutteryx\check.cmd'));
    expect(g, contains('## Ícones'));
    expect(g, contains('`lib/theme/icons/`'));
    expect(
      g,
      contains(
        "`TablerIcons` — `import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';`",
      ),
    );
    expect(g.toLowerCase(), isNot(contains('flutterflow')));
    expect(agentBlock(info).toLowerCase(), isNot(contains('flutterflow')));
    // After editing, the AI saves a version the user can restore (Versões).
    expect(g, contains('## Salve uma versão ao terminar'));
    expect(g, contains(r'.flutteryx\check.cmd --save-version "o que mudou"'));
    expect(g, contains('sh .flutteryx/check --save-version'));
    expect(agentBlock(info), contains('--save-version'));
    const noCheck = AiGuideInfo(projectName: 'x');
    expect(buildGuide(noCheck), contains('Versões › Salvar versão'));
    expect(agentBlock(noCheck), contains('salvar uma versão em Versões'));

    final ff = buildGuide(
      const AiGuideInfo(projectName: 'x', flutterFlow: true, appStateClass: 'FFAppState'),
    );
    expect(ff, contains('FlutterFlowModel'));
    expect(ff, contains('`lib/flutter_flow/icons/`'));
    expect(ff, contains('verificador (`flutteryx-check`) não está instalado'));
  });

  test('CLAUDE.md / AGENTS.md keep the user text; the block is replaced', () {
    final files = aiGuideFiles(info, (rel) => rel == 'CLAUDE.md' ? '# Minhas regras\n' : null);
    final claude = files['CLAUDE.md']!;
    expect(claude, startsWith('# Minhas regras\n\n<!-- flutteryx:begin'));
    expect(files['AGENTS.md'], startsWith('<!-- flutteryx:begin'));
    expect(files[checkShFile], contains('exec "/c/Program Files/Flutteryx/flutteryx-check.exe"'));
    expect(files[checkCmdFile], contains(r'"C:\Program Files\Flutteryx\flutteryx-check.exe" %*'));

    final again = upsertBlock(claude, agentBlock(info));
    expect(again, claude);
    expect(removeBlock(claude), '# Minhas regras\n');
    expect(removeBlock(files['AGENTS.md']!), isNull);
  });

  test('flutteryx-check flags helper methods and accepts plain trees', () {
    const ok = '''
import 'package:flutter/material.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key, this.child});
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(body: Column(children: [const Text('a'), if (child != null) child!]));
  }
}
''';
    const helper = '''
import 'package:flutter/material.dart';

class Outra extends StatelessWidget {
  const Outra({super.key});

  Widget _header() => const Text('h');

  @override
  Widget build(BuildContext context) {
    return Scaffold(body: Column(children: [_header()]));
  }
}
''';
    final good = checkSources({'lib/pages/home_page.dart': ok});
    expect(good.exitCode, 0, reason: good.summary());
    expect(good.pages, ['HomePage']);

    final bad = checkSources({'lib/pages/outra.dart': helper});
    expect(bad.exitCode, 1);
    expect(
      bad.issues.where((i) => i.level == CheckLevel.warning).single.format(),
      startsWith('lib/pages/outra.dart:10: aviso: Outra:'),
    );

    final broken = checkSources({'lib/x.dart': 'class X extends StatelessWidget {'});
    expect(broken.exitCode, 2);
  });
}
