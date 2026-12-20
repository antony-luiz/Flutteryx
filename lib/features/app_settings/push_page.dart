import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';
import '../../core/project/push_notifications.dart';
import '../editor/editor_controller.dart';
import '../../app/links.dart';

/// Configurações do app › Notificações push: connects the app to a Firebase
/// project (Cloud Messaging) with the identifiers of the Firebase console.
/// The actions "Notificação push" ask for permission, read the device token
/// and subscribe to topics.
class PushPage extends ConsumerStatefulWidget {
  const PushPage({super.key});

  @override
  ConsumerState<PushPage> createState() => _PushPageState();
}

class _PushPageState extends ConsumerState<PushPage> {
  late final _ctrl = ref.read(editorProvider.notifier);
  late final PushConfig _initial = _ctrl.pushConfig ?? const PushConfig();
  late final _project = TextEditingController(text: _initial.projectId);
  late final _sender = TextEditingController(text: _initial.messagingSenderId);
  late final _apiKey = TextEditingController(text: _initial.apiKey);
  late final _android = TextEditingController(text: _initial.androidAppId);
  late final _ios = TextEditingController(text: _initial.iosAppId);
  String? _message;
  bool _error = false;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_project, _sender, _apiKey, _android, _ios]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final config = PushConfig(
      projectId: _project.text.trim(),
      messagingSenderId: _sender.text.trim(),
      apiKey: _apiKey.text.trim(),
      androidAppId: _android.text.trim(),
      iosAppId: _ios.text.trim(),
    );
    if (!config.isComplete) {
      return setState(() {
        _error = true;
        _message = tr(
          'Preencha o ID do projeto, o ID do remetente, a chave de API e o ID do app (Android '
          'ou iOS).',
        );
      });
    }
    setState(() => _busy = true);
    final note = await _ctrl.savePush(config);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = note != null;
      _message = note ?? tr('Notificações push ativadas no app.');
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(editorProvider.select((s) => s.revision));
    final c = LoomColors.of(context);
    final on = _ctrl.pushConfig != null;
    Widget field(String label, TextEditingController ctrl, String hint) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          SizedBox(width: 210, child: Text(label)),
          Expanded(
            child: TextField(
              controller: ctrl,
              style: monoStyle(size: 12.5),
              decoration: InputDecoration(hintText: hint),
            ),
          ),
        ],
      ),
    );
    Widget check(bool ok, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 3, right: 8),
            child: StatusDot(color: ok ? Loom.success : Loom.warning),
          ),
          Expanded(
            child: Text(text, style: TextStyle(color: c.textMuted, height: 1.4)),
          ),
        ],
      ),
    );
    return Container(
      color: c.bg,
      child: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 28),
            child: Align(
              alignment: Alignment.topLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 860),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SectionPageHeader(
                      icon: TablerIcons.bell_ringing,
                      title: tr('Notificações push'),
                      subtitle: tr(
                        'As notificações usam o Firebase Cloud Messaging (grátis). No console do '
                        'Firebase, abra Configurações do projeto › Geral e copie os valores abaixo '
                        '(são identificadores públicos do app, não senhas).',
                      ),
                      actions: [
                        OutlinedButton.icon(
                          onPressed: () => openUrl('https://console.firebase.google.com/'),
                          icon: const Icon(TablerIcons.external_link, size: 14),
                          label: Text(tr('Abrir o console do Firebase')),
                        ),
                      ],
                    ),
                    SectionLabel(tr('PROJETO DO FIREBASE')),
                    const SizedBox(height: 10),
                    field(tr('ID do projeto'), _project, 'meu-app-1234'),
                    field(tr('ID do remetente (número do projeto)'), _sender, '123456789012'),
                    field(tr('Chave de API da Web'), _apiKey, 'AIza…'),
                    field(tr('ID do app Android'), _android, '1:123456789012:android:abc123'),
                    field(tr('ID do app iOS (opcional)'), _ios, '1:123456789012:ios:abc123'),
                    if (_message != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4, bottom: 8),
                        child: Text(
                          _message!,
                          style: TextStyle(color: _error ? Loom.error : Loom.success),
                        ),
                      ),
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton(
                        onPressed: _busy ? null : _save,
                        child: Text(on ? tr('Salvar') : tr('Ativar notificações push')),
                      ),
                    ),
                    const SizedBox(height: 24),
                    SectionLabel(tr('O QUE O EDITOR FAZ E O QUE FALTA')),
                    const SizedBox(height: 10),
                    check(on, tr('Arquivo lib/notifications/push_notifications.dart no app.')),
                    check(
                      _ctrl.pushStartsInMain,
                      tr('PushNotifications.init() chamado no main.dart antes do runApp.'),
                    ),
                    check(
                      pushPackages.every(
                        (x) => ref.read(editorProvider).pubspec?.dependencies.contains(x) ?? false,
                      ),
                      tr('Pacotes firebase_core e firebase_messaging no pubspec.yaml.'),
                    ),
                    check(
                      false,
                      tr(
                        'iOS (feito por você no Xcode e no Firebase): ativar "Push Notifications" '
                        'e "Background Modes › Remote notifications", e enviar a chave APNs no '
                        'console do Firebase.',
                      ),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: c.surface,
                        border: Border.all(color: c.border),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        tr(
                          'Como usar: no fluxo de ações, o bloco "Notificação push" pede a '
                          'permissão, pega o endereço (token) do aparelho para você guardar com o '
                          'usuário, e assina tópicos. Para enviar, use o console do Firebase '
                          '(Messaging) ou o seu servidor; o envio nunca sai do app.',
                        ),
                        style: TextStyle(color: c.textMuted, height: 1.45),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_busy) const LinearProgressIndicator(minHeight: 2),
        ],
      ),
    );
  }
}
