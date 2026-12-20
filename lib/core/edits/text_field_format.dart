/// What a text field accepts (FlutterFlow's "Keyboard type" + "Mask"), in
/// plain Flutter: keyboard, input formatters and the app's own
/// `AppMaskFormatter` (lib/widgets/app_input_mask.dart, no package).
library;

import '../../app/i18n.dart';

const appInputMaskFile = 'lib/widgets/app_input_mask.dart';

/// Written into the app the first time a field gets a mask (phone, date…).
const appInputMaskSource = r'''// Input mask for text fields (written by Flutteryx, plain Flutter).
// `#` takes a digit, `A` a letter, `*` anything; other characters of the
// mask are written for the user: AppMaskFormatter('(##) #####-####').
import 'package:flutter/services.dart';

class AppMaskFormatter extends TextInputFormatter {
  AppMaskFormatter(this.mask);

  final String mask;

  static bool _fits(String slot, String ch) => switch (slot) {
    '#' => RegExp(r'\d').hasMatch(ch),
    'A' => RegExp(r'[A-Za-zÀ-ÿ]').hasMatch(ch),
    '*' => true,
    _ => false,
  };

  static bool _isSlot(String s) => s == '#' || s == 'A' || s == '*';

  /// [text] written through the mask (characters that don't fit are left out).
  String apply(String text) {
    final raw = [
      for (final ch in text.split(''))
        if (RegExp(r'[A-Za-z0-9À-ÿ]').hasMatch(ch)) ch,
    ];
    final out = StringBuffer();
    var i = 0;
    for (var m = 0; m < mask.length && i < raw.length; m++) {
      final slot = mask[m];
      if (!_isSlot(slot)) {
        out.write(slot);
        continue;
      }
      while (i < raw.length && !_fits(slot, raw[i])) {
        i++;
      }
      if (i < raw.length) out.write(raw[i++]);
    }
    return out.toString();
  }

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    // Deleting a fixed character (a dash, a bracket) deletes it as typed.
    if (newValue.text.length < oldValue.text.length) return newValue;
    final text = apply(newValue.text);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
''';

/// A choice of the "Formato" menu of a text field.
enum TextFieldFormat {
  free('Texto livre'),
  digits('Só números'),
  decimal('Número com vírgula'),
  phone('Telefone'),
  date('Data (dd/mm/aaaa)'),
  time('Hora (hh:mm)'),
  cpf('CPF'),
  cnpj('CNPJ'),
  cep('CEP'),
  email('E-mail'),
  password('Senha'),
  multiline('Várias linhas'),
  url('Link (URL)'),
  mask('Máscara personalizada…');

  const TextFieldFormat(this._label);
  final String _label;
  String get label => tr(_label);

  /// The mask of the formats that use one.
  String? get defaultMask => switch (this) {
    phone => '(##) #####-####',
    date => '##/##/####',
    time => '##:##',
    cpf => '###.###.###-##',
    cnpj => '##.###.###/####-##',
    cep => '#####-###',
    _ => null,
  };
}

/// Properties a format sets on the field (null removes one).
Map<String, String?> textFieldFormatProps(TextFieldFormat f, {String? mask}) {
  String masked(String m) => "[AppMaskFormatter('${m.replaceAll("'", r"\'")}')]";
  final none = <String, String?>{
    'keyboardType': null,
    'inputFormatters': null,
    'obscureText': null,
    'enableSuggestions': null,
    'autocorrect': null,
    'maxLines': null,
  };
  return {
    ...none,
    ...switch (f) {
      TextFieldFormat.free => const <String, String?>{},
      TextFieldFormat.digits => {
        'keyboardType': 'TextInputType.number',
        'inputFormatters': '[FilteringTextInputFormatter.digitsOnly]',
      },
      TextFieldFormat.decimal => {
        'keyboardType': 'const TextInputType.numberWithOptions(decimal: true)',
        'inputFormatters': "[FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))]",
      },
      TextFieldFormat.email => {'keyboardType': 'TextInputType.emailAddress'},
      TextFieldFormat.url => {'keyboardType': 'TextInputType.url'},
      TextFieldFormat.password => {
        'obscureText': 'true',
        'enableSuggestions': 'false',
        'autocorrect': 'false',
        'keyboardType': 'TextInputType.visiblePassword',
      },
      TextFieldFormat.multiline => {'keyboardType': 'TextInputType.multiline', 'maxLines': '4'},
      TextFieldFormat.phone => {
        'keyboardType': 'TextInputType.phone',
        'inputFormatters': masked(f.defaultMask!),
      },
      TextFieldFormat.date || TextFieldFormat.time => {
        'keyboardType': 'TextInputType.datetime',
        'inputFormatters': masked(f.defaultMask!),
      },
      TextFieldFormat.cpf || TextFieldFormat.cnpj || TextFieldFormat.cep => {
        'keyboardType': 'TextInputType.number',
        'inputFormatters': masked(f.defaultMask!),
      },
      TextFieldFormat.mask => {'inputFormatters': masked(mask ?? '####')},
    },
  };
}

/// The format a field has now, read from its properties' code.
TextFieldFormat textFieldFormatOf(Map<String, String> props) {
  final fmt = props['inputFormatters'] ?? '';
  final kb = props['keyboardType'] ?? '';
  final mask = textFieldMaskOf(props);
  if (mask != null) {
    for (final f in TextFieldFormat.values) {
      if (f.defaultMask == mask) return f;
    }
    return TextFieldFormat.mask;
  }
  if (fmt.contains('digitsOnly')) return TextFieldFormat.digits;
  if (fmt.contains('[0-9.,]') || kb.contains('decimal: true')) return TextFieldFormat.decimal;
  if ((props['obscureText'] ?? '') == 'true') return TextFieldFormat.password;
  if (kb.contains('emailAddress')) return TextFieldFormat.email;
  if (kb.contains('multiline')) return TextFieldFormat.multiline;
  if (kb.contains('url')) return TextFieldFormat.url;
  if (kb.contains('phone')) return TextFieldFormat.phone;
  if (kb.contains('number')) return TextFieldFormat.digits;
  return TextFieldFormat.free;
}

/// The mask of `AppMaskFormatter('…')` (also FlutterFlow's
/// `MaskTextInputFormatter(mask: '…')`), or null.
String? textFieldMaskOf(Map<String, String> props) {
  final fmt = props['inputFormatters'] ?? '';
  return RegExp(r"""AppMaskFormatter\(\s*'([^']*)'""").firstMatch(fmt)?[1] ??
      RegExp(r"""MaskTextInputFormatter\(\s*mask:\s*'([^']*)'""").firstMatch(fmt)?[1];
}
