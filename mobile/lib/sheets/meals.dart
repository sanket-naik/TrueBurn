/// Saving a meal, and building a recipe.
///
/// See domain/meals.dart for the difference. Both exist for the same reason: §8 names
/// logging coverage as the whole product risk, and the commonest way coverage dies is
/// a food that takes too long to log — a breakfast of four items entered one by one, a
/// home-cooked dish no list has. Each is now built once and logged in a tap after.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../domain/foods.dart';
import '../domain/meals.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/motion.dart';
import '../widgets/primitives.dart';

const _pad = EdgeInsets.fromLTRB(18, 12, 18, 24);

TextStyle _title(Palette c) =>
    TextStyle(fontSize: 23, fontWeight: FontWeight.w600, color: c.ink);

InputDecoration _field(Palette c, String hint) => InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: c.ink3),
      filled: true,
      fillColor: c.sunken,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: c.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: c.line.withValues(alpha: 0.7)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: c.accent, width: 1.6),
      ),
    );

String _qty(double q) => q % 1 == 0 ? q.toInt().toString() : q.toStringAsFixed(1);

// ------------------------------------------------------------- save a meal

/// Save what was eaten at one meal as a meal that can be logged again in one tap.
///
/// Offered from the meal's own heading — on Today and on a past day — because that is
/// where the user can see it is the breakfast they always have. Building a saved meal
/// from scratch would be a form; saving one that already happened is a name.
Future<void> showSaveMealSheet(
  BuildContext context,
  Store s,
  List<MealItem> items, {
  required String suggested,
}) =>
    showAppSheet(context, (ctx) => _SaveMeal(s, items, suggested));

class _SaveMeal extends StatefulWidget {
  final Store s;
  final List<MealItem> items;
  final String suggested;
  const _SaveMeal(this.s, this.items, this.suggested);
  @override
  State<_SaveMeal> createState() => _SaveMealState();
}

class _SaveMealState extends State<_SaveMeal> {
  late final _name = TextEditingController(text: widget.suggested);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final name = _name.text.trim();
    final replaces =
        widget.s.savedMeals.any((m) => m.name.toLowerCase() == name.toLowerCase());
    final total = widget.items.fold(0, (a, e) => a + e.kcal);
    return Padding(
      padding: _pad,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Save as a meal', style: _title(c)),
        const SizedBox(height: 6),
        Text(
          'It sits at the top of Add food. Logging it adds each item, so the day still '
          'says what you ate.',
          style: sans(c, size: 12.5, color: c.ink3),
        ),
        const SizedBox(height: 16),
        const Label('Name'),
        const SizedBox(height: 8),
        TextField(
          controller: _name,
          autofocus: false,
          textCapitalization: TextCapitalization.sentences,
          decoration: _field(c, 'My breakfast'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: BoxDecoration(color: c.sunken, borderRadius: BorderRadius.circular(14)),
          child: Column(children: [
            for (final it in widget.items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Expanded(
                    child: Text('${it.name}  ·  ${_qty(it.qty)} × ${it.unit}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: sans(c, size: 13, color: c.ink2)),
                  ),
                  Text('${it.kcal}', style: mono(c, size: 12.5, color: c.ink2)),
                ]),
              ),
            Divider(color: c.line, height: 14),
            Row(children: [
              Expanded(child: Text('Together', style: sans(c, size: 13, color: c.ink))),
              Text('$total kcal', style: mono(c, size: 13, weight: FontWeight.w700)),
            ]),
          ]),
        ),
        if (replaces) ...[
          const SizedBox(height: 10),
          Notice('Replaces the meal you already saved as “$name”.'),
        ],
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: SecondaryButton('Cancel', onTap: () => Navigator.pop(context))),
          const SizedBox(width: 9),
          Expanded(
            child: PrimaryButton(
              replaces ? 'Replace meal' : 'Save meal',
              icon: Icons.bookmark_add_outlined,
              onTap: name.isEmpty
                  ? null
                  : () {
                      final u = widget.s.undoable(() => widget.s.saveMeal(name, widget.items));
                      Haptics.success();
                      showUndo(context, 'Saved “$name” — it is under Your meals', u.revert,
                          icon: Icons.bookmark_added_rounded);
                      Navigator.pop(context);
                    },
            ),
          ),
        ]),
      ]),
    );
  }
}

// ------------------------------------------------------------- recipe

