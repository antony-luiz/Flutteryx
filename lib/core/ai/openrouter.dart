import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// OpenRouter chat client (one account, many models), ported from Eterna Code
/// to `dart:io` so Flutteryx needs no HTTP package.
const openRouterApi = 'https://openrouter.ai/api/v1';
const openRouterCreditsPage = 'https://openrouter.ai/settings/credits';

enum ChatRole { system, user, assistant, tool }

class ToolCall {
  const ToolCall({required this.id, required this.name, required this.arguments});

  final String id;
  final String name;

  /// Arguments JSON as the model sent it (may be invalid).
  final String arguments;

  Map<String, Object?> toJson() => {
    'id': id,
    'type': 'function',
    'function': {'name': name, 'arguments': arguments},
  };

  static ToolCall fromJson(Map<String, Object?> j) {
    final fn = j['function']! as Map<String, Object?>;
    return ToolCall(
      id: j['id']! as String,
      name: fn['name']! as String,
      arguments: fn['arguments']! as String,
    );
  }
}

class ChatMessage {
  const ChatMessage(
    this.role,
    this.content, {
    this.toolCalls = const [],
    this.toolCallId,
    this.images = const [],
  });

  const ChatMessage.system(String content) : this(ChatRole.system, content);
  const ChatMessage.user(String content, {List<String> images = const []})
    : this(ChatRole.user, content, images: images);
  const ChatMessage.assistant(String content, {List<ToolCall> toolCalls = const []})
    : this(ChatRole.assistant, content, toolCalls: toolCalls);
  const ChatMessage.tool(String toolCallId, String content)
    : this(ChatRole.tool, content, toolCallId: toolCallId);

  final ChatRole role;
  final String content;
  final List<ToolCall> toolCalls;
  final String? toolCallId;

  /// Image files sent with a user message (the model sees them).
  final List<String> images;

  /// The message for the API: images go as data URLs next to the text.
  Map<String, Object?> toJson() => {
    'role': role.name,
    'content': images.isEmpty
        ? content
        : [
            {'type': 'text', 'text': content},
            for (final url in [for (final i in images) ?imageDataUrl(i)])
              {
                'type': 'image_url',
                'image_url': {'url': url},
              },
          ],
    if (toolCalls.isNotEmpty) 'tool_calls': [for (final t in toolCalls) t.toJson()],
    'tool_call_id': ?toolCallId,
  };

  /// The message as saved in the chat history (image paths, not their data).
  Map<String, Object?> toStorageJson() => {
    'role': role.name,
    'content': content,
    if (toolCalls.isNotEmpty) 'tool_calls': [for (final t in toolCalls) t.toJson()],
    'tool_call_id': ?toolCallId,
    if (images.isNotEmpty) 'images': images,
  };

  static ChatMessage fromJson(Map<String, Object?> j) => ChatMessage(
    ChatRole.values.byName(j['role']! as String),
    j['content'] is String ? j['content']! as String : '',
    toolCalls: [
      for (final t in (j['tool_calls'] as List?) ?? const [])
        ToolCall.fromJson(t as Map<String, Object?>),
    ],
    toolCallId: j['tool_call_id'] as String?,
    images: [for (final i in (j['images'] as List?) ?? const []) '$i'],
  );

  ChatMessage withContent(String content) =>
      ChatMessage(role, content, toolCalls: toolCalls, toolCallId: toolCallId, images: images);
}

/// A function the model may call (OpenAI function format).
class ToolSpec {
  const ToolSpec({required this.name, required this.description, required this.parameters});

  final String name;
  final String description;

  /// JSON Schema of the parameters.
  final Map<String, Object?> parameters;

  Map<String, Object?> toJson() => {
    'type': 'function',
    'function': {'name': name, 'description': description, 'parameters': parameters},
  };
}

class ChatRequest {
  const ChatRequest({
    required this.model,
    required this.messages,
    this.tools = const [],
    this.maxTokens,
    this.temperature,
    this.jsonMode = false,
    this.promptCache = true,
    this.effort,
    this.openRouter = true,
  });

  /// OpenRouter's extras (usage, reasoning, cache). Off for the other
  /// OpenAI-compatible APIs, which refuse unknown fields.
  final bool openRouter;

  ChatRequest plain() => ChatRequest(
    model: model,
    messages: messages,
    tools: tools,
    maxTokens: maxTokens,
    temperature: temperature,
    jsonMode: jsonMode,
    promptCache: false,
    openRouter: false,
  );

