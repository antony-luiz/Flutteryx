import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:window_manager/window_manager.dart';

import '../../app/theme.dart';

/// Custom title bar: drag area + window buttons.
/// Left padding of the bar's content and width of the minimize/close
/// buttons on its right, so a group can be centered in the whole window.
const titleBarLeftPadding = 10.0;
const titleBarWindowButtonsWidth = 2 * _winButtonWidth;
const _winButtonWidth = 46.0;

class LoomTitleBar extends StatelessWidget {
  const LoomTitleBar({super.key, required this.children, this.height = 44});

  final List<Widget> children;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          // Always maximized: no drag area (dragging or double-clicking
          // the title would restore the window).
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: titleBarLeftPadding),
              child: Row(children: children),
            ),
          ),
          const _WindowButtons(),
        ],
      ),
    );
  }
}

class LoomLogo extends StatelessWidget {
  const LoomLogo({super.key, this.size = 22});
  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * 0.22),
    child: Image.asset(
      'assets/branding/flutteryx_icon_256.png',
      width: size,
      height: size,
      filterQuality: FilterQuality.medium,
    ),
  );
}

/// The Flutteryx "X" alone, in one color, for the title bar (DESIGN.md ›
/// Icons): grey like the rail icons, no tile. Same geometry as
/// `tool/make_icon.py` (1024 grid), fitted to [size].
class LoomMark extends StatelessWidget {
  const LoomMark({super.key, this.size = 16, this.color});
  final double size;

  /// Defaults to `textSecondary`.
  final Color? color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _MarkPainter(color ?? LoomColors.of(context).textSecondary),
  );
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.color);
  final Color color;

  // tool/make_icon.py: LONG, SHORT, DOT and STROKE; the glyph spans
  // 247..777 of the 1024 grid (round caps included).
  static const _from = 247.0, _span = 530.0, _stroke = 150.0;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / _span;
    Offset o(double x, double y) => Offset((x - _from) * k, (y - _from) * k);
    final line = Paint()
      ..color = color
      ..strokeWidth = _stroke * k
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(o(322, 322), o(702, 702), line);
    canvas.drawLine(o(702, 322), o(540, 484), line);
    canvas.drawCircle(o(330, 694), 75 * k, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.color != color;
}

class _WindowButtons extends StatefulWidget {
  const _WindowButtons();

  @override
  State<_WindowButtons> createState() => _WindowButtonsState();
}

class _WindowButtonsState extends State<_WindowButtons> with WindowListener {
  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  /// Locked maximized: any restore (Win+Down, Aero Snap) maximizes again.
  @override
  void onWindowUnmaximize() {
    windowManager.maximize().catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _WinButton(icon: TablerIcons.minus, onTap: windowManager.minimize),
        _WinButton(icon: TablerIcons.x, onTap: windowManager.close, danger: true),
      ],
    );
  }
}

class _WinButton extends StatefulWidget {
  const _WinButton({required this.icon, required this.onTap, this.danger = false});
  final IconData icon;
  final VoidCallback onTap;
  final bool danger;

  @override
  State<_WinButton> createState() => _WinButtonState();
}

class _WinButtonState extends State<_WinButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          width: _winButtonWidth,
          height: double.infinity,
          color: _hover ? (widget.danger ? const Color(0xFFE81123) : c.hover) : null,
          child: Icon(
            widget.icon,
            size: 15,
            color: _hover && widget.danger ? Colors.white : c.textSecondary,
          ),
        ),
      ),
    );
  }
}
