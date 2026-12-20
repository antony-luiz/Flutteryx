import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/project/web_deploy.dart';
import 'package:path/path.dart' as p;
import 'package:pointycastle/asn1.dart';
import 'package:pointycastle/export.dart';

/// A request the fake host got.
class _Req {
  _Req(this.method, this.url, this.headers, this.body);
  final String method;
  final Uri url;
  final Map<String, String> headers;
  final List<int>? body;
  dynamic get json => jsonDecode(utf8.decode(body!));
}

/// Configurações do app › Publicar: the built site sent to Netlify, Vercel
/// or Firebase Hosting (each host's API played by a fake here).
void main() {
  late Directory web;
  setUp(() {
    web = Directory.systemTemp.createTempSync('web');
    File(p.join(web.path, 'index.html')).writeAsStringSync('<html></html>');
    File(p.join(web.path, 'assets', 'a.js'))
      ..createSync(recursive: true)
      ..writeAsStringSync('x');
  });

  test('site files, names and the saved publication', () {
    final net = siteFiles(web.path, DeployHost.netlify);
    expect(net.keys, containsAll(['/index.html', '/assets/a.js', '/_redirects', '/_headers']));
    expect(utf8.decode(net['/_redirects']!), contains('/index.html   200'));
    final ver = siteFiles(web.path, DeployHost.vercel);
    expect(utf8.decode(ver['/vercel.json']!), contains('"destination":"/index.html"'));
    final wk = Directory.systemTemp.createTempSync('wk');
    File(p.join(wk.path, 'assetlinks.json')).writeAsStringSync('[]');
    expect(
      siteFiles(web.path, DeployHost.firebase, wellKnownDir: wk.path).keys,
      contains('/.well-known/assetlinks.json'),
    );
    expect(siteNameOf('Minha Loja!'), 'minha-loja');
    expect(siteNameOf('***'), 'meu-app');

    final root = Directory.systemTemp.createTempSync('pub').path;
    DeployConfig(
      host: DeployHost.vercel,
      site: 'loja',
      url: 'https://loja.vercel.app',
      at: DateTime(2026, 11, 12),
    ).write(root);
    final back = DeployConfig.read(root);
    expect(back.host, DeployHost.vercel);
    expect(back.url, 'https://loja.vercel.app');
    expect(back.at, DateTime(2026, 11, 12));
  });

  test('Netlify: creates the site, sends only what it asks for and waits', () async {
    final reqs = <_Req>[];
    final files = siteFiles(web.path, DeployHost.netlify);
    final indexSha = sha1Hex(files['/index.html']!);
    var polls = 0;
    final d = WebDeployer(
      pollEvery: Duration.zero,
      send: (m, u, h, b) async {
        reqs.add(_Req(m, u, h, b));
        final path = u.path;
        if (m == 'POST' && path == '/api/v1/sites') {
          return const DeployResponse(201, '{"id":"s1","ssl_url":"https://loja.netlify.app"}');
        }
        if (m == 'POST' && path == '/api/v1/sites/s1/deploys') {
          return DeployResponse(
            200,
            jsonEncode({
              'id': 'd1',
              'required': [indexSha],
            }),
          );
        }
        if (m == 'PUT') return const DeployResponse(200, '{}');
        if (m == 'GET') {
          polls++;
          return DeployResponse(
            200,
            jsonEncode({
              'state': polls < 2 ? 'processing' : 'ready',
              'ssl_url': 'https://loja.netlify.app',
            }),
          );
        }
        return const DeployResponse(404, 'no');
      },
    );
    final (url, id) = await d.netlify(token: 'T', site: 'loja', siteId: '', files: files);
    expect(url, 'https://loja.netlify.app');
    expect(id, 's1');
    expect(reqs.first.headers['Authorization'], 'Bearer T');
    expect(reqs.first.json, {'name': 'loja'});
    final manifest = reqs[1].json['files'] as Map;
    expect(manifest.keys, containsAll(['/index.html', '/assets/a.js', '/_redirects']));
    final puts = reqs.where((r) => r.method == 'PUT').toList();
    expect(puts.single.url.path, '/api/v1/deploys/d1/files/index.html');
  });

  test('Vercel: sends the files and makes a production deployment', () async {
    final reqs = <_Req>[];
    final d = WebDeployer(
      pollEvery: Duration.zero,
      send: (m, u, h, b) async {
        reqs.add(_Req(m, u, h, b));
        if (u.path == '/v2/files') return const DeployResponse(200, '{}');
        if (m == 'POST') {
          return const DeployResponse(200, '{"id":"dpl1","url":"loja-x.vercel.app"}');
        }
        return const DeployResponse(
          200,
          '{"readyState":"READY","url":"loja-x.vercel.app","alias":["loja.vercel.app"]}',
        );
      },
    );
    final url = await d.vercel(
      token: 'T',
      site: 'loja',
      files: siteFiles(web.path, DeployHost.vercel),
    );
    expect(url, 'https://loja.vercel.app');
    final uploads = reqs.where((r) => r.url.path == '/v2/files').toList();
    expect(uploads.length, 3);
    expect(uploads.first.headers['x-vercel-digest'], hasLength(40));
    final create = reqs.firstWhere((r) => r.url.path == '/v13/deployments');
    expect(create.json['target'], 'production');
    expect(create.json['name'], 'loja');
    expect((create.json['files'] as List).map((f) => f['file']), contains('index.html'));
  });

  test('domains: names, the bought part and what is refused', () {
    expect(apexDomain('www.loja.com.br'), 'loja.com.br');
    expect(apexDomain('app.loja.dev.br'), 'loja.dev.br');
    expect(apexDomain('www.loja.com'), 'loja.com');
    expect(apexDomain('a.b.shop.co.uk'), 'shop.co.uk');
    expect(isApexDomain('loja.com.br'), isTrue);
    expect(isApexDomain('www.loja.io'), isFalse);
    for (final ok in ['loja.com.br', 'www.loja-1.com', 'xn--ao-eka.com']) {
      expect(domainError(ok), isNull, reason: ok);
    }
    for (final bad in ['', 'loja', 'loja..com', '-a.com', 'ação.com', 'a b.com', 'x.vercel.app']) {
      expect(domainError(bad), isNotNull, reason: bad);
    }
    final r = DnsRecord('CNAME', 'www.loja.com.br.', 'x.vercel-dns.com.');
    expect((r.hostOf('loja.com.br'), r.value), ('www', 'x.vercel-dns.com'));
    expect(DnsRecord('A', 'loja.com.br', '1.1.1.1').hostOf('loja.com.br'), '@');
  });

  test('Vercel domain: added, the records to create, working, removed', () async {
    final reqs = <_Req>[];
    var pointed = false;
    final d = WebDeployer(
      send: (m, u, h, b) async {
        reqs.add(_Req(m, u, h, b));
        if (u.path.endsWith('/verify')) return const DeployResponse(400, '{}');
        if (u.path.endsWith('/config')) {
          return DeployResponse(
            200,
            jsonEncode({
              'misconfigured': !pointed,
              'recommendedIPv4': [
                {
                  'rank': 2,
                  'value': ['9.9.9.9'],
                },
                {
                  'rank': 1,
                  'value': ['216.198.79.1'],
                },
              ],
              'recommendedCNAME': [
                {'rank': 1, 'value': 'abc.vercel-dns-017.com.'},
              ],
            }),
          );
        }
        if (m == 'GET') {
          return DeployResponse(
            200,
            jsonEncode({
              'domains': [
                {'name': 'loja.vercel.app', 'apexName': 'vercel.app', 'verified': true},
                {'name': 'loja.com.br', 'apexName': 'loja.com.br', 'verified': true},
                {
                  'name': 'www.loja.com.br',
                  'apexName': 'loja.com.br',
                  'verified': pointed,
                  'verification': [
                    {'type': 'TXT', 'domain': '_vercel.loja.com.br', 'value': 'vc=1', 'reason': ''},
                  ],
                },
              ],
            }),
          );
        }
        return const DeployResponse(200, '{}');
      },
    );
    await d.addDomain(DeployHost.vercel, 'loja.com.br', key: 'T', site: 'loja');
    expect(reqs.single.url.path, '/v10/projects/loja/domains');
    expect(reqs.single.json, {'name': 'loja.com.br'});
    var list = await d.domains(DeployHost.vercel, key: 'T', site: 'loja');
    expect(
      [for (final x in list) (x.name, x.active)],
      [('loja.com.br', false), ('www.loja.com.br', false)],
    );
    expect(list[0].records, [DnsRecord('A', 'loja.com.br', '216.198.79.1')]);
    expect(list[1].records, [
      DnsRecord('TXT', '_vercel.loja.com.br', 'vc=1'),
      DnsRecord('CNAME', 'www.loja.com.br', 'abc.vercel-dns-017.com'),
    ]);
    pointed = true;
    list = await d.domains(DeployHost.vercel, key: 'T', site: 'loja');
    expect(list.every((x) => x.active && x.records.isEmpty), isTrue);
    await d.removeDomain(DeployHost.vercel, 'loja.com.br', key: 'T', site: 'loja');
    expect(
      (reqs.last.method, reqs.last.url.path),
      ('DELETE', '/v9/projects/loja/domains/loja.com.br'),
    );
  });

  test('a domain in use elsewhere or a key without access says so', () async {
    for (final (status, text) in [(409, 'já está em uso'), (403, 'não deixou')]) {
      final d = WebDeployer(send: (m, u, h, b) async => DeployResponse(status, '{}'));
      await expectLater(
        d.addDomain(DeployHost.vercel, 'loja.com', key: 'T', site: 'loja'),
        throwsA(isA<DeployException>().having((e) => e.message, 'message', contains(text))),
      );
    }
  });

  test('Netlify domain: main one and aliases, certificate once it points there', () async {
    final reqs = <_Req>[];
    var site = <String, Object?>{
      'name': 'loja',
      'ssl_url': 'https://loja.netlify.app',
      'custom_domain': null,
      'domain_aliases': <String>[],
    };
    var ips = <String, Set<String>>{
      'loja.netlify.app': {'1.1.1.1'},
    };
    final d = WebDeployer(
      lookup: (h) async => ips[h] ?? const {},
      send: (m, u, h, b) async {
        reqs.add(_Req(m, u, h, b));
        if (m == 'PATCH') site = {...site, ...(jsonDecode(utf8.decode(b!)) as Map).cast()};
        return DeployResponse(200, jsonEncode(site));
      },
    );
    Future<List<SiteDomain>> list() =>
        d.domains(DeployHost.netlify, key: 'T', site: 'loja', siteId: 's1');
    expect(await list(), isEmpty);
    for (final x in ['loja.com.br', 'www.loja.com.br']) {
      await d.addDomain(DeployHost.netlify, x, key: 'T', site: 'loja', siteId: 's1');
    }
    expect(site['custom_domain'], 'loja.com.br');
    expect(site['domain_aliases'], ['www.loja.com.br']);
    final waiting = await list();
    expect(waiting.any((x) => x.active), isFalse);
    expect(waiting[0].records, [DnsRecord('A', 'loja.com.br', '75.2.60.5')]);
    expect(waiting[1].records, [DnsRecord('CNAME', 'www.loja.com.br', 'loja.netlify.app')]);
    expect(reqs.any((r) => r.url.path.endsWith('/ssl')), isFalse);
    ips = {
      ...ips,
      'loja.com.br': {'75.2.60.5'},
      'www.loja.com.br': {'1.1.1.1'},
    };
    expect((await list()).every((x) => x.active), isTrue);
    expect(reqs.last.url.path, '/api/v1/sites/s1/ssl');
    await d.removeDomain(DeployHost.netlify, 'loja.com.br', key: 'T', site: 'loja', siteId: 's1');
    expect(site['custom_domain'], 'www.loja.com.br');
    expect(site['domain_aliases'], isEmpty);
  });

  test('Firebase domain: records to add and delete, and one removed lately', () async {
    final account = jsonEncode({
      'type': 'service_account',
      'project_id': 'minha-loja',
      'client_email': 'deploy@x',
      'private_key': _testKeyPem(),
    });
    final reqs = <_Req>[];
    final d = WebDeployer(
      send: (m, u, h, b) async {
        reqs.add(_Req(m, u, h, b));
        final s = u.toString();
        if (s.contains('oauth2')) return const DeployResponse(200, '{"access_token":"AT"}');
        if (s.endsWith('/minha-loja/sites')) return const DeployResponse(200, '{"sites":[]}');
        if (m == 'POST' && s.contains('customDomainId=')) return const DeployResponse(409, '{}');
        if (m == 'GET') {
          return DeployResponse(
            200,
            jsonEncode({
              'customDomains': [
                {
                  'name': 'projects/minha-loja/sites/minha-loja/customDomains/loja.com.br',
                  'hostState': 'HOST_MISMATCH',
                  'ownershipState': 'OWNERSHIP_MISSING',
                  'requiredDnsUpdates': {
                    'desired': [
                      {
                        'domainName': 'loja.com.br',
                        'records': [
                          {
                            'domainName': 'loja.com.br',
                            'type': 'A',
                            'rdata': '199.36.158.100',
                            'requiredAction': 'ADD',
                          },
                          {
                            'domainName': 'loja.com.br',
                            'type': 'TXT',
                            'rdata': '"hosting-site=minha-loja"',
                            'requiredAction': 'ADD',
                          },
                        ],
                      },
                    ],
                    'discovered': [
                      {
                        'domainName': 'loja.com.br',
                        'records': [
                          {'type': 'A', 'rdata': '8.8.8.8', 'requiredAction': 'REMOVE'},
                          {'type': 'CAA', 'rdata': 'x', 'requiredAction': 'NONE'},
                        ],
                      },
                    ],
                  },
                },
              ],
            }),
          );
        }
        return const DeployResponse(200, '{}');
      },
    );
    await d.addDomain(DeployHost.firebase, 'loja.com.br', key: account, site: '');
    expect(reqs.last.url.path, endsWith('/customDomains/loja.com.br:undelete'));
    final x = (await d.domains(DeployHost.firebase, key: account, site: '')).single;
    expect((x.name, x.active), ('loja.com.br', false));
    expect(x.records, [
      DnsRecord('A', 'loja.com.br', '199.36.158.100'),
      DnsRecord('TXT', 'loja.com.br', 'hosting-site=minha-loja'),
      DnsRecord('A', 'loja.com.br', '8.8.8.8', remove: true),
    ]);
  });

  test('a refused key says so', () async {
    final d = WebDeployer(send: (m, u, h, b) async => const DeployResponse(401, 'bad'));
    expect(
      () => d.vercel(
        token: 'x',
        site: 'a',
        files: {
          '/a': [1],
        },
      ),
      throwsA(isA<DeployException>().having((e) => e.message, 'message', contains('401'))),
    );
  });

  test('Firebase: signed token, version, files, finalize and release', () async {
    final pem = _testKeyPem();
    final account = jsonEncode({
      'type': 'service_account',
      'project_id': 'minha-loja',
      'client_email': 'deploy@minha-loja.iam.gserviceaccount.com',
      'private_key': pem,
      'token_uri': 'https://oauth2.googleapis.com/token',
    });
    // The JWT is signed with the key (checked with its public half).
    final sa = ServiceAccount.parse(account);
    final jwt = sa.jwt(now: DateTime(2026));
    final parts = jwt.split('.');
    expect(parts, hasLength(3));
    final claims = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
    expect(claims['iss'], 'deploy@minha-loja.iam.gserviceaccount.com');
    final verifier = RSASigner(SHA256Digest(), '0609608648016503040201')
      ..init(false, PublicKeyParameter<RSAPublicKey>(_testPublic));
    expect(
      verifier.verifySignature(
        Uint8List.fromList(utf8.encode('${parts[0]}.${parts[1]}')),
        RSASignature(base64Url.decode(base64Url.normalize(parts[2]))),
      ),
      isTrue,
    );

    final reqs = <_Req>[];
    final d = WebDeployer(
      send: (m, u, h, b) async {
        reqs.add(_Req(m, u, h, b));
        final s = u.toString();
        if (s.contains('oauth2')) return const DeployResponse(200, '{"access_token":"AT"}');
        if (s.endsWith('/projects/minha-loja/sites')) {
          return const DeployResponse(
            200,
            '{"sites":[{"name":"projects/minha-loja/sites/minha-loja","type":"DEFAULT_SITE"}]}',
          );
        }
        if (s.endsWith('/sites/minha-loja/versions')) {
          return const DeployResponse(200, '{"name":"sites/minha-loja/versions/v1"}');
        }
        if (s.contains(':populateFiles')) {
          final hashes = (jsonDecode(utf8.decode(b!))['files'] as Map).values.toList();
          return DeployResponse(
            200,
            jsonEncode({
              'uploadRequiredHashes': [hashes.first],
              'uploadUrl': 'https://upload-firebasehosting.googleapis.com/upload/sites/minha-loja/versions/v1/files',
            }),
          );
        }
        return const DeployResponse(200, '{}');
      },
    );
    final url = await d.firebase(
      serviceAccountJson: account,
      files: siteFiles(web.path, DeployHost.firebase),
    );
    expect(url, 'https://minha-loja.web.app');
    expect(reqs.first.url.host, 'oauth2.googleapis.com');
    expect(reqs[1].headers['Authorization'], 'Bearer AT');
    final version = reqs.firstWhere((r) => r.url.path.endsWith('/versions'));
    expect(jsonEncode(version.json), contains('"path":"/index.html"'));
    expect(reqs.where((r) => r.url.host.startsWith('upload-')).length, 1);
    expect(
      reqs.any((r) => r.method == 'PATCH' && r.url.query.contains('update_mask=status')),
      isTrue,
    );
    expect(reqs.last.url.path, endsWith('/sites/minha-loja/releases'));
    expect(reqs.last.url.queryParameters['versionName'], 'sites/minha-loja/versions/v1');
    expect(() => ServiceAccount.parse('{"a":1}'), throwsA(isA<DeployException>()));
    // Google's keys come as PKCS#8 (`BEGIN PRIVATE KEY`): same signature.
    final pkcs1 = base64.decode(pem.split('\n')[1]);
    final pkcs8 = ASN1Sequence(
      elements: [
        ASN1Integer(BigInt.zero),
        ASN1Sequence(elements: [ASN1ObjectIdentifier.fromName('rsaEncryption'), ASN1Null()]),
        ASN1OctetString(octets: Uint8List.fromList(pkcs1)),
      ],
    ).encode();
    final pem8 =
        '-----BEGIN PRIVATE KEY-----\n${base64.encode(pkcs8)}\n-----END PRIVATE KEY-----\n';
    expect(rsaSha256Sign(pem8, [1, 2, 3]), rsaSha256Sign(pem, [1, 2, 3]));
  });
}

