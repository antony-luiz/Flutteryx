import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:pointycastle/asn1.dart';
import 'package:pointycastle/export.dart'
    show PrivateKeyParameter, RSAPrivateKey, RSASigner, SHA256Digest;

import '../../app/i18n.dart';

/// Where "Publicar" sends the site (`build/web`) in one click.
enum DeployHost { firebase, netlify, vercel }

extension DeployHostX on DeployHost {
  String get label => switch (this) {
    DeployHost.firebase => 'Firebase Hosting',
    DeployHost.netlify => 'Netlify',
    DeployHost.vercel => 'Vercel',
  };

  /// The page where the person gets what [DeployHost] needs to log in.
  String get keyPage => switch (this) {
    DeployHost.firebase =>
      'https://console.firebase.google.com/project/_/settings/serviceaccounts/adminsdk',
    DeployHost.netlify => 'https://app.netlify.com/user/applications#personal-access-tokens',
    DeployHost.vercel => 'https://vercel.com/account/tokens',
  };

  /// The host's own page to set the domain of [site] (Firebase: the project
  /// id; empty: not published yet).
  String domainPage(String site) => switch (this) {
    DeployHost.firebase => 'https://console.firebase.google.com/project/$site/hosting/sites',
    DeployHost.netlify when site.isEmpty => 'https://app.netlify.com',
    DeployHost.netlify => 'https://app.netlify.com/projects/$site/domain-management',
    // Vercel asks which team and project, then opens its Domains page.
    DeployHost.vercel =>
      'https://vercel.com/d?to=${Uri.encodeQueryComponent('/[team]/[project]/settings/domains')}',
  };
}

/// What the project remembers of its last publication
/// (`.flutteryx/publish.json`; no secret: the keys stay in the computer).
class DeployConfig {
  const DeployConfig({this.host, this.site = '', this.siteId = '', this.url = '', this.at});

  final DeployHost? host;

  /// Site name chosen (`meu-app` → meu-app.netlify.app).
  final String site;

  /// The host's id of the site (Netlify), to publish to the same one again.
  final String siteId;

  /// Address of the last publication.
  final String url;
  final DateTime? at;

  static const file = '.flutteryx/publish.json';

  static DeployConfig read(String root) {
    try {
      final f = File(p.join(root, file));
      if (!f.existsSync()) return const DeployConfig();
      final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      return DeployConfig(
        host: DeployHost.values.where((h) => h.name == j['host']).firstOrNull,
        site: '${j['site'] ?? ''}',
        siteId: '${j['siteId'] ?? ''}',
        url: '${j['url'] ?? ''}',
        at: DateTime.tryParse('${j['at'] ?? ''}'),
      );
    } catch (_) {
      return const DeployConfig();
    }
  }

  void write(String root) {
    final f = File(p.join(root, file))..parent.createSync(recursive: true);
    f.writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert({
        'host': host?.name,
        'site': site,
        'siteId': siteId,
        'url': url,
        'at': at?.toIso8601String(),
      }),
    );
  }
}

/// A site name the hosts accept: lowercase letters, digits and dashes.
String siteNameOf(String name) {
  final s = name
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return s.isEmpty ? 'meu-app' : (s.length > 50 ? s.substring(0, 50) : s);
}

/// The Apple file of universal links (served as JSON).
const _aasa = '/.well-known/apple-app-site-association';

/// The files of the built site (`/index.html` → bytes), plus the file each
/// host reads to send every address to the app (pages opened by a link).
/// [wellKnownDir] (the project's `web/.well-known`) goes along too: the
/// files that let the app open the site's links (Links diretos).
Map<String, List<int>> siteFiles(String webDir, DeployHost host, {String? wellKnownDir}) {
  final out = <String, List<int>>{};
  void add(String dir, String prefix) {
    final d = Directory(dir);
    if (!d.existsSync()) return;
    for (final f in d.listSync(recursive: true).whereType<File>()) {
      final rel = '$prefix/${p.relative(f.path, from: dir).replaceAll('\\', '/')}';
      out.putIfAbsent(rel, f.readAsBytesSync);
    }
  }

  add(webDir, '');
  if (wellKnownDir != null) add(wellKnownDir, '/.well-known');
  switch (host) {
    case DeployHost.netlify:
      out.putIfAbsent('/_redirects', () => utf8.encode('/*    /index.html   200\n'));
      out.putIfAbsent('/_headers', () => utf8.encode('$_aasa\n  Content-Type: application/json\n'));
    case DeployHost.vercel:
      out.putIfAbsent(
        '/vercel.json',
        () => utf8.encode(
          '${jsonEncode({
            'rewrites': [
              {'source': '/(.*)', 'destination': '/index.html'},
            ],
            'headers': [
              {
                'source': _aasa,
                'headers': [
                  {'key': 'Content-Type', 'value': 'application/json'},
                ],
              },
            ],
          })}\n',
        ),
      );
    case DeployHost.firebase:
      break; // the rewrite goes in the version's config
  }
  return out;
}

