import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/ai/api_models.dart';
import 'package:flutterloom/core/ai/api_providers.dart';
import 'package:flutterloom/core/ai/openrouter.dart';

/// Models offered with an API key: ready for code, account list filtered.
void main() {
  test('every provider (but custom) has its default among the ready models', () {
    for (final p in ApiProvider.values) {
      if (p == ApiProvider.custom) continue;
      final ids = presetModels(p).map((m) => m.id);
      expect(ids, contains(p.defaultModel), reason: p.name);
      expect(presetModels(p).where((m) => m.recommended).length, 1, reason: p.name);
    }
  });

  test("account models: only chat models that work with code", () {
    final ids = [
      'gemini-2.5-flash',
      'gemini-2.5-flash-preview-tts',
      'text-embedding-004',
      'imagen-4.0-generate-001',
      'gemini-2.5-flash-image',
      'gemma-3-27b-it',
    ];
    expect(ids.where((i) => isCodeModel(ApiProvider.google, i)), ['gemini-2.5-flash']);
    expect(isCodeModel(ApiProvider.openai, 'gpt-4.1-mini'), isTrue);
    expect(isCodeModel(ApiProvider.openai, 'whisper-1'), isFalse);
    expect(isCodeModel(ApiProvider.openai, 'o4-mini'), isTrue);
  });

  test("Google's errors: the real message, a bad key is a key error", () {
    const notFound =
        '[{"error": {"code": 404, "message": "models/gemini-x is not found", "status": "NOT_FOUND"}}]';
    final e = errorFromResponse(404, notFound);
    expect(e, isA<AiHttpException>());
    expect(e.message, contains('not found'));
    const badKey =
        '[{"error": {"code": 400, "message": "Please pass a valid API key", "status": "INVALID_ARGUMENT"}}]';
    expect(errorFromResponse(400, badKey), isA<AiAuthException>());
    expect(isTransient(errorFromResponse(503, '[{"error": {"message": "overloaded"}}]')), isTrue);
  });

  test('a used-up quota is not tried again', () {
    final quota = errorFromResponse(
      429,
      '[{"error": {"message": "You exceeded your current quota ... limit: 0, model: gemini-3.1-pro"}}]',
    );
    expect(isQuotaExceeded(quota), isTrue);
    expect(isQuotaExceeded(errorFromResponse(429, '{"error": {"message": "slow down"}}')), isFalse);
  });
}
