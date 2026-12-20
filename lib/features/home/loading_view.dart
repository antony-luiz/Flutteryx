import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../app/theme.dart';

import '../../app/i18n.dart';

/// Full-window screen shown while a project opens: logo, project name, the
/// current step and a progress bar.
class ProjectLoadingView extends StatelessWidget {
  const ProjectLoadingView({
    super.key,
    required this.root,
    required this.text,
    required this.fraction,
  });

  final String? root;
  final String text;

  /// 0..1, or null while the size is not known yet.
  final double? fraction;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final name = root == null ? '' : p.basename(root!);
    return Material(
      color: c.bg,
      child: Center(
        child: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset('assets/branding/flutteryx_icon_256.png', width: 72, height: 72),
              const SizedBox(height: 20),
              Text(
                name.isEmpty ? tr('Abrindo projeto') : trf('Abrindo {0}', [name]),
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w600),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 18),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: fraction ?? 0),
                  duration: const Duration(milliseconds: 200),
                  builder: (context, v, _) => LinearProgressIndicator(
                    value: fraction == null ? null : v,
                    minHeight: 6,
                    color: LoomColors.of(context).accent,
                    backgroundColor: c.surface2,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                text,
                style: TextStyle(color: c.textMuted),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
              Text(
                tr('Projetos grandes podem levar alguns segundos.'),
                style: TextStyle(color: c.textMuted, fontSize: 11.5),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
