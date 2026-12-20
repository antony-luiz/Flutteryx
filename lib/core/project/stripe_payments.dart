// Stripe payments of an app, the practical way: each product is a Stripe
// Payment Link (created in the Stripe dashboard, no secret key in the app),
// opened by `StripePayments.checkout('id')`. The file the editor writes into
// the app is `lib/payments/stripe_payments.dart`.

import '../codec/dart_writer.dart';

const stripeFile = 'lib/payments/stripe_payments.dart';

class StripeProduct {
  const StripeProduct(this.id, this.name, this.link);

  /// How actions name it (`plano_mensal`).
  final String id;

  /// Shown in the editor (and available to the app).
  final String name;

  /// The Payment Link (`https://buy.stripe.com/…`).
  final String link;

  @override
  bool operator ==(Object other) =>
      other is StripeProduct && other.id == id && other.name == name && other.link == link;

  @override
  int get hashCode => Object.hash(id, name, link);
}

class StripeConfig {
  const StripeConfig({this.products = const [], this.portalLink = ''});
  final List<StripeProduct> products;

  /// The customer portal login link (`https://billing.stripe.com/p/login/…`),
  /// where customers manage their subscription. Optional.
  final String portalLink;
}

/// `Plano Mensal` → `plano_mensal`.
String stripeIdOf(String name) {
  const from = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
  const to = 'aaaaaeeeeiiiiooooouuuucn';
  var s = name.trim().toLowerCase();
  for (var i = 0; i < from.length; i++) {
    s = s.replaceAll(from[i], to[i]);
  }
  return s.replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
}

/// Why [link] can't be used, or null when it is a usable Stripe link.
/// Secret keys are refused outright: they must never be in an app.
String? stripeLinkProblem(String link) {
  final l = link.trim();
  if (l.isEmpty) return 'vazio';
  if (RegExp(r'\b(sk|rk)_(live|test)_').hasMatch(l)) return 'chave secreta';
  final uri = Uri.tryParse(l);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return 'endereço';
  if (!uri.host.endsWith('stripe.com')) return 'outro site';
  return null;
}

String stripeSource(StripeConfig c) {
  final b = StringBuffer()
    ..writeln(
      '// Stripe payments of the app (written by Flutteryx; edit it in Configurações do app › '
      'Pagamentos).',
    )
    ..writeln("import 'package:url_launcher/url_launcher.dart';")
    ..writeln()
    ..writeln('/// Something the app sells: a Stripe Payment Link.')
    ..writeln('class StripeProduct {')
    ..writeln('  const StripeProduct(this.id, this.name, this.link);')
    ..writeln('  final String id;')
    ..writeln('  final String name;')
    ..writeln('  final String link;')
    ..writeln('}')
    ..writeln()
    ..writeln('class StripePayments {')
    ..writeln('  static const products = <StripeProduct>[');
  for (final p in c.products) {
    b.writeln(
      '    StripeProduct(${DartWriter.string(p.id)}, ${DartWriter.string(p.name)}, '
      '${DartWriter.string(p.link)}),',
    );
  }
  b
    ..writeln('  ];')
    ..writeln()
    ..writeln('  /// Where customers manage their subscription (empty: not set).')
    ..writeln('  static const portalLink = ${DartWriter.string(c.portalLink)};')
    ..writeln()
    ..writeln('  static StripeProduct? product(String id) {')
    ..writeln('    for (final p in products) {')
    ..writeln('      if (p.id == id) return p;')
    ..writeln('    }')
    ..writeln('    return null;')
    ..writeln('  }')
    ..writeln()
    ..writeln("  /// Opens Stripe's payment page of [productId] in the browser. [email]")
    ..writeln('  /// fills in the e-mail field and [reference] comes back in the payment')
    ..writeln('  /// (`client_reference_id`), to know who paid. False when the page')
    ..writeln("  /// can't be opened. Whether it was paid is confirmed by Stripe (webhook),")
    ..writeln('  /// never by the app.')
    ..writeln(
      '  static Future<bool> checkout(String productId, {String? email, String? reference}) async {',
    )
    ..writeln('    final p = product(productId);')
    ..writeln('    if (p == null) return false;')
    ..writeln('    final link = Uri.parse(p.link);')
    ..writeln('    final uri = link.replace(')
    ..writeln('      queryParameters: {')
    ..writeln('        ...link.queryParameters,')
    ..writeln("        if (email != null && email.isNotEmpty) 'prefilled_email': email,")
    ..writeln(
      "        if (reference != null && reference.isNotEmpty) 'client_reference_id': reference,",
    )
    ..writeln('      },')
    ..writeln('    );')
    ..writeln('    return launchUrl(uri, mode: LaunchMode.externalApplication);')
    ..writeln('  }')
    ..writeln()
    ..writeln('  /// Opens the customer portal (manage or cancel a subscription).')
    ..writeln('  static Future<bool> openPortal({String? email}) async {')
    ..writeln('    if (portalLink.isEmpty) return false;')
    ..writeln('    final link = Uri.parse(portalLink);')
    ..writeln('    final uri = link.replace(')
    ..writeln('      queryParameters: {')
    ..writeln('        ...link.queryParameters,')
    ..writeln("        if (email != null && email.isNotEmpty) 'prefilled_email': email,")
    ..writeln('      },')
    ..writeln('    );')
    ..writeln('    return launchUrl(uri, mode: LaunchMode.externalApplication);')
    ..writeln('  }')
    ..writeln('}');
  return b.toString();
}

String _unquote(String literal) => literal
    .substring(1, literal.length - 1)
    .replaceAllMapped(RegExp(r'\\(.)'), (m) => m[1] == 'n' ? '\n' : m[1]!);

const _s = r"""('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*")""";

/// The configuration written in [source] (null when it isn't the file).
StripeConfig? readStripe(String source) {
  if (!source.contains('class StripePayments')) return null;
  final portal = RegExp('static const portalLink = $_s;').firstMatch(source);
  return StripeConfig(
    products: [
      for (final m in RegExp('StripeProduct\\($_s, $_s,\\s*$_s\\)').allMatches(source))
        StripeProduct(_unquote(m[1]!), _unquote(m[2]!), _unquote(m[3]!)),
    ],
    portalLink: portal == null ? '' : _unquote(portal[1]!),
  );
}