  final String model;
  final List<ChatMessage> messages;
  final List<ToolSpec> tools;
  final int? maxTokens;
  final double? temperature;

  /// Strict JSON output (triage).
  final bool jsonMode;

  /// Prompt cache (system prompt and tools are fixed and come first).
  final bool promptCache;

  /// Reasoning effort (`low` | `medium` | `high`); models without reasoning
  /// ignore it.
  final String? effort;

  Map<String, Object?> toJson() => !openRouter
      ? {
          'model': model,
          'messages': [for (final m in messages) m.toJson()],
          'stream': true,
          'stream_options': {'include_usage': true},
          if (tools.isNotEmpty) 'tools': [for (final t in tools) t.toJson()],
          'max_tokens': ?maxTokens,
          'temperature': ?temperature,
          if (jsonMode) 'response_format': {'type': 'json_object'},
        }
      : {
          'model': model,
          'messages': [for (final m in messages) m.toJson()],
          'stream': true,
          'usage': {'include': true},
          if (tools.isNotEmpty) 'tools': [for (final t in tools) t.toJson()],
          'max_tokens': ?maxTokens,
          'temperature': ?temperature,
          if (jsonMode) 'response_format': {'type': 'json_object'},
          if (effort != null) 'reasoning': {'effort': effort, 'exclude': true},
          // Anthropic caches only when asked; the top-level field moves the cache
          // point as the conversation grows. The others cache on their own.
          if (promptCache && model.startsWith('anthropic/')) 'cache_control': {'type': 'ephemeral'},
        };
}

class Usage {
  const Usage({
    this.promptTokens = 0,
    this.completionTokens = 0,
    this.cachedTokens = 0,
    this.cost = 0,
  });

  final int promptTokens;
  final int completionTokens;
  final int cachedTokens;

  /// Real cost charged by OpenRouter (US$).
  final double cost;

  Usage operator +(Usage o) => Usage(
    promptTokens: promptTokens + o.promptTokens,
    completionTokens: completionTokens + o.completionTokens,
    cachedTokens: cachedTokens + o.cachedTokens,
    cost: cost + o.cost,
  );

  static Usage fromJson(Map<String, Object?> u) {
    final details = u['prompt_tokens_details'];
    return Usage(
      promptTokens: (u['prompt_tokens'] as num?)?.toInt() ?? 0,
      completionTokens: (u['completion_tokens'] as num?)?.toInt() ?? 0,
      cachedTokens: details is Map ? (details['cached_tokens'] as num?)?.toInt() ?? 0 : 0,
      cost: (u['cost'] as num?)?.toDouble() ?? 0,
    );
  }
}

/// What arrives while a reply streams.
sealed class ChatEvent {
  const ChatEvent();
}

class TextDelta extends ChatEvent {
  const TextDelta(this.text);
  final String text;
}

/// Complete tool calls (the streamed pieces already joined).
class ToolCallsReady extends ChatEvent {
  const ToolCallsReady(this.calls);
  final List<ToolCall> calls;
}

class UsageReport extends ChatEvent {
  const UsageReport(this.usage);
  final Usage usage;
}

class ChatDone extends ChatEvent {
  const ChatDone(this.finishReason);
  final String? finishReason;
}

/// Account balance (US$); [remaining] is null when the key can't read it.
class AiBalance {
  const AiBalance({this.remaining, this.used = 0, this.known = true});
  final double? remaining;
  final double used;

  /// False when OpenRouter does not report a balance for this key.
  final bool known;
}

/// Provider errors, already classified so the UI picks the message.
sealed class AiException implements Exception {
  const AiException(this.message);

  /// Technical message (never contains the key).
  final String message;

  @override
  String toString() => message;
}

class AiAuthException extends AiException {
  const AiAuthException(super.message);
}

class AiNoCreditsException extends AiException {
  const AiNoCreditsException(super.message);
}

class AiRateLimitException extends AiException {
  const AiRateLimitException(super.message);
}

class AiNetworkException extends AiException {
  const AiNetworkException(super.message);
}

class AiHttpException extends AiException {
  const AiHttpException(this.statusCode, String message) : super(message);
  final int statusCode;
}

/// Passing failure: worth trying again (rate limit, overload, network).
bool isTransient(AiException e) => switch (e) {
  AiRateLimitException() || AiNetworkException() => true,
  AiHttpException(:final statusCode) => statusCode == 408 || statusCode >= 500,
  _ => false,
};

