import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:signals/signals_flutter.dart';

import '../models/activity_timer.dart';
import '../models/session_history.dart';
import '../routes/app_pages.dart';
import '../routes/app_routes.dart';
// Gene - Nov, 22, 2026: Clear active activity session when deleting its sequence (alphabetical directives order).
import '../services/activity_session_service.dart';
import '../services/database_service.dart';
// Gene - Dec, 26, 2026: sync top routine into OS app-icon quick actions
import '../services/live_surface_service.dart';
import '../services/ui_messenger.dart';
import '../utils/time_format.dart';

class ActivityListController {
  final _databaseService = DatabaseService();

  // Reactive variables
  final sequences = listSignal<TimerSequence>([]);
  final sessionHistory = listSignal<SessionHistory>([]);
  final isLoading = signal(true);
  final selectedCategory = signal('all'); // 'all', 'fitness', 'work'
  final searchQuery = signal('');

  // Gene - Dec, 26, 2026: support favorites filter and pin starred routines to the top
  // List<TimerSequence> get filteredSequences {
  //   return sequences.where((seq) {
  //     final matchesCategory =
  //         selectedCategory.value == 'all' ||
  //         seq.category.toLowerCase() == selectedCategory.value.toLowerCase();
  //     final query = searchQuery.value.trim().toLowerCase();
  //     final matchesSearch =
  //         query.isEmpty ||
  //         seq.name.toLowerCase().contains(query) ||
  //         (seq.description != null &&
  //             seq.description!.toLowerCase().contains(query));
  //     return matchesCategory && matchesSearch;
  //   }).toList();
  // }
  List<TimerSequence> get filteredSequences {
    final category = selectedCategory.value.toLowerCase();
    final query = searchQuery.value.trim().toLowerCase();
    final matched =
        sequences.where((seq) {
          final matchesCategory = switch (category) {
            'all' => true,
            'favorites' => seq.isFavorite,
            _ => seq.category.toLowerCase() == category,
          };
          final matchesSearch =
              query.isEmpty ||
              seq.name.toLowerCase().contains(query) ||
              (seq.description != null &&
                  seq.description!.toLowerCase().contains(query));
          return matchesCategory && matchesSearch;
        }).toList();
    return [
      ...matched.where((seq) => seq.isFavorite),
      ...matched.where((seq) => !seq.isFavorite),
    ];
  }

  void onInit() {
    loadSequences();
    loadSessionHistory();
  }