class DeployException implements Exception {
  DeployException(this.message, {this.status});
  final String message;

  /// The HTTP status the host answered, when that was it.
  final int? status;
  @override
  String toString() => message;
}

/// An HTTP answer (status and body).
class DeployResponse {
  const DeployResponse(this.status, this.body);
  final int status;
  final String body;
  dynamic get json => body.isEmpty ? null : jsonDecode(body);
}

/// Sends one request; replaced in tests.
typedef DeploySend = Future<DeployResponse> Function(
  String method,
  Uri url,
  Map<String, String> headers,
  List<int>? body,
);

Future<DeployResponse> httpSend(
  String method,
  Uri url,
  Map<String, String> headers,
  List<int>? body,
) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 30);
  try {
    final req = await client.openUrl(method, url);
    headers.forEach(req.headers.set);
    if (body != null) {
      req.contentLength = body.length;
      req.add(body);
    }
    final res = await req.close().timeout(const Duration(minutes: 3));
    final text = await res.transform(utf8.decoder).join();
    return DeployResponse(res.statusCode, text);
  } finally {
    client.close(force: true);
  }
}

/// Publishes a built web app to a host; each method returns the address.
class WebDeployer {
  WebDeployer({
    DeploySend? send,
    this.onStep,
    this.pollEvery = const Duration(seconds: 2),
    Future<Set<String>> Function(String host)? lookup,
  }) : _send = send ?? httpSend,
       _lookup = lookup ?? lookupIps;

  final DeploySend _send;

  /// The IPv4 addresses a name points to; replaced in tests.
  final Future<Set<String>> Function(String host) _lookup;

  /// Progress, said to the person ("Enviando 12 arquivo(s)…").
  final void Function(String step)? onStep;
  final Duration pollEvery;

  void _say(String s) => onStep?.call(s);

  Future<dynamic> _call(
    String method,
    String url, {
    required String token,
    Object? json,
    List<int>? bytes,
    Map<String, String> headers = const {},
  }) async {
    final body = bytes ?? (json == null ? null : utf8.encode(jsonEncode(json)));
    final res = await _send(method, Uri.parse(url), {
      'Authorization': 'Bearer $token',
      if (json != null) 'Content-Type': 'application/json',
      if (bytes != null) 'Content-Type': 'application/octet-stream',
      ...headers,
    }, body);
    if (res.status == 401 || res.status == 403) {
      throw DeployException(
        trf('O acesso foi recusado ({0}). Confira a chave em Publicar › Conta.', [res.status]),
        status: res.status,
      );
    }
    if (res.status < 200 || res.status >= 300) {
      throw DeployException(
        trf('O serviço respondeu {0}: {1}', [res.status, _short(res.body)]),
        status: res.status,
      );
    }
    return res.json;
  }

  static String _short(String s) => s.length > 300 ? '${s.substring(0, 300)}…' : s;

  // ---------------------------------------------------------------- Netlify

