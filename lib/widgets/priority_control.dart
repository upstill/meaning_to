import 'package:flutter/material.dart';
import 'package:meaning_to/models/task.dart';
import 'package:meaning_to/theme/design.dart';

/// A task's priority shown as one colour swatch, flanked by − and + buttons.
///
/// When [onChanged] is null the swatch is shown alone (read-only, e.g. a
/// borrowed pursuit or guest user). [onDark] adapts the outline and button
/// colours for use on the blue featured-task card.
class PriorityControl extends StatelessWidget {
  final int priority;
  final ValueChanged<int>? onChanged;
  final bool onDark;
  final double swatchSize;

  const PriorityControl({
    super.key,
    required this.priority,
    this.onChanged,
    this.onDark = false,
    this.swatchSize = 16,
  });

  @override
  Widget build(BuildContext context) {
    final p = Task.clampPriority(priority);
    final label = Design.priorityLabels[p];
    final swatch = Tooltip(
      message: 'Priority: $label ($p of ${Task.kMaxPriority})',
      child: Container(
        width: swatchSize,
        height: swatchSize,
        decoration: BoxDecoration(
          color: Design.priorityColors[p],
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: onDark ? Colors.white : Design.border,
            width: onDark ? 1.5 : 1,
          ),
        ),
      ),
    );

    if (onChanged == null) {
      return Semantics(label: 'Priority $label', child: swatch);
    }

    return Semantics(
      label: 'Priority $label',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _button(
            icon: Icons.remove,
            tooltip: 'Lower priority',
            enabled: p > Task.kMinPriority,
            onPressed: () => onChanged!(p - 1),
          ),
          swatch,
          _button(
            icon: Icons.add,
            tooltip: 'Raise priority',
            enabled: p < Task.kMaxPriority,
            onPressed: () => onChanged!(p + 1),
          ),
        ],
      ),
    );
  }

  Widget _button({
    required IconData icon,
    required String tooltip,
    required bool enabled,
    required VoidCallback onPressed,
  }) {
    final color = onDark ? Colors.white : Design.textMuted;
    final disabled = onDark ? Colors.white38 : Design.textFaint;
    return SizedBox(
      width: 28,
      height: 28,
      child: IconButton(
        icon: Icon(icon, size: 16),
        tooltip: tooltip,
        onPressed: enabled ? onPressed : null,
        color: color,
        disabledColor: disabled,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 28, height: 28),
      ),
    );
  }
}
