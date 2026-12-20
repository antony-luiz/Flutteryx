import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../app/i18n.dart';

/// A ready-made app offered by Novo projeto. Its files live in
/// `assets/templates/<id>/` (written in English; `assets/templates/pt.json`
/// translates the texts when Flutteryx runs in Portuguese).
class ProjectTemplate {
  const ProjectTemplate(this.id, this._name, this._description, this.icon);

  final String id;
  final String _name;
  final String _description;
  final IconData icon;

  String get name => tr(_name);
  String get description => tr(_description);
}

final projectTemplates = [
  const ProjectTemplate(
    'dashboard',
    'Painel de negócios',
    'Login, cadastro, senha, dashboard com gráfico, clientes, perfil e configurações',
    Icons.insights,
  ),
  const ProjectTemplate(
    'shop',
    'Loja',
    'Login, catálogo com categorias, produto, carrinho, pagamento, pedido e conta',
    Icons.storefront,
  ),
  const ProjectTemplate(
    'tasks',
    'Tarefas',
    'Boas-vindas, login, lista com progresso, nova tarefa, detalhes, estatísticas',
    Icons.task_alt,
  ),
  const ProjectTemplate(
    'finance',
    'Finanças pessoais',
    'Login, saldo com receitas e despesas, gráfico da semana, lançamentos, nova transação',
    Icons.account_balance_wallet_outlined,
  ),
  const ProjectTemplate(
    'booking',
    'Agendamentos',
    'Login, serviços, profissionais, escolha de dia e horário, meus agendamentos, perfil',
    Icons.event_available,
  ),
];

/// Picture of the template shown in Novo projeto: its first screen in the
/// light and the dark theme (drawn by test/template_previews_test.dart).
String templatePreviewAsset(String id) => 'assets/template_previews/$id.png';

const _assetRoot = 'assets/templates';

/// Template files (path relative to the project → content), from the
/// app's bundled assets.
Future<Map<String, String>> loadTemplateFiles(String id, {AssetBundle? bundle}) async {
  final b = bundle ?? rootBundle;
  final manifest = await AssetManifest.loadFromAssetBundle(b);
  final prefix = '$_assetRoot/$id/';
  return {
    for (final asset in manifest.listAssets().where((a) => a.startsWith(prefix)))
      asset.substring(prefix.length): await b.loadString(asset),
  };
}

/// Portuguese texts of the templates (`'English'` → `'Português'`).
Future<Map<String, String>> loadTemplateTranslations({AssetBundle? bundle}) async {
  final raw = await (bundle ?? rootBundle).loadString('$_assetRoot/pt.json');
  return (jsonDecode(raw) as Map<String, dynamic>).cast<String, String>();
}

/// Replaces whole quoted literals of [source] with their translation.
/// Longest keys first, so `'Sign in'` never touches `'Sign in to …'`.
String translateTemplate(String source, Map<String, String> translations) {
  final keys = translations.keys.toList()..sort((a, b) => b.length.compareTo(a.length));
  var out = source;
  for (final k in keys) {
    out = out.replaceAll(k, translations[k]!);
  }
  return out;
}

/// Writes [files] into the freshly created project at [dir] (replacing
/// `flutter create`'s counter app) and a smoke test that fits the new app.
Future<void> writeTemplate(
  String dir,
  String packageName,
  Map<String, String> files, {
  Map<String, String>? translations,
}) async {
  for (final e in files.entries) {
    final f = File(p.joinAll([dir, ...e.key.split('/')]));
    await f.parent.create(recursive: true);
    final text = translations == null ? e.value : translateTemplate(e.value, translations);
    await f.writeAsString(text);
  }
  final test = File(p.join(dir, 'test', 'widget_test.dart'));
  await test.parent.create(recursive: true);
  await test.writeAsString(
    "import 'package:flutter_test/flutter_test.dart';\n"
    "import 'package:$packageName/main.dart';\n"
    '\n'
    'void main() {\n'
    "  testWidgets('app starts', (tester) async {\n"
    '    await tester.pumpWidget(const MyApp());\n'
    '    expect(find.byType(MyApp), findsOneWidget);\n'
    '  });\n'
    '}\n',
  );
}