  /// Netlify: creates the site the first time ([siteId] empty), sends only
  /// the files it doesn't have yet and waits until the site is live.
  /// Returns (address, site id).
  Future<(String, String)> netlify({
    required String token,
    required String site,
    required String siteId,
    required Map<String, List<int>> files,
  }) async {
    const api = 'https://api.netlify.com/api/v1';
    var id = siteId;
    var url = '';
    if (id.isEmpty) {
      _say(tr('Criando o site no Netlify…'));
      dynamic created;
      try {
        created = await _call('POST', '$api/sites', token: token, json: {'name': site});
      } on DeployException {
        // The name is taken: Netlify picks one.
        created = await _call('POST', '$api/sites', token: token, json: <String, Object>{});
      }
      id = '${created['id']}';
      url = '${created['ssl_url'] ?? created['url'] ?? ''}';
    }
    final digests = {for (final e in files.entries) e.key: sha1.convert(e.value).toString()};
    final deploy = await _call(
      'POST',
      '$api/sites/$id/deploys',
      token: token,
      json: {'files': digests},
    );
    final deployId = '${deploy['id']}';
    final required = {...(deploy['required'] as List? ?? const []).map((x) => '$x')};
    final send = files.entries.where((e) => required.contains(digests[e.key])).toList();
    for (final (i, e) in send.indexed) {
      _say(trf('Enviando {0} de {1} arquivo(s)…', [i + 1, send.length]));
      final path = e.key.split('/').map(Uri.encodeComponent).join('/');
      await _call('PUT', '$api/deploys/$deployId/files$path', token: token, bytes: e.value);
    }
    _say(tr('Publicando…'));
    for (var i = 0; i < 90; i++) {
      final d = await _call('GET', '$api/deploys/$deployId', token: token);
      final state = '${d['state']}';
      if (state == 'ready') {
        url = '${d['ssl_url'] ?? d['url'] ?? url}';
        return (url, id);
      }
      if (state == 'error') {
        throw DeployException(trf('O Netlify não publicou: {0}', [d['error_message'] ?? '']));
      }
      await Future<void>.delayed(pollEvery);
    }
    throw DeployException(tr('O Netlify demorou demais para publicar. Tente de novo.'));
  }

  // ----------------------------------------------------------------- Vercel

  /// Vercel: sends the files, creates a production deployment of the
  /// project [site] (created the first time) and waits until it is live.
  Future<String> vercel({
    required String token,
    required String site,
    required Map<String, List<int>> files,
  }) async {
    const api = 'https://api.vercel.com';
    final list = <Map<String, Object>>[];
    var i = 0;
    for (final e in files.entries) {
      i++;
      _say(trf('Enviando {0} de {1} arquivo(s)…', [i, files.length]));
      final sha = sha1.convert(e.value).toString();
      await _call(
        'POST',
        '$api/v2/files',
        token: token,
        bytes: e.value,
        headers: {'x-vercel-digest': sha},
      );
      list.add({'file': e.key.substring(1), 'sha': sha, 'size': e.value.length});
    }
    _say(tr('Publicando…'));
    final d = await _call(
      'POST',
      '$api/v13/deployments?skipAutoDetectionConfirmation=1',
      token: token,
      json: {
        'name': site,
        'files': list,
        'target': 'production',
        'projectSettings': {'framework': null},
      },
    );
    final id = '${d['id']}';
    for (var n = 0; n < 90; n++) {
      final s = await _call('GET', '$api/v13/deployments/$id', token: token);
      final state = '${s['readyState'] ?? s['status']}';
      if (state == 'READY') {
        final aliases = (s['alias'] as List? ?? const []).map((x) => '$x').toList();
        // The project's address (`site.vercel.app`) before the deployment's own.
        final best =
            aliases.where((a) => a.startsWith('$site.')).firstOrNull ?? aliases.firstOrNull;
        return 'https://${best ?? s['url']}';
      }
      if (state == 'ERROR' || state == 'CANCELED') {
        throw DeployException(trf('A Vercel não publicou: {0}', [s['errorMessage'] ?? state]));
      }
      await Future<void>.delayed(pollEvery);
    }
    throw DeployException(tr('A Vercel demorou demais para publicar. Tente de novo.'));
  }

  // --------------------------------------------------------------- Firebase