/// The account's quota is used up (or the model isn't in its plan):
/// trying again now won't help.
bool isQuotaExceeded(AiException e) =>
    e is AiRateLimitException &&
    RegExp(r'quota|limit: 0|per day', caseSensitive: false).hasMatch(e.message);

/// Turns an OpenRouter error response into the right exception.
AiException errorFromResponse(int status, String body) {
  var message = 'HTTP $status';
  try {
    var json = jsonDecode(body);
    // Google's OpenAI-compatible API wraps the error in a list.
    if (json is List && json.isNotEmpty) json = json.first;
    if (json is Map && json['error'] is Map) {
      message = (json['error'] as Map)['message']?.toString() ?? message;
    }
  } on FormatException {
    // Not JSON.
  }
  final badKey =
      RegExp(r'api key|api_key|apikey', caseSensitive: false).hasMatch(message) &&
      (status == 400 || status == 403);
  return switch (status) {
    // 403 is usually about one model, not the connection: only 401 (or a
    // message about the key, as Google sends with 400) means a bad key.
    401 => AiAuthException(message),
    _ when badKey => AiAuthException(message),
    402 => AiNoCreditsException(message),
    429 => AiRateLimitException(message),
    _ => AiHttpException(status, message),
  };
}

/// The `data` field of each Server-Sent Event. Comments (`: OPENROUTER
/// PROCESSING`) are skipped; consecutive `data:` lines join with `\n`.
Stream<String> sseData(Stream<List<int>> bytes) async* {
  final buffer = <String>[];
  await for (final line in bytes.transform(utf8.decoder).transform(const LineSplitter())) {
    if (line.isEmpty) {
      if (buffer.isNotEmpty) {
        yield buffer.join('\n');
        buffer.clear();
      }
      continue;
    }
    if (line.startsWith(':')) continue;
    if (line.startsWith('data:')) {
      final value = line.substring(5);
      buffer.add(value.startsWith(' ') ? value.substring(1) : value);
    }
  }
  if (buffer.isNotEmpty) yield buffer.join('\n');
}

/// Parses an SSE chat stream into [ChatEvent]s (separate from HTTP for tests).
Stream<ChatEvent> parseChatStream(Stream<List<int>> bytes) async* {
  final tools = _ToolCallAccumulator();
  String? finish;
  await for (final data in sseData(bytes)) {
    if (data == '[DONE]') break;
    final Map<String, Object?> json;
    try {
      json = jsonDecode(data) as Map<String, Object?>;
    } on FormatException {
      continue;
    }
    // An error mid-stream comes as an event with "error".
    if (json['error'] case final Map<String, Object?> err) {
      throw errorFromResponse((err['code'] as num?)?.toInt() ?? 500, jsonEncode(json));
    }
    final choices = json['choices'];
    if (choices is List && choices.isNotEmpty) {
      final choice = choices.first as Map<String, Object?>;
      final delta = choice['delta'];
      if (delta is Map<String, Object?>) {
        final content = delta['content'];
        if (content is String && content.isNotEmpty) yield TextDelta(content);
        final calls = delta['tool_calls'];
        if (calls is List) tools.add(calls);
      }
      finish = (choice['finish_reason'] as String?) ?? finish;
    }
    if (json['usage'] case final Map<String, Object?> usage) {
      yield UsageReport(Usage.fromJson(usage));
    }
  }
  if (tools.isNotEmpty) yield ToolCallsReady(tools.build());
  yield ChatDone(finish);
}

/// Talks straight to OpenRouter with the user's key.
class OpenRouterClient {
  OpenRouterClient(this._apiKey, {Uri? api, this.plain = false})
    : _api = api ?? Uri.parse(openRouterApi);

  final String _apiKey;
  final Uri _api;

  /// Another OpenAI-compatible API (Gemini, OpenAI…): requests go without
  /// OpenRouter's extras.
  final bool plain;
  HttpClient? _active;

  Uri _uri(String path) => _api.replace(path: '${_api.path}$path');

  void _headers(HttpClientRequest req) {
    req.headers
      ..set(HttpHeaders.authorizationHeader, 'Bearer $_apiKey')
      ..set('X-Title', 'Flutteryx')
      ..set('HTTP-Referer', 'https://flutteryx.app');
  }

