import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterloom/core/preview/app_widgets/app_avatar.dart';
import 'package:flutterloom/core/preview/app_widgets/app_carousel.dart';
import 'package:flutterloom/core/preview/app_widgets/app_checkbox_group.dart';
import 'package:flutterloom/core/preview/app_widgets/app_choice_chips.dart';
import 'package:flutterloom/core/preview/app_widgets/app_count_controller.dart';
import 'package:flutterloom/core/preview/app_widgets/app_dropdown.dart';
import 'package:flutterloom/core/preview/app_widgets/app_flip_card.dart';
import 'package:flutterloom/core/preview/app_widgets/app_pin_code.dart';
import 'package:flutterloom/core/preview/app_widgets/app_radio_group.dart';
import 'package:flutterloom/core/preview/app_widgets/app_rating_bar.dart';
import 'package:flutterloom/core/preview/app_widgets/app_skeleton.dart';
import 'package:flutterloom/core/preview/app_widgets/app_tab_bar.dart';
import 'package:flutterloom/core/preview/app_widgets/app_timer.dart';
import 'package:flutterloom/core/preview/app_widgets/app_toggle_icon.dart';

/// The helper widgets as they run in the generated app (the same code the
/// editor writes to lib/widgets): what the user does, what the page gets.
void main() {
  Future<void> show(WidgetTester tester, Widget w) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: Center(child: w)),
    ),
  );

  testWidgets('rating bar: tap a star, half stars, read only', (tester) async {
    final got = <double>[];
    final actions = <double>[];
    await show(
      tester,
      AppRatingBar(
        initialRating: 0,
        allowHalf: true,
        onChanged: got.add,
        onRated: (r) async => actions.add(r),
      ),
    );
    // Nothing rated yet: one icon per star.
    final stars = find.byIcon(Icons.star_rounded);
    final fourth = tester.getCenter(stars.at(3));
    final second = tester.getCenter(stars.at(1));
    // Right half of the 4th star: 4; left half of the 2nd: 1.5.
    await tester.tapAt(fourth + const Offset(8, 0));
    await tester.pump();
    await tester.tapAt(second - const Offset(8, 0));
    expect(got, [4.0, 1.5]);
    expect(actions, got);
    got.clear();
    await show(tester, AppRatingBar(readOnly: true, onChanged: got.add));
    await tester.tap(find.byIcon(Icons.star_rounded).first);
    expect(got, isEmpty);
  });

  testWidgets('count controller: steps and stops at the limits', (tester) async {
    final got = <int>[];
    await show(tester, AppCountController(initialValue: 4, max: 6, step: 2, onChanged: got.add));
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pump();
    expect(got, [6]);
    for (var i = 0; i < 5; i++) {
      await tester.tap(find.byIcon(Icons.remove_rounded));
      await tester.pump();
    }
    expect(got, [6, 4, 2, 0]);
    expect(find.text('0'), findsOneWidget);
  });

  testWidgets('pin code: digits only, completes at the last box', (tester) async {
    final typed = <String>[];
    String? done;
    await show(
      tester,
      AppPinCode(length: 4, onChanged: typed.add, onCompleted: (c) async => done = c),
    );
    await tester.enterText(find.byType(TextField), '12a3');
    await tester.pump();
    expect(typed.last, '123');
    expect(done, isNull);
    await tester.enterText(find.byType(TextField), '12345');
    await tester.pump();
    expect(typed.last, '1234');
    expect(done, '1234');
    expect(find.text('4'), findsOneWidget);
  });

  testWidgets('choice chips: one at a time, or several', (tester) async {
    var got = <String>[];
    await show(tester, AppChoiceChips(options: const ['A', 'B', 'C'], onChanged: (v) => got = v));
    await tester.tap(find.text('A'));
    await tester.pump();
    await tester.tap(find.text('B'));
    await tester.pump();
    expect(got, ['B']);
    await tester.tap(find.text('B'));
    await tester.pump();
    expect(got, isEmpty);
    await show(
      tester,
      AppChoiceChips(
        key: const ValueKey('multi'),
        options: const ['A', 'B', 'C'],
        initialValues: const ['C'],
        multiSelect: true,
        onChanged: (v) => got = v,
      ),
    );
    await tester.tap(find.text('A'));
    await tester.pump();
    expect(got, ['C', 'A']);
  });

  testWidgets('toggle icon, radio group, checkbox group', (tester) async {
    final toggles = <bool>[];
    await show(tester, AppToggleIcon(onChanged: toggles.add));
    await tester.tap(find.byIcon(Icons.favorite_border));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.favorite));
    expect(toggles, [true, false]);

    String? radio;
    await show(tester, AppRadioGroup(options: const ['X', 'Y'], onChanged: (v) => radio = v));
    await tester.tap(find.text('Y'));
    expect(radio, 'Y');

    var ticked = <String>[];
    await show(
      tester,
      AppCheckboxGroup(
        options: const ['X', 'Y'],
        initialValues: const ['X'],
        onChanged: (v) => ticked = v,
      ),
    );
    await tester.tap(find.text('Y'));
    await tester.pump();
    expect(ticked, ['X', 'Y']);
    await tester.tap(find.byType(Checkbox).first);
    expect(ticked, ['Y']);
  });

  testWidgets('dropdown: picks an option; a value outside the options does not break it', (
    tester,
  ) async {
    String? got;
    await show(
      tester,
      AppDropdown(
        options: const ['Um', 'Dois', 'Dois'],
        initialValue: 'Nada',
        hintText: 'Escolha',
        onChanged: (v) => got = v,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Escolha'), findsOneWidget);
    await tester.tap(find.text('Escolha'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dois').last);
    await tester.pumpAndSettle();
    expect(got, 'Dois');
  });

  testWidgets('carousel: swipe changes the page, auto play moves by itself', (tester) async {
    final pages = <int>[];
    await show(
      tester,
      AppCarousel(
        autoPlay: true,
        autoPlayIntervalMs: 1000,
        onChanged: pages.add,
        children: const [Text('um'), Text('dois'), Text('três')],
      ),
    );
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pump(const Duration(milliseconds: 500));
    expect(pages, [1]);
    // Taken off the screen: its timer stops.
    await tester.pumpWidget(const SizedBox());

    pages.clear();
    await show(
      tester,
      AppCarousel(onChanged: pages.add, children: const [Text('um'), Text('dois'), Text('três')]),
    );
    await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
    await tester.pumpAndSettle();
    expect(pages, [1]);
  });

  testWidgets('tab bar: with a height, filling the space, and inside a scroll', (tester) async {
    final tabs = <int>[];
    Widget bar({double? height}) => AppTabBar(
      tabs: const ['A', 'B'],
      height: height,
      onChanged: tabs.add,
      children: const [Text('conteúdo A'), Text('conteúdo B')],
    );
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: bar(height: 100))));
    await tester.tap(find.text('B'));
    await tester.pumpAndSettle();
    expect(tabs, [1]);
    expect(find.text('conteúdo B'), findsOneWidget);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: bar())));
    expect(tester.takeException(), isNull);
    // No height limit: it shows the open tab instead of throwing.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: Column(children: [bar()])),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('tabs and carousel obey their controllers', (tester) async {
    final tabs = AppTabBarController();
    final seen = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppTabBar(
            controller: tabs,
            tabs: const ['A', 'B', 'C'],
            height: 80,
            onChanged: seen.add,
            children: const [Text('um'), Text('dois'), Text('três')],
          ),
        ),
      ),
    );
    tabs.next();
    await tester.pumpAndSettle();
    tabs.animateTo(9);
    await tester.pumpAndSettle();
    expect(seen, [1, 2], reason: 'a position past the end stops at the last tab');
    expect(tabs.index, 2);
    tabs.previous();
    await tester.pumpAndSettle();
    expect(tabs.index, 1);

    final slides = AppCarouselController();
    final pages = <int>[];
    await show(
      tester,
      AppCarousel(
        controller: slides,
        onChanged: pages.add,
        children: const [Text('um'), Text('dois'), Text('três')],
      ),
    );
    slides.next();
    await tester.pumpAndSettle();
    slides.animateTo(0);
    await tester.pumpAndSettle();
    expect(pages, [1, 0]);
    // Off the screen: the controller does nothing instead of throwing.
    await tester.pumpWidget(const SizedBox());
    slides.next();
    tabs.next();
    expect(slides.index, 0);
  });

  testWidgets('timer: counts down, ends, and obeys its controller', (tester) async {
    final controller = AppTimerController();
    final seen = <int>[];
    var ended = 0;
    await show(
      tester,
      AppTimer(
        controller: controller,
        initialTimeMs: 3000,
        autoStart: false,
        onChanged: seen.add,
        onEnded: () async => ended++,
      ),
    );
    expect(find.text('00:03'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('00:03'), findsOneWidget, reason: 'not started');
    expect(AppTimer.format(65000), '01:05');
    expect(AppTimer.format(3661000, hours: true), '01:01:01');
    expect(AppTimer.format(1500, minutes: false, milliseconds: true), '01.50');
    // Real time: started, it counts down and tells the page each second.
    await tester.runAsync(() async {
      controller.start();
      await Future<void>.delayed(const Duration(milliseconds: 1400));
      controller.stop();
    });
    await tester.pump();
    expect(controller.isRunning, isFalse);
    expect(seen, isNotEmpty);
    expect(seen.last, lessThan(2000));
    expect(seen.length, lessThan(4), reason: 'told once a second, not on every tick');
    expect(find.text('00:03'), findsNothing);
    // Reset: back to the start.
    controller.reset();
    await tester.pump();
    expect(find.text('00:03'), findsOneWidget);
    // Run to the end.
    await tester.runAsync(() async {
      controller.start();
      await Future<void>.delayed(const Duration(milliseconds: 3400));
    });
    await tester.pump();
    expect(find.text('00:00'), findsOneWidget);
    expect(ended, 1);
    expect(controller.isRunning, isFalse);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('flip card turns; skeleton and avatar draw', (tester) async {
    final flips = <bool>[];
    await show(
      tester,
      AppFlipCard(
        front: const SizedBox(width: 100, height: 60, child: Text('frente')),
        back: const SizedBox(width: 100, height: 60, child: Text('verso')),
        onChanged: flips.add,
      ),
    );
    expect(find.text('frente'), findsOneWidget);
    await tester.tap(find.text('frente'));
    await tester.pumpAndSettle();
    expect(find.text('verso'), findsOneWidget);
    expect(flips, [true]);

    await show(tester, const AppSkeleton(width: 120, animate: false));
    expect(tester.takeException(), isNull);
    await show(tester, const AppAvatar(name: 'ana maria souza'));
    expect(find.text('AS'), findsOneWidget);
    expect(AppAvatar.initialsOf('  '), '');
    expect(AppAvatar.initialsOf('Élton'), 'É');
  });
}
