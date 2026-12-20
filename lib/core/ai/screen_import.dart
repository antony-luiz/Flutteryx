// Turning a picture of a screen, or a Figma frame, into a page of the
// project: what is asked of the AI, and how a Figma frame is fetched (its
// rendered image and a short outline of its layers) with the user's own
// Figma access token.

import 'dart:convert';
import 'dart:io';

import '../../app/i18n.dart';

/// What the AI is asked when a screen is created from a picture. [page]: the
/// name the new page should have ('' lets the AI choose). [component]: a
/// component of the project instead of a page.
String screenFromImagePrompt(String page, {bool component = false}) => [
  component
      ? tr(
          'Crie um componente novo deste projeto igual ao da imagem anexada: mesmas partes, '
          'textos, espaçamentos, cores e ordem.',
        )
      : tr(
          'Crie uma página nova deste projeto igual à tela da imagem anexada: mesmas seções, '
          'textos, espaçamentos, cores e ordem.',
        ),
  if (page.trim().isNotEmpty)
    component
        ? trf('O nome do componente é "{0}".', [page.trim()])
        : trf('O nome da página é "{0}".', [page.trim()]),
  tr(
    'Siga as regras do guia do projeto (widgets que o editor visual entende, cores do tema, '
    'sem pacotes novos). Onde a imagem tiver fotos ou ícones, use ícones do Material ou '
    'um espaço reservado. Ao terminar, rode o verificador do projeto e corrija o que ele '
    'apontar.',
  ),
].join(' ');

/// The same for a Figma frame: its image is attached and [outline] lists its
/// layers (names, sizes, texts, colors).
String screenFromFigmaPrompt(String page, String outline, {bool component = false}) =>
    '${screenFromImagePrompt(page, component: component)}\n\n'
    '${tr('A imagem é um quadro do Figma. Camadas do quadro (nome, tipo, tamanho, texto, cor):')}\n'
    '$outline';

/// File key and node id of a Figma link
/// (`https://www.figma.com/design/<key>/Nome?node-id=12-34`). The node is
/// null when the link has none (the whole file can't be imported).
({String fileKey, String? nodeId})? parseFigmaUrl(String url) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || !uri.host.endsWith('figma.com')) return null;
  final seg = uri.pathSegments;
  final i = seg.indexWhere((s) => s == 'design' || s == 'file' || s == 'proto');
  if (i < 0 || i + 1 >= seg.length) return null;
  final node = uri.queryParameters['node-id'];
  return (fileKey: seg[i + 1], nodeId: node?.replaceAll('-', ':'));
}

String _hex(Map<String, dynamic> color) {
  int c(String k) => (((color[k] as num?) ?? 0) * 255).round().clamp(0, 255);
  String h(int v) => v.toRadixString(16).padLeft(2, '0');
  return '#${h(c('r'))}${h(c('g'))}${h(c('b'))}'.toUpperCase();
}

/// A short outline of a Figma node tree: one line per layer, indented, with
/// what matters to rebuild it. Stops at [maxLines] (big frames).
String figmaOutline(Map<String, dynamic> node, {int maxLines = 220}) {
  final out = <String>[];
  void walk(Map<String, dynamic> n, int depth) {
    if (out.length >= maxLines || n['visible'] == false) return;
    final box = n['absoluteBoundingBox'];
    final size = box is Map
        ? ' ${(box['width'] as num?)?.round()}x${(box['height'] as num?)?.round()}'
        : '';
    final text = n['characters'] is String
        ? ' "${(n['characters'] as String).replaceAll('\n', ' ')}"'
        : '';
    final fills = n['fills'];
    final fill = fills is List
        ? fills
              .whereType<Map>()
              .where((f) => f['type'] == 'SOLID' && f['visible'] != false && f['color'] is Map)
              .map((f) => _hex((f['color'] as Map).cast<String, dynamic>()))
              .firstOrNull
        : null;
    final style = n['style'];
    final font = style is Map && style['fontSize'] != null
        ? ' ${(style['fontSize'] as num).round()}px'
        : '';
    final radius = n['cornerRadius'] is num && n['cornerRadius'] != 0
        ? ' r${(n['cornerRadius'] as num).round()}'
        : '';
    final layout = n['layoutMode'] == 'HORIZONTAL'
        ? ' row'
        : n['layoutMode'] == 'VERTICAL'
        ? ' column'
        : '';
    out.add(
      '${'  ' * depth}- ${n['name']} [${n['type']}$layout]$size$text'
      '${fill == null ? '' : ' $fill'}$font$radius',
    );
    final kids = n['children'];
    if (kids is List) {
      for (final k in kids.whereType<Map>()) {
        walk(k.cast<String, dynamic>(), depth + 1);
      }
    }
  }

  walk(node, 0);
  if (out.length >= maxLines) out.add('  …');
  return out.join('\n');
}

