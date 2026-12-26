import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:signals/signals_flutter.dart';

// Gene - Dec, 26, 2026: import brew dial-in journal sheet
import '../components/brew_dial_in_sheet.dart';
import '../controllers/brew_controller.dart';
import '../models/brew_recipe.dart';
import '../routes/app_pages.dart';
import '../routes/app_routes.dart';
import '../services/database_service.dart';
import '../services/locator.dart';
import '../services/ui_messenger.dart';
// Gene - Nov, 14, 2026: Import AppTheme for contrast-safe foreground color on accent fills.
import '../theme/app_theme.dart';
import '../theme/brew_theme.dart';

class BrewListScreen extends StatelessWidget {
  const BrewListScreen({super.key});

  static String _duration(int seconds) =>
      '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

  static String _ratio(double ratio) {
    if (ratio.truncateToDouble() == ratio) {
      return ratio.toStringAsFixed(0);
    }
    final twoDecimals = ratio.toStringAsFixed(2);
    return twoDecimals.endsWith('0') ? ratio.toStringAsFixed(1) : twoDecimals;
  }

  Future<void> _confirmDelete(
    BrewController controller,
    BrewRecipe recipe,
  ) async {
    final confirmed = await UiMessenger().confirm(
      title: 'Delete Brew',
      message: 'Are you sure you want to delete "${recipe.name}"?',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (confirmed) {
      await controller.deleteBrew(recipe.id);
    }
  }

  void _openLibrary(
    BuildContext context,
    BrewController controller,
    BrewPalette palette,
  ) {
    final templates = DatabaseService().getBrewTemplates();
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        backgroundColor: Colors.transparent,
        builder:
            (sheetContext) => Material(
              color: palette.paperRaised,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      // Gene - Dec, 25, 2026: add labeled close button for keyboard and screen reader users
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Brew Library',
                              style: TextStyle(
                                fontSize: 22,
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
                            onPressed: () => Navigator.pop(sheetContext),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    for (final template in templates)
                      ListTile(
                        title: Text(
                          template.name,
                          style: TextStyle(color: palette.ink),
                        ),
                        subtitle: Text(
                          '${template.method.displayName} · '
                          '${template.totalWaterGrams}g · '
                          '${_duration(template.totalSeconds)}',
                          style: TextStyle(color: palette.inkSoft),
                        ),
                        onTap: () {
                          Navigator.pop(sheetContext);
                          unawaited(controller.addFromTemplate(template));
                        },
                      ),
                  ],
                ),
              ),
            ),
      ),
    );
  }

  // Gene - Oct, 9, 2026: Preserved original build method that hardcoded BrewTheme.themeFor(brightness).
  // @override
  // Widget build(BuildContext context) {
  //   final controller = locator<BrewController>();
  //   final brightness = Theme.of(context).brightness;
  //   final palette = BrewTheme.paletteFor(brightness);
  //
  //   final theme = BrewTheme.themeFor(brightness);
  //   final colorScheme = theme.colorScheme;
  //   final textTheme = theme.textTheme;
  //
  //   return Theme(
  //     data: theme,
  //     child: Scaffold(
  //       backgroundColor: palette.paper,

  // Gene - Oct, 9, 2026: Removed hardcoded BrewTheme wrapper so BrewListScreen dynamically
  // adopts the Modern theme (AppTheme) as well as the Coffee theme (BrewTheme).
  @override
  Widget build(BuildContext context) {
    final controller = locator<BrewController>();
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final palette = BrewTheme.of(context);

    return Scaffold(
      backgroundColor: palette.paper,
      body: SafeArea(
        bottom: false,
        child: SignalBuilder(
          builder:
              (_) => ListView(
                // Gene - Nov, 14, 2026: Increase bottom padding to clear stacked active timer floaters.
                // padding: const EdgeInsets.fromLTRB(20, 12, 20, 100),
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 140),
                children: [
                  // Top Header
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              colorScheme.primary,
                              colorScheme.primary.withValues(alpha: 0.8),
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: [
                            BoxShadow(
                              color: colorScheme.primary.withValues(alpha: 0.3),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        // Gene - Nov, 14, 2026: Use luminance-aware foreground color on primary fill for WCAG contrast.
                        // child: const Icon(
                        //   Icons.coffee,
                        //   color: Colors.white,
                        //   size: 26,
                        // ),
                        child: Icon(
                          Icons.coffee,
                          color: AppTheme.onColor(colorScheme.primary),
                          size: 26,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Brew',
                              style: textTheme.headlineMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.8,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              'Pour-Over & Specialty Coffee',
                              style: textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: () => _openLibrary(context, controller, palette),
                    icon: const Icon(CupertinoIcons.book, size: 16),
                    label: const Text('Brew Library'),
                  ),
                  const SizedBox(height: 20),
                  for (final recipe in controller.recipes) ...[
                    Builder(
                      builder: (context) {
                        final latestLog =
                            controller.latestLogsByRecipe.value[recipe.id];
                        return Card(
                          margin: const EdgeInsets.only(bottom: 14),
                          child: InkWell(
                            onTap:
                                () => unawaited(
                                  AppPages.push<dynamic>(
                                    Routes.brew,
                                    extra: recipe,
                                  ),
                                ),
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          recipe.name,
                                          style: TextStyle(
                                            fontSize: 19,
                                            color: palette.ink,
                                          ),
                                        ),
                                      ),
                                      // Gene - Dec, 26, 2026: open recipe dial-in journal history sheet
                                      IconButton(
                                        tooltip: 'Brew journal',
                                        icon: Icon(
                                          latestLog != null
                                              ? CupertinoIcons.book_fill
                                              : CupertinoIcons.book,
                                          size: 18,
                                        ),
                                        color:
                                            latestLog != null
                                                ? palette.lead
                                                : palette.inkSoft,
                                        constraints: const BoxConstraints(
                                          minWidth: 44,
                                          minHeight: 44,
                                        ),
                                        onPressed:
                                            () => unawaited(
                                              showBrewJournalSheet(
                                                context: context,
                                                recipe: recipe,
                                                controller: controller,
                                              ),
                                            ),
                                      ),
                                      IconButton(
                                        tooltip: 'Edit ${recipe.name}',
                                        icon: const Icon(
                                          CupertinoIcons.pencil,
                                          size: 18,
                                        ),
                                        color: palette.inkSoft,
                                        constraints: const BoxConstraints(
                                          minWidth: 44,
                                          minHeight: 44,
                                        ),
                                        onPressed:
                                            () => unawaited(
                                              controller.editBrew(recipe),
                                            ),
                                      ),
                                      IconButton(
                                        tooltip: 'Delete ${recipe.name}',
                                        icon: const Icon(
                                          CupertinoIcons.trash,
                                          size: 18,
                                        ),
                                        color: palette.inkSoft,
                                        constraints: const BoxConstraints(
                                          minWidth: 44,
                                          minHeight: 44,
                                        ),
                                        onPressed:
                                            () => unawaited(
                                              _confirmDelete(
                                                controller,
                                                recipe,
                                              ),
                                            ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    '${recipe.method.displayName} · '
                                    '${recipe.doseGrams.toStringAsFixed(0)}g · '
                                    '1:${_ratio(recipe.ratio)} · '
                                    '${recipe.totalWaterGrams}g · '
                                    '${_duration(recipe.totalSeconds)}',
                                    style: TextStyle(color: palette.inkSoft),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${recipe.pourCount} pours · '
                                    'bloom ${recipe.targetGramsAt(0) ?? 0}g '
                                    '→ ${recipe.totalWaterGrams}g',
                                    style: TextStyle(
                                      color: palette.inkSoft,
                                      fontSize: 13,
                                    ),
                                  ),
                                  if (latestLog != null) ...[
                                    const SizedBox(height: 6),
                                    Text(
                                      '★ ${latestLog.rating} · '
                                      '${_duration(latestLog.actualSeconds)} · '
                                      '${latestLog.tasteDirection.displayName}',
                                      style: TextStyle(
                                        color: palette.lead,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
        ),
      ),
    );
  }
}