  /// Streaming reply; [cancel] stops it mid-way.
  Stream<ChatEvent> chat(ChatRequest request) async* {
    final client = _active = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final HttpClientResponse res;
      try {
        final req = await client.postUrl(_uri('/chat/completions'));
        _headers(req);
        req.headers.contentType = ContentType.json;
        req.add(utf8.encode(jsonEncode((plain ? request.plain() : request).toJson())));
        res = await req.close();
      } on SocketException catch (e) {
        throw AiNetworkException(e.message);
      } on HttpException catch (e) {
        throw AiNetworkException(e.message);
      }
      if (res.statusCode != 200) {
        throw errorFromResponse(res.statusCode, await utf8.decodeStream(res));
      }
      try {
        yield* parseChatStream(res);
      } on SocketException catch (e) {
        throw AiNetworkException(e.message);
      } on HttpException catch (e) {
        throw AiNetworkException(e.message);
      }
    } finally {
      client.close(force: true);
      if (identical(_active, client)) _active = null;
    }
  }

  /// Aborts the call in progress (Parar).
  void cancel() => _active?.close(force: true);

  /// Account balance (or this key's remaining limit).
  Future<AiBalance> balance() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    Future<(int, Map<String, Object?>)> get(String path) async {
      final req = await client.getUrl(_uri(path));
      _headers(req);
      final res = await req.close();
      final body = await utf8.decodeStream(res);
      if (res.statusCode != 200) return (res.statusCode, <String, Object?>{'_body': body});
      final json = jsonDecode(body);
      return (
        200,
        json is Map<String, Object?> && json['data'] is Map<String, Object?>
            ? json['data'] as Map<String, Object?>
            : <String, Object?>{},
      );
    }

    try {
      // /key works with any key (and confirms it is valid).
      final (status, k) = await get('/key');
      if (status != 200) throw errorFromResponse(status, '${k['_body'] ?? ''}');
      // /credits gives the whole account's balance when the key may read it.
      final (cs, credits) = await get('/credits');
      if (cs == 200) {
        final total = (credits['total_credits'] as num?)?.toDouble() ?? 0;
        final used = (credits['total_usage'] as num?)?.toDouble() ?? 0;
        return AiBalance(remaining: total - used, used: used);
      }
      final remaining = (k['limit_remaining'] as num?)?.toDouble();
      return AiBalance(
        remaining: remaining,
        used: (k['usage'] as num?)?.toDouble() ?? 0,
        known: remaining != null,
      );
    } on SocketException catch (e) {
      throw AiNetworkException(e.message);
    } finally {
      client.close(force: true);
    }
  }
}

/// Joins the `tool_calls` pieces that stream in by index.
class _ToolCallAccumulator {
  final _byIndex = <int, ({StringBuffer id, StringBuffer name, StringBuffer args})>{};

  bool get isNotEmpty => _byIndex.isNotEmpty;

  void add(List<Object?> parts) {
    for (final part in parts) {
      if (part is! Map) continue;
      final index = (part['index'] as num?)?.toInt() ?? _byIndex.length;
      final slot = _byIndex.putIfAbsent(
        index,
        () => (id: StringBuffer(), name: StringBuffer(), args: StringBuffer()),
      );
      if (part['id'] case final String id) slot.id.write(id);
      if (part['function'] case final Map fn) {
        if (fn['name'] case final String name) slot.name.write(name);
        if (fn['arguments'] case final String args) slot.args.write(args);
      }
    }
  }

  List<ToolCall> build() {
    final keys = _byIndex.keys.toList()..sort();
    return [
      for (final k in keys)
        ToolCall(
          id: _byIndex[k]!.id.isEmpty ? 'call_$k' : _byIndex[k]!.id.toString(),
          name: _byIndex[k]!.name.toString(),
          arguments: _byIndex[k]!.args.isEmpty ? '{}' : _byIndex[k]!.args.toString(),
        ),
    ];
  }
}

/// `data:image/png;base64,…` of an image file (null when missing, not an
/// image or over 8 MB).
String? imageDataUrl(String path) {
  final f = File(path);
  if (!f.existsSync() || f.lengthSync() > 8 << 20) return null;
  final ext = path.split('.').last.toLowerCase();
  final mime = switch (ext) {
    'png' => 'image/png',
    'jpg' || 'jpeg' => 'image/jpeg',
    'gif' => 'image/gif',
    'webp' => 'image/webp',
    _ => null,
  };
  if (mime == null) return null;
  return 'data:$mime;base64,${base64Encode(f.readAsBytesSync())}';
}
