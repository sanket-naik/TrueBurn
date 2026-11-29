/// A day's food, by meal — the same rows on Today and on a past day in History, so an
/// entry behaves the same wherever it is found: tap it to change how much, swipe it
/// away to remove it.
library;

import 'package:flutter/material.dart';

import '../domain/foods.dart';
import '../domain/meals.dart';
import '../store.dart';
import '../theme.dart';
import 'primitives.dart';

/// One meal's heading and its entries.
///
/// [onAdd] puts a + on the heading — on a past day every meal is listed, logged or
/// not, because "I forgot dinner" is the commonest reason to be there and its fix
/// should be one tap. [onSave] offers to keep the meal as a saved meal.
class MealSection extends StatelessWidget {
  final Meal meal;
  final List<Entry> entries;
  final VoidCallback? onAdd;
  final VoidCallback? onSave;
  final ValueChanged<Entry> onTapEntry;
  final ValueChanged<Entry> onDeleteEntry;
  const MealSection({
    super.key,
    required this.meal,
    required this.entries,
    required this.onTapEntry,
    required this.onDeleteEntry,
    this.onAdd,
    this.onSave,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final kcal = entries.fold(0, (a, e) => a + e.kcal);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Label(meal.label),
        const SizedBox(width: 6),
        Text(entries.isEmpty ? '—' : '$kcal', style: mono(c, size: 10.5, color: c.ink3)),
        const Spacer(),
        if (onSave != null && entries.isNotEmpty)
          _HeadAction(
            icon: Icons.bookmark_add_outlined,
            label: 'Save ${meal.label.toLowerCase()} as a meal',
            onTap: onSave!,
          ),
        if (onAdd != null)
          _HeadAction(
            icon: Icons.add_rounded,
            label: 'Add to ${meal.label.toLowerCase()}',
            onTap: onAdd!,
          ),
      ]),
      if (entries.isEmpty && onAdd != null)
        Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 4),
          child: Text('Nothing logged', style: sans(c, size: 12.5, color: c.ink3)),
        ),
      for (final e in entries)
        EntryRow(
          key: ValueKey(e.id),
          entry: e,
          onTap: () => onTapEntry(e),
          onDelete: () => onDeleteEntry(e),
        ),
    ]);
  }
}

class _HeadAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _HeadAction({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return IconButton(
      tooltip: label,
      onPressed: onTap,
      visualDensity: VisualDensity.compact,
      icon: Icon(icon, size: 19, color: c.accent),
    );
  }
}

/// One food: swipe it away to remove it, tap it to change how much.
class EntryRow extends StatelessWidget {
  final Entry entry;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  const EntryRow({super.key, required this.entry, required this.onTap, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final e = entry;
    final qty = e.qty % 1 == 0 ? e.qty.toInt().toString() : e.qty.toStringAsFixed(1);
    return Dismissible(
      key: ValueKey('dismiss-${e.id}'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onDelete(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 16),
        decoration: BoxDecoration(color: c.warnSoft, borderRadius: BorderRadius.circular(12)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text('Remove', style: sans(c, size: 12.5, color: c.warn, weight: FontWeight.w600)),
          const SizedBox(width: 6),
          Icon(Icons.delete_outline_rounded, size: 19, color: c.warn),
        ]),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(e.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, color: c.ink)),
                  Text('$qty × ${e.unit}', style: sans(c, size: 11.5, color: c.ink3)),
                ]),
              ),
              Text('${e.kcal}', style: mono(c, size: 13, color: c.ink2)),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, size: 18, color: c.ink3.withValues(alpha: 0.6)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A meal's entries as the items of a saved meal.
List<MealItem> mealItemsOf(List<Entry> entries) =>
    [for (final e in entries) MealItem(e.name, e.unit, e.qty, e.kcal)];
