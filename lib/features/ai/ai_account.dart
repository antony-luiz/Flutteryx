import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/i18n.dart';
import '../../core/ai/cli_agent.dart';
import '../../core/ai/key_store.dart';
import '../../core/ai/openrouter.dart';
import '../../core/ai/openrouter_login.dart';
import '../../app/links.dart';
import '../settings/settings_controller.dart';
import 'api_keys.dart';

class AiAccount {
  const AiAccount({this.key, this.balance, this.connecting = false, this.error});

  /// The OpenRouter key (never shown, logged or written to the project).
  final String? key;
  final AiBalance? balance;
  final bool connecting;
  final String? error;

  bool get connected => key != null;
}

/// OpenRouter connection: browser login (PKCE), key kept with DPAPI in
/// `%APPDATA%\Flutteryx\ai`, balance from `/credits`.
class AiAccountController extends Notifier<AiAccount> {
  Completer<void>? _cancel;

  AiKeyStore get _store => AiKeyStore(ref.read(appDataDirProvider));

  @override
  AiAccount build() {
    final key = _store.read();
    if (key != null) Future.microtask(refreshBalance);
    return AiAccount(key: key);
  }

  Future<void> connect() async {
    if (state.connecting) return;
    _cancel = Completer<void>();
    state = AiAccount(key: state.key, balance: state.balance, connecting: true);
    try {
      final key = await openRouterLogin(openBrowser: openUrl, cancel: _cancel!.future);
      _store.write(key);
      state = AiAccount(key: key);
      await refreshBalance();
    } on OpenRouterLoginCancelled {
      state = AiAccount(key: state.key, balance: state.balance);
    } on AiException catch (e) {
      state = AiAccount(key: state.key, balance: state.balance, error: e.message);
    } catch (e) {
      state = AiAccount(
        key: state.key,
        balance: state.balance,
        error: trf('Não deu para conectar: {0}', [e]),
      );
    }
  }

  void cancelConnect() {
    if (!(_cancel?.isCompleted ?? true)) _cancel!.complete();
  }

  void disconnect() {
    _store.delete();
    state = const AiAccount();
  }

  Future<void> refreshBalance() async {
    final key = state.key;
    if (key == null) return;
    try {
      final b = await OpenRouterClient(key).balance();
      if (state.key == key) state = AiAccount(key: key, balance: b);
    } on AiAuthException {
      // The key was revoked on openrouter.ai: forget it.
      disconnect();
      state = AiAccount(error: tr('A conexão com o OpenRouter expirou. Conecte de novo.'));
    } catch (_) {
      // Balance is informative; offline is fine.
    }
  }
}

final aiAccountProvider = NotifierProvider<AiAccountController, AiAccount>(AiAccountController.new);

/// Path of a command-line agent's program (null = not installed).
final cliPathProvider = FutureProvider.family<String?, AiEngine>((ref, engine) async {
  final program = engine.program;
  return program == null ? null : findProgram(program);
});

/// Engines this computer can use: an API key when one is saved, OpenRouter
/// when connected (its icon only shows then), the coding CLIs installed.
/// Empty: nothing set up yet (the IA tab asks for an API key first).
final aiEnginesProvider = FutureProvider<List<AiEngine>>((ref) async {
  final api = ref.watch(apiKeysProvider.select((s) => s.activeConnection != null));
  final openRouter = ref.watch(aiAccountProvider.select((s) => s.connected));
  final clis = AiEngine.values.where((e) => e.program != null).toList();
  final found = await Future.wait([for (final e in clis) ref.watch(cliPathProvider(e).future)]);
  return [
    if (api) AiEngine.api,
    if (openRouter) AiEngine.openRouter,
    for (var i = 0; i < clis.length; i++)
      if (found[i] != null) clis[i],
  ];
});

/// The engine that answers: [chosen] when it is available; otherwise
/// (automatic, or the chosen one went away) the API key, then the first
/// installed coding CLI, then OpenRouter. [available] null = still looking;
/// empty = none set up ([AiEngine.api], which asks for a key).
AiEngine effectiveEngine(AiEngine? chosen, List<AiEngine>? available) {
  if (available == null) return chosen ?? AiEngine.api;
  if (chosen != null && available.contains(chosen)) return chosen;
  if (available.contains(AiEngine.api)) return AiEngine.api;
  return available.firstWhere(
    (e) => e.program != null,
    orElse: () => available.firstOrNull ?? AiEngine.api,
  );
}

/// Whether a command-line agent is signed in (null = unknown / not installed).
final cliLoginProvider = FutureProvider.family<bool?, AiEngine>((ref, engine) async {
  final exe = await ref.watch(cliPathProvider(engine).future);
  return exe == null ? null : cliLoggedIn(engine, exe);
});
