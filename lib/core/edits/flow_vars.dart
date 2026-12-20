import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';

import '../../app/i18n.dart';
import 'action_outputs.dart' show actionOutputMarker;

/// Where a value offered in the action editor comes from.
enum VarGroup {
  // Listed first in the value pickers.
  item('Item da lista'),
  output('Saídas de ações'),
  query('Consultas ao banco'),
  api('Respostas de API'),
  auth('Usuário autenticado'),
  widget('Estado dos widgets'),
  appState('Estado do app'),
  page('Estado da página'),
  param('Parâmetros da página'),
  componentParam('Parâmetros do componente'),
  global('Valores globais'),
  function('Funções personalizadas');

  const VarGroup(this._label);
  final String _label;
  String get label => tr(_label);
}

/// A value the user can pick instead of typing code.
class FlowVar {
  const FlowVar(this.group, this.name, this.type, this.code, {this.note = '', this.sub = ''});
  final VarGroup group;
  final String name;

  /// Sub-heading inside the group (a query's table): its values are listed
  /// under it once instead of repeating it in every name.
  final String sub;

  /// `Consultas ao banco › pagamentos › valor`.
  String get label => [group.label, if (sub.isNotEmpty) sub, name].join(' › ');
  final String type;

  /// Comment above the field (an action output says where it came from).
  final String note;

  /// Dart inserted when picked (`FFAppState().x`, `functions.f(a)`).
  final String code;
}

const _notState = ['Controller', 'FocusNode', 'Model', 'Mask', 'Timer', 'Validator', 'Stream'];

/// Page state fields of a `*_model.dart` (skips controllers, focus nodes
/// and child models); fields marked as action outputs go to
/// [VarGroup.output].
List<FlowVar> pageStateVars(String modelSource) =>
    _fieldVars(modelSource, (d) => d.namePart.typeName.lexeme.endsWith('Model'), '_model.');

/// Fields of the `State` of [className] (page state of a plain Flutter page).
List<FlowVar> stateFieldVars(String source, String className) =>
    _fieldVars(source, (d) => d.extendsClause?.superclass.toSource() == 'State<$className>', '');

List<FlowVar> _fieldVars(String source, bool Function(ClassDeclaration) take, String prefix) {
  final r = parseString(content: source, throwIfDiagnostics: false);
  final out = <FlowVar>[];
  for (final d in r.unit.declarations) {
    if (d is! ClassDeclaration || !take(d)) continue;
    for (final m in d.body.members) {
      if (m is! FieldDeclaration || m.isStatic) continue;
      // `final c = TextEditingController();` has its type in the initializer.
      final init = m.fields.variables.first.initializer?.toSource() ?? '';
      final type =
          m.fields.type?.toSource() ??
          RegExp(r'^(?:const\s+|new\s+)?([A-Z]\w*)\s*\(').firstMatch(init)?[1] ??
          'var';
      // Text fields: their text (FlutterFlow "Widget State").
      if (type.contains('TextEditingController')) {
        for (final v in m.fields.variables) {
          final n = v.name.lexeme;
          // `emailTextController` → email; a plain `textController` keeps its name.
          final short = n
              .replaceFirst(RegExp(r'^_'), '')
              .replaceFirst(RegExp(r'(Text)?Controller\d*$'), '');
          out.add(
            FlowVar(
              VarGroup.widget,
              trf('Texto digitado ({0})', [
                short.isEmpty || short == 'text' ? n.replaceFirst(RegExp(r'^_'), '') : short,
              ]),
              'String',
              '$prefix$n${type.endsWith('?') ? '!' : ''}.text',
            ),
          );
        }
        continue;
      }
      // A form's key isn't a value to show (FlutterFlow's `formKey`).
      if (_notState.any(type.contains) || init.startsWith('GlobalKey')) continue;
      final note = _comments(m);
      // FlutterFlow's widget state (`// State field(s) for Calendar widget.`).
      final group = note.contains(actionOutputMarker)
          ? VarGroup.output
          : note.contains('State field(s) for')
          ? VarGroup.widget
          : VarGroup.page;
      for (final v in m.fields.variables) {
        final n = v.name.lexeme;
        if ((prefix.isNotEmpty && n.startsWith('_')) || _notState.any(n.endsWith)) continue;
        // A calendar's picked day reads as such in the pickers.
        final label = note.contains('for Calendar widget') ? '${tr('Data selecionada')} ($n)' : n;
        out.add(FlowVar(group, label, type, '$prefix$n', note: note));
      }
    }
  }
  return out;
}

/// The comments right above a declaration (a `///` doc comment before them
/// counts as the declaration's start, so read from the first real token).
String _comments(AnnotatedNode n) {
  final out = <String>[];
  Token? c = n.firstTokenAfterCommentAndMetadata.precedingComments;
  while (c != null) {
    out.add(c.lexeme);
    c = c.next;
  }
  return out.join('\n');
}

