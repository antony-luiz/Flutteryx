import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/actions_codec.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';
import 'package:flutterloom/core/project/stripe_payments.dart';
import 'package:flutterloom/core/schema/widget_schema.dart';
import 'package:flutterloom/features/editor/editor_controller.dart';
import 'package:flutterloom/features/settings/settings_controller.dart';
import 'package:path/path.dart' as p;

import 'core/fixture_utils.dart';

/// Configurações do app › Pagamentos: Stripe Payment Links written into the
/// app and opened by the "Pagamento com Stripe" block. No secret key, ever.
void main() {
  const config = StripeConfig(
    products: [
      StripeProduct('plano_mensal', 'Plano mensal', 'https://buy.stripe.com/test_abc123'),
      StripeProduct('plano_anual', "Plano 'anual'", 'https://buy.stripe.com/test_def456?x=1'),
    ],
    portalLink: 'https://billing.stripe.com/p/login/test_xyz',
  );

  test('the file is valid Dart and reads back the same', () {
    final src = stripeSource(config);
    expect(parseDartFile('lib/payments/stripe_payments.dart', src).hasErrors, isFalse);
    final back = readStripe(src)!;
    expect(back.products, config.products);
    expect(back.portalLink, config.portalLink);
    expect(src, contains("'client_reference_id': reference"));
    expect(src, contains("'prefilled_email': email"));
    expect(readStripe('class Outra {}'), isNull);
  });

  test('ids and links: a secret key is always refused', () {
    expect(stripeIdOf('Plano Mensal — R\$ 29,90'), 'plano_mensal_r_29_90');
    expect(stripeIdOf('Ação única'), 'acao_unica');
    expect(stripeLinkProblem('https://buy.stripe.com/abc'), isNull);
    expect(stripeLinkProblem('https://billing.stripe.com/p/login/abc'), isNull);
    expect(stripeLinkProblem(''), 'vazio');
    expect(stripeLinkProblem('http://buy.stripe.com/abc'), 'endereço');
    expect(stripeLinkProblem('https://exemplo.com/pagar'), 'outro site');
    expect(stripeLinkProblem('sk_live_51Hxxxxxxxxxxxxxxxx'), 'chave secreta');
    expect(stripeLinkProblem('https://buy.stripe.com/x?k=rk_test_123'), 'chave secreta');
  });

  test('saved in a project and used by an action', () async {
    final project = copyFixture('nav_app');
    final c = ProviderContainer(
      overrides: [
        appDataDirProvider.overrideWithValue(Directory.systemTemp.createTempSync('loom_st_').path),
        sdkProvider.overrideWith((ref) async => null),
      ],
    );
    final ctrl = c.read(editorProvider.notifier);
    expect(await ctrl.openProject(project.path), isTrue);
    ctrl.openClass('HomePage');
    expect(ctrl.stripeConfig, isNull);
    // Refusals say why and write nothing.
    expect(
      ctrl.saveStripe(
        const StripeConfig(products: [StripeProduct('x', 'X', 'sk_live_51Hxxxxxxxxxxxxxxxx')]),
      ),
      contains('chave secreta'),
    );
    expect(ctrl.stripeConfig, isNull);
    expect(
      ctrl.saveStripe(
        const StripeConfig(
          products: [
            StripeProduct('a', 'A', 'https://buy.stripe.com/1'),
            StripeProduct('a', 'A', 'https://buy.stripe.com/2'),
          ],
        ),
      ),
      isNotNull,
    );
    expect(ctrl.saveStripe(config), isNull);
    expect(ctrl.stripeConfig!.products, config.products);
    expect(c.read(editorProvider).components.map((x) => x.name), isNot(contains('StripePayments')));

    ctrl.select('HomePage/body/child');
    ctrl.insertSmart(specFor('AppButton')!.template);
    final button = c.read(editorProvider).selected!;
    ctrl.setAction(button.id, ActionTrigger.tap, const [
      ActionStep(StepKind.stripe, field: 'plano_mensal', extra: "'usuario-1'", value: 'abriu'),
      ActionStep(StepKind.stripe, title: 'portal'),
    ]);
    final home = c
        .read(editorProvider)
        .buffers[p.normalize(p.join(project.path, 'lib/pages/home_page.dart'))]!;
    expect(c.read(editorProvider).parsed.values.any((f) => f.hasErrors), isFalse);
    expect(home, contains("import '../payments/stripe_payments.dart';"));
    expect(home, contains('bool? abriu;'));
    expect(
      home.replaceAll(RegExp(r'\s+'), ''),
      contains("abriu=awaitStripePayments.checkout('plano_mensal',reference:'usuario-1'"),
    );
    expect(home, contains('await StripePayments.openPortal();'));
    await ctrl.closeProject();
    c.dispose();
  });
}
