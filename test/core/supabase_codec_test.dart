import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/supabase/supabase_codec.dart';

const _ffConfig = '''
String _kSupabaseUrl = 'https://abc.supabase.co';
String _kSupabaseAnonKey =
    'eyJhbGciOiJIUzI1NiJ9.test.key';
''';

const _ffTable = '''
import '../database.dart';

class OrdensDeServioTable extends SupabaseTable<OrdensDeServioRow> {
  @override
  String get tableName => 'ordens_de_servio';

  @override
  OrdensDeServioRow createRow(Map<String, dynamic> data) => OrdensDeServioRow(data);
}

class OrdensDeServioRow extends SupabaseDataRow {
  OrdensDeServioRow(Map<String, dynamic> data) : super(data);

  int get idOrdem => getField<int>('id_ordem')!;
  set idOrdem(int value) => setField<int>('id_ordem', value);

  String? get nomeCliente => getField<String>('nome_cliente');

  List<String> get fotos => getListField<String>('fotos');
}
''';

void main() {
  test('FlutterFlow config and generated tables', () {
    final cfg = findSupabaseConfig({'C:/p/lib/backend/supabase/supabase.dart': _ffConfig})!;
    expect(cfg.kind, SupabaseConfigKind.flutterFlow);
    expect(cfg.host, 'abc.supabase.co');
    expect(cfg.anonKey, 'eyJhbGciOiJIUzI1NiJ9.test.key');
    expect(cfg.maskedKey, isNot(contains('test')));

    final t = tablesFromFlutterFlow({
      'C:/p/lib/backend/supabase/database/tables/ordens_de_servio.dart': _ffTable,
    }).single;
    expect(t.name, 'ordens_de_servio');
    expect(t.className, 'OrdensDeServioTable');
    expect(t.columns.map((c) => c.name), ['id_ordem', 'nome_cliente', 'fotos']);
    expect(t.columns.first.dartType, 'int');
    expect(t.columns.first.isRequired, isTrue);
    expect(t.columns.last.dartType, 'List<String>');
    expect(flutterFlowTableClass('ordens_de_servio'), 'OrdensDeServioTable');
  });

  test('OpenAPI schema', () {
    const json = '''{"definitions": {"pagamentos": {"required": ["id"], "properties": {
      "id": {"format": "uuid", "type": "string", "description": "Note:\\nThis is a Primary Key.<pk/>"},
      "valor": {"format": "numeric", "type": "number"},
      "created_at": {"format": "timestamp with time zone", "type": "string"},
      "ativo": {"format": "boolean", "type": "boolean"}}}}}''';
    final t = tablesFromOpenApi(json, generated: {'PagamentosTable'}).single;
    expect(t.className, 'PagamentosTable');
    final id = t.columns.firstWhere((c) => c.name == 'id');
    expect(id.isPrimaryKey, isTrue);
    expect(t.columns.firstWhere((c) => c.name == 'valor').dartType, 'double');
    expect(t.columns.firstWhere((c) => c.name == 'created_at').dartType, 'DateTime');
    expect(t.columns.firstWhere((c) => c.name == 'ativo').dartType, 'bool');
  });

  test('main.dart gets Supabase.initialize', () {
    const main = '''import 'package:flutter/material.dart';

void main() {
  runApp(const MyApp());
}
''';
    final out = wireSupabaseInMain(main)!;
    expect(out, contains("import 'package:supabase_flutter/supabase_flutter.dart';"));
    expect(out, contains("import 'supabase_config.dart';"));
    expect(out, contains('Future<void> main() async {'));
    expect(out, contains('WidgetsFlutterBinding.ensureInitialized();'));
    expect(out, contains('await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);'));
    expect(wireSupabaseInMain(out), out);
    final cfg = findSupabaseConfig({
      'C:/p/lib/supabase_config.dart': supabaseConfigSource('https://x.supabase.co', 'k123'),
    })!;
    expect(cfg.kind, SupabaseConfigKind.flutteryx);
    expect(cfg.url, 'https://x.supabase.co');
  });

  test('FlutterFlow class names and Management API rows', () {
    expect(flutterFlowTableClass('ordens de serviço'), 'OrdensDeServioTable');
    expect(flutterFlowTableClass('notificaçoes'), 'NotificaoesTable');
    expect(projectRef('https://kdbg.supabase.co'), 'kdbg');
    const rows = '''[
      {"table_name": "pagamentos", "column_name": "id", "udt_name": "uuid", "is_nullable": "NO", "is_pk": true},
      {"table_name": "pagamentos", "column_name": "fotos", "udt_name": "_text", "is_nullable": "YES", "is_pk": false},
      {"table_name": "pagamentos", "column_name": "valor", "udt_name": "numeric", "is_nullable": "YES", "is_pk": false}
    ]''';
    final t = tablesFromSqlRows(rows, generated: {'PagamentosTable'}).single;
    expect(t.className, 'PagamentosTable');
    expect(t.columns.first.isPrimaryKey, isTrue);
    expect(t.columns[1].pgType, 'text[]');
    expect(t.columns[1].dartType, 'List<String>');
    expect(t.columns[2].dartType, 'double');
  });
}
