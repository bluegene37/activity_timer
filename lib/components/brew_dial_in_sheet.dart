// Gene - Dec, 26, 2026: modal sheets for logging pour-over dial-in notes and browsing recipe brew history
import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../controllers/brew_controller.dart';
import '../models/brew_log_entry.dart';
import '../models/brew_recipe.dart';
import '../services/database_service.dart';
import '../services/locator.dart';
import '../theme/brew_theme.dart';

String _formatBrewClock(int seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

String _formatCompactNum(double value) =>
    value.truncateToDouble() == value
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(1);

/// Opens the quick post-brew tasting & dial-in sheet. Returns the saved
/// [BrewLogEntry], or null if cancelled.
Future<BrewLogEntry?> showBrewDialInEntrySheet({
  required BuildContext context,
  required BrewRecipe recipe,
  required int actualSeconds,
  BrewLogEntry? previousLog,
}) {
  final palette = BrewTheme.of(context);
  return showModalBottomSheet<BrewLogEntry>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder:
        (sheetContext) => _BrewDialInEntrySheetBody(
          recipe: recipe,
          actualSeconds: actualSeconds,
          previousLog: previousLog,
          palette: palette,
        ),
  );
}

class _BrewDialInEntrySheetBody extends StatefulWidget {
  const _BrewDialInEntrySheetBody({
    required this.recipe,
    required this.actualSeconds,
    required this.previousLog,
    required this.palette,
  });

  final BrewRecipe recipe;
  final int actualSeconds;
  final BrewLogEntry? previousLog;
  final BrewPalette palette;

  @override
  State<_BrewDialInEntrySheetBody> createState() =>
      _BrewDialInEntrySheetBodyState();
}

