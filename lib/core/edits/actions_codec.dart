import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';

import '../codec/dart_writer.dart';
import '../model/loom_expr.dart';
import '../model/loom_node.dart';
import '../parser/dart_parser.dart';
import '../schema/widget_schema.dart';
import 'action_flow.dart';
import 'auth_actions.dart';
export 'auth_actions.dart';
import 'supabase_actions.dart';
export 'supabase_actions.dart';
import 'source_edit.dart';
import 'widget_ops.dart';
import 'wrappers.dart' show isHiddenWrapper;

import '../../app/i18n.dart';
import 'form_codec.dart';
import 'app_widgets.dart';
import 'extra_actions.dart';
import 'local_db_actions.dart';

enum StepKind {
  navigate,
  back,
  appState,
  pageState,
  rebuild,
  bottomSheet,
  snackbar,
  dialog,
  unfocus,
  customAction,
  supabase,
  apiCall,
  auth,
  themeMode,
  language,
  permission,
  validateForm,
  cancelTimer,
  wait,
  openUrl,
  print,
  custom,

  // More blocks (extra_actions.dart).
  clipboard,
  haptic,
  drawer,
  hideSnackbar,
  confirmDialog,
  datePicker,
  focus,
  fieldText,
  resetForm,
  contact,
  closeApp,
  timer,
  stripe,
  push,
  scroll,
  goToIndex,
  share,
  signature,
  pickImage,
  uploadFile,
  downloadFile,
  localDb,
  biometrics,
  location,
  sound,
  animate,
}

/// How a state variable is updated (FlutterFlow "Select Update Type").
enum UpdateMode {
  set,
  increment,
  decrement,
  toggle,

  /// List: one item added at the end (FlutterFlow's "Add to List").
  addToList,

  /// List: one item removed (FlutterFlow's "Remove from List").
  removeFromList,

  /// List: the item at a position removed ("Remove at Index").
  removeAtIndex,
}

/// The list modes of [UpdateMode].
const listUpdateModes = {UpdateMode.addToList, UpdateMode.removeFromList, UpdateMode.removeAtIndex};

