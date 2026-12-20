import 'package:analyzer/dart/ast/ast.dart';

import 'actions_codec.dart';

import '../../app/i18n.dart';

/// Supabase authentication actions (FlutterFlow "Supabase Authentication").
///
/// [ActionStep] fields used (kind [StepKind.auth]): `title` = [AuthOp] name,
/// `text` = email (or the new password), `code` = password, `named` =
/// FlutterFlow (GoRouter's `prepareAuthEvent` around the call).
enum AuthOp {
  signIn('Entrar (login)'),
  createAccount('Criar conta'),
  signOut('Sair (logout)'),
  resetPassword('Enviar e-mail para redefinir a senha'),
  updatePassword('Atualizar senha'),
  updateEmail('Atualizar e-mail');

  const AuthOp(this._label);
  final String _label;
  String get label => tr(_label);

  static AuthOp of(String name) =>
      AuthOp.values.where((o) => o.name == name).firstOrNull ?? AuthOp.signIn;

  /// Uses an email (or new password) value.
  bool get hasText => this != signOut;

  /// Uses a password value.
  bool get hasPassword => this == signIn || this == createAccount;
}

String _v(String s) => s.trim().isEmpty ? "''" : s.trim();

/// Dart statements of an auth [ActionStep], as FlutterFlow writes them.
String authDart(ActionStep s) {
  final op = AuthOp.of(s.title);
  const prepare = 'GoRouter.of(context).prepareAuthEvent();\n';
  switch (op) {
    case AuthOp.signIn || AuthOp.createAccount:
      final method = op == AuthOp.signIn ? 'signInWithEmail' : 'createAccountWithEmail';
      return '${s.named ? prepare : ''}'
          'final user = await authManager.$method(\n'
          '  context,\n'
          '  ${_v(s.text)},\n'
          '  ${_v(s.code)},\n'
          ');\n'
          'if (user == null) {\n'
          '  return;\n'
          '}';
    case AuthOp.signOut:
      return s.named
          ? '${prepare}await authManager.signOut();\n'
                'GoRouter.of(context).clearRedirectLocation();'
          : 'await authManager.signOut();';
    case AuthOp.resetPassword:
      return 'await authManager.resetPassword(\n  email: ${_v(s.text)},\n  context: context,\n);';
    case AuthOp.updatePassword:
      return 'await authManager.updatePassword(\n'
          '  newPassword: ${_v(s.text)},\n'
          '  context: context,\n'
          ');';
    case AuthOp.updateEmail:
      return 'await authManager.updateEmail(\n  email: ${_v(s.text)},\n  context: context,\n);';
  }
}

bool _isGoRouterCall(Statement s, String method) {
  if (s is! ExpressionStatement) return false;
  final e = s.expression;
  return e is MethodInvocation &&
      e.methodName.name == method &&
      e.argumentList.arguments.isEmpty &&
      e.target?.toSource() == 'GoRouter.of(context)';
}

/// `await authManager.<method>(…)` → the invocation.
MethodInvocation? _authCall(Expression? e) {
  if (e is! AwaitExpression) return null;
  final c = e.expression;
  if (c is MethodInvocation && c.target?.toSource() == 'authManager') return c;
  return null;
}

Expression? _named(MethodInvocation c, String name) {
  for (final a in c.argumentList.arguments) {
    if (a is NamedArgument && a.name.lexeme == name) return a.argumentExpression;
  }
  return null;
}

/// `if (user == null) { return; }` / `if (user == null) return;`.
bool _isUserNullReturn(Statement s) {
  if (s is! IfStatement || s.elseStatement != null || s.caseClause != null) return false;
  if (s.expression.toSource() != 'user == null') return false;
  final t = s.thenStatement;
  final only = t is Block ? (t.statements.length == 1 ? t.statements.single : null) : t;
  return only is ReturnStatement && only.expression == null;
}

/// An auth action starting at [list][i]: the step and how many statements
/// it takes (FlutterFlow writes login as 3–4 statements). Null otherwise.
(ActionStep, int)? recogniseAuth(List<Statement> list, int i) {
  var j = i;
  final named = _isGoRouterCall(list[j], 'prepareAuthEvent');
  if (named) j++;
  if (j >= list.length) return null;
  final s = list[j];
  // final user = await authManager.signInWithEmail(context, email, password);
  if (s is VariableDeclarationStatement && s.variables.variables.length == 1) {
    final v = s.variables.variables.single;
    final call = _authCall(v.initializer);
    final m = call?.methodName.name;
    final args = call == null ? const <Expression>[] : call.argumentList.arguments.toList();
    if (v.name.lexeme == 'user' &&
        (m == 'signInWithEmail' || m == 'createAccountWithEmail') &&
        args.length == 3 &&
        args.first.toSource() == 'context' &&
        j + 1 < list.length &&
        _isUserNullReturn(list[j + 1])) {
      return (
        ActionStep(
          StepKind.auth,
          title: (m == 'signInWithEmail' ? AuthOp.signIn : AuthOp.createAccount).name,
          text: args[1].toSource(),
          code: args[2].toSource(),
          named: named,
        ),
        j + 2 - i,
      );
    }
    return null;
  }
  if (s is! ExpressionStatement) return null;
  final call = _authCall(s.expression);
  if (call == null) return null;
  final m = call.methodName.name;
  if (m == 'signOut' && call.argumentList.arguments.isEmpty) {
    final clears = j + 1 < list.length && _isGoRouterCall(list[j + 1], 'clearRedirectLocation');
    return (
      ActionStep(StepKind.auth, title: AuthOp.signOut.name, named: named),
      j + (clears ? 2 : 1) - i,
    );
  }
  if (named) return null;
  final text = switch (m) {
    'resetPassword' || 'updateEmail' => _named(call, 'email'),
    'updatePassword' => _named(call, 'newPassword'),
    _ => null,
  };
  if (text == null || _named(call, 'context')?.toSource() != 'context') return null;
  return (
    ActionStep(
      StepKind.auth,
      title: switch (m) {
        'resetPassword' => AuthOp.resetPassword,
        'updateEmail' => AuthOp.updateEmail,
        _ => AuthOp.updatePassword,
      }.name,
      text: text.toSource(),
    ),
    1,
  );
}

/// Values of the signed-in user (FlutterFlow "Authenticated User").
const authUserValues = <(String, String)>[
  ('currentUserUid', 'String'),
  ('currentUserEmail', 'String'),
  ('currentUserDisplayName', 'String'),
  ('currentPhoneNumber', 'String'),
  ('currentJwtToken', 'String'),
  ('currentUserEmailVerified', 'bool'),
  ('loggedIn', 'bool'),
];

/// Whether [source] uses the auth helpers (and so needs their import).
bool usesAuth(String source) => RegExp(
  r'(?<![.\w])(authManager|currentUserUid|currentUserEmail|currentUserDisplayName|currentPhoneNumber|'
  r'currentJwtToken|currentUserEmailVerified|currentUser|loggedIn)\b',
).hasMatch(source);
