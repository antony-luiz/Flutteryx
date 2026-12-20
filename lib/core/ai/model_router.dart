import 'dart:convert';

import 'openrouter.dart';

/// Automatic model choice (Eterna Code's `docs/models.md`): a very cheap
/// model sorts each request into simple / medium / complex, which picks the
/// tier and the reasoning effort. Repeated tool errors move one tier up; no
/// credits (402) falls back to the free models.
enum ModelTier {
  cheap('low'),
  medium('medium'),
  strong('high');

  const ModelTier(this.effort);

  /// OpenRouter `reasoning.effort` for this tier.
  final String effort;

  /// One tier up (strong is the ceiling).
  ModelTier get up => ModelTier.values[(index + 1).clamp(0, ModelTier.values.length - 1)];
}

/// OpenRouter model ids per role. Prices (US$ per million tokens) checked
/// in `/api/v1/models` on 2026-10-14 (Eterna Code's `docs/models.md`).
class ModelConfig {
  const ModelConfig({
    this.triage = 'deepseek/deepseek-v4.1-flash',
    this.tiers = const {
      ModelTier.cheap: 'anthropic/claude-haiku-5.5',
      ModelTier.medium: 'anthropic/claude-sonnet-5.5',
      ModelTier.strong: 'anthropic/claude-fable-5.1',
    },
    this.free = const [
      'nvidia/nemotron-3-super-120b-a12b:free',
      'google/gemma-4-31b-it:free',
      'nvidia/nemotron-3-ultra-550b-a55b:free',
      'poolside/laguna-xs-2.1:free',
      'cohere/north-mini-code:free',
      'poolside/laguna-s-2.1:free',
      'nvidia/nemotron-3.5-lightning:free',
    ],
    this.escalateAfterToolErrors = 3,
  });

  final String triage;
  final Map<ModelTier, String> tiers;
  final List<String> free;

  /// Steps in a row where every tool call failed before moving a tier up.
  final int escalateAfterToolErrors;

  String operator [](ModelTier t) => tiers[t]!;
}

/// Triage prompt: the cheap model answers strict JSON.
const triageSystemPrompt = '''
Classify the programming request. Answer ONLY with JSON, no text outside it:
{"level":"simple"} or {"level":"medium"} or {"level":"complex"}

simple: question, explanation, code search, small change in one file, one simple widget.
medium: new screen, common bug, changing a few files.
complex: architecture, hard bug or unclear cause, many files, big refactor.''';

ChatRequest triageRequest(ModelConfig config, String prompt, {bool hasHistory = false}) =>
    ChatRequest(
      model: config.triage,
      maxTokens: 20,
      temperature: 0,
      jsonMode: true,
      messages: [
        const ChatMessage.system(triageSystemPrompt),
        ChatMessage.user(hasHistory ? '(continuing a conversation)\n$prompt' : prompt),
      ],
    );

/// Triage reply → tier. Invalid JSON or an odd value = medium.
ModelTier tierFromTriage(String reply) {
  var text = reply.trim();
  // Some models wrap it in ```json … ```.
  final start = text.indexOf('{'), end = text.lastIndexOf('}');
  if (start == -1 || end <= start) return ModelTier.medium;
  text = text.substring(start, end + 1);
  try {
    final json = jsonDecode(text);
    if (json is! Map) return ModelTier.medium;
    return switch (json['level'] ?? json['nivel']) {
      'simple' || 'simples' => ModelTier.cheap,
      'complex' || 'complexo' => ModelTier.strong,
      _ => ModelTier.medium,
    };
  } on FormatException {
    return ModelTier.medium;
  }
}

/// The balance ran out (and the provider reports it): free models only.
bool shouldUseFreeMode(AiBalance? balance) =>
    balance != null && balance.known && (balance.remaining ?? 1) <= 0;
