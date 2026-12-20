// The helper widgets of Adicionar that the editor writes into the app as
// `lib/widgets/<name>.dart` (plain Flutter, no packages): which file each one
// needs, the value it keeps in the page (FlutterFlow's "Widget State") and
// the callback its actions run in.

import 'app_widget_sources.g.dart';
import 'package_widgets.dart';

/// The value a widget produces, kept in the page by its `onChanged`
/// (`onChanged: (value) => setState(() => ratingBarValue = value)`).
class WidgetValue {
  const WidgetValue(this.type, this.field, this.widget, {this.prop, this.fallback});

  /// Dart type of the page field (`double?`).
  final String type;

  /// Field name, as FlutterFlow names it (`ratingBarValue`).
  final String field;

  /// Name in the `// State field(s) for <widget> widget.` comment.
  final String widget;

  /// Native widgets are controlled: the argument that shows the value
  /// (`value: checkboxValue ?? false`). Null for the helper widgets, which
  /// keep their own value.
  final String? prop;

  /// What [prop] shows before the user touches the widget (`false`).
  final String? fallback;
}

/// The callback of a helper widget that runs actions, with the value it
/// brings (`onRated: (rating) async {…}`).
class WidgetEvent {
  const WidgetEvent(this.name, {this.param, this.type, this.label});
  final String name;

  /// Parameter name (null: the callback takes nothing).
  final String? param;
  final String? type;

  /// What the parameter is, in Portuguese (translated where shown).
  final String? label;
}

class AppWidget {
  const AppWidget(
    this.name,
    this.fileName,
    this.template, {
    this.value,
    this.event,
    this.inline,
    this.packages = const [],
  });

  /// Class name (`AppRatingBar`).
  final String name;

  /// File name without `.dart` (`app_rating_bar`).
  final String fileName;

  /// Code inserted by Adicionar.
  final String template;
  final WidgetValue? value;
  final WidgetEvent? event;

  /// Path in the app.
  String get file => 'lib/widgets/$fileName.dart';

  /// Source kept as text (widgets that need a package Flutteryx doesn't
  /// have); null: generated from lib/core/preview/app_widgets.
  final String? inline;

  /// Packages the widget needs in the app (`flutter pub add`).
  final List<String> packages;

  /// The file's content.
  String get source => inline?.trimLeft() ?? appWidgetSources[fileName]!;
}

