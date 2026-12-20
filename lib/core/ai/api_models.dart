import 'dart:convert';
import 'dart:io';

import '../../app/i18n.dart';
import 'api_providers.dart';

/// A model offered for an API, with what it is good for.
class ApiModel {
  const ApiModel(this.id, this.note, {this.recommended = false});
  final String id;

  /// Short description (pt, a translation key).
  final String note;
  final bool recommended;

  String get noteText => tr(note);
}

/// Models that read and write code and call tools (what the agent needs),
/// ready to pick for each provider. The user can also fetch the ones of the
/// account or type any other name.
List<ApiModel> presetModels(ApiProvider p) => switch (p) {
  ApiProvider.google => const [
    // Aliases follow Google's newest models (2.5 is closed to new keys).
    ApiModel('gemini-flash-latest', 'Sempre o Flash mais novo: rápido e grátis', recommended: true),
    ApiModel('gemini-3.1-pro-preview', 'O mais forte do Gemini para código (cota grátis menor)'),
    ApiModel('gemini-pro-latest', 'Sempre o Pro mais novo'),
    ApiModel('gemini-flash-lite-latest', 'O mais barato; tarefas simples'),
  ],
  ApiProvider.openai => const [
    ApiModel('gpt-4.1-mini', 'Rápido e barato; bom para código', recommended: true),
    ApiModel('gpt-4.1', 'Mais forte para mudanças grandes'),
    ApiModel('o4-mini', 'Raciocina antes de responder; erros difíceis'),
    ApiModel('gpt-5-mini', 'Geração nova, barata'),
    ApiModel('gpt-5', 'Geração nova, a mais forte'),
  ],
  ApiProvider.anthropic => const [
    ApiModel('claude-sonnet-5-5', 'Equilíbrio entre força e preço para código', recommended: true),
    ApiModel('claude-haiku-5-5', 'Rápido e barato'),
    ApiModel('claude-opus-5-5', 'O mais forte; tarefas complexas'),
  ],
  ApiProvider.deepseek => const [
    ApiModel('deepseek-chat', 'Barato e bom para código', recommended: true),
    ApiModel('deepseek-reasoner', 'Raciocina antes de responder'),
  ],
  ApiProvider.groq => const [
    ApiModel('openai/gpt-oss-120b', 'Rápido, bom para código', recommended: true),
    ApiModel('moonshotai/kimi-k2-instruct', 'Bom com ferramentas'),
    ApiModel('llama-3.3-70b-versatile', 'Uso geral'),
  ],
  ApiProvider.openrouter => const [
    ApiModel('anthropic/claude-sonnet-5.5', 'Claude Sonnet: código', recommended: true),
    ApiModel('google/gemini-2.5-pro', 'Gemini Pro'),
    ApiModel('openai/gpt-5', 'GPT-5'),
    ApiModel('deepseek/deepseek-chat', 'DeepSeek: barato'),
  ],
  ApiProvider.custom => const [],
};

/// Whether [id] (from the account's model list) is a chat model that can
/// work with code; image, audio, embedding and similar models are left out.
bool isCodeModel(ApiProvider p, String id) {
  final m = id.toLowerCase();
  const skip = [
    'embed',
    'tts',
    'image',
    'imagen',
    'audio',
    'whisper',
    'dall-e',
    'moderation',
    'realtime',
    'transcribe',
    'search',
    'aqa',
    'veo',
    'live',
    'vision',
    'guard',
    'babbage',
    'davinci',
    'computer-use',
  ];
  if (skip.any(m.contains)) return false;
  return switch (p) {
    ApiProvider.google => m.contains('gemini'),
    ApiProvider.openai => m.startsWith('gpt-') || RegExp(r'^o\d').hasMatch(m),
    ApiProvider.anthropic => m.startsWith('claude'),
    _ => true,
  };
}

/// The models of the account behind [key] (`GET …/models`, the
/// OpenAI-compatible list every provider here has), code ones only.
/// Throws with a message when the key or the address is refused.
Future<List<String>> fetchApiModels(ApiProvider p, String key, String baseUrl) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final base = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
    final req = await client.getUrl(Uri.parse('$base/models'));
    req.headers
      ..set(HttpHeaders.authorizationHeader, 'Bearer $key')
      ..set('x-api-key', key)
      ..set('anthropic-version', '2023-06-01');
    final res = await req.close();
    final body = await utf8.decodeStream(res);
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw StateError(tr('A chave foi recusada.'));
    }
    if (res.statusCode != 200) {
      throw StateError(trf('A API respondeu {0}.', [res.statusCode]));
    }
    final json = jsonDecode(body);
    final list = json is Map ? (json['data'] ?? json['models']) : json;
    final ids = <String>{
      for (final e in list is List ? list : const [])
        if (e is Map && (e['id'] ?? e['name']) != null)
          '${e['id'] ?? e['name']}'.replaceFirst(RegExp(r'^models/'), ''),
    };
    return ids.where((id) => isCodeModel(p, id)).toList()..sort();
  } on SocketException {
    throw StateError(tr('Sem conexão com a API.'));
  } finally {
    client.close(force: true);
  }
}
