// More action blocks, as FlutterFlow offers them: copy to clipboard, haptic
// feedback, drawer, hide snackbar, confirm dialog, date/time picker, focus a
// field, set/clear a field's text, reset a form, e-mail / call / SMS, close
// the app and the timer controls. Each one is a single statement, written
// by [extraDart] and read back by [recogniseExtra].

import '../../app/i18n.dart';
import '../codec/dart_writer.dart';
import 'actions_codec.dart';
import 'local_db_actions.dart';

/// The kinds handled here.
const extraKinds = {
  StepKind.clipboard,
  StepKind.haptic,
  StepKind.drawer,
  StepKind.hideSnackbar,
  StepKind.confirmDialog,
  StepKind.datePicker,
  StepKind.focus,
  StepKind.fieldText,
  StepKind.resetForm,
  StepKind.contact,
  StepKind.closeApp,
  StepKind.timer,
  StepKind.stripe,
  StepKind.push,
  StepKind.scroll,
  StepKind.goToIndex,
  StepKind.share,
  StepKind.signature,
  StepKind.pickImage,
  StepKind.uploadFile,
  StepKind.downloadFile,
  StepKind.biometrics,
  StepKind.location,
  StepKind.sound,
  StepKind.animate,
};

/// What the biometric prompt says when the block doesn't set it.
const defaultBiometricReason = "'Confirme para continuar'";

/// Haptic feedback kinds (`HapticFeedback.<name>()`), with their label.
const hapticKinds = {
  'lightImpact': 'Leve',
  'mediumImpact': 'Média',
  'heavyImpact': 'Forte',
  'selectionClick': 'Clique de seleção',
  'vibrate': 'Vibrar',
};

/// Drawer operations, with their label.
const drawerOps = {
  'openDrawer': 'Abrir o menu lateral',
  'openEndDrawer': 'Abrir o menu lateral direito',
  'closeDrawer': 'Fechar o menu lateral',
  'closeEndDrawer': 'Fechar o menu lateral direito',
};

/// `mailto` / `tel` / `sms`, with their label.
const contactSchemes = {'mailto': 'Enviar e-mail', 'tel': 'Ligar para', 'sms': 'Enviar SMS'};

/// Push notification operations, with their label.
const pushOps = {
  'permission': 'Pedir permissão de notificação',
  'token': 'Pegar o endereço (token) do aparelho',
  'subscribe': 'Assinar um tópico',
  'unsubscribe': 'Sair de um tópico',
};

/// Tab / carousel operations, with their label.
const indexOps = {
  'go': 'Ir para a posição',
  'next': 'Ir para a próxima',
  'previous': 'Ir para a anterior',
};

/// "Tocar som" operations, with their label.
const soundOps = {
  'play': 'Tocar uma vez',
  'loop': 'Tocar em repetição (música)',
  'stop': 'Parar a música',
};

/// The haptic block's [ActionStep.extra] when it vibrates with the phone's
/// motor (`AppVibration`, package vibration) instead of `HapticFeedback`.
const motorHaptic = 'motor';

/// Haptic kind → `AppVibration.<name>()` (the selection click is a light one).
const motorOfHaptic = {
  'lightImpact': 'light',
  'mediumImpact': 'medium',
  'heavyImpact': 'heavy',
  'selectionClick': 'light',
  'vibrate': 'long',
};

/// The label of a "Tocar som" block.
String soundLabel(ActionStep s) {
  if (s.title == 'stop') return tr('Parar a música');
  final name = s.text.split('/').last;
  return s.title == 'loop' ? trf('Tocar música: {0}', [name]) : trf('Tocar som: {0}', [name]);
}

/// "Animar widget" operations (on the animation's controller), with their
/// label.
const animateOps = {
  'play': 'Tocar a animação',
  'reverse': 'Tocar ao contrário (desfazer)',
  'loop': 'Repetir sem parar',
  'stop': 'Parar',
};

const _animateCalls = {
  'play': 'forward(from: 0.0)',
  'reverse': 'reverse()',
  'loop': 'repeat()',
  'stop': 'stop()',
};

/// The label of an "Animar widget" block.
String animateLabel(ActionStep s) =>
    trf('Animar widget: {0}', [tr(animateOps[s.title] ?? 'Tocar a animação')]);

/// Timer operations, with their label.
const timerOps = {'start': 'Iniciar', 'stop': 'Parar', 'reset': 'Zerar'};

String _target(ActionStep s) => s.value.trim().isEmpty ? '' : '${s.value.trim()} = ';