class FigmaFrame {
  const FigmaFrame(this.name, this.imagePath, this.outline);

  /// The frame's name in Figma.
  final String name;

  /// PNG of the frame, saved in a temporary folder.
  final String imagePath;
  final String outline;
}

class FigmaException implements Exception {
  const FigmaException(this.message);
  final String message;
  @override
  String toString() => message;
}

Future<dynamic> _getJson(HttpClient client, Uri uri, String token) async {
  final req = await client.getUrl(uri);
  req.headers.set('X-Figma-Token', token);
  final res = await req.close();
  final body = await res.transform(utf8.decoder).join();
  if (res.statusCode == 403 || res.statusCode == 401) {
    throw FigmaException(tr('O Figma recusou o token (confira se ele tem acesso a esse arquivo).'));
  }
  if (res.statusCode == 404) {
    throw FigmaException(tr('O Figma não achou esse arquivo ou quadro.'));
  }
  if (res.statusCode != 200) {
    throw FigmaException(trf('O Figma respondeu com erro {0}.', [res.statusCode]));
  }
  return jsonDecode(body);
}

/// Fetches the frame of [url] with the user's [token]: its layers and its
/// rendered image (saved under [tempDir]). Throws [FigmaException] with a
/// message for the user.
Future<FigmaFrame> fetchFigmaFrame(String url, String token, String tempDir) async {
  final link = parseFigmaUrl(url);
  if (link == null) throw FigmaException(tr('Esse não parece um link do Figma.'));
  final node = link.nodeId;
  if (node == null) {
    throw FigmaException(
      tr(
        'O link precisa apontar para um quadro: no Figma, selecione o quadro e use "Copiar link '
        'para a seleção".',
      ),
    );
  }
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  try {
    final nodes = await _getJson(
      client,
      Uri.https('api.figma.com', '/v1/files/${link.fileKey}/nodes', {'ids': node}),
      token,
    );
    final doc = ((nodes as Map)['nodes'] as Map?)?[node]?['document'];
    if (doc is! Map) throw FigmaException(tr('O Figma não achou esse arquivo ou quadro.'));
    final images = await _getJson(
      client,
      Uri.https('api.figma.com', '/v1/images/${link.fileKey}', {
        'ids': node,
        'format': 'png',
        'scale': '1',
      }),
      token,
    );
    final imageUrl = ((images as Map)['images'] as Map?)?[node];
    if (imageUrl is! String) {
      throw FigmaException(tr('O Figma não conseguiu gerar a imagem do quadro.'));
    }
    final req = await client.getUrl(Uri.parse(imageUrl));
    final res = await req.close();
    final bytes = await res.fold<List<int>>([], (a, b) => a..addAll(b));
    final file = File('$tempDir/figma_${DateTime.now().millisecondsSinceEpoch}.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes);
    final map = doc.cast<String, dynamic>();
    return FigmaFrame('${map['name'] ?? ''}', file.path, figmaOutline(map));
  } on SocketException {
    throw FigmaException(tr('Sem conexão com o Figma.'));
  } finally {
    client.close(force: true);
  }
}
