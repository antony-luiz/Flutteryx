import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/ai/api_models.dart';
import '../../core/ai/api_providers.dart';
import '../../core/ai/key_store.dart';
import '../../core/ai/openrouter.dart';
import '../settings/settings_controller.dart';

/// A provider with its key, ready to use.
class ApiConnection {
  const ApiConnection(this.provider, this._key, this.model, this.baseUrl);
  final ApiProvider provider;
  final String _key;
  final String model;
  final String baseUrl;

  String get label => provider == ApiProvider.custom ? model : provider.label;

  /// The code models of this account.
  Future<List<String>> listModels() => fetchApiModels(provider, _key, baseUrl);

  /// Chat client of this API (same agent, any provider).
  OpenRouterClient client() =>
      OpenRouterClient(_key, api: Uri.parse(baseUrl), plain: !provider.openRouterExtras);

  /// One answer as text.
  Future<String> complete(String system, String prompt, {bool json = false}) async {
    final out = StringBuffer();
    await for (final e in client().chat(
      ChatRequest(
        model: model,
        messages: [ChatMessage.system(system), ChatMessage.user(prompt)],
        jsonMode: json,
        temperature: 0.2,
      ),
    )) {
      if (e is TextDelta) out.write(e.text);
    }
    return out.toString();
  }
}

class ApiKeysState {
  const ApiKeysState({
    this.saved = const {},
    this.active,
    this.models = const {},
    this.customBase = '',
    this.connections = const {},
  });

  /// Providers with a key saved.
  final Set<ApiProvider> saved;

  /// The one the IA tab and the editor's AI jobs use.
  final ApiProvider? active;

  /// Model chosen per provider (default: the provider's).
  final Map<ApiProvider, String> models;

  /// Base URL of the "compatível com OpenAI" provider.
  final String customBase;
  final Map<ApiProvider, ApiConnection> connections;

  ApiConnection? get activeConnection => active == null ? null : connections[active];

  bool get any => saved.isNotEmpty;

  String modelOf(ApiProvider p) => models[p] ?? p.defaultModel;
}

/// API keys of any AI (Configurações › IA › Chaves de API): kept encrypted
/// with Windows DPAPI in the app data folder, never in the project.
class ApiKeysController extends Notifier<ApiKeysState> {
  String get _dir => ref.read(appDataDirProvider);
  File get _config => File(p.join(_dir, 'ai', 'api.json'));

  @override
  ApiKeysState build() => _load();

  ApiKeysState _load() {
    Map<String, Object?> cfg = const {};
    try {
      if (_config.existsSync()) {
        cfg = jsonDecode(_config.readAsStringSync()) as Map<String, Object?>;
      }
    } catch (_) {}
    final models = <ApiProvider, String>{
      for (final e in ((cfg['models'] as Map?) ?? const {}).entries)
        ?ApiProvider.byName('${e.key}'): '${e.value}',
    };
    final customBase = '${cfg['customBase'] ?? ''}';
    final connections = <ApiProvider, ApiConnection>{};
    for (final pr in ApiProvider.values) {
      final key = AiKeyStore.named(_dir, pr.name).read();
      if (key == null) continue;
      final base = pr == ApiProvider.custom ? customBase : pr.baseUrl;
      if (base.isEmpty) continue;
      connections[pr] = ApiConnection(pr, key, models[pr] ?? pr.defaultModel, base);
    }
    var active = ApiProvider.byName(cfg['active'] as String?);
    if (active != null && !connections.containsKey(active)) active = null;
    active ??= connections.keys.firstOrNull;
    return ApiKeysState(
      saved: connections.keys.toSet(),
      active: active,
      models: models,
      customBase: customBase,
      connections: connections,
    );
  }

  void _save({ApiProvider? active, Map<ApiProvider, String>? models, String? customBase}) {
    final s = state;
    _config.parent.createSync(recursive: true);
    _config.writeAsStringSync(
      jsonEncode({
        'active': (active ?? s.active)?.name,
        'models': {for (final e in (models ?? s.models).entries) e.key.name: e.value},
        'customBase': customBase ?? s.customBase,
      }),
    );
    state = _load();
  }

  void setKey(ApiProvider pr, String key) {
    final k = key.trim();
    if (k.isEmpty) return;
    AiKeyStore.named(_dir, pr.name).write(k);
    _save(active: pr);
  }

  void removeKey(ApiProvider pr) {
    AiKeyStore.named(_dir, pr.name).delete();
    _save(active: state.active == pr ? null : state.active);
  }

  void setActive(ApiProvider pr) => _save(active: pr);

  void setModel(ApiProvider pr, String model) =>
      _save(models: {...state.models, pr: model.trim().isEmpty ? pr.defaultModel : model.trim()});

  void setCustomBase(String url) => _save(customBase: url.trim());
}

final apiKeysProvider = NotifierProvider<ApiKeysController, ApiKeysState>(ApiKeysController.new);
