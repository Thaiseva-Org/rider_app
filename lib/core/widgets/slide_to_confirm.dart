import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart';

/// Swipe-to-confirm control for critical rider actions (acknowledge, food
/// received, out for delivery, acknowledge delivery). A deliberate swipe
/// avoids accidental taps while riding; it shows a spinner while [onConfirm]
/// runs and resets if it fails.
class SlideToConfirm extends StatefulWidget {
  final String label;
  final Future<void> Function() onConfirm;
  final bool enabled;
  final String? disabledLabel;
  final Gradient gradient;
  final IconData icon;

  const SlideToConfirm({
    super.key,
    required this.label,
    required this.onConfirm,
    this.enabled = true,
    this.disabledLabel,
    this.gradient = AppColors.heroGradient,
    this.icon = Icons.arrow_forward_rounded,
  });

  @override
  State<SlideToConfirm> createState() => _SlideToConfirmState();
}

class _SlideToConfirmState extends State<SlideToConfirm> {
  static const _height = 62.0;
  static const _knob = 52.0;
  double _drag = 0;
  bool _busy = false;

  Future<void> _complete(double max) async {
    setState(() {
      _drag = max;
      _busy = true;
    });
    HapticFeedback.mediumImpact();
    try {
      await widget.onConfirm();
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _drag = 0;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.enabled && !_busy;
    return LayoutBuilder(
      builder: (context, constraints) {
        final max = constraints.maxWidth - _knob - 10;
        final progress = max <= 0 ? 0.0 : (_drag / max).clamp(0.0, 1.0);
        return Semantics(
          button: true,
          enabled: active,
          label: widget.label,
          onTap: active ? () => _complete(max) : null,
          child: Container(
            height: _height,
            decoration: BoxDecoration(
              gradient: widget.enabled ? widget.gradient : null,
              color: widget.enabled ? null : const Color(0xFFE2E8F0),
              borderRadius: BorderRadius.circular(_height / 2),
              boxShadow: widget.enabled
                  ? [
                      BoxShadow(
                        color: AppColors.navy900.withValues(alpha: 0.25),
                        blurRadius: 18,
                        offset: const Offset(0, 8),
                      ),
                    ]
                  : null,
            ),
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                Center(
                  child: Opacity(
                    opacity: (1 - progress * 1.4).clamp(0.0, 1.0),
                    child: Padding(
                      padding: const EdgeInsets.only(left: _knob),
                      child: Text(
                        widget.enabled
                            ? widget.label
                            : (widget.disabledLabel ?? widget.label),
                        style: TextStyle(
                          color: widget.enabled
                              ? Colors.white
                              : AppColors.inkSubtle,
                          fontWeight: FontWeight.w800,
                          fontSize: 15.5,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 5 + _drag,
                  child: GestureDetector(
                    onHorizontalDragUpdate: active
                        ? (d) => setState(
                            () => _drag = (_drag + d.delta.dx).clamp(0, max),
                          )
                        : null,
                    onHorizontalDragEnd: active
                        ? (_) {
                            if (progress > 0.82) {
                              _complete(max);
                            } else {
                              setState(() => _drag = 0);
                            }
                          }
                        : null,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      width: _knob,
                      height: _knob,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x33000000),
                            blurRadius: 8,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: _busy
                          ? const Padding(
                              padding: EdgeInsets.all(15),
                              child: CircularProgressIndicator(
                                strokeWidth: 2.6,
                              ),
                            )
                          : Icon(
                              widget.enabled
                                  ? widget.icon
                                  : Icons.lock_outline_rounded,
                              color: widget.enabled
                                  ? AppColors.navy900
                                  : AppColors.inkSubtle,
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
