import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/action_flow.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/edits/flow_vars.dart';
import 'package:flutterloom/core/model/loom_expr.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/core/project/auth_helper.dart';

ActionFlow _flow(String src) => parseFlow(parseExpression(src)! as ExprFunction);

void main() {
  test('FlutterFlow login, logout and auth navigation are blocks', () {
    final flow = _flow('''() async {
      GoRouter.of(context).prepareAuthEvent();

      final user = await authManager.signInWithEmail(
        context,
        _model.emailTextController.text,
        _model.senhaTextController.text,
      );
      if (user == null) {
        return;
      }

      context.goNamedAuth(Homev2Widget.routeName, context.mounted);
      GoRouter.of(context).prepareAuthEvent();
      await authManager.signOut();
      GoRouter.of(context).clearRedirectLocation();
      await authManager.resetPassword(email: _model.emailTextController.text, context: context);
    }''');
    final steps = [for (final n in flow.nodes) (n as FlowAction).step];
    expect(steps.map((s) => s.kind), [
      StepKind.auth,
      StepKind.navigate,
      StepKind.auth,
      StepKind.auth,
    ]);
    expect(AuthOp.of(steps[0].title), AuthOp.signIn);
    expect(steps[0].named, isTrue);
    expect(steps[0].text, '_model.emailTextController.text');
    expect(steps[0].code, '_model.senhaTextController.text');
    expect(steps[1].field, 'auth');
    expect(steps[1].replace, isTrue);
    expect(AuthOp.of(steps[2].title), AuthOp.signOut);
    expect(AuthOp.of(steps[3].title), AuthOp.resetPassword);

    final code = buildFlowClosure(flow);
    expect(code, contains('GoRouter.of(context).prepareAuthEvent();'));
    expect(code, contains('final user = await authManager.signInWithEmail('));
    expect(code, contains('context.goNamedAuth(Homev2Widget.routeName, context.mounted);'));
    expect(code, contains('GoRouter.of(context).clearRedirectLocation();'));
    // Written back, it reads as the same blocks.
    final again = parseFlow(parseExpression(code)! as ExprFunction);
    expect(again.nodes.length, 4);
  });

  test('plain Flutter auth steps have no GoRouter', () {
    const s = ActionStep(
      StepKind.auth,
      title: 'createAccount',
      text: '_email.text',
      code: '_senha.text',
    );
    expect(s.toDart(), isNot(contains('GoRouter')));
    expect(s.toDart(), contains('authManager.createAccountWithEmail('));
    expect(
      const ActionStep(StepKind.auth, title: 'signOut').toDart(),
      'await authManager.signOut();',
    );
    expect(usesAuth("q.eqOrNull('user_id', currentUserUid)"), isTrue);
    expect(usesAuth('appStateNotifier.loggedIn'), isFalse);
  });

  test('text fields are offered as widget state', () {
    final vars = pageStateVars('''
class InicioModel extends FlutterFlowModel<InicioWidget> {
  FocusNode? emailFocusNode;
  TextEditingController? emailTextController;
  String? Function(BuildContext, String?)? emailTextControllerValidator;
}
''');
    final w = vars.singleWhere((v) => v.group == VarGroup.widget);
    expect(w.name, 'Texto digitado (email)');
    expect(w.code, '_model.emailTextController!.text');
  });

  test('AuthGate home is read back', () {
    final m = authGateHome.firstMatch(
      'home: AuthGate(loggedIn: const HomePage(), loggedOut: const LoginPage()),',
    )!;
    expect(m[1], 'HomePage');
    expect(m[2], 'LoginPage');
  });
}
