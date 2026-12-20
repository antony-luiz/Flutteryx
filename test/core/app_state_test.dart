import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/app_state/app_state_codec.dart';
import 'package:flutterloom/core/parser/dart_parser.dart';

/// Trimmed copy of a FlutterFlow-generated app_state.dart.
const _src = r'''
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class FFAppState extends ChangeNotifier {
  static FFAppState _instance = FFAppState._internal();

  factory FFAppState() {
    return _instance;
  }

  FFAppState._internal();

  Future initializePersistedState() async {
    secureStorage = FlutterSecureStorage();
    await _safeInitAsync(() async {
      _nomeLOJA = await secureStorage.getString('ff_nomeLOJA') ?? _nomeLOJA;
    });
  }

  void update(VoidCallback callback) {
    callback();
    notifyListeners();
  }

  late FlutterSecureStorage secureStorage;

  String _versaoQUERY = '6.28';
  String get versaoQUERY => _versaoQUERY;
  set versaoQUERY(String value) {
    _versaoQUERY = value;
  }

  bool _isConnected = true;
  bool get isConnected => _isConnected;
  set isConnected(bool value) {
    _isConnected = value;
  }

  String _nomeLOJA = 'DeviceDoc';
  String get nomeLOJA => _nomeLOJA;
  set nomeLOJA(String value) {
    _nomeLOJA = value;
    secureStorage.setString('ff_nomeLOJA', value);
  }

  void deleteNomeLOJA({bool resetState = false}) {
    if (resetState) {
      _nomeLOJA = 'DeviceDoc';
    }
    secureStorage.delete(key: 'ff_nomeLOJA');
  }

  List<String> _adbREBOOT = ['adb reboot'];
  List<String> get adbREBOOT => _adbREBOOT;
  set adbREBOOT(List<String> value) {
    _adbREBOOT = value;
  }

  void addToAdbREBOOT(String value) {
    adbREBOOT.add(value);
  }
}
''';

void main() {
  final f = AppStateFile.parse(_src)!;

  test('reads variables, types, defaults and persistence', () {
    expect(f.vars.map((v) => v.name), ['versaoQUERY', 'isConnected', 'nomeLOJA', 'adbREBOOT']);
    expect(f.byName('versaoQUERY')!.defaultSource, "'6.28'");
    expect(f.byName('isConnected')!.type, 'bool');
    expect(f.byName('nomeLOJA')!.persisted, isTrue);
    expect(f.byName('versaoQUERY')!.persisted, isFalse);
    expect(f.byName('adbREBOOT')!.isList, isTrue);
    expect(f.storageName, 'secureStorage');
  });

  test('setDefault also updates the reset value', () {
    final out = f.setDefault('nomeLOJA', "'Loja X'");
    expect(out, contains("String _nomeLOJA = 'Loja X';"));
    expect(out, contains("_nomeLOJA = 'Loja X';\n    }"));
    expect(parseDartFile('a.dart', out).hasErrors, isFalse);
  });

  test('remove deletes field, accessors, helpers and init block', () {
    final out = f.remove('nomeLOJA');
    expect(out, isNot(contains('nomeLOJA')));
    expect(out, contains('_versaoQUERY'));
    expect(parseDartFile('a.dart', out).hasErrors, isFalse);
    final out2 = AppStateFile.parse(out)!.remove('adbREBOOT');
    expect(out2, isNot(contains('adbREBOOT')));
    expect(parseDartFile('a.dart', out2).hasErrors, isFalse);
  });

  test('add creates accessors and persistence', () {
    final out = f.add('contador', 'int', '0', persisted: true);
    final g = AppStateFile.parse(out)!;
    expect(g.byName('contador')!.persisted, isTrue);
    expect(out, contains("secureStorage.setInt('ff_contador', value);"));
    expect(out, contains("_contador = await secureStorage.getInt('ff_contador') ?? _contador;"));
    expect(parseDartFile('a.dart', out).hasErrors, isFalse);
    final out2 = g.add('itens', 'List<String>', "['a']");
    expect(out2, contains('void addToItens(String value)'));
    expect(parseDartFile('a.dart', out2).hasErrors, isFalse);
    expect(() => g.add('contador', 'int', '1'), throwsArgumentError);
  });

  test('usages across files', () {
    final u = appStateUsages({
      'a.dart': 'Text(FFAppState().nomeLOJA); FFAppState().nomeLOJAx;',
      'b.dart': 'nada',
    }, 'nomeLOJA');
    expect(u, {'a.dart': 1});
  });
}