/// `_model.x` fields are nullable in FlutterFlow models: `?.`.
String _dot(String owner) => owner.startsWith('_model.') ? '?.' : '.';

/// The statement of an extra step ('' while it isn't filled in).
String extraDart(ActionStep s) {
  switch (s.kind) {
    case StepKind.clipboard:
      final v = s.code.trim().isEmpty ? "''" : s.code.trim();
      return 'await Clipboard.setData(ClipboardData(text: $v));';
    case StepKind.haptic:
      final kind = hapticKinds.containsKey(s.title) ? s.title : 'lightImpact';
      if (s.extra == motorHaptic) return 'AppVibration.${motorOfHaptic[kind]}();';
      return 'HapticFeedback.$kind();';
    case StepKind.drawer:
      final op = drawerOps.containsKey(s.title) ? s.title : 'openDrawer';
      // FlutterFlow pages keep `scaffoldKey`; elsewhere the nearest Scaffold.
      final owner = s.field.trim().isEmpty ? 'Scaffold.of(context)' : s.field.trim();
      return '$owner.$op();';
    case StepKind.hideSnackbar:
      return 'ScaffoldMessenger.of(context).hideCurrentSnackBar();';
    case StepKind.confirmDialog:
      String t(String v, String fallback) => DartWriter.string(v.isEmpty ? fallback : v);
      return '${_target(s)}await showDialog<bool>(context: context, '
          'builder: (dialogContext) => AlertDialog('
          'title: Text(${DartWriter.string(s.title)}), '
          'content: Text(${DartWriter.string(s.text)}), '
          'actions: [TextButton(onPressed: () => Navigator.pop(dialogContext, false), '
          'child: Text(${t(s.extra, 'Cancelar')})), '
          'TextButton(onPressed: () => Navigator.pop(dialogContext, true), '
          'child: Text(${t(s.code, 'Confirmar')}))])) ?? false;';
    case StepKind.datePicker:
      return s.title == 'time'
          ? '${_target(s)}await showTimePicker(context: context, initialTime: TimeOfDay.now());'
          : '${_target(s)}await showDatePicker(context: context, initialDate: DateTime.now(), '
                'firstDate: DateTime(1900), lastDate: DateTime(2100));';
    case StepKind.focus:
      return s.field.isEmpty ? '' : '${s.field}${_dot(s.field)}requestFocus();';
    case StepKind.fieldText:
      if (s.field.isEmpty) return '';
      if (s.title == 'clear') return '${s.field}${_dot(s.field)}clear();';
      final v = s.code.trim().isEmpty ? "''" : s.code.trim();
      return '${s.field}${_dot(s.field)}text = $v;';
    case StepKind.resetForm:
      return s.field.isEmpty ? '' : '${s.field}.currentState?.reset();';
    case StepKind.contact:
      final scheme = contactSchemes.containsKey(s.title) ? s.title : 'mailto';
      return "await launchUrl(Uri(scheme: '$scheme', path: ${DartWriter.string(s.text)}));";
    case StepKind.closeApp:
      return 'SystemNavigator.pop();';
    case StepKind.timer:
      final op = timerOps.containsKey(s.title) ? s.title : 'start';
      return s.field.isEmpty ? '' : '${s.field}.$op();';
    case StepKind.scroll:
      if (s.field.isEmpty) return '';
      final to = s.title == 'bottom' ? '${s.field}.position.maxScrollExtent' : '0';
      return 'await ${s.field}.animateTo($to, duration: const Duration(milliseconds: 300), '
          'curve: Curves.easeOut);';
    case StepKind.goToIndex:
      if (s.field.isEmpty) return '';
      return switch (s.title) {
        'next' => '${s.field}.next();',
        'previous' => '${s.field}.previous();',
        _ => '${s.field}.animateTo(${s.code.trim().isEmpty ? '0' : s.code.trim()});',
      };
    case StepKind.biometrics:
      final reason = s.code.trim().isEmpty ? defaultBiometricReason : s.code.trim();
      return '${_target(s)}await AppBiometrics.confirm($reason);';
    case StepKind.location:
      // FlutterFlow projects get FlutterFlow's LatLng (its maps use it).
      final method = s.title == 'latlng' ? 'currentLatLng' : 'current';
      return '${_target(s)}await AppLocation.$method();';
    case StepKind.pickImage:
      final source = s.title == 'camera' ? 'camera' : 'gallery';
      return '${_target(s)}(await ImagePicker().pickImage(source: ImageSource.$source))?.path;';
    case StepKind.uploadFile:
      if (s.text.trim().isEmpty) return '';
      final path = s.code.trim().isEmpty ? 'null' : s.code.trim();
      final folder = s.extra.trim().isEmpty ? '' : ', folder: ${DartWriter.string(s.extra.trim())}';
      return '${_target(s)}await AppStorage.upload(${DartWriter.string(s.text.trim())}, $path$folder);';
    case StepKind.downloadFile:
      // `code`: the address; `text`: the name to save it with (optional).
      if (s.code.trim().isEmpty) return '';
      final name = s.text.trim().isEmpty ? '' : ', fileName: ${DartWriter.string(s.text.trim())}';
      return '${_target(s)}await AppDownload.download(${s.code.trim()}$name);';
    case StepKind.signature:
      return s.field.isEmpty ? '' : '${s.field}.clear();';
    case StepKind.share:
      final v = s.code.trim().isEmpty ? "''" : s.code.trim();
      return 'await SharePlus.instance.share(ShareParams(text: $v));';
    case StepKind.push:
      return switch (s.title) {
        'token' => '${_target(s)}await PushNotifications.token();',
        'subscribe' => 'await PushNotifications.subscribe(${DartWriter.string(s.text)});',
        'unsubscribe' => 'await PushNotifications.unsubscribe(${DartWriter.string(s.text)});',
        _ => '${_target(s)}await PushNotifications.requestPermission();',
      };
    case StepKind.stripe:
      // `code`: the customer's e-mail; `extra`: a reference that comes back
      // in the payment (who paid).
      final email = s.code.trim().isEmpty ? '' : 'email: ${s.code.trim()}';
      if (s.title == 'portal') return 'await StripePayments.openPortal($email);';
      if (s.field.isEmpty) return '';
      final ref = s.extra.trim().isEmpty ? '' : 'reference: ${s.extra.trim()}';
      final args = [
        DartWriter.string(s.field),
        if (email.isNotEmpty) email,
        if (ref.isNotEmpty) ref,
      ];
      return '${_target(s)}await StripePayments.checkout(${args.join(', ')});';
    case StepKind.sound:
      if (s.title == 'stop') return 'AppSound.stopLoop();';
      if (s.text.trim().isEmpty) return '';
      final vol = double.tryParse(s.extra.trim());
      final args = [DartWriter.string(s.text.trim()), if (vol != null && vol != 1) 'volume: $vol'];
      return 'AppSound.${s.title == 'loop' ? 'playLoop' : 'play'}(${args.join(', ')});';
    case StepKind.animate:
      // `field`: the animation's key in the page's `animationsMap`.
      if (s.field.isEmpty) return '';
      final op = animateOps.containsKey(s.title) ? s.title : 'play';
      final wait = op == 'play' || op == 'reverse' ? 'await ' : '';
      return "${wait}animationsMap['${s.field}']!.controller.${_animateCalls[op]};";
    default:
      return '';
  }
}

