# -*- coding: utf-8 -*-
"""Run: python tool/model_previews.py

Real pictures of each page and component model (lib/core/project/
page_models.dart), light theme with the sample data, written to
assets/model_previews/<template>_<file>.png.

Each template is copied to a scratch Flutter project (texts in Portuguese)
with a test that runs the real app, opens every model and saves its picture."""
import io, json, os, re, shutil, subprocess, tempfile, time, glob

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__))).replace('\\', '/') + '/'
SCRATCH = tempfile.mkdtemp(prefix='flutteryx_models_').replace('\\', '/') + '/'
BASE = SCRATCH + 'base/'
shutil.copytree(REPO + 'test/fixtures/nav_app', BASE, ignore=shutil.ignore_patterns('lib', 'test', 'build'))
subprocess.run('flutter pub get --offline', cwd=BASE, shell=True, capture_output=True)

catalog = io.open(REPO + 'lib/core/project/page_models.dart', encoding='utf-8').read()
models = re.findall(r"PageModel\(\s*'(\w+)',\s*'([\w/]+)\.dart',\s*'(\w+)'", catalog)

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
%(imports)s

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
  await load('Roboto', ['$mf/roboto-regular.ttf', '$mf/roboto-medium.ttf', '$mf/roboto-bold.ttf']);
  await load('MaterialIcons', ['$mf/materialicons-regular.otf']);
}

void main() {
  testWidgets('previews', (tester) async {
    await tester.runAsync(loadFonts);
    debugDisableShadows = false;
    tester.view.physicalSize = const Size(780, 1560);
    tester.view.devicePixelRatio = 2;
    final key = GlobalKey();
    final part = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(key: key, child: AppStateScope(child: MyApp())),
    );
    await tester.pump(const Duration(milliseconds: 300));
    final shots = <String, Widget Function()>{
%(shots)s
    };
    for (final e in shots.entries) {
      tester.state<NavigatorState>(find.byType(Navigator).first).pushReplacement(
        PageRouteBuilder<void>(pageBuilder: (_, _, _) => e.value()),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      tester.takeException();
      await tester.runAsync(() async {
        // A component: just itself; a page: the whole screen.
        final alone = e.key.contains('|') ;
        final boundary =
            (alone ? part : key).currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: alone ? 1.2 : 0.7);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('out/${e.key.replaceAll('|', '')}.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }
    debugDisableShadows = true;
  });
}
'''

# A component alone on a page, centered with some room around it.
COMPONENT = ("() => Scaffold(body: ListView(padding: const EdgeInsets.all(16), children: "
             "[RepaintBoundary(key: part, child: Builder(builder: (context) => ColoredBox(color: "
             "Theme.of(context).scaffoldBackgroundColor, child: Padding(padding: const EdgeInsets.all(8), "
             "child: Align(alignment: Alignment.centerLeft, child: %s)))))]))")
# Cards made for a horizontal list of fixed height (a Spacer inside).
FIXED_HEIGHT = {'ServiceCard': 190}

flutter_root = os.path.dirname(os.path.dirname(shutil.which('flutter').replace('\\', '/')))
fonts = flutter_root + '/bin/cache/artifacts/material_fonts'
stamp = str(int(time.time()))
out_dir = REPO + 'assets/model_previews/'
os.makedirs(out_dir, exist_ok=True)
for tid in sorted({m[0] for m in models}):
    mine = [m for m in models if m[0] == tid]
    d = SCRATCH + 'models_%s_%s/' % (tid, stamp)
    os.makedirs(d)
    for f in ['pubspec.yaml', 'pubspec.lock', 'analysis_options.yaml']:
        if os.path.exists(BASE + f):
            shutil.copy(BASE + f, d)
    shutil.copytree(BASE + '.dart_tool', d + '.dart_tool')
    src = REPO + 'assets/templates/%s/lib/' % tid
    for f in glob.glob(src + '**/*.dart', recursive=True):
        rel = f.replace('\\', '/')[len(src):]
        os.makedirs(os.path.dirname(d + 'lib/' + rel), exist_ok=True)
        io.open(d + 'lib/' + rel, 'w', encoding='utf-8', newline='\n').write(
            translate(io.open(f, encoding='utf-8').read()))
    imports = '\n'.join("import 'package:nav_app/%s.dart' as m%d;" % (m[1], i) for i, m in enumerate(mine))
    shots = '\n'.join(
        "      '%s_%s%s': %s," % (
            tid, m[1].split('/')[-1], '|' if m[1].startswith('components/') else '',
            (COMPONENT % ('SizedBox(height: %d, child: m%d.%s())' % (FIXED_HEIGHT[m[2]], i, m[2]) if m[2] in FIXED_HEIGHT else 'm%d.%s()' % (i, m[2]))) if m[1].startswith('components/')
            else '() => const m%d.%s()' % (i, m[2]))
        for i, m in enumerate(mine))
    os.makedirs(d + 'test')
    io.open(d + 'test/preview_test.dart', 'w', encoding='utf-8', newline='\n').write(
        TEST % {'imports': imports, 'shots': shots, 'fonts': fonts})
    r = subprocess.run('flutter test --no-pub test/preview_test.dart', cwd=d, shell=True,
                       capture_output=True, text=True, encoding='utf-8', errors='replace')
    made = glob.glob(d + 'out/*.png')
    print(tid, len(made), 'of', len(mine), r.stdout.strip().split('\n')[-1][:160])
    if len(made) < len(mine):
        print(r.stdout[-2500:])
    for f in made:
        shutil.copy(f, out_dir + os.path.basename(f))