String sha1Hex(List<int> b) {
  final d = SHA1Digest();
  return d.process(Uint8List.fromList(b)).map((x) => x.toRadixString(16).padLeft(2, '0')).join();
}

late RSAPublicKey _testPublic;

/// A fresh RSA key as a PKCS#1 PEM (the signer reads PKCS#1 and PKCS#8).
String _testKeyPem() {
  final rnd = FortunaRandom()..seed(KeyParameter(Uint8List.fromList(List.generate(32, (i) => i))));
  final gen = RSAKeyGenerator()
    ..init(ParametersWithRandom(RSAKeyGeneratorParameters(BigInt.from(65537), 1024, 64), rnd));
  final pair = gen.generateKeyPair();
  final priv = pair.privateKey;
  _testPublic = pair.publicKey;
  final seq = ASN1Sequence(
    elements: [
      ASN1Integer(BigInt.zero),
      ASN1Integer(priv.modulus),
      ASN1Integer(_testPublic.exponent),
      ASN1Integer(priv.privateExponent),
      ASN1Integer(priv.p),
      ASN1Integer(priv.q),
      ASN1Integer(priv.privateExponent! % (priv.p! - BigInt.one)),
      ASN1Integer(priv.privateExponent! % (priv.q! - BigInt.one)),
      ASN1Integer(priv.q!.modInverse(priv.p!)),
    ],
  );
  final der = seq.encode();
  return '-----BEGIN RSA PRIVATE KEY-----\n${base64.encode(der)}\n-----END RSA PRIVATE KEY-----\n';
}