  /// Firebase Hosting with a service account key (the JSON downloaded from
  /// the console): a new version with only the missing files, finalized and
  /// released on the project's default site.
  Future<String> firebase({
    required String serviceAccountJson,
    required Map<String, List<int>> files,
    DateTime? now,
  }) async {
    final account = ServiceAccount.parse(serviceAccountJson);
    _say(tr('Entrando no Firebase…'));
    final token = await googleAccessToken(account, now: now);
    const api = _firebaseApi;
    final site = await _firebaseSite(account, token);
    final version = await _call(
      'POST',
      '$api/sites/$site/versions',
      token: token,
      json: {
        'config': {
          'rewrites': [
            {'glob': '**', 'path': '/index.html'},
          ],
          'headers': [
            {
              'glob': _aasa,
              'headers': {'Content-Type': 'application/json'},
            },
          ],
        },
      },
    );
    final versionName = '${version['name']}';
    final gz = {for (final e in files.entries) e.key: GZipCodec(level: 9).encode(e.value)};
    final hashes = {for (final e in gz.entries) e.key: sha256.convert(e.value).toString()};
    final required = <String>{};
    var uploadUrl = '';
    final keys = hashes.keys.toList();
    for (var i = 0; i < keys.length; i += 1000) {
      final chunk = {for (final k in keys.skip(i).take(1000)) k: hashes[k]};
      final r = await _call(
        'POST',
        '$api/$versionName:populateFiles',
        token: token,
        json: {'files': chunk},
      );
      required.addAll((r['uploadRequiredHashes'] as List? ?? const []).map((x) => '$x'));
      uploadUrl = '${r['uploadUrl'] ?? uploadUrl}';
    }
    final send = gz.entries.where((e) => required.contains(hashes[e.key])).toList();
    for (final (i, e) in send.indexed) {
      _say(trf('Enviando {0} de {1} arquivo(s)…', [i + 1, send.length]));
      await _call('POST', '$uploadUrl/${hashes[e.key]}', token: token, bytes: e.value);
    }
    _say(tr('Publicando…'));
    await _call(
      'PATCH',
      '$api/$versionName?update_mask=status',
      token: token,
      json: {'status': 'FINALIZED'},
    );
    await _call('POST', '$api/sites/$site/releases?versionName=$versionName', token: token);
    return 'https://$site.web.app';
  }

  static const _firebaseApi = 'https://firebasehosting.googleapis.com/v1beta1';

  /// The project's default site.
  Future<String> _firebaseSite(ServiceAccount account, String token) async {
    final sites = await _call(
      'GET',
      '$_firebaseApi/projects/${account.projectId}/sites',
      token: token,
    );
    final list = (sites?['sites'] as List? ?? const []).cast<Map<String, dynamic>>();
    final def = list.where((s) => s['type'] == 'DEFAULT_SITE').firstOrNull ?? list.firstOrNull;
    return def == null ? account.projectId : '${def['name']}'.split('/').last;
  }

  // ---------------------------------------------------------------- Domains

  static const _vercelApi = 'https://api.vercel.com';
  static const _netlifyApi = 'https://api.netlify.com/api/v1';

  /// The person's own domains on the published site, each with the DNS
  /// records still missing. [key]: the token, or Firebase's service account.
  Future<List<SiteDomain>> domains(
    DeployHost host, {
    required String key,
    required String site,
    String siteId = '',
  }) async {
    switch (host) {
      case DeployHost.vercel:
        final r = await _call('GET', '$_vercelApi/v9/projects/$site/domains', token: key);
        return [
          for (final d in (r['domains'] as List? ?? const []).cast<Map<String, dynamic>>())
            if (!'${d['name']}'.endsWith('.vercel.app')) await _vercelDomain(d, site, key),
        ];
      case DeployHost.netlify:
        final s = await _call('GET', '$_netlifyApi/sites/$siteId', token: key);
        final names = _netlifyDomains(s);
        if (names.isEmpty) return const [];
        final own = '${s['name']}.netlify.app';
        final ips = {_netlifyIp, ...await _lookup(own)};
        final out = [
          for (final n in names)
            SiteDomain(
              n,
              active: (await _lookup(n)).any(ips.contains),
              records: [
                isApexDomain(n) ? DnsRecord('A', n, _netlifyIp) : DnsRecord('CNAME', n, own),
              ],
            ),
        ];
        // The domain points here and has no certificate yet: ask for it.
        if (out.first.active && s['ssl_url'] != 'https://${names.first}') {
          try {
            await _call('POST', '$_netlifyApi/sites/$siteId/ssl', token: key);
          } on DeployException {
            // Netlify also makes it by itself, later.
          }
        }
        return out;
      case DeployHost.firebase:
        final (token, parent) = await _firebaseParent(key);
        final r = await _call(
          'GET',
          '$_firebaseApi/$parent/customDomains?pageSize=100',
          token: token,
        );
        return [
          for (final d in (r?['customDomains'] as List? ?? const []).cast<Map<String, dynamic>>())
            _firebaseDomain(d),
        ];
    }
  }

