import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/action_flow.dart';
import 'package:flutterloom/core/edits/action_outputs.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/edits/extra_actions.dart';
import 'package:flutterloom/core/model/loom_expr.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';

ExprFunction fn(String code) => parseExpression(code)! as ExprFunction;

/// One filled-in step of every extra kind (FlutterFlow and plain Flutter
/// spellings where they differ).
const samples = <ActionStep>[
  ActionStep(StepKind.clipboard, code: '_model.textController.text'),
  ActionStep(StepKind.clipboard, code: "'fixo, com vírgula'"),
  ActionStep(StepKind.haptic, title: 'mediumImpact'),
  ActionStep(StepKind.haptic, title: 'selectionClick'),
  ActionStep(StepKind.drawer, title: 'openDrawer', field: 'scaffoldKey.currentState!'),
  ActionStep(StepKind.drawer, title: 'closeEndDrawer', field: 'scaffoldKey.currentState!'),
  ActionStep(StepKind.hideSnackbar),
  ActionStep(
    StepKind.confirmDialog,
    title: 'Excluir',
    text: "Tem certeza? Isso não dá para desfazer (it's final).",
    extra: 'Cancelar',
    code: 'Excluir',
  ),
  ActionStep(
    StepKind.confirmDialog,
    title: 'Sair',
    text: 'Quer sair?',
    extra: 'Não',
    code: 'Sim',
    value: '_model.confirmou',
  ),
  ActionStep(StepKind.datePicker, title: 'date', value: '_model.dataEscolhida'),
  ActionStep(StepKind.datePicker, title: 'time', value: 'horaEscolhida'),
  ActionStep(StepKind.datePicker, title: 'date'),
  ActionStep(StepKind.focus, field: '_model.emailFocusNode'),
  ActionStep(StepKind.focus, field: 'textFieldFocusNode'),
  ActionStep(
    StepKind.fieldText,
    title: 'set',
    field: '_model.emailTextController',
    code: "'a@b.c'",
  ),
  ActionStep(StepKind.fieldText, title: 'set', field: 'textController', code: 'widget.nome'),
  ActionStep(StepKind.fieldText, title: 'clear', field: '_model.emailTextController'),
  ActionStep(StepKind.resetForm, field: '_model.formKey'),
  ActionStep(StepKind.resetForm, field: 'formKey2'),
  ActionStep(StepKind.contact, title: 'mailto', text: 'suporte@exemplo.com'),
  ActionStep(StepKind.contact, title: 'tel', text: '+5551999999999'),
  ActionStep(StepKind.contact, title: 'sms', text: '+5551999999999'),
  ActionStep(StepKind.closeApp),
  ActionStep(StepKind.timer, title: 'start', field: '_model.timerController'),
  ActionStep(StepKind.timer, title: 'stop', field: 'timerController'),
  ActionStep(StepKind.timer, title: 'reset', field: 'timerController2'),
  ActionStep(StepKind.stripe, field: 'plano_mensal'),
  ActionStep(StepKind.stripe, field: 'plano_anual', code: 'currentUserEmail', value: 'abriu'),
  ActionStep(
    StepKind.stripe,
    field: 'plano_anual',
    code: '_model.emailTextController.text',
    extra: 'currentUserUid',
  ),
  ActionStep(StepKind.stripe, field: 'avulso', extra: "'pedido-1'"),
  ActionStep(StepKind.stripe, title: 'portal'),
  ActionStep(StepKind.stripe, title: 'portal', code: 'currentUserEmail'),
  ActionStep(StepKind.push, title: 'permission'),
  ActionStep(StepKind.push, title: 'permission', value: 'permitiu'),
  ActionStep(StepKind.push, title: 'token', value: '_model.tokenPush'),
  ActionStep(StepKind.push, title: 'subscribe', text: 'promocoes'),
  ActionStep(StepKind.push, title: 'unsubscribe', text: 'promocoes'),
  ActionStep(StepKind.scroll, title: 'top', field: 'listViewScrollController'),
  ActionStep(StepKind.scroll, title: 'bottom', field: 'scrollViewScrollController2'),
  ActionStep(StepKind.goToIndex, title: 'next', field: 'tabBarController'),
  ActionStep(StepKind.goToIndex, title: 'previous', field: '_model.carouselController'),
  ActionStep(StepKind.goToIndex, title: 'go', field: 'carouselController', code: '2'),
  ActionStep(StepKind.goToIndex, title: 'go', field: 'tabBarController', code: '_model.aba + 1'),
  ActionStep(StepKind.share, code: "'https://exemplo.com'"),
  ActionStep(StepKind.share, code: '_model.textController.text'),
  ActionStep(StepKind.signature, field: 'signatureController'),
  ActionStep(StepKind.signature, field: '_model.signatureController2'),
  ActionStep(StepKind.pickImage, title: 'gallery', value: 'fotoEscolhida'),
  ActionStep(StepKind.pickImage, title: 'camera', value: '_model.foto'),
  ActionStep(StepKind.pickImage, title: 'gallery'),
  ActionStep(StepKind.uploadFile, text: 'fotos', code: 'fotoEscolhida', value: 'enderecoDaFoto'),
  ActionStep(StepKind.uploadFile, text: 'docs', code: '_model.foto', extra: 'usuarios'),
  ActionStep(StepKind.downloadFile, code: "'https://example.com/a.pdf'", value: 'arquivo'),
  ActionStep(StepKind.downloadFile, code: '_model.link', text: 'relatório.pdf'),
  ActionStep(StepKind.biometrics, code: "'Confirme o pagamento'", value: 'confirmado'),
  ActionStep(StepKind.biometrics, code: '_model.motivo'),
  ActionStep(StepKind.location, value: 'local'),
  ActionStep(StepKind.location, title: 'latlng', value: '_model.ponto'),
  ActionStep(StepKind.sound, title: 'play', text: 'assets/sounds/acerto.mp3'),
  ActionStep(StepKind.sound, title: 'play', text: 'assets/sounds/erro.wav', extra: '0.5'),
  ActionStep(StepKind.sound, title: 'loop', text: 'assets/sounds/musica.mp3', extra: '0.25'),
  ActionStep(StepKind.sound, title: 'stop'),
  ActionStep(StepKind.animate, title: 'play', field: 'containerOnPageLoadAnimation'),
  ActionStep(StepKind.animate, title: 'reverse', field: 'containerOnPageLoadAnimation'),
  ActionStep(StepKind.animate, title: 'loop', field: 'containerOnPageLoadAnimation'),
  ActionStep(StepKind.animate, title: 'stop', field: 'containerOnPageLoadAnimation'),
  ActionStep(StepKind.haptic, title: 'lightImpact', extra: 'motor'),
  ActionStep(StepKind.haptic, title: 'heavyImpact', extra: 'motor'),
  ActionStep(StepKind.haptic, title: 'vibrate', extra: 'motor'),
];

