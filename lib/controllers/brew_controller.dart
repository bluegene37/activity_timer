// Gene - Dec, 26, 2026: import dart:async for unawaited quick-action sync
import 'dart:async';

import 'package:signals/signals_flutter.dart';

// Gene - Dec, 26, 2026: import BrewLogEntry for recipe dial-in summaries
import '../models/brew_log_entry.dart';
import '../models/brew_recipe.dart';
import '../routes/app_pages.dart';
import '../routes/app_routes.dart';
// Gene - Nov, 22, 2026: Clear active brew session when deleting its recipe (alphabetical directives order).
import '../services/brew_session_service.dart';
import '../services/database_service.dart';
// Gene - Dec, 26, 2026: sync top brew recipe into OS app-icon quick actions
import '../services/live_surface_service.dart';
import '../services/ui_messenger.dart';

class BrewController {
  final _databaseService = DatabaseService();

  final recipes = listSignal<BrewRecipe>([]);
  final isLoading = signal(true);
  // Gene - Dec, 26, 2026: reactive map of most recent dial-in log per recipe id
  final latestLogsByRecipe = signal<Map<String, BrewLogEntry>>({});
  // Gene - Dec, 26, 2026: search, method filter, and favorites filter signals for BrewListScreen
  final searchQuery = signal('');
  final selectedMethod = signal<BrewMethod?>(null);
  final favoritesOnly = signal(false);

  List<BrewRecipe> get filteredRecipes {
    final query = searchQuery.value.trim().toLowerCase();
    final method = selectedMethod.value;
    final onlyFavs = favoritesOnly.value;
    final matched =
        recipes.where((recipe) {
          if (onlyFavs && !recipe.isFavorite) return false;
          if (method != null && recipe.method != method) return false;
          if (query.isEmpty) return true;
          return recipe.name.toLowerCase().contains(query) ||
              recipe.method.displayName.toLowerCase().contains(query) ||
              (recipe.notes?.toLowerCase().contains(query) ?? false);
        }).toList();
    return [
      ...matched.where((r) => r.isFavorite),
      ...matched.where((r) => !r.isFavorite),
    ];
  }

  void setSearchQuery(String query) {
    searchQuery.value = query;
  }

  void setMethodFilter(BrewMethod? method) {
    selectedMethod.value = method;
  }

  void setFavoritesOnly(bool only) {
    favoritesOnly.value = only;
  }

  Future<void> toggleFavorite(BrewRecipe recipe) async {
    recipe.isFavorite = !recipe.isFavorite;
    try {
      await _databaseService.updateBrewRecipe(recipe);
      recipes.value = List.of(recipes);
      unawaited(LiveSurfaceCoordinator().syncQuickActions(brews: recipes));
    } catch (e) {
      UiMessenger().showMessage(
        'Failed to update favorite: $e',
        title: 'Error',
      );
    }
  }

  /// The recipe a brand-new brew starts from: one bloom, one pour, a drawdown.
  static BrewRecipe starterRecipe() => BrewRecipe(
    name: 'New Brew',
    method: BrewMethod.v60,
    doseGrams: 18,
    ratio: 16,
    steps: [
      BrewStep(
        name: 'Bloom',
        seconds: 45,
        pourToFraction: 0.12,
        pourSeconds: 10,
      ),
      BrewStep(
        name: 'Main pour',
        seconds: 60,
        pourToFraction: 1,
        pourSeconds: 30,
      ),
      BrewStep(name: 'Drawdown', seconds: 60, kind: BrewStepKind.drawdown),
    ],
  );

  void onInit() {
    loadRecipes();
  }

  Future<void> loadRecipes() async {
    isLoading.value = true;
    try {
      final stored = await _databaseService.getAllBrewRecipes();
      stored.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      recipes.value = List.of(stored);
      unawaited(LiveSurfaceCoordinator().syncQuickActions(brews: recipes));
      await refreshLatestLogs();
    } catch (e) {
      UiMessenger().showMessage('Failed to load brews: $e', title: 'Error');
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> refreshRecipes() => loadRecipes();

  Future<void> addNewBrew() async {
    final result = await AppPages.push<dynamic>(
      Routes.editBrew,
      extra: (recipe: starterRecipe(), isNew: true),
    );

    if (result == true) {
      await refreshRecipes();
    }
  }

  Future<void> editBrew(BrewRecipe recipe) async {
    final result = await AppPages.push<dynamic>(
      Routes.editBrew,
      extra: (recipe: recipe, isNew: false),
    );

    if (result == true) {
      await refreshRecipes();
    }
  }

  // Gene - Nov, 22, 2026: Clear active brew session and OS alarms if the deleted recipe is running.
  // Future<void> deleteBrew(String id) async {
  //   try {
  //     await _databaseService.deleteBrewRecipe(id);
  //     recipes.removeWhere((recipe) => recipe.id == id);
  //   } catch (e) {
  //     UiMessenger().showMessage('Failed to delete brew: $e', title: 'Error');
  //   }
  // }
  Future<void> deleteBrew(String id) async {
    try {
      if (BrewSessionService().active.value?.recipe.id == id) {
        BrewSessionService().clear();
      }
      await _databaseService.deleteBrewRecipe(id);
      recipes.removeWhere((recipe) => recipe.id == id);
      final updatedLogs = Map<String, BrewLogEntry>.from(
        latestLogsByRecipe.value,
      )..remove(id);
      latestLogsByRecipe.value = updatedLogs;
    } catch (e) {
      UiMessenger().showMessage('Failed to delete brew: $e', title: 'Error');
    }
  }

  Future<void> addFromTemplate(BrewRecipe template) async {
    try {
      await _databaseService.createBrewRecipe(template.cloneAsNew());
      await refreshRecipes();
      UiMessenger().showMessage(
        '"${template.name}" is in your brews',
        title: 'Added',
      );
    } catch (e) {
      UiMessenger().showMessage('Failed to add brew: $e', title: 'Error');
    }
  }

  // Gene - Dec, 26, 2026: dial-in journal helpers for BrewListScreen and BrewRunScreen
  Future<void> refreshLatestLogs() async {
    try {
      final allLogs = await _databaseService.getAllBrewLogs();
      final latest = <String, BrewLogEntry>{};
      for (final log in allLogs) {
        latest.putIfAbsent(log.recipeId, () => log);
      }
      latestLogsByRecipe.value = latest;
    } catch (_) {}
  }

  Future<List<BrewLogEntry>> getLogsForRecipe(String recipeId) =>
      _databaseService.getBrewLogsForRecipe(recipeId);

  Future<void> saveBrewLog(BrewLogEntry entry) async {
    await _databaseService.saveBrewLog(entry);
    final updated = Map<String, BrewLogEntry>.from(latestLogsByRecipe.value);
    updated[entry.recipeId] = entry;
    latestLogsByRecipe.value = updated;
  }

  Future<void> deleteBrewLog(String id, String recipeId) async {
    await _databaseService.deleteBrewLog(id);
    final remaining = await _databaseService.getBrewLogsForRecipe(recipeId);
    final updated = Map<String, BrewLogEntry>.from(latestLogsByRecipe.value);
    if (remaining.isEmpty) {
      updated.remove(recipeId);
    } else {
      updated[recipeId] = remaining.first;
    }
    latestLogsByRecipe.value = updated;
  }
}
