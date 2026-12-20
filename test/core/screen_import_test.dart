import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/ai/screen_import.dart';

/// "Criar tela a partir de imagem ou Figma": the Figma link, the outline of
/// a frame and what is asked of the AI.
void main() {
  test('Figma links: file key and node id', () {
    final a = parseFigmaUrl('https://www.figma.com/design/AbC123/Meu-App?node-id=12-34&t=x')!;
    expect(a.fileKey, 'AbC123');
    expect(a.nodeId, '12:34');
    final b = parseFigmaUrl('https://figma.com/file/XyZ/Outro')!;
    expect(b.fileKey, 'XyZ');
    expect(b.nodeId, isNull);
    expect(parseFigmaUrl('https://exemplo.com/design/AbC/x?node-id=1-2'), isNull);
    expect(parseFigmaUrl('não é link'), isNull);
  });

  test('outline: one line per visible layer, with size, text, color and font', () {
    final out = figmaOutline({
      'name': 'Login',
      'type': 'FRAME',
      'layoutMode': 'VERTICAL',
      'absoluteBoundingBox': {'width': 390.2, 'height': 844},
      'fills': [
        {
          'type': 'SOLID',
          'color': {'r': 1, 'g': 1, 'b': 1},
        },
      ],
      'children': [
        {
          'name': 'Título',
          'type': 'TEXT',
          'characters': 'Bem-vindo\nde volta',
          'style': {'fontSize': 24},
          'fills': [
            {
              'type': 'SOLID',
              'color': {'r': 0, 'g': 0.5, 'b': 1},
            },
          ],
        },
        {'name': 'Escondido', 'type': 'RECTANGLE', 'visible': false},
        {'name': 'Botão', 'type': 'RECTANGLE', 'cornerRadius': 12},
      ],
    });
    final lines = out.split('\n');
    expect(lines, hasLength(3));
    expect(lines[0], '- Login [FRAME column] 390x844 #FFFFFF');
    expect(lines[1], '  - Título [TEXT] "Bem-vindo de volta" #0080FF 24px');
    expect(lines[2], '  - Botão [RECTANGLE] r12');
    // Big frames are cut short.
    final big = figmaOutline({
      'name': 'x',
      'type': 'FRAME',
      'children': [
        for (var i = 0; i < 500; i++) {'name': 'n$i', 'type': 'TEXT'},
      ],
    }, maxLines: 20);
    expect(big.split('\n'), hasLength(21));
    expect(big, endsWith('…'));
  });

  test('prompts: the page name and the outline go in', () {
    expect(screenFromImagePrompt('Perfil'), contains('"Perfil"'));
    expect(screenFromImagePrompt(''), isNot(contains('""')));
    final p = screenFromFigmaPrompt('Login', '- Login [FRAME]');
    expect(p, contains('- Login [FRAME]'));
    expect(p, contains('"Login"'));
  });
}
