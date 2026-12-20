import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/preview/app_widgets/app_checkbox_group.dart';
import 'package:flutterloom/core/preview/app_widgets/app_choice_chips.dart';
import 'package:flutterloom/core/preview/app_widgets/app_dropdown.dart';
import 'package:flutterloom/core/preview/app_widgets/app_empty_state.dart';
import 'package:flutterloom/core/preview/app_widgets/app_radio_group.dart';
import 'package:flutterloom/core/preview/app_widgets/app_tab_bar.dart';
import 'package:flutterloom/core/preview/app_widgets/app_chart.dart';

/// Rule 7: widgets follow the app's language. The helper widgets show only
/// the texts given to them (translated by the app), and Flutter's own texts
/// come from MaterialLocalizations of the chosen language.
void main() {
  const texts = {
    'pt': (options: ['Sim', 'Não'], hint: 'Escolha', title: 'Nada aqui', button: 'Atualizar'),
    'en': (options: ['Yes', 'No'], hint: 'Choose', title: 'Nothing here', button: 'Refresh'),
  };

  for (final lang in texts.keys) {
    testWidgets('helper widgets in $lang show only the app texts', (tester) async {
      final t = texts[lang]!;
      late MaterialLocalizations material;
      await tester.pumpWidget(
        MaterialApp(
          locale: Locale(lang),
          supportedLocales: const [Locale('pt'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
            body: Builder(
              builder: (context) {
                material = MaterialLocalizations.of(context);
                return SingleChildScrollView(
                  child: Column(
                    children: [
                      AppChoiceChips(options: t.options),
                      AppRadioGroup(options: t.options),
                      AppCheckboxGroup(options: t.options),
                      AppDropdown(options: t.options, hintText: t.hint),
                      AppTabBar(
                        tabs: t.options,
                        height: 60,
                        children: [Text(t.options[0]), Text(t.options[1])],
                      ),
                      AppEmptyState(title: t.title, buttonText: t.button, onPressed: () async {}),
                      AppChart(values: const [1, 2], labels: t.options, height: 120),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      // Flutter's own words are in the chosen language.
      expect(material.okButtonLabel, 'OK');
      expect(material.cancelButtonLabel, lang == 'pt' ? 'Cancelar' : 'Cancel');
      expect(find.text(t.hint), findsOneWidget);
      expect(find.text(t.title), findsOneWidget);
      expect(find.text(t.button), findsOneWidget);
      // Nothing from the other language leaks in.
      final other = texts[lang == 'pt' ? 'en' : 'pt']!;
      for (final word in [...other.options, other.hint, other.title, other.button]) {
        expect(find.text(word), findsNothing, reason: word);
      }
      // Every visible text is one the app gave.
      final shown = {
        for (final w in tester.widgetList<Text>(find.byType(Text)))
          if (w.data case final d? when d.trim().isNotEmpty) d,
      };
      expect(shown.difference({...t.options, t.hint, t.title, t.button}), isEmpty);
    });
  }
}
