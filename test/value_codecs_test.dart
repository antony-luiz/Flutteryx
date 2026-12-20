import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/edits/date_format.dart';
import 'package:flutterloom/core/edits/size_value.dart';

/// Sizes in % of the screen and dates shown in a format.
void main() {
  test('size: px, % of the screen and all the space', () {
    expect(readSizeValue('120', 'width'), (unit: SizeUnit.px, value: 120.0));
    expect(readSizeValue(null, 'width'), (unit: SizeUnit.px, value: null));
    expect(readSizeValue('double.infinity', 'height'), (unit: SizeUnit.infinity, value: null));
    expect(readSizeValue('MediaQuery.sizeOf(context).width * 0.7', 'width'), (
      unit: SizeUnit.percent,
      value: 70.0,
    ));
    expect(readSizeValue('MediaQuery.sizeOf(context).height * 1.071', 'height')?.value, 107.1);
    expect(readSizeValue('MediaQuery.of(context).size.width', 'width')?.value, 100.0);
    // The other axis or another expression: not a plain size.
    expect(readSizeValue('MediaQuery.sizeOf(context).height * 0.5', 'width'), isNull);
    expect(readSizeValue('_model.largura', 'width'), isNull);

    expect(sizeValueCode(SizeUnit.percent, 70, 'width'), 'MediaQuery.sizeOf(context).width * 0.7');
    expect(
      sizeValueCode(SizeUnit.percent, 100, 'height'),
      'MediaQuery.sizeOf(context).height * 1.0',
    );
    expect(
      sizeValueCode(SizeUnit.percent, 12.5, 'width'),
      'MediaQuery.sizeOf(context).width * 0.125',
    );
    expect(sizeValueCode(SizeUnit.px, 120, 'width'), '120');
    expect(sizeValueCode(SizeUnit.px, null, 'width'), isNull);
    expect(sizeValueCode(SizeUnit.infinity, null, 'width'), 'double.infinity');
  });

  test('date format: FlutterFlow and intl code round-trip', () {
    // As FlutterFlow wrote it in a real page (formatted over several lines).
    const ffSrc = '''valueOrDefault<
        String>(
      dateTimeFormat(
        "dd",
        getCurrentTimestamp,
        locale: FFLocalizations
                .of(context)
            .languageCode,
      ),
      '-',
    )''';
    final ff = readDateFormat(ffSrc)!;
    expect((ff.date, ff.format, ff.fallback), ('getCurrentTimestamp', 'dd', '-'));

    for (final (v, isFf) in [
      (const DateFormatValue('getCurrentTimestamp', 'dd/MM/yyyy', fallback: '-'), true),
      (const DateFormatValue('FFAppState().ultimoUso', 'Hm'), true),
      (const DateFormatValue('DateTime.now()', 'EEEE'), false),
      (
        const DateFormatValue('_model.data', "d 'de' MMMM", fallback: 'Sem data', nullable: true),
        false,
      ),
      (const DateFormatValue('_model.data', 'd/M/y', nullable: true), false),
    ]) {
      final code = dateFormatCode(v, ff: isFf);
      final back = readDateFormat(code);
      expect(back?.date, v.date, reason: code);
      expect(back?.format, v.format, reason: code);
      expect(back?.fallback, v.fallback, reason: code);
    }
    expect(
      dateFormatCode(const DateFormatValue('getCurrentTimestamp', 'dd', fallback: '-'), ff: true),
      'valueOrDefault<String>(dateTimeFormat("dd", getCurrentTimestamp, '
      "locale: FFLocalizations.of(context).languageCode), '-')",
    );
    expect(
      dateFormatCode(const DateFormatValue('DateTime.now()', 'dd/MM'), ff: false),
      "DateFormat('dd/MM').format(DateTime.now())",
    );
    expect(readDateFormat('FFAppState().nome'), isNull);
  });
}