  /// Puts [domain] on the published site.
  Future<void> addDomain(
    DeployHost host,
    String domain, {
    required String key,
    required String site,
    String siteId = '',
  }) => _changingDomain(host, domain, () async {
    switch (host) {
      case DeployHost.vercel:
        await _call(
          'POST',
          '$_vercelApi/v10/projects/$site/domains',
          token: key,
          json: {'name': domain},
        );
      case DeployHost.netlify:
        final s = await _call('GET', '$_netlifyApi/sites/$siteId', token: key);
        await _netlifySetDomains(siteId, key, {..._netlifyDomains(s), domain}.toList());
      case DeployHost.firebase:
        final (token, parent) = await _firebaseParent(key);
        final all = '$_firebaseApi/$parent/customDomains';
        try {
          await _call(
            'POST',
            '$all?customDomainId=$domain',
            token: token,
            json: <String, Object>{},
          );
        } on DeployException catch (e) {
          if (e.status != 409) rethrow;
          // Removed less than 30 days ago: Firebase still keeps it.
          await _call('POST', '$all/$domain:undelete', token: token, json: <String, Object>{});
        }
    }
  });

  /// Takes [domain] off the published site.
  Future<void> removeDomain(
    DeployHost host,
    String domain, {
    required String key,
    required String site,
    String siteId = '',
  }) => _changingDomain(host, domain, () async {
    switch (host) {
      case DeployHost.vercel:
        await _call('DELETE', '$_vercelApi/v9/projects/$site/domains/$domain', token: key);
      case DeployHost.netlify:
        final s = await _call('GET', '$_netlifyApi/sites/$siteId', token: key);
        await _netlifySetDomains(siteId, key, _netlifyDomains(s)..remove(domain));
      case DeployHost.firebase:
        final (token, parent) = await _firebaseParent(key);
        await _call('DELETE', '$_firebaseApi/$parent/customDomains/$domain', token: token);
    }
  });

  /// [job], with the usual refusals said plainly.
  Future<void> _changingDomain(DeployHost host, String domain, Future<void> Function() job) async {
    try {
      await job();
    } on DeployException catch (e) {
      throw switch (e.status) {
        401 || 403 => DeployException(
          trf(
            '{0} não deixou mudar o domínio com essa chave. Configure direto no site da plataforma.',
            [host.label],
          ),
          status: e.status,
        ),
        409 => DeployException(
          trf('{0} já está em uso em outro site ou conta ({1}). Tire de lá primeiro.', [
            domain,
            host.label,
          ]),
          status: e.status,
        ),
        _ => e,
      };
    }
  }

  Future<SiteDomain> _vercelDomain(Map<String, dynamic> d, String site, String token) async {
    final name = '${d['name']}';
    var verified = d['verified'] == true;
    if (!verified) {
      try {
        final v = await _call(
          'POST',
          '$_vercelApi/v9/projects/$site/domains/$name/verify',
          token: token,
        );
        verified = v['verified'] == true;
      } on DeployException {
        // The TXT record is not there yet.
      }
    }
    final cfg = await _call('GET', '$_vercelApi/v6/domains/$name/config', token: token);
    final pointed = cfg['misconfigured'] == false;
    // The preferred value is the one with the lowest rank.
    Object? best(String key) {
      final l = [...(cfg[key] as List? ?? const []).cast<Map<String, dynamic>>()]
        ..sort((a, b) => (a['rank'] as num).compareTo(b['rank'] as num));
      final v = l.firstOrNull?['value'];
      return v is List ? v.firstOrNull : v;
    }

    return SiteDomain(
      name,
      active: verified && pointed,
      records: [
        if (!verified)
          for (final v in (d['verification'] as List? ?? const []).cast<Map<String, dynamic>>())
            DnsRecord('${v['type']}', '${v['domain']}', '${v['value']}'),
        if (!pointed)
          name == d['apexName']
              ? DnsRecord('A', name, '${best('recommendedIPv4') ?? '76.76.21.21'}')
              : DnsRecord('CNAME', name, '${best('recommendedCNAME') ?? 'cname.vercel-dns.com'}'),
      ],
      apex: '${d['apexName']}',
    );
  }