/// Build a recipe, or change one. Resolves to the food the recipe logs as, so the
/// caller can go straight on to logging a portion — or null if nothing was saved.
Future<Food?> showRecipeSheet(
  BuildContext context,
  Store s, {
  Recipe? recipe,
  String initialName = '',
}) {
  final key = GlobalKey<_RecipeState>();
  return showAppSheet<Food?>(
    context,
    (ctx) => _RecipeSheet(s, recipe, initialName, key: key),
    footer: (ctx) => _RecipeFooter(editor: key),
  );
}

class _RecipeSheet extends StatefulWidget {
  final Store s;
  final Recipe? recipe;
  final String initialName;
  const _RecipeSheet(this.s, this.recipe, this.initialName, {super.key});
  @override
  State<_RecipeSheet> createState() => _RecipeState();
}

const _units = ['serving', 'katori', 'bowl', 'plate', 'piece', 'glass'];

class _RecipeState extends State<_RecipeSheet> {
  late final _name = TextEditingController(text: widget.recipe?.name ?? widget.initialName);
  final _find = TextEditingController();
  final _ownKcal = TextEditingController();
  late List<MealItem> _items = [...?widget.recipe?.ingredients];
  late int _servings = widget.recipe?.servings ?? 4;
  late String _unit = widget.recipe == null
      ? 'serving'
      : widget.recipe!.unit.replaceFirst(RegExp(r'^1 '), '');
  String _q = '';

  /// Notifies the pinned footer, which lives outside this widget, that Save may have
  /// become possible or impossible.
  final ValueNotifier<int> changed = ValueNotifier(0);

  @override
  void dispose() {
    _name.dispose();
    _find.dispose();
    _ownKcal.dispose();
    super.dispose();
  }

  void _touch(VoidCallback f) {
    setState(f);
    changed.value++;
  }

  String get name => _name.text.trim();

  /// A recipe may not take a seed food's name: both would show in search with the
  /// same label and different numbers, and nobody could tell which was theirs.
  bool get clashes => seedFoods.any((f) => f.n.toLowerCase() == name.toLowerCase());

  bool get canSave => name.isNotEmpty && _items.isNotEmpty && !clashes;

  int get _total => _items.fold(0, (a, e) => a + e.kcal);

  void save() {
    if (!canSave) return;
    final r = Recipe(
      widget.recipe?.id ?? '${DateTime.now().microsecondsSinceEpoch}',
      name,
      _items,
      _servings,
      '1 $_unit',
    );
    widget.s.saveRecipe(r);
    Haptics.success();
    Navigator.pop(context, r.food);
  }

  void delete() {
    final r = widget.recipe;
    if (r == null) return;
    final u = widget.s.undoable(() => widget.s.deleteRecipe(r.id));
    showUndo(context, 'Deleted the recipe for ${r.name}', u.revert,
        icon: Icons.delete_outline_rounded);
    Navigator.pop(context);
  }

  void _add(Food f) {
    Haptics.tick();
    _find.clear();
    _touch(() {
      _q = '';
      _items = [..._items, MealItem.of(f, 1)];
    });
  }