String _capFirst(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
String _lowerFirst(String s) => s.isEmpty ? s : s[0].toLowerCase() + s.substring(1);

/// One step of an action.
/// `a: 1, b: f(x, y)` → [('a', '1'), ('b', 'f(x, y)')]; positional
/// arguments get a null name. Commas inside brackets/strings don't split.
/// showModalBottomSheet arguments of a new bottom sheet (FlutterFlow's,
/// plus the app animation from Configurações do app › Animações).
const defaultSheetOptions = {
  'isScrollControlled': 'true',
  'backgroundColor': 'Colors.transparent',
  'enableDrag': 'false',
  // Material 3 caps bottom sheets at 640 px wide; this lets them fill the screen.
  'constraints': fullWidthSheet,
  'sheetAnimationStyle': 'loomSheetAnimation',
};

/// `constraints:` of a bottom sheet that fills the screen's width.
const fullWidthSheet = 'const BoxConstraints()';

List<(String?, String)> splitArgs(String code) {
  final out = <(String?, String)>[];
  var depth = 0;
  String? quote;
  var start = 0;
  void add(int end) {
    final part = code.substring(start, end).trim();
    if (part.isEmpty) return;
    final m = RegExp(r'^([A-Za-z_]\w*)\s*:(?!:)\s*(.*)$', dotAll: true).firstMatch(part);
    out.add(m == null ? (null, part) : (m.group(1), m.group(2)!.trim()));
  }

  for (var i = 0; i < code.length; i++) {
    final ch = code[i];
    if (quote != null) {
      if (ch == '\\') {
        i++;
      } else if (ch == quote) {
        quote = null;
      }
    } else if (ch == "'" || ch == '"') {
      quote = ch;
    } else if ('([{'.contains(ch)) {
      depth++;
    } else if (')]}'.contains(ch)) {
      depth--;
    } else if (ch == ',' && depth == 0) {
      add(i);
      start = i + 1;
    }
  }
  add(code.length);
  return out;
}

/// A value that compiles for a required parameter of [type].
String placeholderFor(String? type) {
  final t = (type ?? '').trim();
  if (t.endsWith('?')) return 'null';
  return switch (t) {
    'String' => "''",
    'int' => '0',
    'double' || 'num' => '0.0',
    'bool' => 'false',
    _ when t.startsWith('List') => 'const []',
    _ when t.startsWith('Map') => 'const {}',
    _ => '',
  };
}

class ActionStep {
  const ActionStep(
    this.kind, {
    this.page,
    this.replace = false,
    this.text = '',
    this.title = '',
    this.code = '',
    this.field = '',
    this.value = '',
    this.mode = UpdateMode.set,
    this.rebuild = true,
    this.named = false,
    this.extra = '',
    this.options = const {},
    this.stateClass = 'FFAppState',
    this.filters = const [],
    this.updates = const [],
    this.rebuildCall = '',
  });

  /// appState / pageState: the fields set by this block (FlutterFlow
  /// "Set Fields"). Empty = the single [field]/[mode]/[value].
  final List<StateUpdate> updates;

  /// How the screen is rebuilt after a state update: `update`
  /// (`FFAppState().update`, all pages), `safe` (`safeSetState`, current
  /// page), `set` (`setState`), `updatePage` (`_model.updatePage`), or ''
  /// for the default of the kind.
  final String rebuildCall;

  /// Every field this state block sets.
  List<StateUpdate> get allUpdates =>
      updates.isNotEmpty ? updates : [if (field.isNotEmpty) StateUpdate(field, mode, value)];

  /// supabase: row filters (`eq('id', widget!.id)`).
  final List<QueryFilter> filters;

  /// appState: `FFAppState` (FlutterFlow) or `AppState` (Flutteryx).
  final String stateClass;

  final StepKind kind;

  /// navigate: target page class. bottomSheet: component class.
  final String? page;

  /// navigate: no way back (`pushReplacement` / `goNamed`).
  final bool replace;

  /// snackbar text / dialog message / url / print text.
  final String text;

  /// dialog title.
  final String title;

  /// custom: Dart statements. bottomSheet: component constructor arguments.
  final String code;

  /// appState / pageState: variable name.
  final String field;

  /// appState / pageState: Dart expression of the value.
  final String value;

  final UpdateMode mode;

  /// appState / pageState: rebuild after the update. bottomSheet: rebuild
  /// when it closes.
  final bool rebuild;

  /// navigate: GoRouter style (`context.pushNamed(X.routeName)`), as
  /// FlutterFlow generates.
  final bool named;

  /// navigate (named): the other arguments, kept as written (`extra: …`).
  final String extra;

  /// bottomSheet: named arguments of showModalBottomSheet besides context
  /// and builder (`backgroundColor` → `Color(0x83333333)`).
  final Map<String, String> options;

  ActionStep copyWith({
    StepKind? kind,
    String? page,
    bool? replace,
    String? text,
    String? title,
    String? code,
    String? field,
    String? value,
    UpdateMode? mode,
    bool? rebuild,
    bool? named,
    String? extra,
    Map<String, String>? options,
    String? stateClass,
    List<QueryFilter>? filters,
    List<StateUpdate>? updates,
    String? rebuildCall,
  }) => ActionStep(
    kind ?? this.kind,
    page: page ?? this.page,
    replace: replace ?? this.replace,
    text: text ?? this.text,
    title: title ?? this.title,
    code: code ?? this.code,
    field: field ?? this.field,
    value: value ?? this.value,
    mode: mode ?? this.mode,
    rebuild: rebuild ?? this.rebuild,
    named: named ?? this.named,
    extra: extra ?? this.extra,
    options: options ?? this.options,
    stateClass: stateClass ?? this.stateClass,
    filters: filters ?? this.filters,
    updates: updates ?? this.updates,
    rebuildCall: rebuildCall ?? this.rebuildCall,
  );

  /// The rebuild statement of a state block (see [rebuildCall]).
  String get rebuildDart {
    final call = rebuildCall.isNotEmpty
        ? rebuildCall
        : (kind == StepKind.appState ? 'update' : 'safe');
    return switch (call) {
      'update' => '$stateClass().update(() {});',
      'set' => 'setState(() {});',
      'updatePage' => '_model.updatePage(() {});',
      _ => 'safeSetState(() {});',
    };
  }

  /// `FFAppState().x` / `_model.x`.
  String get stateTarget => kind == StepKind.appState ? '$stateClass().$field' : '_model.$field';

  /// Dart statements for this step.
  String toDart({bool constPage = true}) {
    switch (kind) {
      case StepKind.navigate:
        if (named) {
          // `field == 'auth'`: FlutterFlow's navigation after login/logout.
          final auth = field == 'auth';
          final method = '${replace ? 'goNamed' : 'pushNamed'}${auth ? 'Auth' : ''}';
          final more = [
            if (auth) 'context.mounted',
            if (extra.trim().isNotEmpty) extra.trim(),
          ].map((x) => ', $x').join();
          return 'context.$method(${page ?? 'Placeholder'}.routeName$more);';
        }
        final method = replace ? 'pushReplacement' : 'push';
        // Page parameters (code) may not be constant: const only without them.
        final args = code.trim();
        final ctor = '${constPage && args.isEmpty ? 'const ' : ''}${page ?? 'Placeholder'}($args)';
        return 'Navigator.$method(context, MaterialPageRoute(builder: (_) => $ctor));';
      case StepKind.back:
        return named ? 'context.safePop();' : 'Navigator.pop(context);';
      case StepKind.rebuild:
        if (rebuildCall == 'updatePage') return '_model.updatePage(() {});';
        return named ? 'safeSetState(() {});' : 'setState(() {});';
      case StepKind.cancelTimer:
        return field.isEmpty ? '' : '$field?.cancel();';
      case StepKind.wait:
        // FlutterFlow's layout of "Wait (Delay)".
        final unit = title.isEmpty ? 'milliseconds' : title;
        final amount = value.trim().isEmpty ? '0' : value.trim();
        final dur = '${extra == 'const' ? 'const ' : ''}Duration(\n    $unit: $amount,\n  )';
        return 'await Future.delayed(\n  $dur,\n);';
      case StepKind.unfocus:
        return 'FocusScope.of(context).unfocus();\nFocusManager.instance.primaryFocus?.unfocus();';
      case StepKind.supabase:
        return supabaseDart(this);
      case StepKind.auth:
        return authDart(this);
      case StepKind.themeMode:
        // FlutterFlow's "Set Dark Mode Settings" / Flutteryx's AppThemeMode.
        final mode = 'ThemeMode.${title.isEmpty ? 'dark' : title}';
        return named ? 'setDarkModeSetting(context, $mode);' : 'AppThemeMode.set($mode);';
      case StepKind.validateForm:
        // FlutterFlow's "Validate Form": stops here when a field is refused.
        return field.isEmpty ? '' : validateFormCode(field);
      case StepKind.permission:
        // FlutterFlow's "Request Permission".
        return field.isEmpty ? '' : 'await requestPermission($field);';
      case StepKind.language:
        // FlutterFlow's "Set App Language" / Flutteryx's AppLanguage.
        final code = "'${title.isEmpty ? 'en' : title}'";
        return named ? 'setAppLanguage(context, $code);' : 'AppLanguage.set($code);';
      case StepKind.customAction:
        if (field.isEmpty) return '';
        final call = 'await actions.$field(${code.trim()});';
        return value.trim().isEmpty ? call : '${value.trim()} = $call';
      case StepKind.apiCall:
        // FlutterFlow's "Backend Call › API Call": `await XCall.call(...)`.
        if (field.isEmpty) return '';
        final call = 'await $field.call(${code.trim()});';
        return value.trim().isEmpty ? call : '${value.trim()} = $call';
      case StepKind.appState:
      case StepKind.pageState:
        final lines = <String>[];
        for (final u in allUpdates) {
          if (u.field.isEmpty) continue;
          final owner = kind == StepKind.appState ? '$stateClass()' : '_model';
          final t = '$owner.${u.field}';
          final v = u.value.trim().isEmpty
              ? (u.mode == UpdateMode.set ? 'null' : '1')
              : u.value.trim();
          // Lists: FlutterFlow's helpers (`_model.addToDiag(x)`), else List's own.
          final f = _capFirst(u.field);
          lines.add(switch (u.mode) {
            UpdateMode.set => '$t = $v;',
            UpdateMode.increment => '$t = $t + $v;',
            UpdateMode.decrement => '$t = $t - $v;',
            UpdateMode.toggle => '$t = !$t;',
            UpdateMode.addToList => u.helper ? '$owner.addTo$f($v);' : '$t.add($v);',
            UpdateMode.removeFromList => u.helper ? '$owner.removeFrom$f($v);' : '$t.remove($v);',
            UpdateMode.removeAtIndex =>
              u.helper ? '$owner.removeAtIndexFrom$f($v);' : '$t.removeAt($v);',
          });
        }
        if (lines.isEmpty) return '';
        if (rebuild) lines.add(rebuildDart);
        return lines.join('\n');
      case StepKind.bottomSheet:
        // Read sheets keep their own arguments; new ones get FlutterFlow's.
        // Flutteryx apps (Material 3) always get the full-width sheet.
        final opts = {
          ...(options.isNotEmpty ? options : defaultSheetOptions),
          if (!named && !options.containsKey('constraints')) 'constraints': fullWidthSheet,
        };
        final b = StringBuffer('await showModalBottomSheet(');
        for (final e in opts.entries) {
          b.write('${e.key}: ${e.value}, ');
        }
        final sheet =
            'Padding(padding: MediaQuery.viewInsetsOf(context), '
            'child: ${page ?? 'Placeholder'}(${code.trim()}),)';
        // `extra`: arguments of FlutterFlow's GestureDetector wrapper.
        var content = extra.trim().isEmpty
            ? sheet
            : 'GestureDetector(${extra.trim()}, child: $sheet)';
        if (opts['sheetAnimationStyle'] == 'loomSheetAnimation') {
          content = 'LoomSheetIn(child: $content)';
        }
        b.write('context: context, builder: (context) { return $content; },)');
        if (rebuild) b.write('.then((value) => ${named ? 'safeSetState' : 'setState'}(() {}))');
        b.write(';');
        return b.toString();
      case StepKind.snackbar:
        return 'ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text(${DartWriter.string(text)})));';
      case StepKind.dialog:
        return 'showDialog<void>(context: context, builder: (context) => AlertDialog('
            'title: const Text(${DartWriter.string(title)}), '
            'content: const Text(${DartWriter.string(text)}), '
            "actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))]));";
      case StepKind.openUrl:
        // [code]: an address built from values (App State, a field…).
        final url = code.trim().isNotEmpty ? code.trim() : DartWriter.string(text);
        return 'launchUrl(Uri.parse($url));';
      case StepKind.print:
        return 'debugPrint(${DartWriter.string(text)});';
      case StepKind.clipboard:
      case StepKind.haptic:
      case StepKind.drawer:
      case StepKind.hideSnackbar:
      case StepKind.confirmDialog:
      case StepKind.datePicker:
      case StepKind.focus:
      case StepKind.fieldText:
      case StepKind.resetForm:
      case StepKind.contact:
      case StepKind.closeApp:
      case StepKind.timer:
      case StepKind.stripe:
      case StepKind.push:
      case StepKind.scroll:
      case StepKind.goToIndex:
      case StepKind.share:
      case StepKind.signature:
      case StepKind.pickImage:
      case StepKind.uploadFile:
      case StepKind.downloadFile:
      case StepKind.biometrics:
      case StepKind.location:
      case StepKind.sound:
      case StepKind.animate:
        return extraDart(this);
      case StepKind.localDb:
        return localDbDart(this);
      case StepKind.custom:
        final c = code.trim();
        if (c.isEmpty) return '';
        return c.endsWith(';') || c.endsWith('}') ? c : '$c;';
    }
  }

  String get label => switch (kind) {
    StepKind.navigate =>
      replace ? trf('Substituir por {0}', [page]) : trf('Navegar para {0}', [page]),
    StepKind.back => tr('Voltar'),
    StepKind.rebuild => tr('Atualizar tela'),
    StepKind.unfocus => tr('Fechar teclado'),
    StepKind.customAction => trf('Ação personalizada: {0}', [field]),
    StepKind.apiCall => trf('Chamada de API: {0}', [apiCallLabel(field)]),
    StepKind.cancelTimer => tr('Parar ação periódica'),
    StepKind.wait => 'Esperar ${waitLabel(this)}',
    StepKind.supabase => 'Supabase: ${SupaOp.of(title).label} ${field.isEmpty ? page : field}',
    StepKind.auth => AuthOp.of(title).label,
    StepKind.themeMode => themeModeLabel(title),
    StepKind.language => trf('Trocar idioma: {0}', [title]),
    StepKind.permission => trf('Pedir permissão: {0}', [field]),
    StepKind.validateForm => trf('Validar formulário: {0}', [field]),
    StepKind.appState => 'Estado do app: $field',
    StepKind.pageState => trf('Estado da página: {0}', [field]),
    StepKind.bottomSheet => 'Bottom Sheet: $page',
    StepKind.snackbar => 'SnackBar: $text',
    StepKind.dialog => trf('Diálogo: {0}', [title]),
    StepKind.openUrl => trf('Abrir URL: {0}', [code.trim().isNotEmpty ? code.trim() : text]),
    StepKind.print => 'Console: $text',
    StepKind.custom => tr('Código personalizado'),
    StepKind.clipboard => tr('Copiar para a área de transferência'),
    StepKind.haptic =>
      extra == motorHaptic
          ? trf('Vibrar pelo motor: {0}', [tr(hapticKinds[title] ?? 'Leve')])
          : trf('Vibração: {0}', [tr(hapticKinds[title] ?? 'Leve')]),
    StepKind.drawer => tr(drawerOps[title] ?? 'Abrir o menu lateral'),
    StepKind.hideSnackbar => tr('Esconder SnackBar'),
    StepKind.confirmDialog => trf('Diálogo de confirmação: {0}', [title]),
    StepKind.datePicker => title == 'time' ? tr('Escolher hora') : tr('Escolher data'),
    StepKind.focus => trf('Focar campo: {0}', [field]),
    StepKind.fieldText =>
      title == 'clear' ? trf('Limpar campo: {0}', [field]) : trf('Definir texto: {0}', [field]),
    StepKind.resetForm => trf('Limpar formulário: {0}', [field]),
    StepKind.contact => '${tr(contactSchemes[title] ?? 'Enviar e-mail')}: $text',
    StepKind.closeApp => tr('Fechar o app'),
    StepKind.timer => trf('Cronômetro: {0}', [tr(timerOps[title] ?? 'Iniciar')]),
    StepKind.push => tr(pushOps[title] ?? 'Pedir permissão de notificação'),
    StepKind.scroll => title == 'bottom' ? tr('Rolar até o fim') : tr('Rolar até o topo'),
    StepKind.goToIndex => tr(indexOps[title] ?? 'Ir para a posição'),
    StepKind.share => tr('Compartilhar'),
    StepKind.signature => tr('Limpar assinatura'),
    StepKind.pickImage => title == 'camera' ? tr('Tirar foto') : tr('Escolher imagem da galeria'),
    StepKind.uploadFile => trf('Enviar arquivo para {0}', [text]),
    StepKind.downloadFile => tr('Baixar arquivo'),
    StepKind.biometrics => tr('Confirmar com biometria'),
    StepKind.location => tr('Pegar a localização'),
    StepKind.sound => soundLabel(this),
    StepKind.animate => animateLabel(this),
    StepKind.localDb => localDbLabel(this),
    StepKind.stripe =>
      title == 'portal' ? tr('Stripe: portal do cliente') : trf('Stripe: pagar {0}', [field]),
  };
}

/// "Modo escuro" / "Modo claro" / "Modo do sistema".
String themeModeLabel(String mode) => switch (mode) {
  'light' => tr('Modo claro'),
  'system' => tr('Modo do sistema'),
  _ => tr('Modo escuro'),
};

/// The gestures an action can be bound to.
enum ActionTrigger { tap, doubleTap, longPress, shortcut }

extension ActionTriggerX on ActionTrigger {
  String get label => switch (this) {
    ActionTrigger.tap => tr('Ao clicar'),
    ActionTrigger.doubleTap => tr('Duplo clique'),
    ActionTrigger.longPress => tr('Clique longo'),
    ActionTrigger.shortcut => tr('Atalho de teclado'),
  };
}

/// Parses the statements of a callback into steps. Anything not recognised
/// becomes a [StepKind.custom] step with the original code.
List<ActionStep> parseSteps(ExprFunction fn) {
  final body = fn.isBlock ? fn.bodySource : '${fn.bodySource};';
  final wrapped = 'void __f() {\n$body\n}';
  final result = parseString(content: wrapped, throwIfDiagnostics: false);
  if (result.errors.any((e) => e.severity.name.toLowerCase() == 'error')) {
    return [ActionStep(StepKind.custom, code: fn.bodySource.trim())];
  }
  final f = result.unit.declarations.single as FunctionDeclaration;
  final block = (f.functionExpression.body as BlockFunctionBody).block;
  return [
    for (final s in block.statements)
      _recognise(s) ?? ActionStep(StepKind.custom, code: wrapped.substring(s.offset, s.end)),
  ];
}

String? _stringArg(Expression? e) {
  if (e is SimpleStringLiteral) return e.value;
  if (e is AdjacentStrings && e.strings.every((s) => s is SimpleStringLiteral)) {
    return e.strings.map((s) => (s as SimpleStringLiteral).value).join();
  }
  return null;
}

/// `Text('x')` / `const Text('x')` → `x`.
String? _textWidget(Expression? e) {
  ArgumentList? args;
  String? name;
  if (e is InstanceCreationExpression) {
    name = creationName(e);
    args = e.argumentList;
  } else if (e is MethodInvocation && e.target == null) {
    name = e.methodName.name;
    args = e.argumentList;
  }
  if (name != 'Text' || args == null || args.arguments.isEmpty) return null;
  return _stringArg(args.arguments.first.argumentExpression);
}

/// `XCall.call(...)`: an API call class (FlutterFlow's naming).
bool _isApiCall(Expression? target, String method) =>
    method == 'call' &&
    target is SimpleIdentifier &&
    target.name.endsWith('Call') &&
    target.name.length > 4 &&
    target.name[0] == target.name[0].toUpperCase();

/// `ApiBUSCAnomeCall` → `apiBUSCAnome`.
String apiCallLabel(String cls) {
  if (cls.isEmpty) return '';
  final base = cls.endsWith('Call') ? cls.substring(0, cls.length - 4) : cls;
  return base[0].toLowerCase() + base.substring(1);
}

const waitUnits = {'milliseconds': 'ms', 'seconds': 's', 'minutes': 'min'};

/// "5000 ms", "2 s".
String waitLabel(ActionStep s) =>
    '${s.value.trim().isEmpty ? '0' : s.value.trim()} ${waitUnits[s.title.isEmpty ? 'milliseconds' : s.title]}';

/// `Duration(milliseconds: 5000)` (optionally const) with a single unit.
ActionStep? _recogniseWait(Expression d) {
  final args = _argsOf(d);
  if (_typeOf(d) != 'Duration' || args == null || args.arguments.length != 1) return null;
  final a = args.arguments.single;
  if (a is! NamedArgument || !waitUnits.containsKey(a.name.lexeme)) return null;
  final isConst = d is InstanceCreationExpression && d.keyword?.lexeme == 'const';
  return ActionStep(
    StepKind.wait,
    title: a.name.lexeme,
    value: a.argumentExpression.toSource(),
    extra: isConst ? 'const' : '',
  );
}

Expression? _named(ArgumentList args, String name) {
  for (final a in args.arguments) {
    if (a is NamedArgument && a.name.lexeme == name) return a.argumentExpression;
  }
  return null;
}

ArgumentList? _argsOf(Expression? e) => switch (e) {
  InstanceCreationExpression() => e.argumentList,
  MethodInvocation() => e.argumentList,
  _ => null,
};

String? _typeOf(Expression? e) => switch (e) {
  InstanceCreationExpression() => creationName(e).split('.').first,
  MethodInvocation() when e.target == null => e.methodName.name,
  _ => null,
};

/// Recognised no-code step for one statement, or null.
ActionStep? recogniseStatement(Statement s) => _recognise(s);

ActionStep? _recognise(Statement s) {
  // if (_model.formKey.currentState == null || !…validate()) { return; }
  if (s is IfStatement && s.elseStatement == null && s.caseClause == null) {
    final t = s.thenStatement;
    final only = t is Block ? (t.statements.length == 1 ? t.statements.single : null) : t;
    final key = validatedFormKey(s.expression.toSource());
    if (key != null && only is ReturnStatement && only.expression == null) {
      return ActionStep(StepKind.validateForm, field: key);
    }
    return null;
  }
  if (s is! ExpressionStatement) return null;
  // Clipboard, haptic, drawer, confirm dialog, pickers, fields, timer…
  final extra = recogniseExtra(s.toSource());
  if (extra != null) return extra;
  // Single-statement auth actions (reset password, update email…).
  final auth = recogniseAuth([s], 0);
  if (auth != null && auth.$2 == 1) return auth.$1;
  var e = s.expression;
  if (e is AwaitExpression) e = e.expression;
  if (e is AssignmentExpression) {
    final r = e.rightHandSide;
    if (e.operator.lexeme == '=' && r is AwaitExpression) {
      final q = recogniseSupabase(r.expression);
      if (q != null) return q.copyWith(value: e.leftHandSide.toSource());
    }
    return _recogniseCustomActionResult(e) ?? _recogniseAssignment(e);
  }
  if (s.expression is AwaitExpression) {
    final q = recogniseSupabase(e);
    if (q != null) return q;
  }
  if (e is! MethodInvocation) return null;
  final target = e.target;
  final method = e.methodName.name;
  final args = e.argumentList.arguments;
  final listUpdate = recogniseListUpdate(e);
  if (listUpdate != null) return listUpdate;

  if (target == null && _isEmptyCallback(e, 'safeSetState')) {
    return const ActionStep(StepKind.rebuild, named: true);
  }
  if (target == null && _isEmptyCallback(e, 'setState')) {
    return const ActionStep(StepKind.rebuild);
  }
  if (target?.toSource() == '_model' && _isEmptyCallback(e, 'updatePage')) {
    return const ActionStep(StepKind.rebuild, named: true, rebuildCall: 'updatePage');
  }
  // _model.instantTimer?.cancel();
  if (method == 'cancel' && args.isEmpty && target != null) {
    final t = target.toSource();
    if (t.toLowerCase().endsWith('timer')) return ActionStep(StepKind.cancelTimer, field: t);
  }
  // await Future.delayed(Duration(milliseconds: 5000));
  if (s.expression is AwaitExpression &&
      method == 'delayed' &&
      target is SimpleIdentifier &&
      target.name == 'Future' &&
      args.length == 1) {
    final w = _recogniseWait(args.single.argumentExpression);
    if (w != null) return w;
  }
  // FocusScope.of(context).unfocus();
  if (method == 'unfocus' &&
      args.isEmpty &&
      target is MethodInvocation &&
      target.methodName.name == 'of' &&
      target.target is SimpleIdentifier &&
      (target.target as SimpleIdentifier).name == 'FocusScope') {
    return const ActionStep(StepKind.unfocus);
  }
  // FocusManager.instance.primaryFocus?.unfocus();
  if (method == 'unfocus' &&
      args.isEmpty &&
      e.toSource().startsWith('FocusManager.instance.primaryFocus')) {
    return const ActionStep(StepKind.unfocus);
  }
  // setDarkModeSetting(context, ThemeMode.dark); / AppThemeMode.set(ThemeMode.dark);
  if (args.isNotEmpty) {
    final last = args.last.toSource();
    final m = RegExp(r'^ThemeMode\.(light|dark|system)$').firstMatch(last);
    if (m != null &&
        ((target == null &&
                method == 'setDarkModeSetting' &&
                args.length == 2 &&
                args.first.toSource() == 'context') ||
            (target is SimpleIdentifier &&
                target.name == 'AppThemeMode' &&
                method == 'set' &&
                args.length == 1))) {
      return ActionStep(StepKind.themeMode, title: m[1]!, named: target == null);
    }
  }
  // await requestPermission(cameraPermission);
  if (target == null &&
      method == 'requestPermission' &&
      args.length == 1 &&
      args.single.argumentExpression is SimpleIdentifier) {
    return ActionStep(
      StepKind.permission,
      field: (args.single.argumentExpression as SimpleIdentifier).name,
    );
  }
  // setAppLanguage(context, 'en'); / AppLanguage.set('en');
  if (args.isNotEmpty && args.last.argumentExpression is SimpleStringLiteral) {
    final code = (args.last.argumentExpression as SimpleStringLiteral).value;
    if ((target == null &&
            method == 'setAppLanguage' &&
            args.length == 2 &&
            args.first.toSource() == 'context') ||
        (target is SimpleIdentifier &&
            target.name == 'AppLanguage' &&
            method == 'set' &&
            args.length == 1)) {
      return ActionStep(StepKind.language, title: code, named: target == null);
    }
  }
  // context.safePop();
  if (method == 'safePop' &&
      args.isEmpty &&
      target is SimpleIdentifier &&
      target.name == 'context') {
    return const ActionStep(StepKind.back, named: true);
  }
  // await ApiBUSCAnomeCall.call(search: x);
  if (s.expression is AwaitExpression && _isApiCall(target, method)) {
    return ActionStep(
      StepKind.apiCall,
      field: (target! as SimpleIdentifier).name,
      code: args.map((a) => a.toSource()).join(', '),
    );
  }
  // await actions.minhaAcao(a, b);
  if (s.expression is AwaitExpression && target is SimpleIdentifier && target.name == 'actions') {
    return ActionStep(
      StepKind.customAction,
      field: method,
      code: args.map((a) => a.toSource()).join(', '),
    );
  }

  // FlutterFlow: context.pushNamed(XWidget.routeName, extra: ...) / goNamed,
  // and goNamedAuth(X.routeName, context.mounted, …) after login/logout.
  final authNav = method == 'pushNamedAuth' || method == 'goNamedAuth';
  if (target is SimpleIdentifier &&
      target.name == 'context' &&
      (method == 'pushNamed' || method == 'goNamed' || authNav) &&
      args.isNotEmpty &&
      args.first is! NamedArgument &&
      (!authNav || (args.length >= 2 && args[1].toSource() == 'context.mounted'))) {
    final first = args.first.argumentExpression;
    if (first is PrefixedIdentifier && first.identifier.name == 'routeName') {
      return ActionStep(
        StepKind.navigate,
        page: first.prefix.name,
        replace: method.startsWith('goNamed'),
        named: true,
        field: authNav ? 'auth' : '',
        extra: args.skip(authNav ? 2 : 1).map((a) => a.toSource()).join(', '),
      );
    }
    return null;
  }

  // await showModalBottomSheet(..., builder: (context) { return Padding(
  //   padding: MediaQuery.viewInsetsOf(context), child: X(...)); })
  //   [.then((value) => safeSetState(() {}))]
  final sheet = _recogniseBottomSheet(e);
  if (sheet != null) return sheet;

  // Navigator.push(context, MaterialPageRoute(builder: (_) => const X()))
  final isNavigator =
      (target is SimpleIdentifier && target.name == 'Navigator') ||
      (target is MethodInvocation &&
          target.target is SimpleIdentifier &&
          (target.target as SimpleIdentifier).name == 'Navigator' &&
          target.methodName.name == 'of');
  if (isNavigator) {
    final positional = [
      for (final a in args)
        if (a is! NamedArgument) a.argumentExpression,
    ];
    if (method == 'pop' && positional.length <= 1) {
      return const ActionStep(StepKind.back);
    }
    if (method == 'push' || method == 'pushReplacement') {
      final route = positional.isEmpty ? null : positional.last;
      final routeArgs = _argsOf(route);
      if (_typeOf(route) == 'MaterialPageRoute' && routeArgs != null) {
        final builder = _named(routeArgs, 'builder');
        if (builder is FunctionExpression) {
          final b = builder.body;
          final ret = b is ExpressionFunctionBody ? b.expression : null;
          final page = _typeOf(ret);
          final pageArgs = _argsOf(ret);
          if (page != null && pageArgs != null) {
            return ActionStep(
              StepKind.navigate,
              page: page,
              replace: method == 'pushReplacement',
              code: pageArgs.arguments.map((a) => a.toSource()).join(', '),
            );
          }
        }
      }
    }
    return null;
  }

  // ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('x')))
  if (method == 'showSnackBar' && args.length == 1) {
    final bar = args.first.argumentExpression;
    final barArgs = _argsOf(bar);
    if (_typeOf(bar) == 'SnackBar' && barArgs != null && barArgs.arguments.length == 1) {
      final text = _textWidget(_named(barArgs, 'content'));
      if (text != null) return ActionStep(StepKind.snackbar, text: text);
    }
    return null;
  }

  // showDialog(context: context, builder: (context) => AlertDialog(...))
  if (target == null && method == 'showDialog') {
    final builder = _named(e.argumentList, 'builder');
    if (builder is FunctionExpression && builder.body is ExpressionFunctionBody) {
      final dlg = (builder.body as ExpressionFunctionBody).expression;
      final dArgs = _argsOf(dlg);
      if (_typeOf(dlg) == 'AlertDialog' && dArgs != null) {
        final title = _textWidget(_named(dArgs, 'title'));
        final content = _textWidget(_named(dArgs, 'content'));
        if (title != null && content != null) {
          return ActionStep(StepKind.dialog, title: title, text: content);
        }
      }
    }
    return null;
  }

  // launchUrl(Uri.parse('...'))
  if (target == null && method == 'launchUrl' && args.length == 1) {
    final u = args.first.argumentExpression;
    if (u is MethodInvocation &&
        u.methodName.name == 'parse' &&
        u.target is SimpleIdentifier &&
        (u.target as SimpleIdentifier).name == 'Uri') {
      final arg = u.argumentList.arguments.firstOrNull?.argumentExpression;
      final url = _stringArg(arg);
      if (url != null) return ActionStep(StepKind.openUrl, text: url);
      // An address built from values: `Uri.parse('https://wa.me/${x}')`.
      if (arg != null && u.argumentList.arguments.length == 1) {
        return ActionStep(StepKind.openUrl, code: arg.toSource());
      }
    }
    return null;
  }

  if (target == null && (method == 'debugPrint' || method == 'print') && args.length == 1) {
    final t = _stringArg(args.first.argumentExpression);
    if (t != null) return ActionStep(StepKind.print, text: t);
  }
  return null;
}

const _stateClasses = {'FFAppState', 'AppState'};

/// `FFAppState().x = …` / `_model.x = …` (set, `x + n`, `x - n`, `!x`).
ActionStep? _recogniseAssignment(AssignmentExpression a) {
  if (a.operator.lexeme != '=') return null;
  final lhs = a.leftHandSide;
  StepKind? kind;
  String? field;
  var cls = 'FFAppState';
  if (lhs is PropertyAccess) {
    final t = lhs.target;
    if (t is MethodInvocation &&
        t.target == null &&
        _stateClasses.contains(t.methodName.name) &&
        t.argumentList.arguments.isEmpty) {
      kind = StepKind.appState;
      field = lhs.propertyName.name;
      cls = t.methodName.name;
    }
  } else if (lhs is PrefixedIdentifier && lhs.prefix.name == '_model') {
    kind = StepKind.pageState;
    field = lhs.identifier.name;
  }
  if (kind == null || field == null) return null;
  final k = kind, f = field;
  final self = lhs.toSource();
  final r = a.rightHandSide;
  ActionStep step(UpdateMode mode, String value) =>
      ActionStep(k, field: f, mode: mode, value: value, rebuild: false, stateClass: cls);
  if (r is PrefixExpression && r.operator.lexeme == '!' && r.operand.toSource() == self) {
    return step(UpdateMode.toggle, '');
  }
  if (r is BinaryExpression &&
      (r.operator.lexeme == '+' || r.operator.lexeme == '-') &&
      r.leftOperand.toSource() == self) {
    return step(
      r.operator.lexeme == '+' ? UpdateMode.increment : UpdateMode.decrement,
      r.rightOperand.toSource(),
    );
  }
  return step(UpdateMode.set, r.toSource());
}

bool _isEmptyCallback(MethodInvocation e, String name) {
  if (e.methodName.name != name || e.argumentList.arguments.length != 1) return false;
  final f = e.argumentList.arguments.single.argumentExpression;
  return f is FunctionExpression &&
      f.body is BlockFunctionBody &&
      (f.body as BlockFunctionBody).block.statements.isEmpty;
}

/// `_model.x = await actions.minhaAcao(...)`.
ActionStep? _recogniseCustomActionResult(AssignmentExpression a) {
  final r = a.rightHandSide;
  if (a.operator.lexeme != '=' || r is! AwaitExpression) return null;
  final call = r.expression;
  if (call is! MethodInvocation) return null;
  final t = call.target;
  // `_model.resultado = await XCall.call(...)`.
  if (_isApiCall(t, call.methodName.name)) {
    return ActionStep(
      StepKind.apiCall,
      field: (t! as SimpleIdentifier).name,
      code: call.argumentList.arguments.map((x) => x.toSource()).join(', '),
      value: a.leftHandSide.toSource(),
    );
  }
  if (t is! SimpleIdentifier || t.name != 'actions') return null;
  return ActionStep(
    StepKind.customAction,
    field: call.methodName.name,
    code: call.argumentList.arguments.map((x) => x.toSource()).join(', '),
    value: a.leftHandSide.toSource(),
  );
}

/// `safeSetState(() {});`, `setState(() {});`, `FFAppState().update(() {});`
bool isRebuildStatement(Statement s) {
  if (s is! ExpressionStatement) return false;
  final e = s.expression;
  if (e is! MethodInvocation || e.argumentList.arguments.length != 1) return false;
  final t = e.target;
  final ok =
      (t == null && (e.methodName.name == 'safeSetState' || e.methodName.name == 'setState')) ||
      (t is MethodInvocation &&
          _stateClasses.contains(t.methodName.name) &&
          e.methodName.name == 'update') ||
      (t?.toSource() == '_model' && e.methodName.name == 'updatePage');
  if (!ok) return false;
  final f = e.argumentList.arguments.single.argumentExpression;
  return f is FunctionExpression &&
      f.body is BlockFunctionBody &&
      (f.body as BlockFunctionBody).block.statements.isEmpty;
}

ActionStep? _recogniseBottomSheet(MethodInvocation e) {
  var call = e;
  var rebuild = false;
  var safe = true;
  if (e.methodName.name == 'then' && e.target is MethodInvocation) {
    final cb = e.argumentList.arguments.singleOrNull?.toSource().replaceAll(' ', '');
    if (cb != '(value)=>safeSetState((){})' && cb != '(value)=>setState((){})') return null;
    call = e.target! as MethodInvocation;
    rebuild = true;
    safe = cb!.contains('safeSetState');
  }
  if (call.target != null || call.methodName.name != 'showModalBottomSheet') return null;
  final builder = _named(call.argumentList, 'builder');
  if (builder is! FunctionExpression) return null;
  final body = builder.body;
  Expression? content = switch (body) {
    ExpressionFunctionBody() => body.expression,
    BlockFunctionBody(:final block)
        when block.statements.length == 1 && block.statements.single is ReturnStatement =>
      (block.statements.single as ReturnStatement).expression,
    _ => null,
  };
  // The app animation (Configurações do app › Animações).
  if (_typeOf(content) == 'LoomSheetIn') content = _named(_argsOf(content)!, 'child');
  // FlutterFlow wraps the sheet in a GestureDetector that closes the
  // keyboard; its arguments (besides `child`) are kept as written.
  var wrapper = '';
  if (_typeOf(content) == 'GestureDetector') {
    final gArgs = _argsOf(content)!;
    var child = _named(gArgs, 'child');
    if (_typeOf(child) == 'LoomSheetIn') child = _named(_argsOf(child)!, 'child');
    if (_typeOf(child) != 'Padding') return null;
    wrapper = gArgs.arguments
        .where((a) => !(a is NamedArgument && a.name.lexeme == 'child'))
        .map((a) => a.toSource())
        .join(', ');
    content = child;
  }
  if (_typeOf(content) == 'Padding') {
    final pArgs = _argsOf(content)!;
    if (!(_named(pArgs, 'padding')?.toSource().contains('viewInsets') ?? false)) return null;
    content = _named(pArgs, 'child');
  }
  final comp = _typeOf(content);
  final compArgs = _argsOf(content);
  if (comp == null || compArgs == null) return null;
  return ActionStep(
    StepKind.bottomSheet,
    named: safe,
    page: comp,
    code: compArgs.arguments.map((a) => a.toSource()).join(', '),
    extra: wrapper,
    rebuild: rebuild,
    options: {
      for (final a in call.argumentList.arguments)
        if (a is NamedArgument && a.name.lexeme != 'context' && a.name.lexeme != 'builder')
          a.name.lexeme: a.argumentExpression.toSource(),
    },
  );
}

/// Builds a closure from [steps]. [params] are the callback parameters
/// (`value` for onChanged).
String buildClosure(
  List<ActionStep> steps, {
  List<String> params = const [],
  bool isAsync = false,
  bool Function(String page)? isConstPage,
  String indent = '',
  String eol = '\n',
}) {
  final body = [
    for (final s in steps)
      s.toDart(constPage: s.page == null || (isConstPage?.call(s.page!) ?? true)),
  ].where((s) => s.isNotEmpty);
  final inner = '$indent    ';
  final async = isAsync || body.any((s) => RegExp(r'\bawait\b').hasMatch(s));
  return '(${params.join(', ')})${async ? ' async' : ''} {'
      '${body.map((s) => '$eol$inner${s.replaceAll('\n', '$eol$inner')}').join()}'
      '$eol$indent  }';
}

/// Imports a list of steps needs.
Set<String> importsFor(List<ActionStep> steps) => {
  if (steps.any((s) => s.kind == StepKind.share)) 'package:share_plus/share_plus.dart',
  if (steps.any((s) => s.kind == StepKind.pickImage)) 'package:image_picker/image_picker.dart',
  if (steps.any((s) => s.kind == StepKind.openUrl || s.kind == StepKind.contact))
    'package:url_launcher/url_launcher.dart',
  // Clipboard, HapticFeedback and SystemNavigator (the motor vibration
  // lives in AppVibration).
  if (steps.any(
    (s) =>
        const {StepKind.clipboard, StepKind.closeApp}.contains(s.kind) ||
        (s.kind == StepKind.haptic && s.extra != motorHaptic),
  ))
    'package:flutter/services.dart',
};

// ---------------------------------------------------------------------------
// Keyboard shortcuts (page-level CallbackShortcuts).

/// Names of the keys the recorder supports, keyed by `LogicalKeyboardKey`
/// constant name.
final shortcutKeyNames = {
  for (final c in 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split('')) 'key$c': c,
  for (final d in '0123456789'.split('')) 'digit$d': d,
  for (var i = 1; i <= 12; i++) 'f$i': 'F$i',
  'enter': 'Enter',
  'escape': 'Esc',
  'space': tr('Espaço'),
  'tab': 'Tab',
  'backspace': 'Backspace',
  'delete': 'Delete',
  'insert': 'Insert',
  'home': 'Home',
  'end': 'End',
  'pageUp': 'PageUp',
  'pageDown': 'PageDown',
  'arrowUp': '↑',
  'arrowDown': '↓',
  'arrowLeft': '←',
  'arrowRight': '→',
};

/// A recorded key combination.
class KeyCombo {
  const KeyCombo(
    this.key, {
    this.control = false,
    this.shift = false,
    this.alt = false,
    this.meta = false,
  });

  /// `LogicalKeyboardKey` constant name (`keyS`, `enter`, `f1`).
  final String key;
  final bool control;
  final bool shift;
  final bool alt;
  final bool meta;

  String get label => [
    if (control) 'Ctrl',
    if (shift) 'Shift',
    if (alt) 'Alt',
    if (meta) 'Win',
    shortcutKeyNames[key] ?? key,
  ].join('+');

  String toDart() {
    final mods = [
      if (control) 'control: true',
      if (shift) 'shift: true',
      if (alt) 'alt: true',
      if (meta) 'meta: true',
    ];
    return 'SingleActivator(LogicalKeyboardKey.$key${mods.isEmpty ? '' : ', ${mods.join(', ')}'})';
  }

  static KeyCombo? fromExpr(LoomExpr e) {
    if (e is! ExprCall || e.type != 'SingleActivator') return null;
    final k = e.positional.firstOrNull;
    if (k is! ExprRef || k.segments.length != 2 || k.first != 'LogicalKeyboardKey') {
      return null;
    }
    bool flag(String n) {
      final v = e.named[n];
      return v is ExprLiteral && v.value == true;
    }

    return KeyCombo(
      k.last,
      control: flag('control'),
      shift: flag('shift'),
      alt: flag('alt'),
      meta: flag('meta'),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is KeyCombo &&
      other.key == key &&
      other.control == control &&
      other.shift == shift &&
      other.alt == alt &&
      other.meta == meta;

  @override
  int get hashCode => Object.hash(key, control, shift, alt, meta);
}

/// One entry of a `CallbackShortcuts.bindings` map.
class ShortcutBinding {
  const ShortcutBinding(this.combo, this.callback, this.entrySpan, this.keySource);
  final KeyCombo? combo;
  final ExprFunction? callback;
  final SourceSpan entrySpan;
  final String keySource;

  List<ActionStep> get steps => callback == null ? const [] : parseSteps(callback!);
}

/// Finds the page-level CallbackShortcuts (root, or root's child chain).
LoomNode? findShortcutsNode(LoomNode root) {
  LoomNode? n = root;
  for (var i = 0; i < 3 && n != null; i++) {
    if (n.type == 'CallbackShortcuts') return n;
    n = n.slot('child')?.children.firstOrNull;
  }
  return null;
}

/// Parses the `bindings:` map of [shortcuts] from [source].
(List<ShortcutBinding>, SeparatedList?) readBindings(String source, LoomNode shortcuts) {
  final prop = shortcuts.props['bindings'];
  if (prop == null) return (const [], null);
  final text = prop.valueSpan.of(source);
  final shift = prop.valueSpan.offset - 'final __x = '.length;
  final wrapped = 'final __x = $text;';
  final r = parseString(content: wrapped, throwIfDiagnostics: false);
  final decl = r.unit.declarations.whereType<TopLevelVariableDeclaration>().firstOrNull;
  final init = decl?.variables.variables.single.initializer;
  if (init is! SetOrMapLiteral) return (const [], null);
  final out = <ShortcutBinding>[];
  final spans = <SourceSpan>[];
  for (final el in init.elements) {
    final span = SourceSpan(el.offset + shift, el.length);
    spans.add(span);
    if (el is! MapLiteralEntry) continue;
    final key = exprFromAst(el.key, wrapped, offsetShift: shift);
    final value = exprFromAst(el.value, wrapped, offsetShift: shift);
    out.add(
      ShortcutBinding(
        KeyCombo.fromExpr(key),
        value is ExprFunction ? value : null,
        span,
        key.source,
      ),
    );
  }
  final list = SeparatedList(
    open: init.leftBracket.offset + shift,
    close: init.rightBracket.offset + shift,
    items: spans,
    layout: TextLayout(source),
  );
  return (out, list);
}

/// Shortcut operations on a page root.
abstract final class ShortcutOps {
  /// Adds (or replaces) the binding for [combo] on the page whose build
  /// root is [rootId].
  static EditResult setShortcut(EditContext ctx, String rootId, KeyCombo combo, String closure) {
    final root = ctx.node(rootId);
    final shortcuts = findShortcutsNode(root);
    final entry = '${combo.toDart()}: $closure';
    String out;
    if (shortcuts == null) {
      final src = root.span.of(ctx.source);
      final text =
          'CallbackShortcuts(bindings: <ShortcutActivator, VoidCallback>{$entry}, '
          'child: Focus(autofocus: true, child: $src))';
      out = ctx.finish([SourceEdit(root.span.offset, root.span.length, text)]);
    } else {
      final (bindings, list) = readBindings(ctx.source, shortcuts);
      if (list == null) {
        throw EditException(tr('Os atalhos desta página são uma expressão; edite pelo código.'));
      }
      final i = bindings.indexWhere((b) => b.combo == combo);
      out = ctx.finish([i >= 0 ? list.replace(i, entry) : list.insert(list.items.length, entry)]);
    }
    return EditResult(ensureImport(out, 'package:flutter/services.dart'), selectId: rootId);
  }

  /// Removes the binding for [combo]; unwraps CallbackShortcuts + Focus when
  /// it was the last one.
  static EditResult removeShortcut(EditContext ctx, String rootId, KeyCombo combo) {
    final root = ctx.node(rootId);
    final shortcuts = findShortcutsNode(root);
    if (shortcuts == null) return EditResult(ctx.source, selectId: rootId);
    final (bindings, list) = readBindings(ctx.source, shortcuts);
    final i = bindings.indexWhere((b) => b.combo == combo);
    if (i < 0 || list == null) return EditResult(ctx.source, selectId: rootId);
    if (bindings.length == 1) {
      // Replace CallbackShortcuts(... child: Focus(child: X)) by X.
      var inner = shortcuts.slot('child')?.children.firstOrNull;
      if (inner != null && inner.type == 'Focus') {
        inner = inner.slot('child')?.children.firstOrNull ?? inner;
      }
      if (inner != null) {
        final text = ctx.layout.reindent(
          inner.span.of(ctx.source),
          ctx.layout.indentAt(inner.span.offset),
          ctx.layout.indentAt(shortcuts.span.offset),
        );
        return EditResult(
          ctx.finish([SourceEdit(shortcuts.span.offset, shortcuts.span.length, text)]),
          selectId: rootId,
        );
      }
    }
    return EditResult(ctx.finish([list.remove(i)]), selectId: rootId);
  }
}

/// Which argument a trigger maps to on [node], or null when the widget has
/// no native callback for it (needs a GestureDetector/InkWell wrapper).
String? eventFor(LoomNode node, ActionTrigger t) {
  final spec = specFor(node.type);
  final events = spec?.events ?? const <String>[];
  switch (t) {
    case ActionTrigger.tap:
      if (events.contains('onPressed')) return 'onPressed';
      if (events.contains('onTap')) return 'onTap';
      // A row of the table / a day of the calendar.
      if (events.contains('onRowTap')) return 'onRowTap';
      if (events.contains('onDateSelected')) return 'onDateSelected';
      // Pull to refresh.
      if (events.contains('onRefresh')) return 'onRefresh';
      // The helper widgets: their own callback (onRated, onSelected…).
      if (appWidgetOf(node.type)?.event case final e?) return e.name;
      // Checkbox, Switch, Slider: when the value changes.
      if (nativeValueWidgets.containsKey(node.type) && events.contains('onChanged')) {
        return 'onChanged';
      }
    case ActionTrigger.doubleTap:
      if (events.contains('onDoubleTap')) return 'onDoubleTap';
    case ActionTrigger.longPress:
      if (events.contains('onLongPress')) return 'onLongPress';
    case ActionTrigger.shortcut:
      return null;
  }
  return null;
}

/// Callbacks of the Flutteryx widgets that take a value and return a
/// Future (`onDateSelected: (date) async {…}`): their parameters, kept even
/// when the action was removed and added again.
const eventSignatures = <String, List<String>>{
  'AppCalendar.onDateSelected': ['date'],
  'AppDataTable.onRowTap': ['row'],
  'RefreshIndicator.onRefresh': [],
};

/// Parameters and async-ness the callback [event] of [owner] must have.
({List<String> params, bool async}) eventSignature(LoomNode owner, String event) {
  final own = appWidgetOf(owner.type)?.event;
  final sig =
      eventSignatures['${owner.type}.$event'] ??
      (own != null && own.name == event ? [?own.param] : null);
  final existing = owner.props[event]?.value;
  final params = existing is ExprFunction && existing.params.isNotEmpty
      ? existing.params
      : sig ?? (existing is ExprFunction ? existing.params : const <String>[]);
  return (params: params, async: sig != null);
}

String argForTrigger(ActionTrigger t) => switch (t) {
  ActionTrigger.tap => 'onTap',
  ActionTrigger.doubleTap => 'onDoubleTap',
  ActionTrigger.longPress => 'onLongPress',
  ActionTrigger.shortcut => '',
};

/// The node that owns gesture actions for [node]: itself when it has
/// native callbacks, else a wrapping GestureDetector/InkWell parent.
LoomNode? gestureOwner(LoomNode node) {
  if (specFor(node.type)?.events.isNotEmpty ?? false) return node;
  final p = node.parent;
  if (p != null &&
      (p.type == 'GestureDetector' || p.type == 'InkWell') &&
      node.parentSlot == 'child') {
    return p;
  }
  // The click may sit outside other hidden wrappers (elevation's Material,
  // padding, align…): FlutterFlow writes `InkWell(child: Material(…))`.
  for (var w = p; w != null && isHiddenWrapper(w); w = w.parent) {
    if (isGestureWrapper(w)) return w;
  }
  return null;
}

const _wrapperArgs = {
  'onTap',
  'onDoubleTap',
  'onLongPress',
  'onTapDown',
  'onTapUp',
  'onTapCancel',
  'onSecondaryTap',
  'splashColor',
  'focusColor',
  'hoverColor',
  'highlightColor',
  'behavior',
  'mouseCursor',
  'excludeFromSemantics',
};

/// An InkWell/GestureDetector that only adds clicks to its single child
/// (what FlutterFlow and "Adicionar ação" generate). The tree hides it and
/// shows its actions on the child, like FlutterFlow does.
bool isGestureWrapper(LoomNode n) =>
    (n.type == 'InkWell' || n.type == 'GestureDetector') &&
    n.kind == LoomNodeKind.widget &&
    n.children.length == 1 &&
    n.children.single.parentSlot == 'child' &&
    n.props.keys.every(_wrapperArgs.contains);

bool _onlyKeepsValue(ExprFunction fn) {
  final state = valueStateStatement(fn.source);
  if (state == null) return fn.bodySource.trim().isEmpty && fn.isBlock;
  final rest = fn.bodySource.replaceFirst(state, '').replaceAll(RegExp(r'[\s;]'), '');
  return rest.isEmpty;
}

/// Gesture actions currently set on [owner], by trigger.
Map<ActionTrigger, ExprFunction?> actionsOf(LoomNode owner) {
  final out = <ActionTrigger, ExprFunction?>{};
  for (final t in [ActionTrigger.tap, ActionTrigger.doubleTap, ActionTrigger.longPress]) {
    final ev = eventFor(owner, t) ?? argForTrigger(t);
    final v = owner.props[ev]?.value;
    // An `onChanged` that only keeps the value in the page is no action.
    if (v is ExprFunction && ev == 'onChanged' && _onlyKeepsValue(v)) continue;
    if (v is ExprFunction) {
      out[t] = v;
    } else if (v != null && !(v is ExprLiteral && v.value == null)) {
      // e.g. onPressed: _increment  -> custom step calling it
      out[t] = ExprFunction('() => ${v.source}()', const [], '${v.source}()', isBlock: false);
    }
  }
  return out;
}

/// The wrapper that adds a click to a widget without a native callback:
/// InkWell under a Material ancestor (hand cursor, effects made transparent
/// like FlutterFlow does), else GestureDetector.
String gestureWrapperFor(LoomNode node) {
  LoomNode? p = node.parent;
  while (p != null) {
    if (const {'Scaffold', 'Material', 'Card', 'Drawer', 'Dialog'}.contains(p.type)) {
      return 'InkWell';
    }
    p = p.parent;
  }
  return 'GestureDetector';
}

const _effectColors = ['splashColor', 'focusColor', 'hoverColor', 'highlightColor'];

/// InkWell arguments that turn off the ripple/highlight effects.
final noSplashArgs = _effectColors.map((c) => '$c: Colors.transparent').join(', ');

String _wrapperArgsFor(String wrapper, String event, String closure) =>
    wrapper == 'InkWell' ? '$noSplashArgs, $event: $closure' : '$event: $closure';

/// Makes the effects of a click-only InkWell wrapper (added by older
/// versions) transparent when its action is edited.
String _withoutRipple(String source, LoomNode owner) {
  if (owner.type != 'InkWell' ||
      !isGestureWrapper(owner) ||
      _effectColors.any(owner.props.containsKey)) {
    return source;
  }
  final at = owner.span.offset;
  if (!source.startsWith('InkWell(', at)) return source;
  final open = at + 'InkWell('.length;
  return source.replaceRange(open, open, '$noSplashArgs, ');
}

/// Gesture action operations.
abstract final class ActionOps {
  static const _requiredEvents = {'onPressed', 'onChanged'};

  /// Sets the steps of [trigger] on node [id], wrapping it with a
  /// GestureDetector/InkWell when it has no native callback.
  static EditResult setAction(
    EditContext ctx,
    String id,
    ActionTrigger trigger,
    List<ActionStep> steps, {
    bool Function(String page)? isConstPage,
  }) {
    final node = ctx.node(id);
    final owner = gestureOwner(node);
    final indent = ctx.layout.indentAt((owner ?? node).span.offset);
    if (owner != null) {
      final ev = eventFor(owner, trigger) ?? argForTrigger(trigger);
      // A checkbox / switch / slider keeps its value: written as a flow,
      // which puts that statement back first.
      if (valueStateStatement(owner.props[ev]?.value.source) != null) {
        return setActionFlow(
          ctx,
          id,
          trigger,
          ActionFlow([for (final s in steps) FlowAction(s)]),
          isConstPage: isConstPage,
        );
      }
      final sig = eventSignature(owner, ev);
      final closure = buildClosure(
        steps,
        params: sig.params,
        isAsync: sig.async,
        isConstPage: isConstPage,
        indent: indent,
        eol: ctx.layout.eol,
      );
      final r = WidgetOps.setProp(ctx, owner.id, ev, closure);
      return EditResult(_withImports(_withoutRipple(r.source, owner), steps), selectId: id);
    }
    final wrapper = gestureWrapperFor(node);
    final ev = argForTrigger(trigger);
    final closure = buildClosure(
      steps,
      isConstPage: isConstPage,
      indent: indent,
      eol: ctx.layout.eol,
    );
    final r = WidgetOps.wrap(ctx, id, wrapper, args: _wrapperArgsFor(wrapper, ev, closure));
    // The wrapper takes the node's id; the node is now its child.
    return EditResult(_withImports(r.source, steps), selectId: '$id/child');
  }

  /// Sets a whole block flow (conditions + actions) as [trigger]'s callback.
  static EditResult setActionFlow(
    EditContext ctx,
    String id,
    ActionTrigger trigger,
    ActionFlow flow, {
    bool Function(String page)? isConstPage,
  }) {
    final node = ctx.node(id);
    final owner = gestureOwner(node);
    final steps = flowSteps(flow.nodes);
    if (owner != null) {
      final ev = eventFor(owner, trigger) ?? argForTrigger(trigger);
      final existing = owner.props[ev]?.value;
      final sig = eventSignature(owner, ev);
      final params = existing is ExprFunction || sig.async ? sig.params : flow.params;
      final closure = buildFlowClosure(
        ActionFlow(
          flow.nodes,
          isAsync: flow.isAsync || sig.async,
          params: params,
          // The widget's own value stays tied to the page.
          valueState: flow.valueState ?? valueStateStatement(existing?.source),
        ),
        isConstPage: isConstPage,
      );
      final r = WidgetOps.setProp(ctx, owner.id, ev, closure);
      return EditResult(_withImports(_withoutRipple(r.source, owner), steps), selectId: id);
    }
    final wrapper = gestureWrapperFor(node);
    final closure = buildFlowClosure(flow, isConstPage: isConstPage);
    final r = WidgetOps.wrap(
      ctx,
      id,
      wrapper,
      args: _wrapperArgsFor(wrapper, argForTrigger(trigger), closure),
    );
    return EditResult(_withImports(r.source, steps), selectId: '$id/child');
  }

  /// Removes [trigger]'s action; unwraps an auto-added gesture wrapper when
  /// it has no callbacks left.
  static EditResult removeAction(EditContext ctx, String id, ActionTrigger trigger) {
    final node = ctx.node(id);
    final owner = gestureOwner(node);
    if (owner == null) return EditResult(ctx.source, selectId: id);
    final ev = eventFor(owner, trigger) ?? argForTrigger(trigger);
    final isWrapper = owner != node;
    if (isWrapper) {
      final remaining = actionsOf(owner).keys.where((t) => t != trigger);
      if (remaining.isEmpty) {
        final r = WidgetOps.unwrap(ctx, owner.id);
        return EditResult(r.source, selectId: owner.id);
      }
    }
    if (_requiredEvents.contains(ev)) {
      final existing = owner.props[ev]?.value;
      final params = existing is ExprFunction ? existing.params : const <String>[];
      // A checkbox / switch / slider keeps writing its value to the page.
      final state = valueStateStatement(existing?.source);
      if (state != null) {
        return WidgetOps.setProp(ctx, owner.id, ev, '(${params.join(', ')}) => $state');
      }
      return WidgetOps.setProp(ctx, owner.id, ev, '(${params.join(', ')}) {}');
    }
    final r = WidgetOps.setProp(ctx, owner.id, ev, null);
    return EditResult(r.source, selectId: id);
  }

  static String _withImports(String source, List<ActionStep> steps) {
    var out = source;
    for (final i in importsFor(steps)) {
      out = ensureImport(out, i);
    }
    return out;
  }
}

/// All action steps of a flow (for imports / packages).
List<ActionStep> flowSteps(List<FlowNode> nodes) => [
  for (final n in nodes)
    ...switch (n) {
      FlowAction() => [n.step],
      FlowStop() => const <ActionStep>[],
      FlowCondition() => [...flowSteps(n.then), ...flowSteps(n.otherwise)],
      FlowPeriodic() => flowSteps(n.body),
      FlowLoop() => flowSteps(n.body),
      FlowParallel() => [for (final b in n.branches) ...flowSteps(b)],
    },
];

/// One field set by a state block.
class StateUpdate {
  const StateUpdate(this.field, [this.mode = UpdateMode.set, this.value = '', this.helper = false]);
  final String field;
  final UpdateMode mode;
  final String value;

  /// List modes: FlutterFlow's helper methods (`addToDiag(x)`) instead of
  /// List's own (`diag.add(x)`).
  final bool helper;

  StateUpdate copyWith({String? field, UpdateMode? mode, String? value, bool? helper}) =>
      StateUpdate(
        field ?? this.field,
        mode ?? this.mode,
        value ?? this.value,
        helper ?? this.helper,
      );
}

/// `_model.addToDiag(x)`, `FFAppState().removeFromLogs(x)`, `_model.diag.add(x)`,
/// `AppState().itens.removeAt(i)`: one list update.
ActionStep? recogniseListUpdate(MethodInvocation e) {
  if (e.argumentList.arguments.length != 1) return null;
  final arg = e.argumentList.arguments.single;
  if (arg is NamedArgument) return null;
  final value = arg.toSource();
  final target = e.target;
  final name = e.methodName.name;
  (StepKind, String)? owner(Expression? x) {
    if (x is SimpleIdentifier && x.name == '_model') return (StepKind.pageState, '');
    if (x is MethodInvocation &&
        x.target == null &&
        _stateClasses.contains(x.methodName.name) &&
        x.argumentList.arguments.isEmpty) {
      return (StepKind.appState, x.methodName.name);
    }
    return null;
  }

  ActionStep step(StepKind k, String cls, String field, UpdateMode mode, bool helper) => ActionStep(
    k,
    updates: [StateUpdate(field, mode, value, helper)],
    rebuild: false,
    stateClass: k == StepKind.appState ? cls : 'FFAppState',
  );
  // FlutterFlow's helpers.
  final o = owner(target);
  if (o != null) {
    for (final (prefix, mode) in const [
      ('removeAtIndexFrom', UpdateMode.removeAtIndex),
      ('removeFrom', UpdateMode.removeFromList),
      ('addTo', UpdateMode.addToList),
    ]) {
      if (name.startsWith(prefix) && name.length > prefix.length) {
        return step(o.$1, o.$2, _lowerFirst(name.substring(prefix.length)), mode, true);
      }
    }
    return null;
  }
  // List's own methods on the field.
  final mode = switch (name) {
    'add' => UpdateMode.addToList,
    'remove' => UpdateMode.removeFromList,
    'removeAt' => UpdateMode.removeAtIndex,
    _ => null,
  };
  if (mode == null) return null;
  if (target is PrefixedIdentifier && target.prefix.name == '_model') {
    return step(StepKind.pageState, '', target.identifier.name, mode, false);
  }
  if (target is PropertyAccess) {
    final so = owner(target.target);
    if (so != null && so.$1 == StepKind.appState) {
      return step(so.$1, so.$2, target.propertyName.name, mode, false);
    }
  }
  return null;
}