  /// Netlify's address for domains without `www` (its load balancer).
  static const _netlifyIp = '75.2.60.5';

  static List<String> _netlifyDomains(dynamic site) => [
    if ('${site['custom_domain'] ?? ''}'.isNotEmpty) '${site['custom_domain']}',
    for (final a in site['domain_aliases'] as List? ?? const [])
      if (a != site['custom_domain']) '$a',
  ];

  /// The first is the main one, the others are aliases.
  Future<void> _netlifySetDomains(String siteId, String token, List<String> names) => _call(
    'PATCH',
    '$_netlifyApi/sites/$siteId',
    token: token,
    json: {'custom_domain': names.firstOrNull, 'domain_aliases': names.skip(1).toList()},
  );

  Future<(String, String)> _firebaseParent(String serviceAccountJson) async {
    final account = ServiceAccount.parse(serviceAccountJson);
    final token = await googleAccessToken(account);
    final site = await _firebaseSite(account, token);
    return (token, 'projects/${account.projectId}/sites/$site');
  }

  static SiteDomain _firebaseDomain(Map<String, dynamic> d) {
    final dns = d['requiredDnsUpdates'] as Map<String, dynamic>? ?? const {};
    final records = <DnsRecord>[
      for (final set in [...?dns['desired'] as List?, ...?dns['discovered'] as List?])
        for (final r in (set['records'] as List? ?? const []).cast<Map<String, dynamic>>())
          if (r['requiredAction'] == 'ADD' || r['requiredAction'] == 'REMOVE')
            DnsRecord(
              '${r['type']}',
              '${r['domainName'] ?? set['domainName']}',
              '${r['rdata']}'.replaceAll('"', ''),
              remove: r['requiredAction'] == 'REMOVE',
            ),
    ];
    return SiteDomain(
      '${d['name']}'.split('/').last,
      active: d['hostState'] == 'HOST_ACTIVE' && d['ownershipState'] == 'OWNERSHIP_ACTIVE',
      records: records.toSet().toList(),
    );
  }

  /// An OAuth access token for [account] (JWT signed with its key).
  Future<String> googleAccessToken(ServiceAccount account, {DateTime? now}) async {
    final res = await _send(
      'POST',
      Uri.parse(account.tokenUri),
      {'Content-Type': 'application/x-www-form-urlencoded'},
      utf8.encode(
        'grant_type=${Uri.encodeQueryComponent('urn:ietf:params:oauth:grant-type:jwt-bearer')}'
        '&assertion=${account.jwt(now: now)}',
      ),
    );
    if (res.status != 200) {
      throw DeployException(
        trf('O Google recusou a chave da conta de serviço ({0}): {1}', [
          res.status,
          _short(res.body),
        ]),
      );
    }
    return '${res.json['access_token']}';
  }
}

/// A DNS record to create where the domain was bought ([remove]: to delete).
class DnsRecord {
  DnsRecord(this.type, String name, String value, {this.remove = false})
    : name = _noDot(name),
      value = _noDot(value);

  final String type;

  /// Full name (`www.loja.com.br`).
  final String name;
  final String value;
  final bool remove;

  static String _noDot(String s) => s.endsWith('.') ? s.substring(0, s.length - 1) : s;

  /// What goes in the "name" field of the DNS page: `www`, or `@` for the
  /// domain itself.
  String hostOf(String apex) => name == apex
      ? '@'
      : name.endsWith('.$apex')
      ? name.substring(0, name.length - apex.length - 1)
      : name;

  @override
  bool operator ==(Object other) =>
      other is DnsRecord &&
      (other.type, other.name, other.value, other.remove) == (type, name, value, remove);

  @override
  int get hashCode => Object.hash(type, name, value, remove);
}

/// A domain of the person on the published site.
class SiteDomain {
  SiteDomain(this.name, {required this.active, this.records = const [], String? apex})
    : apex = apex ?? apexDomain(name);

  final String name;

  /// The part that was bought (`loja.com.br`).
  final String apex;

  /// It already opens the site.
  final bool active;

  /// The DNS records it needs.
  final List<DnsRecord> records;
}

