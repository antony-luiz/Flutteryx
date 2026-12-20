import 'dart:convert';

import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../../app/i18n.dart';
import '../../core/ai/model_router.dart';
import '../../core/ai/openrouter.dart';
import 'ai_account.dart';
import 'api_keys.dart';

/// `ref.read` of a widget or a provider.
typedef AiReader = T Function<T>(ProviderListenable<T> provider);

/// Whether an AI is connected (an API key or the OpenRouter account).
bool aiConnected(AiReader read) =>
    read(apiKeysProvider).activeConnection != null || read(aiAccountProvider).key != null;

/// One question to the AI, answered as text (no tools): translations and
/// other small jobs of the editor. Uses the AI the user connected: an API
/// key (Google Gemini, OpenAI, Anthropic…) or the OpenRouter account.
/// Throws [AiException] / [StateError] with a message for the user.
Future<String> aiComplete(AiReader read, String system, String prompt, {bool json = false}) async {
  final api = read(apiKeysProvider).activeConnection;
  if (api != null) return api.complete(system, prompt, json: json);
  final key = read(aiAccountProvider).key;
  if (key == null) {
    throw StateError(tr('Configure uma chave de API em Configurações › IA.'));
  }
  final out = StringBuffer();
  await for (final e in OpenRouterClient(key).chat(
    ChatRequest(
      model: const ModelConfig().tiers[ModelTier.cheap]!,
      messages: [ChatMessage.system(system), ChatMessage.user(prompt)],
      jsonMode: json,
      temperature: 0.2,
    ),
  )) {
    if (e is TextDelta) out.write(e.text);
  }
  return out.toString();
}

/// [texts] (key → text in [from]) translated to [to], as key → text.
Future<Map<String, String>> aiTranslate(
  AiReader read,
  Map<String, String> texts, {
  required String from,
  required String to,
}) async {
  if (texts.isEmpty) return const {};
  final out = <String, String>{};
  // In parts, so a big app doesn't hit the reply limit.
  final entries = texts.entries.toList();
  for (var i = 0; i < entries.length; i += 80) {
    final part = Map.fromEntries(entries.skip(i).take(80));
    final reply = await aiComplete(
      read,
      'You translate the user interface texts of an app. Reply only with a JSON object: '
          'the same keys, each value translated. Keep placeholders, line breaks, emojis and '
          'the meaning; short UI wording.',
      'From language "$from" to language "$to":\n${jsonEncode(part)}',
      json: true,
    );
    final start = reply.indexOf('{');
    final end = reply.lastIndexOf('}');
    if (start < 0 || end < start) continue;
    final m = jsonDecode(reply.substring(start, end + 1));
    if (m is! Map) continue;
    for (final e in m.entries) {
      if (part.containsKey(e.key) && e.value is String) out['${e.key}'] = e.value as String;
    }
  }
  return out;
}
