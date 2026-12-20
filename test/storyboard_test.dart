import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/app/theme.dart';
import 'package:flutterloom/core/model/loom_node.dart';
import 'package:flutterloom/core/project/canvas_device.dart';
import 'package:flutterloom/core/project/storyboard.dart';
import 'package:flutterloom/features/canvas/canvas_view.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/editor/editor_page.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:flutterloom/features/storyboard/storyboard_page.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

void main() {
  group('findNavigations', () {
    test('Navigator.push with a MaterialPageRoute', () {
      final n = findNavigations('''
        onPressed: () {
          Navigator.push(context, MaterialPageRoute(builder: (_) => const DetailsPage()));
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (context) { return LoginPage(id: 1); }),
          );
        }''');
      expect(
        [for (final x in n) (x.target, x.replace)],
        [('DetailsPage', false), ('LoginPage', true)],
      );
    });

    test('FlutterFlow / go_router named routes', () {
      final n = findNavigations('''
        context.pushNamed(ProdutoWidget.routeName, queryParameters: {});
        context.goNamed(
          LoginWidget.routeName,
        );
        context.go(HomeWidget.routePath);''');
      expect(
        [for (final x in n) (x.target, x.replace)],
        [('ProdutoWidget', false), ('LoginWidget', true), ('HomeWidget', true)],
      );
    });

    test('a route made by a function of the project (fadeRoute)', () {
      const code = '''
        Navigator.push(context, fadeRoute(const GameScreen()));
        Navigator.of(context).pushReplacement(slideRoute(child: HomeScreen(id: 2)));''';
      final n = findNavigations(code, const {}, {'GameScreen', 'HomeScreen'});
      expect(
        [for (final x in n) (x.target, x.replace)],
        [('GameScreen', false), ('HomeScreen', true)],
      );
      // Without the pages it only knows builder: routes.
      expect(findNavigations(code), isEmpty);
    });

    test('route strings resolved through the routes table', () {
      final n = findNavigations("Navigator.pushNamed(context, '/perfil');", {
        '/perfil': 'ProfilePage',
      });
      expect(n.single.target, 'ProfilePage');
      expect(findNavigations("Navigator.pushNamed(context, '/x');"), isEmpty);
    });
  });

  test('a component opened as a dialog is a card with arrows of its own', () {
    WidgetClassInfo info(String name, String src) => WidgetClassInfo(
      name: name,
      file: '$name.dart',
      isStateful: false,
      span: SourceSpan(0, src.length),
    );
    const home = '''
class HomeWidget {
  Widget build(BuildContext context) => TextButton(onPressed: () {
    showDialog(context: context, builder: (_) => const OfflineDialog());
  });
}''';
    const dialog = '''
class OfflineDialog {
  Widget build(BuildContext context) => TextButton(onPressed: () {
    Navigator.push(context, MaterialPageRoute(builder: (_) => const RetryPage()));
  });
}''';
    final classes = {
      'HomeWidget': info('HomeWidget', home),
      'OfflineDialog': info('OfflineDialog', dialog),
      'RetryPage': info('RetryPage', 'class RetryPage {}'),
    };
    final buffers = {
      'HomeWidget.dart': home,
      'OfflineDialog.dart': dialog,
      'RetryPage.dart': 'class RetryPage {}',
    };
    const pages = {'HomeWidget', 'RetryPage'};
    final uses = storyComponents(
      classes: classes,
      buffers: buffers,
      pages: pages,
      components: {'OfflineDialog'},
    );
    expect(uses['HomeWidget']!.single.popup, isTrue);
    final links = storyLinks(
      classes: classes,
      buffers: buffers,
      pages: pages,
      uses: uses,
      popups: {'OfflineDialog'},
    );
    expect(
      {for (final l in links) '${l.from}>${l.to}${l.opens ? ' opens' : ''}'},
      {'HomeWidget>OfflineDialog opens', 'OfflineDialog>RetryPage'},
    );
  });

  test('a component opened as a dialog is not repeated inside a page', () {
    final split = storyPopups(
      {
        'HomeWidget': const [StoryUse('AvisoWidget'), StoryUse('MenuWidget')],
        'ListaWidget': const [StoryUse('AvisoWidget', popup: true, offset: 9)],
      },
      {'HomeWidget', 'ListaWidget'},
    );
    expect(split.popups, ['AvisoWidget']);
    expect(
      [for (final u in split.uses['HomeWidget']!) (u.component, u.popup)],
      [('AvisoWidget', true), ('MenuWidget', false)],
    );
    expect(split.uses['ListaWidget']!.single.offset, 9);
  });

  group('layout', () {
    test('columns by steps from the start; pages without links at the end', () {
      final pos = autoStoryLayout(
        pages: ['A', 'B', 'C', 'Loose'],
        links: const [
          StoryLink(from: 'A', to: 'B'),
          StoryLink(from: 'B', to: 'C'),
        ],
        start: 'A',
        cell: (w: 100, h: 100),
      );
      expect(pos['A'], (x: 0.0, y: 0.0));
      expect(pos['B'], (x: 100.0, y: 0.0));
      expect(pos['C'], (x: 200.0, y: 0.0));
      expect(pos['Loose'], (x: 300.0, y: 0.0));
    });

    test('columns as wide as their widest card', () {
      final pos = autoStoryLayout(
        pages: ['A', 'B', 'C'],
        links: const [
          StoryLink(from: 'A', to: 'B'),
          StoryLink(from: 'B', to: 'C'),
        ],
        start: 'A',
        widths: {'A': 300, 'B': 100, 'C': 100},
        cell: (w: 50, h: 100),
      );
      expect(pos['B'], (x: 350.0, y: 0.0));
      expect(pos['C'], (x: 500.0, y: 0.0));
    });

    test('saved positions win and round-trip through the file', () {
      final dir = Directory.systemTemp.createTempSync('story');
      addTearDown(() => dir.deleteSync(recursive: true));
      const layout = StoryboardLayout({'A': (x: 40.0, y: -12.0)});
      layout.write(dir.path);
      final read = StoryboardLayout.read(dir.path);
      expect(read.positions['A'], (x: 40.0, y: -12.0));
      final pos = autoStoryLayout(pages: ['A'], links: const [], saved: read.positions);
      expect(pos['A'], (x: 40.0, y: -12.0));
      // Nothing moved: the file goes away.
      const StoryboardLayout().write(dir.path);
      expect(File(p.join(dir.path, StoryboardLayout.file)).existsSync(), isFalse);
    });
  });

  group('components', () {
    WidgetClassInfo info(String name, String src) => WidgetClassInfo(
      name: name,
      file: '$name.dart',
      isStateful: false,
      span: SourceSpan(0, src.length),
    );

    test('read from the code: on screen, in wrapWithModel and in dialogs', () {
      const page = '''
class HomeWidget extends StatelessWidget {
  Widget build(BuildContext context) {
    return Column(children: [
      wrapWithModel(model: _model.menuModel, updateCallback: () {}, child: MenuWidget()),
      ElevatedButton(onPressed: () async {
        await showModalBottomSheet(context: context, builder: (context) {
          return Padding(padding: EdgeInsets.zero, child: FiltroWidget(a: 1));
        });
      }, child: Text('x')),
      HeaderWidget(),
      HeaderWidget(),
    ]);
  }
}''';
      const menu = 'class MenuWidget { Widget build(c) => BadgeWidget(); }';
      final classes = {
        'HomeWidget': info('HomeWidget', page),
        'MenuWidget': info('MenuWidget', menu),
        'BadgeWidget': info('BadgeWidget', 'class BadgeWidget {}'),
        'FiltroWidget': info('FiltroWidget', 'class FiltroWidget {}'),
        'HeaderWidget': info('HeaderWidget', 'class HeaderWidget {}'),
      };
      final uses = storyComponents(
        classes: classes,
        buffers: {
          'HomeWidget.dart': page,
          'MenuWidget.dart': menu,
          'BadgeWidget.dart': 'class BadgeWidget {}',
          'FiltroWidget.dart': 'class FiltroWidget {}',
          'HeaderWidget.dart': 'class HeaderWidget {}',
        },
        pages: {'HomeWidget'},
        components: {'MenuWidget', 'BadgeWidget', 'FiltroWidget', 'HeaderWidget'},
      );
      expect(
        [for (final u in uses['HomeWidget']!) (u.component, u.popup)],
        [('MenuWidget', false), ('FiltroWidget', true), ('HeaderWidget', false)],
      );
      // The badge comes inside the menu.
      expect(storyAllComponents('HomeWidget', uses), {
        'MenuWidget': null,
        'FiltroWidget': null,
        'HeaderWidget': null,
        'BadgeWidget': 'MenuWidget',
      });
    });
  });

  test('pages of each folder are kept together', () {
    final pos = autoStoryLayout(
      pages: ['A', 'B', 'C', 'D'],
      links: const [
        StoryLink(from: 'A', to: 'B'),
        StoryLink(from: 'A', to: 'C'),
      ],
      start: 'A',
      folders: {'A': '', 'B': 'loja', 'C': '', 'D': 'loja'},
      cell: (w: 100, h: 100),
    );
    // The start page's folder first ('' : A, C), then "loja" (B, D) after a gap.
    expect(pos['A'], (x: 0.0, y: 0.0));
    expect(pos['C'], (x: 100.0, y: 0.0));
    expect(pos['B']!.x, greaterThan(200));
    expect(pos['D']!.x, greaterThan(pos['B']!.x));
  });

  test('the canvas screen size is kept per project', () {
    final dir = Directory.systemTemp.createTempSync('cv');
    addTearDown(() => dir.deleteSync(recursive: true));
    expect(CanvasDeviceFile.read(dir.path), isNull);
    const CanvasDeviceFile(device: 'custom', width: 700, height: 500).write(dir.path);
    final f = CanvasDeviceFile.read(dir.path)!;
    expect((f.device, f.width, f.height), ('custom', 700.0, 500.0));
  });

  group('start page', () {
    test('home: wins, else the route at /', () {
      expect(storyStartPage(buffers: const {}, pages: {'A'}, home: 'A'), 'A');
      final ff = {
        'nav.dart': '''
          FFRoute(
            name: '_initialize',
            path: '/',
            builder: (context, _) =>
                appStateNotifier.loggedIn ? InicioWidget() : LoginWidget(),
          ),''',
      };
      expect(storyStartPage(buffers: ff, pages: {'LoginWidget', 'InicioWidget'}), 'InicioWidget');
    });
  });

  testWidgets('the Storyboard tab shows the pages and their navigations', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('sb').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(theme: buildLoomTheme(), home: const EditorPage()),
      ),
    );
    final root = copyFixture('nav_app').path;
    // A badge on Início, and inside a card on Detalhes.
    File(p.join(root, 'lib/components/info_badge.dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync('''
import 'package:flutter/material.dart';

class InfoBadge extends StatelessWidget {
  const InfoBadge({super.key});

  @override
  Widget build(BuildContext context) {
    // Taller than its tile's strip: the miniature shrinks it to fit.
    return Container(
      padding: const EdgeInsets.all(4),
      child: const Column(
        mainAxisSize: MainAxisSize.min,
        children: [SizedBox(height: 300), Text('Novo')],
      ),
    );
  }
}
''');
    File(p.join(root, 'lib/components/info_card.dart')).writeAsStringSync('''
import 'package:flutter/material.dart';

import '../pages/settings_page.dart';
import 'info_badge.dart';

class InfoCard extends StatelessWidget {
  const InfoCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Row(
        children: [
          const Text('Info'),
          const InfoBadge(),
          TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SettingsPage()),
            ),
            child: const Text('Ajustes'),
          ),
        ],
      ),
    );
  }
}
''');
    // Opened as a dialog (as an "offline" warning): a card of its own.
    File(p.join(root, 'lib/components/offline_dialog.dart')).writeAsStringSync('''
