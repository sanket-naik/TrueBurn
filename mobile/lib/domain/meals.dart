/// Saved meals and recipes. Pure — no Flutter, no clock, no I/O.
///
/// Two different answers to "I eat this a lot", kept apart because they log differently:
///
/// - A **saved meal** is several foods eaten together — "my usual breakfast" — and logs
///   as the separate items it is made of, so the day's list still says what was eaten.
/// - A **recipe** is one dish made from ingredients — "the sabzi my mother makes" — and
///   logs as ONE food, per serving. It answers §8 risk 2 (home-cooked food has no row in
///   any list) by letting the guess be built from parts once and reused, which is the
///   §5.1 rule: a rough number used every time beats a careful one re-guessed.
///
/// A recipe produces an ordinary [Food], so search, portion memory and the
/// "usually at breakfast" ordering all work on it without knowing recipes exist.
library;

import 'foods.dart';

/// One line of a meal or a recipe: a food at a quantity, with its kcal at that quantity.
class MealItem {
  final String name;
  final String unit;
  final double qty;
  final int kcal;
  const MealItem(this.name, this.unit, this.qty, this.kcal);

  /// From a food at [qty] of its unit.
  factory MealItem.of(Food f, double qty) => MealItem(f.n, f.u, qty, (f.k * qty).round());

  /// The same item at another quantity, at its own per-unit rate — so an item edited
  /// later can never disagree with how it was first added.
  MealItem withQty(double q) =>
      MealItem(name, unit, q, qty > 0 ? (kcal / qty * q).round() : kcal);

  Map<String, dynamic> toJson() => {'name': name, 'unit': unit, 'qty': qty, 'kcal': kcal};
  static MealItem fromJson(Map<String, dynamic> j) => MealItem(
        j['name'] as String,
        j['unit'] as String,
        (j['qty'] as num).toDouble(),
        j['kcal'] as int,
      );
}

int _sum(List<MealItem> items) => items.fold(0, (a, e) => a + e.kcal);

class SavedMeal {
  final String id;
  final String name;
  final List<MealItem> items;
  const SavedMeal(this.id, this.name, this.items);

  int get kcal => _sum(items);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'items': items.map((e) => e.toJson()).toList(),
      };
  static SavedMeal fromJson(Map<String, dynamic> j) => SavedMeal(
        j['id'] as String,
        j['name'] as String,
        (j['items'] as List).map((e) => MealItem.fromJson(e as Map<String, dynamic>)).toList(),
      );
}

class Recipe {
  final String id;
  final String name;
  final List<MealItem> ingredients;

  /// How many portions the whole dish makes. At least 1.
  final int servings;

  /// What one portion is called, as a food unit: "1 serving", "1 katori".
  final String unit;

  const Recipe(this.id, this.name, this.ingredients, this.servings, this.unit);

  int get totalKcal => _sum(ingredients);

  /// Rounded once, here. Every log of the recipe goes through [food], so a portion is
  /// the same number every time it is logged — the consistency §4.3 depends on.
  int get perServing => (totalKcal / (servings < 1 ? 1 : servings)).round();

  /// The recipe as something the food list can hold.
  Food get food => Food(name, unit, perServing);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'ingredients': ingredients.map((e) => e.toJson()).toList(),
        'servings': servings,
        'unit': unit,
      };
  static Recipe fromJson(Map<String, dynamic> j) => Recipe(
        j['id'] as String,
        j['name'] as String,
        (j['ingredients'] as List)
            .map((e) => MealItem.fromJson(e as Map<String, dynamic>))
            .toList(),
        j['servings'] as int,
        j['unit'] as String,
      );
}

/// Saved meals whose name contains [q], case-insensitive; all of them for an empty
/// query, most recently saved first (the store keeps them in that order).
List<SavedMeal> matchMeals(String q, List<SavedMeal> meals) {
  final needle = q.trim().toLowerCase();
  if (needle.isEmpty) return meals;
  return meals.where((m) => m.name.toLowerCase().contains(needle)).toList();
}