  void _addOwn() {
    final k = int.tryParse(_ownKcal.text);
    if (_q.trim().isEmpty || k == null || k <= 0) return;
    Haptics.tick();
    final it = MealItem(_q.trim(), '1 serving', 1, k);
    _find.clear();
    _ownKcal.clear();
    _touch(() {
      _q = '';
      _items = [..._items, it];
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final editing = widget.recipe != null;
    final matches = _q.trim().isEmpty
        ? const <Food>[]
        : searchFoods(_q, widget.s.recents,
                widget.s.customFoods.where((f) => f.n != widget.recipe?.name).toList())
            .take(6)
            .toList();
    final per = (_total / math.max(1, _servings)).round();

    return Padding(
      padding: _pad,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(editing ? 'Edit recipe' : 'New recipe', style: _title(c)),
        const SizedBox(height: 6),
        Text(
          'Add what goes into the whole pot, then say how many portions it makes. '
          'Rough is fine — it is the same number every time you log it that matters.',
          style: sans(c, size: 12.5, color: c.ink3),
        ),
        const SizedBox(height: 16),
        const Label('Name'),
        const SizedBox(height: 8),
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.sentences,
          decoration: _field(c, "Amma's sambar"),
          onChanged: (_) => _touch(() {}),
        ),
        SmoothReveal(
          visible: clashes,
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('That name is already in the food list — make it yours, like '
                '“Home ${name.isEmpty ? 'sambar' : name.toLowerCase()}”.',
                style: sans(c, size: 12, color: c.warn)),
          ),
        ),
        const SizedBox(height: 18),
        Row(children: [
          const Label('In the whole pot'),
          const Spacer(),
          Text('${_items.length} item${_items.length == 1 ? '' : 's'}',
              style: sans(c, size: 11.5, color: c.ink3)),
        ]),
        const SizedBox(height: 6),
        AnimatedSize(
          duration: motion(context, Dur.base),
          curve: Ease.standard,
          alignment: Alignment.topCenter,
          child: Column(children: [
            for (var i = 0; i < _items.length; i++)
              _IngredientRow(
                key: ValueKey('${_items[i].name}$i'),
                item: _items[i],
                onQty: (q) => _touch(() => _items = [
                      for (var j = 0; j < _items.length; j++)
                        j == i ? _items[j].withQty(q) : _items[j],
                    ]),
                onRemove: () => _touch(() => _items = [..._items]..removeAt(i)),
              ),
          ]),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _find,
          decoration: _field(c, 'Add an ingredient — toor dal, onion, oil…').copyWith(
            prefixIcon: Icon(Icons.add_rounded, color: c.accent, size: 21),
          ),
          onChanged: (v) => setState(() => _q = v),
        ),
        if (_q.trim().isNotEmpty) ...[
          const SizedBox(height: 6),
          for (final f in matches)
            InkWell(
              onTap: () => _add(f),
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(f.n, style: TextStyle(fontSize: 13.5, color: c.ink)),
                      Text(f.u, style: sans(c, size: 11.5, color: c.ink3)),
                    ]),
                  ),
                  Text('${f.k}', style: mono(c, size: 12.5, color: c.ink2)),
                  const SizedBox(width: 8),
                  Icon(Icons.add_circle_outline_rounded, size: 20, color: c.accent),
                ]),
              ),
            ),
          // Not every ingredient is in the list — and the ones that are not (a
          // particular masala, a brand of oil) are exactly the ones a home recipe has.
          Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
            decoration: BoxDecoration(
              color: c.sunken,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(children: [
              Expanded(
                child: Text('Add “${_q.trim()}” with its own calories',
                    style: sans(c, size: 12.5, color: c.ink2)),
              ),
              SizedBox(
                width: 74,
                child: TextField(
                  controller: _ownKcal,
                  keyboardType: TextInputType.number,
                  style: mono(c, size: 13),
                  decoration: _field(c, 'kcal').copyWith(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  ),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _addOwn(),
                ),
              ),
              IconButton(
                tooltip: 'Add',
                onPressed: (int.tryParse(_ownKcal.text) ?? 0) > 0 ? _addOwn : null,
                icon: Icon(Icons.add_circle_rounded,
                    color: (int.tryParse(_ownKcal.text) ?? 0) > 0 ? c.accent : c.ink3),
              ),
            ]),
          ),
        ],
        const SizedBox(height: 18),
        const Label('It makes'),
        const SizedBox(height: 8),
        Row(children: [
          _RoundStep(
              icon: Icons.remove_rounded,
              label: 'Fewer portions',
              onTap: _servings > 1 ? () => _touch(() => _servings--) : null),
          Expanded(
            child: Column(children: [
              Text('$_servings', style: display(c, size: 30)),
              Text('portion${_servings == 1 ? '' : 's'}',
                  style: sans(c, size: 12, color: c.ink3)),
            ]),
          ),
          _RoundStep(
              icon: Icons.add_rounded,
              label: 'More portions',
              onTap: _servings < 30 ? () => _touch(() => _servings++) : null),
        ]),
        const SizedBox(height: 12),
        // What a portion is called, so the log reads "1 katori" rather than "1 serving"
        // when that is how it is actually served.
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final u in _units)
            ChoiceChip(
              label: Text(u),
              selected: _unit == u,
              onSelected: (_) => _touch(() => _unit = u),
              selectedColor: c.accentSoft,
              labelStyle: TextStyle(
                  fontSize: 12.5,
                  fontWeight: _unit == u ? FontWeight.w600 : FontWeight.w400,
                  color: _unit == u ? c.accent : c.ink2),
              side: BorderSide(color: _unit == u ? c.accent : c.line),
              shape: const StadiumBorder(),
              showCheckmark: false,
            ),
        ]),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: c.sunken, borderRadius: BorderRadius.circular(14)),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Whole pot', style: sans(c, size: 12, color: c.ink3)),
                AnimatedNumber(_total.toDouble(),
                    format: (v) => '${v.round()} kcal', style: display(c, size: 18)),
              ]),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('1 $_unit', style: sans(c, size: 12, color: c.ink3)),
              AnimatedNumber(per.toDouble(),
                  format: (v) => '${v.round()} kcal',
                  style: display(c, size: 22, color: c.accent)),
            ]),
          ]),
        ),
        if (editing) ...[
          const SizedBox(height: 10),
          Center(
            child: TextButton.icon(
              onPressed: delete,
              icon: Icon(Icons.delete_outline_rounded, size: 18, color: c.warn),
              label: Text('Delete this recipe', style: sans(c, size: 13, color: c.warn)),
            ),
          ),
        ],
      ]),
    );
  }
}