class _BrewDialInEntrySheetBodyState extends State<_BrewDialInEntrySheetBody> {
  late final TextEditingController _beanController;
  late final TextEditingController _grindController;
  late final TextEditingController _tempController;
  late final TextEditingController _notesController;
  int _rating = 4;
  BrewTasteDirection _direction = BrewTasteDirection.balanced;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final prev = widget.previousLog;
    _beanController = TextEditingController(text: prev?.beanName ?? '');
    _grindController = TextEditingController(text: prev?.grindSetting ?? '');
    _tempController = TextEditingController(
      text:
          prev?.waterTempC != null ? _formatCompactNum(prev!.waterTempC!) : '',
    );
    _notesController = TextEditingController();
  }

  @override
  void dispose() {
    _beanController.dispose();
    _grindController.dispose();
    _tempController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) {
      return;
    }
    setState(() => _saving = true);
    final bean = _beanController.text.trim();
    final grind = _grindController.text.trim();
    final tempText = _tempController.text.trim();
    final notes = _notesController.text.trim();
    final parsedTemp = double.tryParse(tempText);

    final entry = BrewLogEntry(
      recipeId: widget.recipe.id,
      recipeName: widget.recipe.name,
      method: widget.recipe.method,
      doseGrams: widget.recipe.doseGrams,
      ratio: widget.recipe.ratio,
      waterGrams: widget.recipe.totalWaterGrams,
      actualSeconds: widget.actualSeconds,
      targetSeconds: widget.recipe.totalSeconds,
      grindSetting: grind.isEmpty ? null : grind,
      waterTempC: parsedTemp,
      beanName: bean.isEmpty ? null : bean,
      rating: _rating,
      tasteDirection: _direction,
      notes: notes.isEmpty ? null : notes,
    );

    if (locator.isRegistered<BrewController>()) {
      await locator<BrewController>().saveBrewLog(entry);
    } else {
      await DatabaseService().saveBrewLog(entry);
    }

    if (mounted) {
      Navigator.pop(context, entry);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Material(
        color: palette.paperRaised,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Log Tasting',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: palette.ink,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      icon: Icon(
                        CupertinoIcons.xmark_circle_fill,
                        size: 22,
                        color: palette.inkSoft,
                      ),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: palette.paper,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: palette.hairline),
                  ),
                  child: Text(
                    '${_formatCompactNum(widget.recipe.doseGrams)}g · '
                    '1:${_formatCompactNum(widget.recipe.ratio)} · '
                    '${widget.recipe.totalWaterGrams}g · '
                    '${_formatBrewClock(widget.actualSeconds)} actual',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: palette.inkSoft,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Rating',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: palette.inkSoft,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 4,
                  children: [
                    for (var star = 1; star <= 5; star++)
                      SizedBox(
                        width: 44,
                        height: 44,
                        child: IconButton(
                          key: Key('dial-in-star-$star'),
                          tooltip: '$star stars',
                          padding: EdgeInsets.zero,
                          icon: Icon(
                            star <= _rating
                                ? CupertinoIcons.star_fill
                                : CupertinoIcons.star,
                            size: 26,
                            color:
                                star <= _rating
                                    ? palette.lead
                                    : palette.inkSoft,
                          ),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            setState(() => _rating = star);
                          },
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'Taste balance',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: palette.inkSoft,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final dir in BrewTasteDirection.values)
                      ChoiceChip(
                        label: Text(dir.displayName),
                        selected: _direction == dir,
                        selectedColor: palette.lead.withValues(alpha: 0.16),
                        labelStyle: TextStyle(
                          color: _direction == dir ? palette.lead : palette.ink,
                          fontWeight:
                              _direction == dir
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                        ),
                        onSelected: (_) {
                          HapticFeedback.selectionClick();
                          setState(() => _direction = dir);
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  _direction.dialInHint,
                  style: TextStyle(
                    fontSize: 13,
                    color: palette.lead,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  key: const Key('dial-in-bean-field'),
                  controller: _beanController,
                  decoration: const InputDecoration(
                    labelText: 'Bean / Roaster (optional)',
                    hintText: 'e.g. Ethiopia Guji washed',
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        key: const Key('dial-in-grind-field'),
                        controller: _grindController,
                        decoration: const InputDecoration(
                          labelText: 'Grind setting',
                          hintText: 'e.g. 24 clicks',
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        key: const Key('dial-in-temp-field'),
                        controller: _tempController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Temp (°C)',
                          hintText: '93',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('dial-in-notes-field'),
                  controller: _notesController,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Tasting notes (optional)',
                    hintText: 'Aroma, sweetness, body...',
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    key: const Key('dial-in-save-button'),
                    onPressed: _saving ? null : _save,
                    child: const Text('Save Tasting Log'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens the recipe's dial-in journal history sheet with the latest adjustment
/// hint pinned at the top.
Future<void> showBrewJournalSheet({
  required BuildContext context,
  required BrewRecipe recipe,
  required BrewController controller,
}) {
  final palette = BrewTheme.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder:
        (sheetContext) => _BrewJournalSheetBody(
          recipe: recipe,
          controller: controller,
          palette: palette,
        ),
  );
}

class _BrewJournalSheetBody extends StatefulWidget {
  const _BrewJournalSheetBody({
    required this.recipe,
    required this.controller,
    required this.palette,
  });

  final BrewRecipe recipe;
  final BrewController controller;
  final BrewPalette palette;

  @override
  State<_BrewJournalSheetBody> createState() => _BrewJournalSheetBodyState();
}

class _BrewJournalSheetBodyState extends State<_BrewJournalSheetBody> {
  List<BrewLogEntry> _logs = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final entries = await widget.controller.getLogsForRecipe(widget.recipe.id);
    if (!mounted) {
      return;
    }
    setState(() {
      _logs = entries;
      _loading = false;
    });
  }

  Future<void> _delete(BrewLogEntry entry) async {
    await widget.controller.deleteBrewLog(entry.id, widget.recipe.id);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final dateFormat = DateFormat('MMM d, h:mm a');

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.9,
      builder:
          (context, scrollController) => Material(
            color: palette.paperRaised,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            ),
            child: ListView(
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Dial-In Journal',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: palette.ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.recipe.name,
                            style: TextStyle(
                              fontSize: 13,
                              color: palette.inkSoft,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      icon: Icon(
                        CupertinoIcons.xmark_circle_fill,
                        size: 22,
                        color: palette.inkSoft,
                      ),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 32),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_logs.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    child: Text(
                      'No tastings logged for this recipe yet. Finish a brew to capture drawdown time, grind setting, and taste notes.',
                      style: TextStyle(color: palette.inkSoft),
                    ),
                  )
                else ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: palette.lead.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: palette.lead.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Next brew tip',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: palette.lead,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _logs.first.tasteDirection.dialInHint,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: palette.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  for (final entry in _logs)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: palette.paper,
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
                                  '★ ${entry.rating} · ${entry.tasteDirection.displayName}',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: palette.ink,
                                  ),
                                ),
                              ),
                              Text(
                                dateFormat.format(entry.brewedAt),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: palette.inkSoft,
                                ),
                              ),
                              IconButton(
                                tooltip: 'Delete log',
                                constraints: const BoxConstraints(
                                  minWidth: 44,
                                  minHeight: 44,
                                ),
                                icon: Icon(
                                  CupertinoIcons.trash,
                                  size: 16,
                                  color: palette.inkSoft,
                                ),
                                onPressed: () => unawaited(_delete(entry)),
                              ),
                            ],
                          ),
                          Text(
                            '${_formatCompactNum(entry.doseGrams)}g · '
                            '1:${_formatCompactNum(entry.ratio)} · '
                            '${entry.waterGrams}g · '
                            '${_formatBrewClock(entry.actualSeconds)} actual',
                            style: TextStyle(
                              fontSize: 13,
                              color: palette.inkSoft,
                            ),
                          ),
                          if (entry.beanName != null ||
                              entry.grindSetting != null ||
                              entry.waterTempC != null) ...[
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                if (entry.beanName != null)
                                  Text(
                                    entry.beanName!,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: palette.ink,
                                    ),
                                  ),
                                if (entry.grindSetting != null)
                                  Text(
                                    'Grind: ${entry.grindSetting}',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: palette.inkSoft,
                                    ),
                                  ),
                                if (entry.waterTempC != null)
                                  Text(
                                    '${_formatCompactNum(entry.waterTempC!)}°C',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: palette.inkSoft,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                          if (entry.notes != null &&
                              entry.notes!.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              entry.notes!,
                              style: TextStyle(
                                fontSize: 13,
                                color: palette.ink,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
    );
  }
}
