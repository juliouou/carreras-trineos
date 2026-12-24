import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Joystick virtual táctil y con mouse para conducir el trineo.
/// Emite un `Offset(dx, dy)` normalizado en el rango `[-1, 1]`.
class VirtualJoystick extends StatefulWidget {
  const VirtualJoystick({
    super.key,
    required this.onChanged,
    this.size = 118,
  });

  final ValueChanged<Offset> onChanged;
  final double size;

  @override
  State<VirtualJoystick> createState() => _VirtualJoystickState();
}

class _VirtualJoystickState extends State<VirtualJoystick> {
  Offset _knob = Offset.zero;

  double get _maxRadius => widget.size * 0.34;

  void _updateFromLocal(Offset localPosition) {
    final center = Offset(widget.size / 2, widget.size / 2);
    final delta = localPosition - center;
    final dist = delta.distance;
    final clamped = dist > _maxRadius
        ? Offset(delta.dx / dist * _maxRadius, delta.dy / dist * _maxRadius)
        : delta;

    setState(() => _knob = clamped);
    widget.onChanged(Offset(
      clamped.dx / _maxRadius,
      clamped.dy / _maxRadius,
    ));
  }

  void _reset() {
    setState(() => _knob = Offset.zero);
    widget.onChanged(Offset.zero);
  }

  @override
  Widget build(BuildContext context) {
    final knobSize = widget.size * 0.42;

    return Semantics(
      label: 'Joystick de conducción del trineo',
      child: GestureDetector(
        onPanStart: (d) => _updateFromLocal(d.localPosition),
        onPanUpdate: (d) => _updateFromLocal(d.localPosition),
        onPanEnd: (_) => _reset(),
        onPanCancel: _reset,
        child: Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.black.withValues(alpha: 0.42),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.45),
              width: 2,
            ),
            boxShadow: const [
              BoxShadow(
                color: Colors.black38,
                blurRadius: 10,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Indicadores cardinales discretos
              Positioned(
                top: 8,
                child: Icon(Icons.keyboard_arrow_up,
                    size: 18, color: Colors.white.withValues(alpha: 0.65)),
              ),
              Positioned(
                bottom: 8,
                child: Icon(Icons.keyboard_arrow_down,
                    size: 18, color: Colors.white.withValues(alpha: 0.65)),
              ),
              Positioned(
                left: 8,
                child: Icon(Icons.keyboard_arrow_left,
                    size: 18, color: Colors.white.withValues(alpha: 0.65)),
              ),
              Positioned(
                right: 8,
                child: Icon(Icons.keyboard_arrow_right,
                    size: 18, color: Colors.white.withValues(alpha: 0.65)),
              ),
              Transform.translate(
                offset: _knob,
                child: Container(
                  width: knobSize,
                  height: knobSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF38BDF8), Color(0xFF0284C7)],
                    ),
                    border: Border.all(color: Colors.white, width: 2.2),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF38BDF8).withValues(alpha: 0.45),
                        blurRadius: math.max(6, _knob.distance * 0.25),
                      ),
                    ],
                  ),
                  child: const Icon(Icons.sports_esports,
                      color: Colors.white, size: 22),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
