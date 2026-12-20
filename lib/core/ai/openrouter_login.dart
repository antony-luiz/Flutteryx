import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

import '../../app/i18n.dart';
import 'openrouter.dart';

String _b64url(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

/// PKCE pair: (verifier, S256 challenge).
(String, String) pkcePair([Random? random]) {
  final r = random ?? Random.secure();
  final verifier = _b64url(List.generate(48, (_) => r.nextInt(256)));
  return (verifier, _b64url(sha256.convert(ascii.encode(verifier)).bytes));
}

/// The user cancelled or refused access in the browser.
class OpenRouterLoginCancelled implements Exception {
  const OpenRouterLoginCancelled();
}

/// Signs in to OpenRouter in the browser; the user never sees or copies the
/// key (Eterna Code's flow):
/// 1. a server on `127.0.0.1:<free port>` (OpenRouter accepts any port);
/// 2. `openrouter.ai/auth` with the PKCE challenge;
/// 3. the returned `code` is exchanged for the key at `/auth/keys`.
///
/// [cancel] completing stops the wait. [exchange] replaces the HTTP call in
/// tests.
Future<String> openRouterLogin({
  required Future<void> Function(String url) openBrowser,
  Future<void>? cancel,
  Duration timeout = const Duration(minutes: 10),
  Future<String> Function(String code, String verifier)? exchange,
}) async {
  final (verifier, challenge) = pkcePair();
  final rnd = Random.secure();
  final state = base64Url.encode(List.generate(16, (_) => rnd.nextInt(256))).replaceAll('=', '');
  final loopback = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final callback = 'http://localhost:${loopback.port}/callback';
  final result = Completer<String?>();
  final sub = loopback.listen((req) async {
    if (req.uri.path != '/callback') {
      req.response.statusCode = 404;
      await req.response.close();
      return;
    }
    final q = req.uri.queryParameters;
    // No "code" = the user refused. A wrong "state" did not come from us.
    final code = q['state'] == state ? q['code'] : null;
    final ok = code != null && code.isNotEmpty;
    req.response
      ..statusCode = 200
      ..headers.contentType = ContentType.html
      ..write(
        '<!doctype html><meta charset="utf-8"><title>Flutteryx</title>'
        '<body style="font-family:Segoe UI,sans-serif;background:#0c0d0f;color:#e7e8ea;'
        'display:flex;align-items:center;justify-content:center;height:100vh">'
        '<div style="text-align:center"><h2>${ok ? tr('OpenRouter conectado') : tr('Não deu certo')}</h2>'
        '<p>${ok ? tr('Pode fechar esta aba e voltar ao Flutteryx.') : tr('A autorização foi cancelada.')}</p></div>',
      );
    await req.response.close();
    if (!result.isCompleted) result.complete(ok ? code : null);
  });
  unawaited(cancel?.then((_) => result.isCompleted ? null : result.complete(null)));
  try {
    final url = Uri.https('openrouter.ai', '/auth', {
      'callback_url': callback,
      'code_challenge': challenge,
      'code_challenge_method': 'S256',
      'state': state,
      'key_label': 'Flutteryx',
    });
    await openBrowser(url.toString());
    final code = await result.future.timeout(timeout, onTimeout: () => null);
    if (code == null) throw const OpenRouterLoginCancelled();
    return await (exchange ?? _exchange)(code, verifier);
  } finally {
    await sub.cancel();
    await loopback.close(force: true);
  }
}

Future<String> _exchange(String code, String verifier) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final req = await client.postUrl(Uri.parse('$openRouterApi/auth/keys'));
    req.headers.contentType = ContentType.json;
    req.add(
      utf8.encode(
        jsonEncode({'code': code, 'code_verifier': verifier, 'code_challenge_method': 'S256'}),
      ),
    );
    final res = await req.close();
    final body = await utf8.decodeStream(res);
    if (res.statusCode != 200) throw errorFromResponse(res.statusCode, body);
    final key = (jsonDecode(body) as Map)['key'];
    if (key is! String || key.isEmpty) throw const AiHttpException(500, 'no key in response');
    return key;
  } on SocketException catch (e) {
    throw AiNetworkException(e.message);
  } finally {
    client.close(force: true);
  }
}