const appWidgets = <AppWidget>[
  AppWidget(
    'AppRatingBar',
    'app_rating_bar',
    'AppRatingBar(initialRating: 3, itemCount: 5, itemSize: 32, onRated: (rating) async {})',
    value: WidgetValue('double?', 'ratingBarValue', 'RatingBar'),
    event: WidgetEvent('onRated', param: 'rating', type: 'double', label: 'Nota escolhida'),
  ),
  AppWidget(
    'AppCountController',
    'app_count_controller',
    'AppCountController(initialValue: 0, min: 0, max: 99, step: 1, width: 140, height: 44, '
        'onCountChanged: (count) async {})',
    value: WidgetValue('int?', 'countControllerValue', 'CountController'),
    event: WidgetEvent('onCountChanged', param: 'count', type: 'int', label: 'Número atual'),
  ),
  AppWidget(
    'AppPinCode',
    'app_pin_code',
    'AppPinCode(length: 6, numbersOnly: true, onCompleted: (code) async {})',
    value: WidgetValue('String?', 'pinCodeValue', 'PinCode'),
    event: WidgetEvent('onCompleted', param: 'code', type: 'String', label: 'Código digitado'),
  ),
  AppWidget(
    'AppChoiceChips',
    'app_choice_chips',
    "AppChoiceChips(options: const ['Opção 1', 'Opção 2', 'Opção 3'], multiSelect: false, "
        'onSelected: (values) async {})',
    value: WidgetValue('List<String>?', 'choiceChipsValues', 'ChoiceChips'),
    event: WidgetEvent(
      'onSelected',
      param: 'values',
      type: 'List<String>',
      label: 'Opções escolhidas',
    ),
  ),
  AppWidget(
    'AppToggleIcon',
    'app_toggle_icon',
    'AppToggleIcon(initialValue: false, onIcon: Icons.favorite, offIcon: Icons.favorite_border, '
        'size: 28, onToggled: (value) async {})',
    value: WidgetValue('bool?', 'toggleIconValue', 'ToggleIcon'),
    event: WidgetEvent('onToggled', param: 'value', type: 'bool', label: 'Ligado'),
  ),
  AppWidget(
    'AppRadioGroup',
    'app_radio_group',
    "AppRadioGroup(options: const ['Opção 1', 'Opção 2', 'Opção 3'], "
        'onSelected: (value) async {})',
    value: WidgetValue('String?', 'radioButtonValue', 'RadioButton'),
    event: WidgetEvent('onSelected', param: 'value', type: 'String', label: 'Opção escolhida'),
  ),
  AppWidget(
    'AppCheckboxGroup',
    'app_checkbox_group',
    "AppCheckboxGroup(options: const ['Opção 1', 'Opção 2', 'Opção 3'], "
        'onSelected: (values) async {})',
    value: WidgetValue('List<String>?', 'checkboxGroupValues', 'CheckboxGroup'),
    event: WidgetEvent(
      'onSelected',
      param: 'values',
      type: 'List<String>',
      label: 'Opções marcadas',
    ),
  ),
  AppWidget(
    'AppDropdown',
    'app_dropdown',
    "AppDropdown(options: const ['Opção 1', 'Opção 2', 'Opção 3'], hintText: 'Selecione…', "
        'width: 220, height: 48, onSelected: (value) async {})',
    value: WidgetValue('String?', 'dropDownValue', 'DropDown'),
    event: WidgetEvent('onSelected', param: 'value', type: 'String', label: 'Opção escolhida'),
  ),
  AppWidget(
    'AppCarousel',
    'app_carousel',
    'AppCarousel(height: 180, showIndicators: true, autoPlay: false, '
        'onPageSelected: (index) async {}, children: [Container(color: Colors.blueGrey), '
        'Container(color: Colors.teal), Container(color: Colors.indigo)])',
    value: WidgetValue('int?', 'carouselCurrentIndex', 'Carousel'),
    event: WidgetEvent('onPageSelected', param: 'index', type: 'int', label: 'Posição do slide'),
  ),
  AppWidget(
    'AppTabBar',
    'app_tab_bar',
    "AppTabBar(tabs: const ['Aba 1', 'Aba 2'], height: 200, onTabSelected: (index) async {}, "
        "children: [Center(child: Text('Conteúdo 1')), Center(child: Text('Conteúdo 2'))])",
    value: WidgetValue('int?', 'tabBarCurrentIndex', 'TabBar'),
    event: WidgetEvent('onTabSelected', param: 'index', type: 'int', label: 'Posição da aba'),
  ),
  AppWidget(
    'AppTimer',
    'app_timer',
    'AppTimer(initialTimeMs: 60000, countDown: true, autoStart: true, fontSize: 28, '
        'onEnded: () async {})',
    value: WidgetValue('int?', 'timerMilliseconds', 'Timer'),
    event: WidgetEvent('onEnded'),
  ),
  AppWidget(
    'AppFlipCard',
    'app_flip_card',
    'AppFlipCard(onFlipped: (showingBack) async {}, '
        "front: Card(child: SizedBox(width: 200, height: 120, child: Center(child: Text('Frente')))), "
        "back: Card(child: SizedBox(width: 200, height: 120, child: Center(child: Text('Verso')))))",
    value: WidgetValue('bool?', 'flipCardShowingBack', 'FlipCard'),
    event: WidgetEvent('onFlipped', param: 'showingBack', type: 'bool', label: 'Mostrando o verso'),
  ),
  AppWidget(
    'AppChart',
    'app_chart',
    "AppChart(type: 'bar', values: const [12, 19, 7, 15], labels: const ['Jan', 'Fev', 'Mar', 'Abr'], "
        'height: 220, showValues: true, showGrid: true)',
  ),
  AppWidget(
    'AppSignature',
    'app_signature',
    'AppSignature(height: 160, penWidth: 3, borderRadius: 8, onSigned: () async {})',
    value: WidgetValue('bool?', 'signatureHasDrawing', 'Signature'),
    event: WidgetEvent('onSigned'),
  ),
  AppWidget(
    'AppEmptyState',
    'app_empty_state',
    "AppEmptyState(icon: Icons.inbox_outlined, title: 'Nada por aqui', "
        "message: 'Quando houver itens, eles aparecem aqui.', buttonText: 'Atualizar', "
        'onPressed: () async {})',
    event: WidgetEvent('onPressed'),
  ),
  AppWidget(
    'AppWebView',
    'app_web_view',
    "AppWebView(url: 'https://flutter.dev', height: 400)",
    inline: appWebViewSource,
    packages: ['webview_flutter'],
  ),
  AppWidget(
    'AppVideoPlayer',
    'app_video_player',
    "AppVideoPlayer(url: 'https://flutter.github.io/assets-for-api-docs/assets/videos/bee.mp4', "
        'autoPlay: false, looping: false, showControls: true, borderRadius: 12)',
    inline: appVideoPlayerSource,
    packages: ['video_player'],
  ),
  AppWidget(
    'AppQrScanner',
    'app_qr_scanner',
    'AppQrScanner(height: 280, borderRadius: 12, scanOnce: true, onScanned: (code) async {})',
    value: WidgetValue('String?', 'scannedCode', 'QrScanner'),
    event: WidgetEvent('onScanned', param: 'code', type: 'String', label: 'Código lido'),
    inline: appQrScannerSource,
    packages: ['mobile_scanner'],
  ),
  AppWidget(
    'AppMap',
    'app_map',
    'AppMap(latitude: -23.5505, longitude: -46.6333, zoom: 14, height: 260, borderRadius: 12, '
        'showMarker: true)',
    inline: appMapSource,
    packages: ['flutter_map', 'latlong2'],
  ),
  AppWidget(
    'AppTilt',
    'app_tilt',
    'AppTilt(maxAngle: 20, dragToTilt: true, idleSway: true, '
        "child: Container(width: 200, height: 280, alignment: Alignment.center, "
        "decoration: BoxDecoration(color: Colors.indigo, borderRadius: BorderRadius.circular(16)), "
        "child: Text('Incline o celular', style: TextStyle(color: Colors.white))))",
    inline: appTiltSource,
    packages: ['sensors_plus'],
  ),
  AppWidget(
    'AppPressable',
    'app_pressable',
    'AppPressable(scale: 0.95, vibrate: false, onTap: () async {}, '
        "child: Container(padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14), "
        "decoration: BoxDecoration(color: Colors.blue, borderRadius: BorderRadius.circular(12)), "
        "child: Text('Toque aqui', style: TextStyle(color: Colors.white))))",
    event: WidgetEvent('onTap'),
  ),
  AppWidget('AppSkeleton', 'app_skeleton', 'AppSkeleton(width: 200, height: 16, borderRadius: 8)'),
  AppWidget('AppAvatar', 'app_avatar', "AppAvatar(name: 'Ana Souza', size: 48)"),
];