/// `www.loja.com.br` → `loja.com.br`.
String apexDomain(String domain) {
  final parts = domain.split('.');
  if (parts.length <= 2) return domain;
  const second = {'com', 'net', 'org', 'gov', 'edu', 'co', 'ac', 'or', 'ne', 'go'};
  // `.br` domains are always sold under a category (`.com.br`, `.dev.br`…).
  final two =
      parts.last == 'br' || (parts.last.length == 2 && second.contains(parts[parts.length - 2]));
  return parts.skip(parts.length - (two ? 3 : 2)).join('.');
}

bool isApexDomain(String domain) => apexDomain(domain) == domain;

/// What is wrong with a domain typed by the person, or null.
String? domainError(String domain) {
  if (!RegExp(r'^([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}$').hasMatch(domain)) {
    return tr('Escreva um domínio como seusite.com.br ou www.seusite.com.br, sem acentos.');
  }
  if (RegExp(r'\.(vercel\.app|netlify\.app|web\.app|firebaseapp\.com)$').hasMatch(domain)) {
    return tr('Esse é o endereço gratuito da plataforma. Use um domínio seu.');
  }
  return null;
}

/// The IPv4 addresses [host] points to (none when it does not exist).
Future<Set<String>> lookupIps(String host) async {
  try {
    final l = await InternetAddress.lookup(
      host,
      type: InternetAddressType.IPv4,
    ).timeout(const Duration(seconds: 10));
    return {for (final a in l) a.address};
  } catch (_) {
    return const {};
  }
}

/// A Google service account key (the JSON from Firebase › Configurações do
/// projeto › Contas de serviço › Gerar nova chave privada).
class ServiceAccount {
  ServiceAccount(this.projectId, this.email, this.privateKeyPem, this.tokenUri);

  final String projectId;
  final String email;
  final String privateKeyPem;
  final String tokenUri;

  static ServiceAccount parse(String json) {
    try {
      final j = jsonDecode(json) as Map<String, dynamic>;
      if (j['type'] != 'service_account' || j['private_key'] == null) throw const FormatException();
      return ServiceAccount(
        '${j['project_id']}',
        '${j['client_email']}',
        '${j['private_key']}',
        '${j['token_uri'] ?? 'https://oauth2.googleapis.com/token'}',
      );
    } catch (_) {
      throw DeployException(
        tr('Esse arquivo não é uma chave de conta de serviço do Firebase (JSON).'),
      );
    }
  }

  static String _b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

  /// The signed assertion asking for a Firebase Hosting token.
  String jwt({DateTime? now}) {
    final iat = (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
    final head = _b64(utf8.encode(jsonEncode({'alg': 'RS256', 'typ': 'JWT'})));
    final claims = _b64(
      utf8.encode(
        jsonEncode({
          'iss': email,
          'scope':
              'https://www.googleapis.com/auth/firebase.hosting '
              'https://www.googleapis.com/auth/cloud-platform',
          'aud': tokenUri,
          'iat': iat,
          'exp': iat + 3600,
        }),
      ),
    );
    final signed = '$head.$claims';
    return '$signed.${_b64(rsaSha256Sign(privateKeyPem, utf8.encode(signed)))}';
  }
}

/// RS256 signature of [data] with a PKCS#8 (or PKCS#1) PEM private key.
Uint8List rsaSha256Sign(String pem, List<int> data) {
  final body = pem
      .replaceAll(RegExp(r'-----[A-Z ]+-----'), '')
      .replaceAll(RegExp(r'\s+'), '')
      .replaceAll(r'\n', '');
  var der = base64.decode(body);
  var seq = ASN1Parser(der).nextObject() as ASN1Sequence;
  // PKCS#8 wraps the PKCS#1 key in an octet string.
  if (seq.elements!.length == 3 && seq.elements![2] is ASN1OctetString) {
    der = (seq.elements![2] as ASN1OctetString).octets!;
    seq = ASN1Parser(der).nextObject() as ASN1Sequence;
  }
  BigInt n(int i) => (seq.elements![i] as ASN1Integer).integer!;
  final key = RSAPrivateKey(n(1), n(3), n(4), n(5));
  final signer = RSASigner(SHA256Digest(), '0609608648016503040201')
    ..init(true, PrivateKeyParameter<RSAPrivateKey>(key));
  return signer.generateSignature(Uint8List.fromList(data)).bytes;
}
