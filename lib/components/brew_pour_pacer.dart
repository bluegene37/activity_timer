// Gene - Dec, 26, 2026: live brew pour pacer bar and pre-brew dose/ratio scaling strip
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/brew_theme.dart';

/// Shows live interpolated target grams and pour-window progress while pouring.
class BrewPourPacerCard extends StatelessWidget {
  const BrewPourPacerCard({
    required this.pacedGrams,
    required this.targetGrams,
    required this.progress,
    required this.isPouring,
    required this.palette,
    super.key,
  });

  final int pacedGrams;
  final int targetGrams;
  final double progress;
  final bool isPouring;
  final BrewPalette palette;

  @override
  Widget build(BuildContext context) {
    final barColor = isPouring ? palette.lead : palette.inkSoft;
    final label =
        isPouring
            ? 'Scale pace: ${pacedGrams}g / ${targetGrams}g'
            : 'Target reached: ${targetGrams}g';

    return Container(
      key: const Key('brew-pour-pacer'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: palette.paperRaised,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: isPouring ? palette.ink : palette.inkSoft,
                  ),
                ),
              ),
              Text(
                '${(progress * 100).round()}%',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: barColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progress.clamp(0.0, 1.0),
              minHeight: 7,
              backgroundColor: palette.hairline,
              valueColor: AlwaysStoppedAnimation<Color>(barColor),
            ),
          ),
        ],
      ),
    );
  }
}

/// Pre-start inline dose and ratio scaler so brewers can tweak batch size
/// without duplicating or permanently editing a recipe.
class BrewPreStartScalerBar extends StatelessWidget {
  const BrewPreStartScalerBar({
    required this.doseGrams,
    required this.ratio,
    required this.totalWaterGrams,
    required this.hasOverride,
    required this.palette,
    required this.onDoseChanged,
    required this.onRatioChanged,
    required this.onSaveToRecipe,
    required this.onResetScaling,
    super.key,
  });

  final double doseGrams;
  final double ratio;
  final int totalWaterGrams;
  final bool hasOverride;
  final BrewPalette palette;
  final ValueChanged<double> onDoseChanged;
  final ValueChanged<double> onRatioChanged;
  final VoidCallback onSaveToRecipe;
  final VoidCallback onResetScaling;

  String _formatNumber(double value) =>
      value.truncateToDouble() == value
          ? value.toStringAsFixed(0)
          : value.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('brew-prestart-scaler'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.paperRaised,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _StepperPill(
                label: 'Dose',
                valueText: '${_formatNumber(doseGrams)}g',
                decrementKey: const Key('brew-dose-decrement'),
                incrementKey: const Key('brew-dose-increment'),
                palette: palette,
                onDecrement: () => onDoseChanged(doseGrams - 1),
                onIncrement: () => onDoseChanged(doseGrams + 1),
              ),
              _StepperPill(
                label: 'Ratio',
                valueText: '1:${_formatNumber(ratio)}',
                decrementKey: const Key('brew-ratio-decrement'),
                incrementKey: const Key('brew-ratio-increment'),
                palette: palette,
                onDecrement: () => onRatioChanged(ratio - 0.5),
                onIncrement: () => onRatioChanged(ratio + 0.5),
              ),
              Text(
                'Total ${totalWaterGrams}g',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: palette.inkSoft,
                ),
              ),
            ],
          ),
          if (hasOverride) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton(
                  key: const Key('brew-save-scaling'),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    onSaveToRecipe();
                  },
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: palette.lead,
                  ),
                  child: const Text('Save to recipe'),
                ),
                TextButton(
                  key: const Key('brew-reset-scaling'),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    onResetScaling();
                  },
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: palette.inkSoft,
                  ),
                  child: const Text('Reset scale'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _StepperPill extends StatelessWidget {
  const _StepperPill({
    required this.label,
    required this.valueText,
    required this.decrementKey,
    required this.incrementKey,
    required this.palette,
    required this.onDecrement,
    required this.onIncrement,
  });

  final String label;
  final String valueText;
  final Key decrementKey;
  final Key incrementKey;
  final BrewPalette palette;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;

  @override
  Widget build(BuildContext context) {
    // Gene - Dec, 26, 2026: wrap stepper controls cleanly so 320px @ 2.0x text scale never overflows
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 2,
      runSpacing: 0,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: palette.inkSoft)),
        SizedBox(
          width: 44,
          height: 44,
          child: IconButton(
            key: decrementKey,
            tooltip: 'Decrease $label',
            padding: EdgeInsets.zero,
            icon: Icon(
              CupertinoIcons.minus_circle,
              size: 20,
              color: palette.ink,
            ),
            onPressed: () {
              HapticFeedback.selectionClick();
              onDecrement();
            },
          ),
        ),
        Text(
          valueText,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: palette.ink,
          ),
        ),
        SizedBox(
          width: 44,
          height: 44,
          child: IconButton(
            key: incrementKey,
            tooltip: 'Increase $label',
            padding: EdgeInsets.zero,
            icon: Icon(
              CupertinoIcons.plus_circle,
              size: 20,
              color: palette.ink,
            ),
            onPressed: () {
              HapticFeedback.selectionClick();
              onIncrement();
            },
          ),
        ),
      ],
    );
  }
}
