import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Boxes to type a code, one character each (written by Flutteryx; edit it
/// in the Flutteryx panel). [onCompleted] runs when every box is filled.
class AppPinCode extends StatefulWidget {
  const AppPinCode({
    super.key,
    this.length = 6,
    this.fieldWidth = 44,
    this.fieldHeight = 48,
    this.spacing = 8,
    this.fontSize = 20,
    this.borderRadius = 8,
    this.borderWidth = 1.5,
    this.obscureText = false,
    this.numbersOnly = true,
    this.autofocus = false,
    this.textColor,
    this.fillColor,
    this.borderColor,
    this.activeBorderColor,
    this.onChanged,
    this.onCompleted,
  });

  final int length;
  final double fieldWidth;
  final double fieldHeight;
  final double spacing;
  final double fontSize;
  final double borderRadius;
  final double borderWidth;
  final bool obscureText;
  final bool numbersOnly;
  final bool autofocus;
  final Color? textColor;
  final Color? fillColor;
  final Color? borderColor;
  final Color? activeBorderColor;

  /// Keeps the typed code in the page (widget state).
  final ValueChanged<String>? onChanged;

  /// Actions to run when the code is complete.
  final Future<void> Function(String code)? onCompleted;

  @override
  State<AppPinCode> createState() => _AppPinCodeState();
}

class _AppPinCodeState extends State<AppPinCode> {
  final _controller = TextEditingController();
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _typed(String v) {
    setState(() {});
    widget.onChanged?.call(v);
    if (v.length == widget.length) widget.onCompleted?.call(v);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = _controller.text;
    final width = widget.length * widget.fieldWidth + (widget.length - 1) * widget.spacing;
    return SizedBox(
      width: width,
      height: widget.fieldHeight,
      child: Stack(
        children: [
          Row(
            children: [
              for (var i = 0; i < widget.length; i++) ...[
                if (i > 0) SizedBox(width: widget.spacing),
                Container(
                  width: widget.fieldWidth,
                  height: widget.fieldHeight,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: widget.fillColor,
                    borderRadius: BorderRadius.circular(widget.borderRadius),
                    border: Border.all(
                      width: widget.borderWidth,
                      color: _focus.hasFocus && i == text.length.clamp(0, widget.length - 1)
                          ? widget.activeBorderColor ?? theme.colorScheme.primary
                          : widget.borderColor ?? theme.dividerColor,
                    ),
                  ),
                  child: Text(
                    i < text.length ? (widget.obscureText ? '•' : text[i]) : '',
                    style: TextStyle(
                      fontSize: widget.fontSize,
                      fontWeight: FontWeight.w600,
                      color: widget.textColor ?? theme.colorScheme.onSurface,
                    ),
                  ),
                ),
              ],
            ],
          ),
          // The real (invisible) field over the boxes.
          Positioned.fill(
            child: Opacity(
              opacity: 0,
              child: TextField(
                controller: _controller,
                focusNode: _focus,
                autofocus: widget.autofocus,
                maxLength: widget.length,
                showCursor: false,
                enableInteractiveSelection: false,
                keyboardType: widget.numbersOnly ? TextInputType.number : TextInputType.text,
                inputFormatters: [
                  if (widget.numbersOnly) FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(widget.length),
                ],
                decoration: const InputDecoration(counterText: '', border: InputBorder.none),
                onChanged: _typed,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