final Map<String, AppWidget> _byName = {for (final w in appWidgets) w.name: w};

AppWidget? appWidgetOf(String type) => _byName[type];

/// Native Flutter widgets that show a value the page keeps (FlutterFlow's
/// `_model.checkboxValue`, `switchValue`, `sliderValue`…).
const nativeValueWidgets = <String, WidgetValue>{
  'Checkbox': WidgetValue('bool?', 'checkboxValue', 'Checkbox', prop: 'value', fallback: 'false'),
  'Switch': WidgetValue('bool?', 'switchValue', 'Switch', prop: 'value', fallback: 'false'),
  'Slider': WidgetValue('double?', 'sliderValue', 'Slider', prop: 'value', fallback: '0.5'),
  'CheckboxListTile': WidgetValue(
    'bool?',
    'checkboxListTileValue',
    'CheckboxListTile',
    prop: 'value',
    fallback: 'false',
  ),
  'SwitchListTile': WidgetValue(
    'bool?',
    'switchListTileValue',
    'SwitchListTile',
    prop: 'value',
    fallback: 'false',
  ),
};

/// The page value of [type] (helper or native widget), if it has one.
WidgetValue? widgetValueOf(String type) => appWidgetOf(type)?.value ?? nativeValueWidgets[type];

/// The field written by a value widget's `onChanged`
/// (`(v) => setState(() => _model.ratingBarValue = v)` → `_model.ratingBarValue`).
String? valueFieldIn(String? onChanged) => onChanged == null
    ? null
    : RegExp(r'[sS]etState\(\s*\(\)\s*(?:=>|\{)\s*((?:_model\.)?\w+)\s*=\s*\w+!?\s*;?\s*\}?\s*\)')
          .firstMatch(onChanged)?[1];

/// The statement that keeps a native value widget's value in the page, as
/// written at the start of its `onChanged` (`setState(() => switchValue =
/// value)`, FlutterFlow: `safeSetState(() => _model.switchValue = newValue!)`),
/// or null when [onChanged] has none. Actions on the widget come after it.
String? valueStateStatement(String? onChanged) => onChanged == null
    ? null
    : RegExp(
        r'(?:safeSetState|setState)\(\s*\(\)\s*(?:=>|\{)\s*(?:_model\.)?\w+\s*=\s*\w+!?\s*;?\s*\}?\s*\)',
      ).firstMatch(onChanged)?[0];

/// Files the helper widgets used in [code] need in the app.
List<AppWidget> appWidgetsIn(String code) => [
  for (final w in appWidgets)
    if (RegExp('\\b${w.name}\\(').hasMatch(code)) w,
];
