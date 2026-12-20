import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

import '../../app/i18n.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../core/edits/date_format.dart';

/// Picks how a date is shown as text (format and default text). Returns
/// the new Dart, the bare [date] for "don't format", or null when
/// cancelled.
Future<String?> showDateFormatDialog(
  BuildContext context, {
  required String date,
  required String dateLabel,
  required bool nullable,
  required bool ff,
  DateFormatValue? initial,
}) => showDialog<String>(
  context: context,
  builder: (_) => _DateFormatDialog(
    date: date,
    dateLabel: dateLabel,
    nullable: nullable,
    ff: ff,
    initial: initial,
  ),
);

class _DateFormatDialog extends StatefulWidget {
  const _DateFormatDialog({
    required this.date,
    required this.dateLabel,
    required this.nullable,
    required this.ff,
    required this.initial,
  });
  final String date;
  final String dateLabel;
  final bool nullable;
  final bool ff;
  final DateFormatValue? initial;

  @override
  State<_DateFormatDialog> createState() => _DateFormatDialogState();
}

class _DateFormatDialogState extends State<_DateFormatDialog> {
  late final _custom = TextEditingController(text: widget.initial?.format ?? '');
  late final _fallback = TextEditingController(text: widget.initial?.fallback ?? '');
  late String _format = widget.initial?.format ?? dateFormatPresets.first.$1;
  late final Future<void> _symbols = initializeDateFormatting(_locale);

  /// Same locale as the app (FlutterFlow passes the language code).
  String get _locale => Localizations.localeOf(context).languageCode;

  List<(String, String)> get _presets => [
    ...dateFormatPresets,
    if (widget.ff) (relativeDateFormat, 'Tempo relativo (há 5 minutos)'),
  ];

  @override
  void dispose() {
    _custom.dispose();
    _fallback.dispose();
    super.dispose();
  }

  /// [pattern] applied to a sample date, or null when it's not valid.
  String? _sample(String pattern) {
    if (pattern.trim().isEmpty) return null;
    if (pattern == relativeDateFormat) return tr('há 5 minutos');
    try {
      return DateFormat(pattern, _locale).format(DateTime(2026, 3, 7, 14, 5));
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final presets = _presets;
    final isPreset = presets.any((p) => p.$1 == _format);
    return AlertDialog(
      title: Text(trf('Mostrar {0} como texto', [widget.dateLabel])),
      content: SizedBox(
        width: 460,
        height: 480,
        child: FutureBuilder(
          future: _symbols,
          builder: (context, snap) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('Formato'), style: TextStyle(fontSize: 11.5, color: c.textMuted)),
              const SizedBox(height: 4),
              Expanded(
                child: ListView(
                  children: [
                    for (final (pattern, label) in presets)
                      ListTile(
                        dense: true,
                        selected: _format == pattern,
                        title: Text(tr(label)),
                        subtitle: Text(pattern, style: monoStyle(color: c.textMuted)),
                        trailing: Text(
                          snap.connectionState == ConnectionState.done
                              ? _sample(pattern) ?? ''
                              : '',
                          style: TextStyle(fontSize: 12, color: c.accent),
                        ),
                        onTap: () => setState(() {
                          _format = pattern;
                          _custom.text = pattern;
                        }),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _custom,
                style: monoStyle(),
                decoration: InputDecoration(
                  labelText: tr('Formato personalizado'),
                  helperText: tr(
                    'd dia · M mês · y ano · E dia da semana · H hora · m minuto. '
                    "Texto entre aspas simples: d 'de' MMMM",
                  ),
                  helperMaxLines: 2,
                  suffixText: isPreset ? null : _sample(_custom.text) ?? tr('inválido'),
                ),
                onChanged: (t) => setState(() => _format = t),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _fallback,
                decoration: InputDecoration(
                  labelText: tr('Texto padrão'),
                  helperText: tr('Aparece quando a data estiver vazia.'),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, widget.date),
          child: Text(tr('Usar sem formatar')),
        ),
        OutlinedButton(onPressed: () => Navigator.pop(context), child: Text(S.cancel)),
        FilledButton(
          onPressed: _sample(_format) == null
              ? null
              : () => Navigator.pop(
                  context,
                  dateFormatCode(
                    DateFormatValue(
                      widget.date,
                      _format,
                      fallback: _fallback.text.isEmpty ? null : _fallback.text,
                      nullable: widget.nullable,
                    ),
                    ff: widget.ff,
                  ),
                ),
          child: Text(tr('OK')),
        ),
      ],
    );
  }
}
