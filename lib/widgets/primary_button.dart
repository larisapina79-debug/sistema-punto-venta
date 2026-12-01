import 'package:flutter/material.dart';

const Color _kGreen = Color(0xFF63B7C4);
const Color _kSoftBg = Color(0xFFECF6F8);
const Color _kPressedBg = Color(0xFFD9E2E4);

class PrimaryButton extends StatelessWidget {
  final String text;
  final VoidCallback? onPressed;
  final bool loading;
  final double? width;
  final double height;
  final IconData? icon;
  final double fontSize;
  final double iconSize;

  const PrimaryButton({
    super.key,
    required this.text,
    required this.onPressed,
    this.loading = false,
    this.width,
    this.height = 54,
    this.icon,
    this.fontSize = 16,
    this.iconSize = 20,
  });

  static BoxDecoration decoration() {
    return BoxDecoration(
      color: _kSoftBg,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(
        color: _kGreen,
        width: 1.5,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width ?? double.infinity,
      height: height,
      child: ElevatedButton(
        onPressed: loading ? null : onPressed,
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith<Color>(
            (states) {
              if (states.contains(WidgetState.disabled)) {
                return _kSoftBg.withValues(alpha: 0.6);
              }
              if (states.contains(WidgetState.pressed) ||
                  states.contains(WidgetState.hovered)) {
                return _kPressedBg;
              }
              return _kSoftBg;
            },
          ),
          foregroundColor:
              const WidgetStatePropertyAll(Colors.black),
          elevation: const WidgetStatePropertyAll(0),
          shadowColor:
              const WidgetStatePropertyAll(Colors.transparent),
          splashFactory: NoSplash.splashFactory,
          padding: WidgetStatePropertyAll(
            EdgeInsets.symmetric(
              horizontal: height < 54 ? 12 : 24,
              vertical: height < 54 ? 0 : 14,
            ),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          side: WidgetStateProperty.resolveWith<BorderSide>(
            (states) {
              final disabled =
                  states.contains(WidgetState.disabled);
              return BorderSide(
                color: disabled
                    ? _kGreen.withValues(alpha: 0.5)
                    : _kGreen,
                width: 1.5,
              );
            },
          ),
          overlayColor:
              const WidgetStatePropertyAll(Colors.transparent),
        ),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: loading
              ? const SizedBox(
                  key: ValueKey('loading'),
                  width: 23,
                  height: 23,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: _kGreen,
                  ),
                )
              : Row(
                  key: const ValueKey('text'),
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (icon != null) ...[
                      Icon(
                        icon,
                        color: _kGreen,
                        size: iconSize,
                      ),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.black,
                          fontSize: fontSize,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0,
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}