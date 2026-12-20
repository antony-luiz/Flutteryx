# -*- coding: utf-8 -*-
"""Run: python tool/template_previews.py

Real screenshots of each project template (its first screen, light and
dark, with the sample data), written to assets/template_previews/<id>.png.

Each template is copied to a scratch Flutter project (texts in Portuguese)
with a test that runs the real app and saves the picture."""
import io, json, os, shutil, subprocess, sys, time, glob

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__))).replace('\', '/') + '/'
import tempfile
SCRATCH = tempfile.mkdtemp(prefix='flutteryx_previews_').replace('\', '/') + '/'
# A resolved Flutter project to run the templates in (the nav_app fixture).
BASE = SCRATCH + 'base/'
shutil.copytree(REPO + 'test/fixtures/nav_app', BASE, ignore=shutil.ignore_patterns('lib', 'test', 'build'))
subprocess.run('flutter pub get --offline', cwd=BASE, shell=True, capture_output=True)
HOME = {'dashboard': ('dashboard_page.dart', 'DashboardPage'), 'shop': ('home_page.dart', 'HomePage'),
        'tasks': ('home_page.dart', 'HomePage'), 'finance': ('home_page.dart', 'HomePage'),
        'booking': ('home_page.dart', 'HomePage')}

pt = json.load(io.open(REPO + 'assets/templates/pt.json', encoding='utf-8'))
keys = sorted(pt.keys(), key=len, reverse=True)

def translate(s):
    for k in keys:
        s = s.replace(k, pt[k])
    return s

TEST = r'''import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nav_app/app_state.dart';
import 'package:nav_app/main.dart';
import 'package:nav_app/pages/%(file)s';
import 'package:nav_app/theme/app_theme_mode.dart';

Future<void> loadFonts() async {
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final f in files) {
      if (!File(f).existsSync()) continue;
      loader.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
    }
    await loader.load();
  }

  const mf = r'%(fonts)s';
  await load('Roboto', [
    '$mf/roboto-regular.ttf',
    '$mf/roboto-medium.ttf',
    '$mf/roboto-bold.ttf',
  ]);
  await load('MaterialIcons', ['$mf/materialicons-regular.otf']);
}

void main() {
  testWidgets('preview', (tester) async {
    await tester.runAsync(loadFonts);
    // Real shadows (tests draw them as black boxes by default).
    debugDisableShadows = false;
    tester.view.physicalSize = const Size(780, 1560);
    tester.view.devicePixelRatio = 2;
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: AppStateScope(
          child: ListenableBuilder(
            listenable: AppThemeMode.mode,
            builder: (context, _) => MyApp(),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    tester.state<NavigatorState>(find.byType(Navigator).first).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const %(cls)s()),
    );
    Future<ui.Image> shot(ThemeMode mode) async {
      AppThemeMode.set(mode);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      late ui.Image image;
      await tester.runAsync(() async {
        final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        image = await boundary.toImage(pixelRatio: 1.5);
      });
      return image;
    }

    final light = await shot(ThemeMode.light);
    final dark = await shot(ThemeMode.dark);
    await tester.runAsync(() async {
      const gap = 24.0, radius = 34.0;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      void phone(ui.Image image, double dx) {
        final r = RRect.fromRectAndRadius(
          Rect.fromLTWH(dx, 0, image.width.toDouble(), image.height.toDouble()),
          const Radius.circular(radius),
        );
        canvas
          ..save()
          ..clipRRect(r)
          ..drawImage(image, Offset(dx, 0), Paint())
          ..restore();
      }

      phone(light, 0);
      phone(dark, light.width + gap);
      final out = await recorder.endRecording().toImage(
        (light.width + dark.width + gap).round(),
        light.height,
      );
      final bytes = await out.toByteData(format: ui.ImageByteFormat.png);
      File('preview.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
    debugDisableShadows = true;
    tester.takeException();
  });
}
'''

flutter_root = os.path.dirname(os.path.dirname(shutil.which('flutter').replace('\\', '/')))
fonts = flutter_root + '/bin/cache/artifacts/material_fonts'
stamp = str(int(time.time()))
for tid, (file, cls) in HOME.items():
    d = SCRATCH + 'tplprev_%s_%s/' % (tid, stamp)
    os.makedirs(d)
    for f in ['pubspec.yaml', 'pubspec.lock', 'analysis_options.yaml']:
        if os.path.exists(BASE + f):
            shutil.copy(BASE + f, d)
    shutil.copytree(BASE + '.dart_tool', d + '.dart_tool')
    src = REPO + 'assets/templates/%s/lib/' % tid
    for f in glob.glob(src + '**/*.dart', recursive=True):
        rel = f.replace('\\', '/')[len(src):]
        os.makedirs(os.path.dirname(d + 'lib/' + rel), exist_ok=True)
        io.open(d + 'lib/' + rel, 'w', encoding='utf-8', newline='\n').write(translate(io.open(f, encoding='utf-8').read()))
    os.makedirs(d + 'test')
    io.open(d + 'test/preview_test.dart', 'w', encoding='utf-8', newline='\n').write(TEST % {'file': file, 'cls': cls, 'fonts': fonts})
    r = subprocess.run('flutter test --no-pub test/preview_test.dart', cwd=d, shell=True, capture_output=True, text=True)
    ok = os.path.exists(d + 'preview.png')
    print(tid, 'ok' if ok else 'FAILED', r.stdout.strip().split('\n')[-1][:160])
    if ok:
        os.makedirs(REPO + 'assets/template_previews', exist_ok=True)
        shutil.copy(d + 'preview.png', REPO + 'assets/template_previews/%s.png' % tid)
    else:
        print(r.stdout[-1500:])