/// Save pinned under the editor — a recipe with a dozen ingredients pushes it far
/// below the fold, and the primary action should never need a scroll to reach.
class _RecipeFooter extends StatelessWidget {
  final GlobalKey<_RecipeState> editor;
  const _RecipeFooter({required this.editor});

  @override
  Widget build(BuildContext context) {
    final st = editor.currentState;
    if (st == null) {
      // The editor builds in the same frame; ask again once it exists.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) (context as Element).markNeedsBuild();
      });
      return const SizedBox(height: 50);
    }
    return ValueListenableBuilder<int>(
      valueListenable: st.changed,
      builder: (context, _, _) => Row(children: [
        Expanded(child: SecondaryButton('Cancel', onTap: () => Navigator.pop(context))),
        const SizedBox(width: 9),
        Expanded(
          child: PrimaryButton(
            'Save recipe',
            icon: Icons.check_rounded,
            onTap: st.canSave ? st.save : null,
          ),
        ),
      ]),
    );
  }
}

/// One ingredient: name, how much, its kcal, and a way out.
class _IngredientRow extends StatelessWidget {
  final MealItem item;
  final ValueChanged<double> onQty;
  final VoidCallback onRemove;
  const _IngredientRow(
      {super.key, required this.item, required this.onQty, required this.onRemove});

  static double _less(double q) => math.max(0.5, q <= 2 ? q - 0.5 : q - 1);
  static double _more(double q) => math.min(50, q < 2 ? q + 0.5 : q + 1);

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13.5, color: c.ink)),
            Text('${item.kcal} kcal', style: mono(c, size: 11.5, color: c.ink3)),
          ]),
        ),
        _MiniStep(icon: Icons.remove_rounded, label: 'Less ${item.name}',
            onTap: () => onQty(_less(item.qty))),
        SizedBox(
          width: 64,
          child: Column(children: [
            Text(_qty(item.qty), style: mono(c, size: 13.5, weight: FontWeight.w700)),
            Text(item.unit,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: sans(c, size: 10.5, color: c.ink3)),
          ]),
        ),
        _MiniStep(icon: Icons.add_rounded, label: 'More ${item.name}',
            onTap: () => onQty(_more(item.qty))),
        IconButton(
          tooltip: 'Remove ${item.name}',
          visualDensity: VisualDensity.compact,
          onPressed: onRemove,
          icon: Icon(Icons.close_rounded, size: 18, color: c.ink3),
        ),
      ]),
    );
  }
}

class _MiniStep extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _MiniStep({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Semantics(
      button: true,
      label: label,
      child: Pressable(
        onTap: () {
          Haptics.tick();
          onTap();
        },
        scale: 0.85,
        child: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: c.sunken,
            border: Border.all(color: c.line),
          ),
          child: Icon(icon, size: 16, color: c.ink2),
        ),
      ),
    );
  }
}

class _RoundStep extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  const _RoundStep({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Semantics(
      button: true,
      label: label,
      child: Pressable(
        onTap: onTap == null
            ? null
            : () {
                Haptics.tick();
                onTap!();
              },
        scale: 0.88,
        child: AnimatedOpacity(
          opacity: onTap == null ? 0.35 : 1,
          duration: motion(context, Dur.quick),
          child: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: c.sunken,
              border: Border.all(color: c.line),
            ),
            child: Icon(icon, color: c.ink, size: 22),
          ),
        ),
      ),
    );
  }
}
