import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/ai/agent_tools.dart';
import 'package:flutterloom/core/ai/cli_agent.dart';
import 'package:flutterloom/core/ai/key_store.dart';
import 'package:flutterloom/core/ai/model_router.dart';
import 'package:flutterloom/core/ai/openrouter.dart';
import 'package:flutterloom/core/ai/openrouter_login.dart';
import 'package:flutterloom/core/ai/sandbox.dart';
import 'package:flutterloom/core/project/settings.dart';
import 'package:flutterloom/features/ai/ai_entries.dart';
import 'package:flutterloom/features/ai/ai_account.dart';
import 'package:path/path.dart' as p;

Stream<List<int>> _sse(List<Object> events) => Stream.value(
  utf8.encode([for (final e in events) 'data: ${e is String ? e : jsonEncode(e)}\n\n'].join()),
);

void main() {
  test('PKCE challenge is the S256 of the verifier', () {
    final (verifier, challenge) = pkcePair();
    expect(verifier.length, greaterThanOrEqualTo(43));
    expect(verifier, isNot(contains('=')));
    final expected = base64Url
        .encode(sha256.convert(ascii.encode(verifier)).bytes)
        .replaceAll('=', '');
    expect(challenge, expected);
  });

  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('flutteryx_ai_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  group('OpenRouter stream', () {
    test('joins text, tool call pieces and usage', () async {
      final events = await parseChatStream(
        _sse([
          ': OPENROUTER PROCESSING',
          {
            'choices': [
              {
                'delta': {'content': 'Olá'},
              },
            ],
          },
          {
            'choices': [
              {
                'delta': {
                  'tool_calls': [
                    {
                      'index': 0,
                      'id': 'c1',
                      'function': {'name': 'read_file', 'arguments': '{"pa'},
                    },
                  ],
                },
              },
            ],
          },
          {
            'choices': [
              {
                'delta': {
                  'tool_calls': [
                    {
                      'index': 0,
                      'function': {'arguments': 'th":"lib/main.dart"}'},
                    },
                  ],
                },
                'finish_reason': 'tool_calls',
              },
            ],
            'usage': {'prompt_tokens': 10, 'completion_tokens': 3, 'cost': 0.0012},
          },
          '[DONE]',
        ]),
      ).toList();
      expect((events.whereType<TextDelta>().single).text, 'Olá');
      final call = events.whereType<ToolCallsReady>().single.calls.single;
      expect(call.name, 'read_file');
      expect(jsonDecode(call.arguments), {'path': 'lib/main.dart'});
      expect(events.whereType<UsageReport>().single.usage.cost, 0.0012);
      expect(events.last, isA<ChatDone>());
    });

    test('an error event mid-stream becomes the right exception', () {
      expect(
        parseChatStream(
          _sse([
            {
              'error': {'code': 402, 'message': 'no credits'},
            },
          ]),
        ).toList(),
        throwsA(isA<AiNoCreditsException>()),
      );
      expect(errorFromResponse(401, '{}'), isA<AiAuthException>());
      expect(isTransient(errorFromResponse(503, '')), isTrue);
    });

    test('request carries effort, cache and usage', () {
      final j = const ChatRequest(
        model: 'anthropic/claude-sonnet-5.5',
        messages: [ChatMessage.user('x')],
        effort: 'high',
      ).toJson();
      expect(j['reasoning'], {'effort': 'high', 'exclude': true});
      expect(j['cache_control'], {'type': 'ephemeral'});
      expect(j['usage'], {'include': true});
    });
  });

  group('model choice', () {
    test('triage reply picks the tier and effort', () {
      expect(tierFromTriage('{"level":"simple"}'), ModelTier.cheap);
      expect(tierFromTriage('```json\n{"level":"complex"}\n```'), ModelTier.strong);
      expect(tierFromTriage('nonsense'), ModelTier.medium);
      expect(ModelTier.cheap.effort, 'low');
      expect(ModelTier.strong.up, ModelTier.strong);
    });

    test('free mode only with a known zero balance', () {
      expect(shouldUseFreeMode(const AiBalance(remaining: 0)), isTrue);
      expect(shouldUseFreeMode(const AiBalance(remaining: 2)), isFalse);
      expect(shouldUseFreeMode(const AiBalance(known: false)), isFalse);
    });
  });

  group('sandbox', () {
    test('keeps paths inside the project', () {
      final box = Sandbox(tmp.path);
      expect(box.resolve('lib/main.dart'), p.join(box.root, 'lib', 'main.dart'));
      expect(() => box.resolve('../x'), throwsA(isA<OutsideProjectException>()));
      expect(() => box.resolve(r'C:\Windows\win.ini'), throwsA(isA<OutsideProjectException>()));
      expect(() => box.resolve('.flutteryx/ai/chat.json'), throwsA(isA<OutsideProjectException>()));
    });

    test('trimOutput keeps the first error and the tail', () {
      final text = [for (var i = 0; i < 500; i++) i == 100 ? 'Error: boom' : 'line $i'].join('\n');
      final out = trimOutput(text, maxChars: 600);
      expect(out.length, lessThan(700));
      expect(out, contains('Error: boom'));
      expect(out, contains('line 499'));
    });

    test('lineDiff marks added and removed lines', () {
      final d = lineDiff('a\nb\nc', 'a\nB\nc');
      expect([for (final l in d) '${l.kind}${l.text}'], [' a', '-b', '+B', ' c']);
    });
  });

  group('agent tools', () {
    late String root;
    setUp(() {
      root = tmp.path;
      Directory(p.join(root, 'lib')).createSync();
      File(p.join(root, 'lib', 'a.dart')).writeAsStringSync('void a() {\n  print(1);\n}\n');
    });

    ToolCall call(String name, Map<String, Object?> args) =>
        ToolCall(id: 'x', name: name, arguments: jsonEncode(args));

    test('edit asks, writes and can be undone', () async {
      final asked = <AiEdit>[];
      final box = AgentToolbox(
        root: root,
        approveEdit: (e) async {
          asked.add(e);
          return true;
        },
      );
      final r = await box.run(
        call('edit_file', {'path': 'lib/a.dart', 'old_text': 'print(1)', 'new_text': 'print(2)'}),
      );
      expect(r.failed, isFalse);
      expect(asked.single.path, 'lib/a.dart');
      expect(File(p.join(root, 'lib', 'a.dart')).readAsStringSync(), contains('print(2)'));

      await box.run(call('create_file', {'path': 'lib/b.dart', 'content': 'void b() {}\n'}));
      expect(box.written, ['lib/a.dart', 'lib/b.dart']);
      AgentToolbox.restore(box.originals);
      expect(File(p.join(root, 'lib', 'a.dart')).readAsStringSync(), contains('print(1)'));
      expect(File(p.join(root, 'lib', 'b.dart')).existsSync(), isFalse);
    });

    test('a rejected edit does not touch the file', () async {
      final box = AgentToolbox(root: root, approveEdit: (_) async => false);
      final r = await box.run(
        call('edit_file', {'path': 'lib/a.dart', 'old_text': 'print(1)', 'new_text': 'x'}),
      );
      expect(r.failed, isTrue);
      expect(File(p.join(root, 'lib', 'a.dart')).readAsStringSync(), contains('print(1)'));
    });

    test('reads, searches and refuses paths outside', () async {
      final box = AgentToolbox(root: root, approveEdit: (_) async => true);
      expect(
        (await box.run(call('read_file', {'path': 'lib/a.dart', 'start_line': 2}))).output,
        contains('print(1)'),
      );
      expect((await box.run(call('search', {'query': 'PRINT'}))).output, contains('lib/a.dart:2'));
      expect((await box.run(call('list_files', {}))).output, contains('lib/'));
      final out = await box.run(call('read_file', {'path': '../secret.txt'}));
      expect(out.failed, isTrue);
      expect((await box.run(call('run_command', {'command': 'analyze'}))).failed, isTrue);
    });
  });

  group('command-line agents', () {
    test('Claude Code stream-json', () {
      final a = parseCliLine(
        AiEngine.claudeCode,
        jsonEncode({
          'type': 'assistant',
          'message': {
            'content': [
              {'type': 'text', 'text': 'Vou ler.'},
              {
                'type': 'tool_use',
                'name': 'Read',
                'input': {'file_path': 'lib/main.dart'},
              },
            ],
          },
        }),
      );
      expect((a[0] as CliText).text, 'Vou ler.');
      expect((a[1] as CliTool).kind, 'read');
      final r =
          parseCliLine(
                AiEngine.claudeCode,
                jsonEncode({
                  'type': 'result',
                  'subtype': 'success',
                  'total_cost_usd': 0.05,
                  'session_id': 's1',
                }),
              ).single
              as CliFinished;
      expect(r.cost, 0.05);
      expect(r.sessionId, 's1');
      expect(r.error, isNull);
      expect(parseCliLine(AiEngine.claudeCode, 'not json'), isEmpty);
    });

    test('Codex --json', () {
      expect(
        (parseCliLine(
                  AiEngine.codex,
                  jsonEncode({
                    'type': 'item.completed',
                    'item': {'type': 'agent_message', 'text': 'Feito.'},
                  }),
                ).single
                as CliText)
            .text,
        'Feito.',
      );
      expect(
        parseCliLine(
          AiEngine.codex,
          jsonEncode({
            'type': 'turn.failed',
            'error': {'message': 'boom'},
          }),
        ).single,
        isA<CliFinished>().having((f) => f.error, 'error', 'boom'),
      );
      final args = cliArguments(AiEngine.codex, root: r'C:\p', flutterFlow: false);
      expect(args, containsAll(['exec', '--json', 'workspace-write', '-']));
    });

    test('model and effort go to each CLI its own way', () {
      final claude = cliArguments(
        AiEngine.claudeCode,
        root: r'C:\p',
        flutterFlow: false,
        model: 'opus',
        effort: 'xhigh',
      );
      expect(claude.sublist(0, 4), ['--model', 'opus', '--effort', 'xhigh']);
      final codex = cliArguments(
        AiEngine.codex,
        root: r'C:\p',
        flutterFlow: false,
        model: 'gpt-5.5',
        effort: 'high',
      );
      expect(codex.sublist(0, 5), ['exec', '-m', 'gpt-5.5', '-c', 'model_reasoning_effort=high']);
      final gemini = cliArguments(AiEngine.gemini, root: '', flutterFlow: false, model: 'flash');
      expect(gemini.sublist(0, 2), ['-m', 'flash']);
      // Empty = the CLI's own default: nothing is passed.
      expect(
        cliArguments(AiEngine.claudeCode, root: '', flutterFlow: false, model: ' '),
        isNot(contains('--model')),
      );
      expect(AiEngine.gemini.efforts, isEmpty);
    });

    test('Gemini CLI stream-json', () {
      final t =
          parseCliLine(
                AiEngine.gemini,
                jsonEncode({
                  'type': 'message',
                  'role': 'assistant',
                  'content': 'Oi',
                  'delta': true,
                }),
              ).single
              as CliText;
      expect((t.text, t.delta), ('Oi', true));
      expect(
        parseCliLine(
          AiEngine.gemini,
          jsonEncode({
            'type': 'tool_use',
            'tool_name': 'replace',
            'parameters': {'file_path': 'lib/a.dart'},
          }),
        ).single,
        isA<CliTool>().having((x) => x.kind, 'kind', 'edit'),
      );
      expect(
        (parseCliLine(AiEngine.gemini, jsonEncode({'type': 'result', 'status': 'success'})).single
                as CliFinished)
            .error,
        isNull,
      );
      expect(
        parseCliLine(AiEngine.gemini, jsonEncode({'type': 'message', 'role': 'user'})),
        isEmpty,
      );
    });

    test('Gemini sign-in is read from its files or a key', () async {
      expect(
        await cliLoggedIn(AiEngine.gemini, 'gemini', environment: {'HOME': tmp.path}),
        isFalse,
      );
      File(p.join(tmp.path, '.gemini', 'oauth_creds.json')).createSync(recursive: true);
      expect(await cliLoggedIn(AiEngine.gemini, 'gemini', environment: {'HOME': tmp.path}), isTrue);
      expect(
        await cliLoggedIn(AiEngine.gemini, 'gemini', environment: {'GEMINI_API_KEY': 'x'}),
        isTrue,
      );
    });

    test('a chosen engine that is not installed falls back to OpenRouter', () {
      const both = [AiEngine.openRouter, AiEngine.claudeCode];
      expect(effectiveEngine(AiEngine.codex, [AiEngine.openRouter]), AiEngine.openRouter);
      // Automatic: an installed coding AI first, OpenRouter when there is none.
      expect(effectiveEngine(null, both), AiEngine.claudeCode);
      expect(effectiveEngine(null, [AiEngine.openRouter]), AiEngine.openRouter);
      // OpenRouter picked by hand stays.
      expect(effectiveEngine(AiEngine.openRouter, both), AiEngine.openRouter);
      expect(effectiveEngine(AiEngine.codex, both), AiEngine.claudeCode);
      expect(effectiveEngine(AiEngine.codex, null), AiEngine.codex);
    });

    test('finds the Claude Code bundled with the desktop app', () {
      final exe = File(
        p.join(tmp.path, 'Claude-Data', 'claude_x', 'claude-code', '2.1.0', 'abc', 'claude.exe'),
      )..createSync(recursive: true);
      expect(bundledClaudeCode(environment: {'LOCALAPPDATA': tmp.path}), exe.path);
      expect(bundledClaudeCode(environment: const {}), isNull);
    });

    test('snapshot finds changes and restores them', () {
      File(p.join(tmp.path, 'a.txt')).writeAsStringSync('1');
      File(p.join(tmp.path, 'gone.txt')).writeAsStringSync('g');
      Directory(p.join(tmp.path, 'build')).createSync();
      File(p.join(tmp.path, 'build', 'x.txt')).writeAsStringSync('ignored');
      final snap = ProjectSnapshot.take(tmp.path);
      File(p.join(tmp.path, 'a.txt')).writeAsStringSync('2');
      File(p.join(tmp.path, 'new.txt')).writeAsStringSync('n');
      File(p.join(tmp.path, 'gone.txt')).deleteSync();
      File(p.join(tmp.path, 'build', 'x.txt')).writeAsStringSync('changed');
      final changes = snap.changes();
      expect(changes.keys.map(p.basename).toSet(), {'a.txt', 'new.txt', 'gone.txt'});
      restoreFiles(changes);
      expect(File(p.join(tmp.path, 'a.txt')).readAsStringSync(), '1');
      expect(File(p.join(tmp.path, 'gone.txt')).readAsStringSync(), 'g');
      expect(File(p.join(tmp.path, 'new.txt')).existsSync(), isFalse);
    });
  });

  test('the key is stored encrypted and read back', () {
    final store = AiKeyStore(tmp.path);
    store.write('sk-or-v1-test');
    expect(store.read(), 'sk-or-v1-test');
    if (Platform.isWindows) {
      expect(
        utf8.decode(store.file.readAsBytesSync(), allowMalformed: true),
        isNot(contains('sk-or')),
      );
    }
    store.delete();
    expect(store.read(), isNull);
  });

  test('browser login returns the exchanged key', () async {
    final key = await openRouterLogin(
      openBrowser: (url) async {
        final u = Uri.parse(url);
        expect(u.host, 'openrouter.ai');
        expect(u.queryParameters['code_challenge_method'], 'S256');
        final back = Uri.parse(u.queryParameters['callback_url']!).replace(
          host: '127.0.0.1',
          queryParameters: {'code': 'abc', 'state': u.queryParameters['state']},
        );
        unawaited(HttpClient().getUrl(back).then((r) => r.close()));
      },
      exchange: (code, verifier) async => 'key-for-$code',
    );
    expect(key, 'key-for-abc');
  });

  test('settings and entries keep the AI fields', () {
    final s = Settings.fromJson(
      const Settings(aiEngine: 'claude', aiAskBeforeEdit: false).toJson(),
    );
    expect(s.aiEngine, 'claude');
    expect(s.aiAskBeforeEdit, isFalse);
    expect(const Settings().aiEngine, '');
    final cli = Settings.fromJson(
      const Settings(aiCliModels: {'claude': 'opus'}, aiCliEfforts: {'codex': 'high'}).toJson(),
    );
    expect(cli.aiCliModels, {'claude': 'opus'});
    expect(cli.aiCliEfforts, {'codex': 'high'});
    expect(Settings.fromJson({'aiEngine': 'openrouter'}).aiEngine, '');
    expect(AiEngine.byId('nope'), AiEngine.openRouter);
    expect(AiEngine.tryId(''), isNull);

    final done = AiEntry.fromJson(
      const AiDoneEntry(taskId: 't', cost: 0.1, files: ['lib/a.dart']).toJson(),
    ) as AiDoneEntry;
    expect(done.files, ['lib/a.dart']);
    expect(done.canUndo, isFalse);
    final edit = AiEntry.fromJson(const AiEditEntry('1', 'lib/a.dart', 'a', 'b').toJson());
    expect((edit as AiEditEntry).status, AiDecision.rejected);
  });
}