  Future<void> loadSequences() async {
    isLoading.value = true;
    try {
      final loadedSequences = await _databaseService.getAllActivitySequences();
      sequences.value = List.of(loadedSequences);
      unawaited(LiveSurfaceCoordinator().syncQuickActions(routines: sequences));
    } catch (e) {
      UiMessenger().showMessage(
        'Failed to load activities: $e',
        title: 'Error',
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> loadSessionHistory() async {
    try {
      final history = await _databaseService.getSessionHistory();
      sessionHistory.value = List.of(history);
    } catch (_) {}
  }

  void setCategory(String category) {
    selectedCategory.value = category;
  }

  void setSearchQuery(String query) {
    searchQuery.value = query;
  }

  // Gene - Dec, 26, 2026: toggle favorite star on a routine and refresh OS quick actions
  Future<void> toggleFavorite(TimerSequence sequence) async {
    sequence.isFavorite = !sequence.isFavorite;
    try {
      await _databaseService.updateActivitySequence(sequence);
      sequences.value = List.of(sequences);
      unawaited(LiveSurfaceCoordinator().syncQuickActions(routines: sequences));
    } catch (e) {
      UiMessenger().showMessage(
        'Failed to update favorite: $e',
        title: 'Error',
      );
    }
  }

  Future<void> addPresetTemplate(TimerSequence template) async {
    final newSequence = TimerSequence(
      name: template.name,
      description: template.description,
      category: template.category,
      preparationSeconds: template.preparationSeconds,
      defaultLoopEnabled: template.defaultLoopEnabled,
      // Gene - Dec, 6, 2026: carry custom iconName when cloning a preset template
      // timers:
      //     template.timers
      //         .map(
      //           (t) => ActivityTimer(
      //             name: t.name,
      //             durationInSeconds: t.durationInSeconds,
      //             description: t.description,
      //             alarmSoundName: t.alarmSoundName,
      //             phase: t.phase,
      //           ),
      //         )
      //         .toList(),
      timers:
          template.timers
              .map(
                (t) => ActivityTimer(
                  name: t.name,
                  durationInSeconds: t.durationInSeconds,
                  description: t.description,
                  alarmSoundName: t.alarmSoundName,
                  phase: t.phase,
                  iconName: t.iconName,
                ),
              )
              .toList(),
    );

    try {
      await _databaseService.createActivitySequence(newSequence);
      sequences.add(newSequence);
      UiMessenger().showMessage(
        'Added "${newSequence.name}" preset',
        title: 'Success',
      );
    } catch (e) {
      UiMessenger().showMessage('Failed to add preset: $e', title: 'Error');
    }
  }

  Future<void> duplicateSequence(int index) async {
    final original = sequences[index];
    try {
      final duplicate = await _databaseService.duplicateSequence(original.id);
      if (duplicate != null) {
        sequences.add(duplicate);
        UiMessenger().showMessage(
          'Duplicated "${original.name}"',
          title: 'Success',
        );
      }
    } catch (e) {
      UiMessenger().showMessage(
        'Failed to duplicate activity: $e',
        title: 'Error',
      );
    }
  }

  // JSON Serialization for Sharing
  static String sequenceToJson(TimerSequence sequence) {
    const encoder = JsonEncoder.withIndent('  ');
    return encoder.convert(sequence.toJson());
  }

  // Gene - Nov, 14, 2026: Reject malformed or negative timer/preparation durations when decoding shared routine JSON, and require non-empty timers on UI import.
  // static TimerSequence? sequenceFromJson(String jsonString) {
  //   try {
  //     final decoded = jsonDecode(jsonString);
  //     if (decoded is Map<String, dynamic>) {
  //       return TimerSequence.fromJson(decoded);
  //     }
  //     return null;
  //   } catch (_) {
  //     return null;
  //   }
  // }
  static TimerSequence? sequenceFromJson(String jsonString) {
    try {
      final decoded = jsonDecode(jsonString);
      if (decoded is Map) {
        final sequence = TimerSequence.fromJson(
          Map<String, dynamic>.from(decoded),
        );
        if (sequence.preparationSeconds < 0 ||
            sequence.timers.any((t) => t.durationInSeconds <= 0)) {
          return null;
        }
        return sequence;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<void> exportSequenceToClipboard(TimerSequence sequence) async {
    final jsonStr = sequenceToJson(sequence);
    await Clipboard.setData(ClipboardData(text: jsonStr));
    UiMessenger().showMessage(
      'Routine "${sequence.name}" JSON copied to clipboard. '
      'Share it with anyone!',
      title: 'Exported to Clipboard',
    );
  }

  // Gene - Nov, 14, 2026: Require non-empty valid timers when importing a routine from clipboard/JSON.
  // Future<bool> importSequenceFromJson(String jsonString) async {
  //   final sequence = sequenceFromJson(jsonString);
  //   if (sequence == null) {
  //     UiMessenger().showMessage(
  //       'Invalid timer routine JSON format.',
  //       title: 'Import Failed',
  //     );
  //     return false;
  //   }
  Future<bool> importSequenceFromJson(String jsonString) async {
    final sequence = sequenceFromJson(jsonString);
    if (sequence == null || sequence.timers.isEmpty) {
      UiMessenger().showMessage(
        'Invalid timer routine JSON format.',
        title: 'Import Failed',
      );
      return false;
    }

    try {
      // Gene - Dec, 6, 2026: sanitize duplicate timer ids in imported routine JSON
      // final newSequence = TimerSequence(
      //   name: sequence.name,
      //   description: sequence.description,
      //   category: sequence.category,
      //   preparationSeconds: sequence.preparationSeconds,
      //   defaultLoopEnabled: sequence.defaultLoopEnabled,
      //   timers: sequence.timers.map((t) => t.copyWith()).toList(),
      // );
      //
      // await _databaseService.createActivitySequence(newSequence);
      final newSequence = TimerSequence(
        name: sequence.name,
        description: sequence.description,
        category: sequence.category,
        preparationSeconds: sequence.preparationSeconds,
        defaultLoopEnabled: sequence.defaultLoopEnabled,
        timers: sequence.timers.map((t) => t.copyWith()).toList(),
      );
      DatabaseService.sanitizeSequenceTimers(newSequence);

      await _databaseService.createActivitySequence(newSequence);
      sequences.add(newSequence);
      UiMessenger().showMessage(
        'Successfully added "${newSequence.name}" to your routines.',
        title: 'Imported!',
      );
      return true;
    } catch (e) {
      UiMessenger().showMessage('Failed to import routine: $e', title: 'Error');
      return false;
    }
  }

  Future<void> addNewSequence({
    String category = 'custom',
    int preparationSeconds = 5,
  }) async {
    final nameController = TextEditingController();
    final descriptionController = TextEditingController();

    final result = await UiMessenger()
        .showDialogBuilder<({String name, String description})>(
          (dialogContext) => AlertDialog(
            title: const Text('New Activity Routine'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameController,
                    decoration: const InputDecoration(
                      labelText: 'Activity Name',
                      hintText: 'e.g. HIIT Sprint, Pomodoro Focus',
                    ),
                    autofocus: true,
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: descriptionController,
                    decoration: const InputDecoration(
                      labelText: 'Description (Optional)',
                      hintText: 'e.g. 5 rounds of high intensity',
                    ),
                    maxLines: 2,
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () {
                  final name = nameController.text.trim();
                  Navigator.pop(dialogContext, (
                    name: name.isNotEmpty ? name : 'New Activity',
                    description: descriptionController.text.trim(),
                  ));
                },
                child: const Text('Create'),
              ),
            ],
          ),
        );

    await Future<void>.delayed(const Duration(milliseconds: 300));
    nameController.dispose();
    descriptionController.dispose();

    if (result case (
      name: final name,
      description: final description,
    ) when name.isNotEmpty) {
      final newSequence = TimerSequence(
        name: name,
        description: description.isEmpty ? null : description,
        category: category,
        preparationSeconds: preparationSeconds,
        timers: [],
      );

      try {
        await _databaseService.createActivitySequence(newSequence);
        sequences.add(newSequence);

        unawaited(AppPages.push<void>(Routes.timerList, extra: newSequence));
      } catch (e) {
        UiMessenger().showMessage(
          'Failed to create activity: $e',
          title: 'Error',
        );
      }
    }
  }

  Future<void> editSequence(
    int index,
    String newName,
    String newDescription, {
    String? category,
    int? prepSeconds,
  }) async {
    if (newName.isEmpty) return;

    final sequence = sequences[index];
    final updatedSequence = TimerSequence(
      id: sequence.id,
      name: newName,
      description: newDescription.isEmpty ? null : newDescription,
      category: category ?? sequence.category,
      preparationSeconds: prepSeconds ?? sequence.preparationSeconds,
      timers: sequence.timers,
      defaultLoopEnabled: sequence.defaultLoopEnabled,
      targetRounds: sequence.effectiveRounds,
      isFavorite: sequence.isFavorite,
      createdAt: sequence.createdAt,
      updatedAt: DateTime.now(),
    );

    try {
      await _databaseService.updateActivitySequence(updatedSequence);
      sequences[index] = updatedSequence;
      // Gene - Dec, 21, 2026: sync edits into the live activity session
      ActivitySessionService().refreshIfActive(updatedSequence);
    } catch (e) {
      UiMessenger().showMessage(
        'Failed to update activity: $e',
        title: 'Error',
      );
    }
  }

  // Gene - Nov, 22, 2026: Clear active activity session and OS alarms if the deleted routine is running.
  // Future<void> deleteSequence(int index) async {
  //   final sequence = sequences[index];
  //
  //   try {
  //     await _databaseService.deleteActivitySequence(sequence.id);
  //     sequences.removeAt(index);
  //
  //     await Future<void>.delayed(const Duration(milliseconds: 100));
  //     UiMessenger().showMessage('Activity deleted', title: 'Success');
  //   } catch (e) {
  //     await Future<void>.delayed(const Duration(milliseconds: 100));
  //     UiMessenger().showMessage(
  //       'Failed to delete activity: $e',
  //       title: 'Error',
  //     );
  //   }
  // }
  Future<void> deleteSequence(int index) async {
    final sequence = sequences[index];

    try {
      if (ActivitySessionService().active.value?.sequence.id == sequence.id) {
        ActivitySessionService().clear();
      }
      await _databaseService.deleteActivitySequence(sequence.id);
      sequences.removeAt(index);

      await Future<void>.delayed(const Duration(milliseconds: 100));
      UiMessenger().showMessage('Activity deleted', title: 'Success');
    } catch (e) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      UiMessenger().showMessage(
        'Failed to delete activity: $e',
        title: 'Error',
      );
    }
  }

  Future<void> toggleDefaultLoop(int index) async {
    final sequence = sequences[index];
    // Mutate in place rather than replacing the object: a minimized run
    // session holds this same instance, and swapping in a copy would leave
    // it showing — and later re-saving — the stale flag.
    sequence.defaultLoopEnabled = !sequence.defaultLoopEnabled;

    try {
      await _databaseService.updateActivitySequence(sequence);
      // Same object, but the assignment is what tells the signal to rebuild.
      sequences[index] = sequence;
      ActivitySessionService().refreshIfActive(sequence);
    } catch (e) {
      UiMessenger().showMessage(
        'Failed to update loop setting: $e',
        title: 'Error',
      );
    }
  }

  String formatTotalDuration(int totalSeconds) =>
      TimeFormat.compact(totalSeconds);
}