const _str = r"""('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*")""";
const _field = r'((?:_model\.)?\w+)';

String _unquote(String literal) {
  final body = literal.substring(1, literal.length - 1);
  return body.replaceAllMapped(RegExp(r'\\(.)'), (m) => m[1] == 'n' ? '\n' : m[1]!);
}

/// Splits `target = rest` (a plain field on the left) from [src].
(String, String) _splitTarget(String src) {
  final m = RegExp('^$_field = (await .*)\$', dotAll: true).firstMatch(src);
  return m == null ? ('', src) : (m[1]!, m[2]!);
}

/// The extra step written as the statement [source] (as printed by the
/// analyzer's `toSource()`), or null.
ActionStep? recogniseExtra(String source) {
  final src = source.trim();
  final local = recogniseLocalDb(src);
  if (local != null) return local;
  RegExpMatch? m;

  m = RegExp(
    r'^await Clipboard\.setData\(ClipboardData\(text: (.+)\)\);$',
    dotAll: true,
  ).firstMatch(src);
  if (m != null) return ActionStep(StepKind.clipboard, code: m[1]!);

  m = RegExp('^AppSound\\.(play|playLoop)\\($_str(?:, volume: ([\\d.]+))?\\);\$').firstMatch(src);
  if (m != null) {
    return ActionStep(
      StepKind.sound,
      title: m[1] == 'playLoop' ? 'loop' : 'play',
      text: _unquote(m[2]!),
      extra: m[3] ?? '',
    );
  }
  if (src == 'AppSound.stopLoop();') return const ActionStep(StepKind.sound, title: 'stop');
  m = RegExp(
    r"^(?:await )?animationsMap\['(\w+)'\]!\.controller\.(forward\(from: 0\.0\)|reverse\(\)|repeat\(\)|stop\(\));$",
  ).firstMatch(src);
  if (m != null) {
    final op = _animateCalls.entries.firstWhere((e) => e.value == m![2]).key;
    return ActionStep(StepKind.animate, title: op, field: m[1]!);
  }
  m = RegExp(r'^AppVibration\.(\w+)\(\);$').firstMatch(src);
  if (m != null && motorOfHaptic.containsValue(m[1])) {
    final kind = motorOfHaptic.entries.firstWhere((e) => e.value == m![1]).key;
    return ActionStep(StepKind.haptic, title: kind, extra: motorHaptic);
  }

  m = RegExp(r'^HapticFeedback\.(\w+)\(\);$').firstMatch(src);
  if (m != null && hapticKinds.containsKey(m[1])) {
    return ActionStep(StepKind.haptic, title: m[1]!);
  }

  m = RegExp(r'^(scaffoldKey\.currentState!|Scaffold\.of\(context\))\.(\w+)\(\);$').firstMatch(src);
  if (m != null && drawerOps.containsKey(m[2])) {
    return ActionStep(
      StepKind.drawer,
      title: m[2]!,
      field: m[1] == 'Scaffold.of(context)' ? '' : m[1]!,
    );
  }

  if (RegExp(r'^ScaffoldMessenger\.of\(context\)\.(hideCurrentSnackBar|clearSnackBars)\(\);$')
      .hasMatch(src)) {
    return const ActionStep(StepKind.hideSnackbar);
  }

  if (src == 'SystemNavigator.pop();') return const ActionStep(StepKind.closeApp);

  final (target, rest) = _splitTarget(src);

  m = RegExp(
    '^await showDialog<bool>\\(context: context, '
    'builder: \\(dialogContext\\) => AlertDialog\\('
    'title: Text\\($_str\\), content: Text\\($_str\\), '
    'actions: \\[TextButton\\(onPressed: \\(\\) => Navigator\\.pop\\(dialogContext, false\\), '
    'child: Text\\($_str\\)\\), '
    'TextButton\\(onPressed: \\(\\) => Navigator\\.pop\\(dialogContext, true\\), '
    'child: Text\\($_str\\)\\)\\]\\)\\) \\?\\? false;\$',
    dotAll: true,
  ).firstMatch(rest);
  if (m != null) {
    return ActionStep(
      StepKind.confirmDialog,
      title: _unquote(m[1]!),
      text: _unquote(m[2]!),
      extra: _unquote(m[3]!),
      code: _unquote(m[4]!),
      value: target,
    );
  }

  if (RegExp(
    r'^await showDatePicker\(context: context, initialDate: DateTime\.now\(\), '
    r'firstDate: DateTime\(1900\), lastDate: DateTime\(2100\)\);$',
  ).hasMatch(rest)) {
    return ActionStep(StepKind.datePicker, title: 'date', value: target);
  }
  if (rest == 'await showTimePicker(context: context, initialTime: TimeOfDay.now());') {
    return ActionStep(StepKind.datePicker, title: 'time', value: target);
  }

  m = RegExp("^await launchUrl\\(Uri\\(scheme: '(mailto|tel|sms)', path: $_str\\)\\);\$")
      .firstMatch(src);
  if (m != null) return ActionStep(StepKind.contact, title: m[1]!, text: _unquote(m[2]!));

  m = RegExp(
    '^await $_field\\.animateTo\\((0|\\1\\.position\\.maxScrollExtent), '
    'duration: const Duration\\(milliseconds: 300\\), curve: Curves\\.easeOut\\);\$',
  ).firstMatch(src);
  if (m != null) {
    return ActionStep(StepKind.scroll, field: m[1]!, title: m[2] == '0' ? 'top' : 'bottom');
  }
  bool indexed(String f) =>
      f.toLowerCase().contains('tabbarcontroller') ||
      f.toLowerCase().contains('carouselcontroller');
  m = RegExp('^$_field\\.(next|previous)\\(\\);\$').firstMatch(src);
  if (m != null && indexed(m[1]!)) {
    return ActionStep(StepKind.goToIndex, field: m[1]!, title: m[2]!);
  }
  m = RegExp('^$_field\\.animateTo\\((.+)\\);\$', dotAll: true).firstMatch(src);
  if (m != null && indexed(m[1]!)) {
    return ActionStep(StepKind.goToIndex, field: m[1]!, title: 'go', code: m[2]!);
  }
  m = RegExp(
    r'^await SharePlus\.instance\.share\(ShareParams\(text: (.+)\)\);$',
    dotAll: true,
  ).firstMatch(src);
  if (m != null) return ActionStep(StepKind.share, code: m[1]!);

  // `x = (await ImagePicker().pickImage(source: ImageSource.gallery))?.path;`
  m = RegExp(
    '^(?:$_field = )?\\(await ImagePicker\\(\\)\\.pickImage\\(source: ImageSource\\.(gallery|camera)\\)\\)\\?\\.path;\$',
  ).firstMatch(src);
  if (m != null) return ActionStep(StepKind.pickImage, title: m[2]!, value: m[1] ?? '');
  m = RegExp(
    '^await AppStorage\\.upload\\($_str, (.+?)(?:, folder: $_str)?\\);\$',
    dotAll: true,
  ).firstMatch(rest);
  if (m != null) {
    return ActionStep(
      StepKind.uploadFile,
      text: _unquote(m[1]!),
      code: m[2] == 'null' ? '' : m[2]!,
      extra: m[3] == null ? '' : _unquote(m[3]!),
      value: target,
    );
  }

  m = RegExp(
    '^await AppDownload\\.download\\((.+?)(?:, fileName: $_str)?\\);\$',
    dotAll: true,
  ).firstMatch(rest);
  if (m != null) {
    return ActionStep(
      StepKind.downloadFile,
      code: m[1]!,
      text: m[2] == null ? '' : _unquote(m[2]!),
      value: target,
    );
  }

  m = RegExp(r'^await AppBiometrics\.confirm\((.+)\);$', dotAll: true).firstMatch(rest);
  if (m != null) return ActionStep(StepKind.biometrics, code: m[1]!.trim(), value: target);
  m = RegExp(r'^await AppLocation\.(current|currentLatLng)\(\);$').firstMatch(rest);
  if (m != null) {
    return ActionStep(
      StepKind.location,
      title: m[1] == 'currentLatLng' ? 'latlng' : '',
      value: target,
    );
  }

  if (rest == 'await PushNotifications.requestPermission();') {
    return ActionStep(StepKind.push, title: 'permission', value: target);
  }
  if (rest == 'await PushNotifications.token();') {
    return ActionStep(StepKind.push, title: 'token', value: target);
  }
  m = RegExp('^await PushNotifications\\.(subscribe|unsubscribe)\\($_str\\);\$').firstMatch(src);
  if (m != null) return ActionStep(StepKind.push, title: m[1]!, text: _unquote(m[2]!));

  m = RegExp(
    r'^await StripePayments\.openPortal\((?:email: (.+))?\);$',
    dotAll: true,
  ).firstMatch(src);
  if (m != null) return ActionStep(StepKind.stripe, title: 'portal', code: m[1] ?? '');
  m = RegExp(
    '^await StripePayments\\.checkout\\($_str(?:, email: (.+?))?(?:, reference: (.+))?\\);\$',
    dotAll: true,
  ).firstMatch(rest);
  if (m != null) {
    return ActionStep(
      StepKind.stripe,
      field: _unquote(m[1]!),
      code: m[2] ?? '',
      extra: m[3] ?? '',
      value: target,
    );
  }

  m = RegExp('^$_field\\??\\.requestFocus\\(\\);\$').firstMatch(src);
  if (m != null) return ActionStep(StepKind.focus, field: m[1]!);

  // Only controllers: `x.clear()` of a list is a state update.
  m = RegExp('^$_field\\??\\.clear\\(\\);\$').firstMatch(src);
  if (m != null && m[1]!.toLowerCase().contains('signaturecontroller')) {
    return ActionStep(StepKind.signature, field: m[1]!);
  }
  if (m != null && m[1]!.toLowerCase().endsWith('controller')) {
    return ActionStep(StepKind.fieldText, title: 'clear', field: m[1]!);
  }
  m = RegExp('^$_field\\??\\.text = (.+);\$', dotAll: true).firstMatch(src);
  if (m != null && m[1]!.toLowerCase().endsWith('controller')) {
    return ActionStep(StepKind.fieldText, title: 'set', field: m[1]!, code: m[2]!);
  }

  m = RegExp('^$_field\\.currentState\\?\\.reset\\(\\);\$').firstMatch(src);
  if (m != null) return ActionStep(StepKind.resetForm, field: m[1]!);

  m = RegExp('^$_field\\.(start|stop|reset)\\(\\);\$').firstMatch(src);
  if (m != null && m[1]!.toLowerCase().contains('timercontroller')) {
    return ActionStep(StepKind.timer, title: m[2]!, field: m[1]!);
  }
  return null;
}