void main() {
  test('every extra kind has a sample', () {
    expect({for (final s in samples) s.kind}, extraKinds);
  });

  for (final s in samples) {
    test('${s.kind.name} ${s.title} ${s.field}: written and read back the same', () {
      final dart = s.toDart();
      expect(dart, isNotEmpty);
      // Through the real path: a closure, parsed, turned into blocks.
      final flow = parseFlow(fn('() async {\n$dart\n}'));
      expect(flow.nodes, hasLength(1));
      final back = (flow.nodes.single as FlowAction).step;
      expect(back.kind, s.kind, reason: dart);
      expect(back.title, s.title);
      expect(back.text, s.text);
      expect(back.field, s.field);
      expect(back.code, s.code);
      expect(back.extra, s.extra);
      expect(back.value, s.value);
      // And the same code comes out again.
      expect(back.toDart(), dart);
      expect(back.label, isNotEmpty);
      final again = buildFlowClosure(flow);
      expect(again.replaceAll(RegExp(r'\s+'), ''), contains(dart.replaceAll(RegExp(r'\s+'), '')));
    });
  }

  test('outputs: confirm dialog is a bool, the pickers a DateTime / TimeOfDay', () {
    final out = outputSteps(samples).toList();
    expect(out.map((s) => outputFieldOf(s.value)), [
      'confirmou',
      'dataEscolhida',
      'horaEscolhida',
      'abriu',
      'permitiu',
      'tokenPush',
      'fotoEscolhida',
      'foto',
      'enderecoDaFoto',
      'arquivo',
      'confirmado',
      'local',
      'ponto',
    ]);
    expect(out.map(outputType), [
      'bool?',
      'DateTime?',
      'TimeOfDay?',
      'bool?',
      'bool?',
      'String?',
      'String?',
      'String?',
      'String?',
      'String?',
      // Biometrics: true / false; location: Position, or LatLng in FlutterFlow.
      'bool?',
      'Position?',
      'LatLng?',
    ]);
  });

  test('imports: services for clipboard / haptic / close, url_launcher for contact', () {
    expect(importsFor(const [ActionStep(StepKind.clipboard)]), {'package:flutter/services.dart'});
    expect(importsFor(const [ActionStep(StepKind.contact, title: 'tel')]), {
      'package:url_launcher/url_launcher.dart',
    });
    expect(importsFor(const [ActionStep(StepKind.timer)]), isEmpty);
  });

  test('look-alikes stay what they were', () {
    // A list cleared is not a text field cleared.
    final flow = parseFlow(
      fn('''() async {
        _model.itens.clear();
        Navigator.pop(context);
        showDialog<void>(context: context, builder: (context) => AlertDialog(title: const Text('a'), content: const Text('b'), actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))]));
        launchUrl(Uri.parse('https://x.y'));
      }'''),
    );
    final kinds = [for (final n in flow.nodes) (n as FlowAction).step.kind];
    expect(kinds, isNot(contains(StepKind.fieldText)));
    expect(kinds, containsAll([StepKind.back, StepKind.dialog, StepKind.openUrl]));
  });

  test('a step not filled in yet writes nothing', () {
    expect(const ActionStep(StepKind.focus).toDart(), '');
    expect(const ActionStep(StepKind.fieldText).toDart(), '');
    expect(const ActionStep(StepKind.resetForm).toDart(), '');
    expect(const ActionStep(StepKind.timer).toDart(), '');
  });
}
