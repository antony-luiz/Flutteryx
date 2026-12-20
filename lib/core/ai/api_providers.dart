/// AI providers reached straight with the user's own API key, all through
/// their OpenAI-compatible chat endpoint (streaming and tools), so the same
/// agent runs on any of them.
enum ApiProvider {
  google(
    'Google Gemini',
    'https://generativelanguage.googleapis.com/v1beta/openai',
    'gemini-flash-latest',
    'https://aistudio.google.com/app/apikey',
  ),
  openai(
    'OpenAI',
    'https://api.openai.com/v1',
    'gpt-4.1-mini',
    'https://platform.openai.com/api-keys',
  ),
  anthropic(
    'Anthropic (Claude)',
    'https://api.anthropic.com/v1',
    'claude-haiku-5-5',
    'https://console.anthropic.com/settings/keys',
  ),
  deepseek(
    'DeepSeek',
    'https://api.deepseek.com/v1',
    'deepseek-chat',
    'https://platform.deepseek.com/api_keys',
  ),
  groq(
    'Groq',
    'https://api.groq.com/openai/v1',
    'llama-3.3-70b-versatile',
    'https://console.groq.com/keys',
  ),
  openrouter(
    'OpenRouter',
    'https://openrouter.ai/api/v1',
    'anthropic/claude-sonnet-5.5',
    'https://openrouter.ai/settings/keys',
  ),
  custom('Outra (compatível com OpenAI)', '', '', '');

  const ApiProvider(this.label, this.baseUrl, this.defaultModel, this.keyPage);

  final String label;

  /// OpenAI-compatible base (`…/v1`); `/chat/completions` goes after it.
  final String baseUrl;
  final String defaultModel;

  /// Where the user creates and copies a key.
  final String keyPage;

  /// The one recommended to start with: free tier, no card.
  bool get recommended => this == google;

  /// OpenRouter takes its own extras (usage, reasoning, cache); the others
  /// get the plain OpenAI request.
  bool get openRouterExtras => this == openrouter;

  static ApiProvider? byName(String? n) => values.where((p) => p.name == n).firstOrNull;
}