import 'package:flutter/material.dart';

import '../pages/settings_page.dart';

class OfflineDialog extends StatelessWidget {
  const OfflineDialog({super.key});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Sem internet'),
      actions: [
        TextButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const SettingsPage()),
          ),
          child: const Text('Ajustes'),
        ),
      ],
    );
  }
}
''');
    final home = File(p.join(root, 'lib/pages/home_page.dart'));
    home.writeAsStringSync(
      home
          .readAsStringSync()
          .replaceFirst(
            "import 'details_page.dart';",
            "import '../components/info_badge.dart';\n"
                "import '../components/offline_dialog.dart';\nimport 'details_page.dart';",
          )
          .replaceFirst(
            'const SizedBox(height: 12),',
            'const SizedBox(height: 12),\nconst InfoBadge(),\n'
                'TextButton(onPressed: () => showDialog(context: context, '
                'builder: (_) => const OfflineDialog()), child: const Text(\'Offline\')),',
          ),
    );
    final det = File(p.join(root, 'lib/pages/details_page.dart'));
    det.writeAsStringSync(
      det
          .readAsStringSync()
          .replaceFirst(
            "import 'package:flutter/material.dart';",
            "import 'package:flutter/material.dart';\n\nimport '../components/info_card.dart';",
          )
          .replaceFirst('children: const [', 'children: const [\nInfoCard(),'),
    );
    await tester.runAsync(() => c.read(editorProvider.notifier).openProject(root));
    final ctrl = c.read(editorProvider.notifier);

    // The links of the open project.
    final s = c.read(editorProvider);
    final pages = {for (final pg in s.pages) pg.name};
    final buffers = {for (final e in s.buffers.entries) e.key: e.value};
    final uses = storyComponents(
      classes: s.classes,
      buffers: buffers,
      pages: pages,
      components: {for (final x in s.components) x.name},
    );
    expect(
      [for (final u in uses['HomePage']!) (u.component, u.popup)],
      [('InfoBadge', false), ('OfflineDialog', true)],
    );
    expect([for (final u in uses['DetailsPage']!) u.component], ['InfoCard']);
    final links = storyLinks(
      classes: s.classes,
      buffers: buffers,
      pages: pages,
      uses: uses,
      popups: {'OfflineDialog'},
    );
    expect(
      {for (final l in links) '${l.from}>${l.to}${l.via == null ? '' : ' [${l.via}]'}'},
      {
        'HomePage>DetailsPage',
        'HomePage>SettingsPage',
        'HomePage>OfflineDialog',
        'OfflineDialog>SettingsPage',
        'DetailsPage>SettingsPage [InfoCard]',
      },
    );

    // The rail button right below Construir opens it.
    await tester.tap(find.byTooltip('Storyboard'));
    await tester.pumpAndSettle();
    expect(c.read(editorProvider).view, EditorView.storyboard);
    expect(find.byType(StoryboardPage), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(find.textContaining('2 '), findsWidgets);
    // Drawn once, the pages are kept as images (moving and zooming stay light).
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(
      find.descendant(of: find.byType(StoryboardPage), matching: find.byType(RawImage)),
      findsWidgets,
    );

    // The wheel zooms where the mouse is, as on the canvas.
    String zoomLabel() => tester
        .widget<Text>(
          find.descendant(of: find.byType(StoryboardPage), matching: find.textContaining('%')),
        )
        .data!;
    final before = zoomLabel();
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(mouse.hover(const Offset(300, 800)));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, -100)));
    await tester.pumpAndSettle();
    expect(zoomLabel(), isNot(before));
    // Clicking the % fits everything again.
    await tester.tap(find.text(zoomLabel()).last);
    await tester.pumpAndSettle();

    // The dialog is a card of its own, not a tile of the page.
    expect(find.text('OfflineDialog'), findsOneWidget);
    // Loose components (no folder) show without a box or a "Sem pasta" label.
    expect(
      find.descendant(of: find.byType(StoryboardPage), matching: find.text('Sem pasta')),
      findsNothing,
    );
    expect(find.text('InfoBadge'), findsWidgets);
    // A click on a component lights the arrows that go through it.
    await tester.tap(find.text('InfoCard'));
    await tester.pumpAndSettle();
    expect(
      find.text('InfoCard: 1 caminho passa por ele · duplo clique abre no Construir'),
      findsOneWidget,
    );
    expect(find.textContaining('Aparece em'), findsNothing);
    // A double click opens it in Construir.
    await tester.pump(kDoubleTapTimeout * 2);
    await tester.tap(find.text('InfoBadge').first);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('InfoBadge').first);
    await tester.pumpAndSettle();
    expect(c.read(editorProvider).view, EditorView.build);
    expect(c.read(editorProvider).currentClass, 'InfoBadge');
    ctrl.setView(EditorView.storyboard);
    await tester.pumpAndSettle();

    // Search: the matching page comes to the middle; Enter goes to the next.
    await tester.enterText(
      find.descendant(of: find.byType(StoryboardPage), matching: find.byType(TextField)),
      'settings',
    );
    await tester.pumpAndSettle();
    expect(find.text('1/1'), findsOneWidget);
    await tester.enterText(
      find.descendant(of: find.byType(StoryboardPage), matching: find.byType(TextField)),
      '',
    );
    await tester.pumpAndSettle();
    // Back to everything on screen.
    await tester.tap(find.text(zoomLabel()).last);
    await tester.pumpAndSettle();

    // Dragging a page keeps the layout in .flutteryx/storyboard.json.
    final details = find.text('DetailsPage');
    expect(details, findsOneWidget);
    await tester.drag(details, const Offset(60, 40));
    await tester.pumpAndSettle();
    final file = File(p.join(root, StoryboardLayout.file));
    expect(file.existsSync(), isTrue);
    expect(StoryboardLayout.read(root).positions.keys, containsAll(pages));

    // A double click opens the page in Construir.
    await tester.tap(find.text('SettingsPage'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('SettingsPage'));
    await tester.pumpAndSettle();
    expect(c.read(editorProvider).view, EditorView.build);
    expect(c.read(editorProvider).currentClass, 'SettingsPage');

    // The canvas' screen size goes with the project: closed and opened
    // again, it comes back on desktop.
    c.read(canvasProvider.notifier).setDevice(DeviceKind.desktop);
    await tester.pump();
    expect(CanvasDeviceFile.read(root)?.device, 'desktop');
    ctrl.setView(EditorView.storyboard);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    c.read(canvasProvider.notifier).setDevice(DeviceKind.phone);
    await tester.pump();
    const CanvasDeviceFile(device: 'desktop').write(root);
    await tester.runAsync(ctrl.closeProject);
    await tester.runAsync(() => ctrl.openProject(root));
    await tester.pump();
    expect(c.read(canvasProvider).device, DeviceKind.desktop);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(ctrl.closeProject);
  });
}