/// Top-level functions of `custom_functions.dart`, called as FlutterFlow
/// does (`functions.name(param1, param2)`).
List<FlowVar> customFunctionVars(String source) {
  final r = parseString(content: source, throwIfDiagnostics: false);
  return [
    for (final d in r.unit.declarations)
      if (d is FunctionDeclaration && !d.name.lexeme.startsWith('_'))
        FlowVar(
          VarGroup.function,
          d.name.lexeme,
          d.returnType?.toSource() ?? 'dynamic',
          'functions.${d.name.lexeme}(${[for (final p in d.functionExpression.parameters?.parameters ?? const <FormalParameter>[]) p.name?.lexeme ?? ''].join(', ')})',
        ),
  ];
}

/// [source] without the top-level function [name] (and its doc comment), or
/// null when there is no such function.
String? removeTopLevelFunction(String source, String name) {
  final r = parseString(content: source, throwIfDiagnostics: false);
  for (final d in r.unit.declarations) {
    if (d is! FunctionDeclaration || d.name.lexeme != name) continue;
    final before = source.substring(0, d.offset).trimRight();
    final after = source.substring(d.end).trimLeft();
    if (before.isEmpty) return after;
    return after.isEmpty ? '$before\n' : '$before\n\n$after';
  }
  return null;
}

/// A custom action (`lib/custom_code/actions/x.dart`) and its parameters.
class CustomActionInfo {
  const CustomActionInfo(
    this.name,
    this.params, {
    this.returnType,
    this.types = const [],
    this.named = const {},
  });
  final String name;
  final List<String> params;

  /// Declared type of each of [params] (`List<String>`, '' when untyped).
  final List<String> types;

  /// Which of [params] are named (`{required String x}`).
  final Set<String> named;

  /// Declared return type (`Future<String?>`).
  final String? returnType;
}

/// Public top-level functions of a custom action file.
List<CustomActionInfo> customActionsIn(String source) {
  final r = parseString(content: source, throwIfDiagnostics: false);
  return [
    for (final d in r.unit.declarations)
      if (d is FunctionDeclaration && !d.name.lexeme.startsWith('_'))
        CustomActionInfo(
          d.name.lexeme,
          [for (final p in _paramsOf(d)) p.name?.lexeme ?? ''],
          returnType: d.returnType?.toSource(),
          types: [for (final p in _paramsOf(d)) _paramType(p)],
          named: {
            for (final p in _paramsOf(d))
              if (p.isNamed) p.name?.lexeme ?? '',
          },
        ),
  ];
}

List<FormalParameter> _paramsOf(FunctionDeclaration d) =>
    d.functionExpression.parameters?.parameters ?? const <FormalParameter>[];

String _paramType(FormalParameter p) => p.type?.toSource() ?? '';

/// Arguments of a call split at top-level commas: `a, f(b, c), x: 1` →
/// `a`, `f(b, c)`, `x: 1`.
List<String> splitArguments(String code) {
  final out = <String>[];
  var depth = 0, start = 0;
  String? quote;
  for (var i = 0; i < code.length; i++) {
    final ch = code[i];
    if (quote != null) {
      if (ch == r'\') {
        i++;
      } else if (ch == quote) {
        quote = null;
      }
      continue;
    }
    if (ch == "'" || ch == '"') {
      quote = ch;
    } else if ('([{'.contains(ch)) {
      depth++;
    } else if (')]}'.contains(ch)) {
      depth--;
    } else if (ch == ',' && depth == 0) {
      out.add(code.substring(start, i).trim());
      start = i + 1;
    }
  }
  final last = code.substring(start).trim();
  if (last.isNotEmpty) out.add(last);
  return out;
}

/// Each parameter of [info] → its argument in [code] ('' when missing).
Map<String, String> actionArguments(CustomActionInfo info, String code) {
  final args = splitArguments(code);
  final out = {for (final p in info.params) p: ''};
  final positional = [
    for (final p in info.params)
      if (!info.named.contains(p)) p,
  ];
  var i = 0;
  for (final a in args) {
    final m = RegExp(r'^(\w+)\s*:(?!:)\s*(.*)$', dotAll: true).firstMatch(a);
    if (m != null && info.named.contains(m[1])) {
      out[m[1]!] = m[2]!.trim();
    } else if (i < positional.length) {
      out[positional[i++]] = a;
    }
  }
  return out;
}

/// The argument list for [values] (named ones as `name: value`; empty
/// trailing positionals left out only when nothing follows).
String actionArgumentsCode(CustomActionInfo info, Map<String, String> values) => [
  for (final p in info.params)
    if (!info.named.contains(p))
      values[p]?.trim().isNotEmpty ?? false ? values[p]!.trim() : 'null'
    else if (values[p]?.trim().isNotEmpty ?? false)
      '$p: ${values[p]!.trim()}',
].join(', ');
