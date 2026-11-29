import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/targets.dart';
import '../core/tdee.dart';
import '../core/types.dart';
import '../core/weight_trend.dart';
import '../domain/clock.dart';
import '../domain/foods.dart';
import '../domain/help.dart';
import '../domain/insights.dart';
import '../domain/meals.dart';
import '../domain/routine.dart';
import '../links.dart';
import '../notifications.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/motion.dart';
import '../widgets/primitives.dart';
import '../widgets/ruler.dart';
import 'help.dart';
import 'meals.dart';

const _pad = EdgeInsets.fromLTRB(18, 12, 18, 24);

TextStyle _title(Palette c) =>
    TextStyle(fontSize: 23, fontWeight: FontWeight.w600, color: c.ink);

InputDecoration _dec(Palette c, String hint) => InputDecoration(
  hintText: hint,
  hintStyle: TextStyle(color: c.ink3),
  filled: true,
  fillColor: c.sunken,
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

// ------------------------------------------------------------------ weigh-in

/// One number, and an honest preview of what it does.
///
/// Raw weight swings a kilo or two on water alone, and reacting to that swing is the
/// behaviour the trend exists to prevent — so the sheet shows the trend the entry
/// produces, with the 0.01 precision on the *movement*, which is where the small change
/// actually lives (§4.1).
///
/// [date] fills in a past day instead of today. The trend preview is left out there: it
/// is the arithmetic of APPENDING a point, and a point slotted into the middle of the
/// series changes the trend from that day forward instead.
Future<void> showWeighSheet(BuildContext context, Store s, {String? date}) =>
    showAppSheet(context, (ctx) => _WeighSheet(s, date: date));

class _WeighSheet extends StatefulWidget {
  final Store s;
  final String? date;
  const _WeighSheet(this.s, {this.date});
  @override
  State<_WeighSheet> createState() => _WeighSheetState();
}

/// Bounds on a typed weight. Wide enough to cover any real person, narrow enough to
/// catch a slipped decimal point or a value entered in pounds — the same class of error
/// the engine's plausibility guard exists for, caught here where it can still be fixed.
const _minKg = 25.0;
const _maxKg = 350.0;

class _WeighSheetState extends State<_WeighSheet> {
  String get _day => widget.date ?? isoOf(DateTime.now());
  bool get _past => _day != isoOf(DateTime.now());

  /// Weigh-ins before the day being logged — what a past entry is checked against.
  List<WeighIn> get _before =>
      widget.s.weighIns.where((w) => w.date.compareTo(_day) < 0).toList();

  /// That day's own weigh-in if it has one, else the latest before it.
  late double v = () {
    final own = widget.s.weighIns.where((w) => w.date == _day);
    final base = own.isNotEmpty
        ? own.first.kg
        : (_past ? (_before.isEmpty ? null : _before.last.kg) : null) ??
            (widget.s.weighIns.isNotEmpty ? widget.s.weighIns.last.kg : 75.0);
    return (base * 10).round() / 10;
  }();

  late final TextEditingController _ctl = TextEditingController(text: v.toStringAsFixed(1));
  late final FocusNode _focus = FocusNode()..addListener(_onFocus);
  bool _touched = false;
  bool _rejected = false;

  /// The value as it stood when editing began.
  ///
  /// Not the same as "last valid keystroke". Typing 999 passes through 9, then 99 —
  /// and 99 is a perfectly valid weight, so a naive revert lands on a number the user
  /// never meant and never saw as final. Only what was there before they started
  /// typing is safe to fall back to.
  late double _beforeEdit = v;

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    _focus.dispose();
    _ctl.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (_focus.hasFocus) {
      // Select the whole number on focus so typing replaces it. Otherwise entering 82.4
      // means backspacing 75.0 first, which is the same tedium the steppers had.
      _beforeEdit = v;
      setState(() => _touched = true);
      _ctl.selection = TextSelection(baseOffset: 0, extentOffset: _ctl.text.length);
    } else {
      _commit();
    }
  }

  /// Typing moves the value live so the trend preview below tracks it — but the text is
  /// left exactly as typed. Rewriting it mid-entry fights the cursor and makes "8"
  /// impossible to get through on the way to "82".
  void _typed(String text) {
    final parsed = double.tryParse(text);
    if (parsed == null || parsed < _minKg || parsed > _maxKg) return;
    setState(() {
      v = parsed;
      _rejected = false;
    });
  }

  /// Normalise on blur or Done.
  ///
  /// An out-of-range entry **reverts** rather than clamping. Clamping 999 to 350 would
  /// write a plausible-looking weight that was never measured, and the trend would
  /// carry that lie for weeks; snapping back to the last good value says plainly that
  /// nothing was accepted.
  void _commit() {
    final parsed = double.tryParse(_ctl.text);
    final bad = parsed == null || parsed < _minKg || parsed > _maxKg;
    setState(() {
      _rejected = bad && _ctl.text.isNotEmpty;
      v = bad ? _beforeEdit : (parsed * 10).round() / 10;
      _ctl.text = v.toStringAsFixed(1);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final trend = weightTrend(_past ? _before : widget.s.weighIns);
    final prev = trend.isNotEmpty ? trend.last.trend : v;
    final next = trend.isNotEmpty ? prev + trendAlpha * (v - prev) : v;
    final move = next - prev;
    final loggedToday = widget.s.weighIns.any((w) => w.date == _day);
    // Checked against the trend it is about to join, not the last raw number — one
    // heavy morning should not make the next day's honest reading look suspicious.
    final check = checkWeighIn(v, trend.isEmpty ? null : prev);

    return Padding(
      padding: _pad,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Log weight', style: _title(c)),
          if (_past)
            Text('for ${dayLabel(_day)}', style: sans(c, size: 12.5, color: c.accent)),
          const SizedBox(height: 10),
          // The number *is* the input — tap it to type. The ruler under it is the fast
          // way; the field is there for anyone who would rather use the keyboard.
          Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                IntrinsicWidth(
                  child: TextField(
                    controller: _ctl,
                    focusNode: _focus,
                    textAlign: TextAlign.center,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                    ],
                    textInputAction: TextInputAction.done,
                    onChanged: _typed,
                    onSubmitted: (_) => _focus.unfocus(),
                    style: display(c, size: 52),
                    cursorColor: c.accent,
                    decoration: InputDecoration(
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 2),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: UnderlineInputBorder(
                        borderSide: BorderSide(color: c.accent, width: 2),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text('kg', style: display(c, size: 20, color: c.ink3)),
              ],
            ),
          ),
          // The hint retires once they have used the field — it is scaffolding for the
          // first weigh-in, not a permanent label.
          Center(
            child: AnimatedOpacity(
              opacity: _touched ? 0 : 1,
              duration: motion(context, Dur.base),
              child: Text('drag the ruler, or tap the number to type',
                  style: sans(c, size: 11.5, color: c.ink3)),
            ),
          ),
          const SizedBox(height: 10),
          Ruler(
            value: v,
            min: _minKg,
            max: _maxKg,
            step: 0.1,
            onChanged: (x) => setState(() {
              v = x;
              _beforeEdit = v;
              _rejected = false;
              _touched = true;
              if (_focus.hasFocus) _focus.unfocus();
              _ctl.text = v.toStringAsFixed(1);
            }),
          ),
          // Weight is the input every other number derives from, so a slipped digit
          // corrupts the expenditure measurement for weeks — and unlike a mistyped
          // food, nothing downstream ever looks obviously wrong.
          SmoothReveal(
            visible: !_rejected && check.verdict == WeighInVerdict.farFromTrend,
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Notice(
                'That is ${check.delta.abs().toStringAsFixed(1)} kg '
                '${check.delta > 0 ? 'above' : 'below'} your trend of '
                '${prev.toStringAsFixed(1)} kg. Weight really does move a kilo or two '
                'on water alone — save it if it is right. This is only here to catch a '
                'slipped digit.',
                tone: 'warn',
              ),
            ),
          ),
          // Grows into place rather than shoving the trend panel down a notch.
          SmoothReveal(
            visible: _rejected,
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Notice(
                'That is outside ${_minKg.round()}–${_maxKg.round()} kg, so it was not '
                'accepted — check for a slipped decimal point or a value in pounds.',
                tone: 'warn',
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (_past)
            Notice('Goes in on ${dayLabel(_day)}. The trend is worked out again from '
                'that day on, so the days after it shift a little to fit.')
          else
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: c.sunken,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Trend after this', style: sans(c)),
                    Num('${next.toStringAsFixed(1)} kg', size: 17),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: 'Moves the trend by ', style: sans(c, size: 12)),
                          TextSpan(
                            text:
                                '${move >= 0 ? '+' : '−'}${move.abs().toStringAsFixed(2)} kg',
                            style: mono(c, size: 12),
                          ),
                        ],
                      ),
                    ),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: 'from ', style: sans(c, size: 12)),
                          TextSpan(text: prev.toStringAsFixed(1), style: mono(c, size: 12)),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Day-to-day weight swings a kilo or two on water and food alone. TrueBurn '
            'records the number you enter but reads the trend, so a heavy morning does not '
            'mean a bad week.',
            style: sans(c, size: 12, color: c.ink3),
          ),
          // A weigh-in on the wrong day, or one that should not exist, can be taken out.
          if (loggedToday)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () {
                  final u = widget.s.undoable(() => widget.s.removeWeighIn(_day));
                  showUndo(context, 'Removed the weigh-in for ${_past ? dayLabel(_day) : 'today'}',
                      u.revert, icon: Icons.delete_outline_rounded);
                  Navigator.pop(context);
                },
                child: Text('Remove this weigh-in', style: sans(c, size: 12.5, color: c.ink3)),
              ),
            )
          else
            const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: SecondaryButton('Cancel', onTap: () => Navigator.pop(context)),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: PrimaryButton(
                  loggedToday ? 'Update' : 'Save',
                  onTap: () {
                    // Commit explicitly: tapping Save while the field still has focus would
                    // otherwise save the value from before the last keystroke.
                    _commit();
                    final kg = v;
                    final u = widget.s.undoable(() => widget.s.logWeight(kg, date: widget.date));
                    Haptics.success();
                    showUndo(context, 'Weight ${loggedToday ? 'updated' : 'saved'} · '
                        '${kg.toStringAsFixed(1)} kg${_past ? ' for ${dayLabel(_day)}' : ''}', u.revert,
                        icon: Icons.monitor_weight_outlined);
                    Navigator.pop(context);
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------- food

/// [date] logs to a past day instead of today — History's "add to this day" — and
/// [meal] preselects the meal it goes under. Both default to now.
Future<void> showFoodSheet(
  BuildContext context,
  Store s,
  int consumed,
  double? target, {
  String? date,
  Meal? meal,
}) {
  final key = GlobalKey<_FoodSheetState>();
  final browsing = ValueNotifier(true);
  return showAppSheet(
    context,
    (ctx) => _FoodSheet(s, consumed, target, browsing, date: date, meal: meal, key: key),
    // The sheet owns its own lazy list, so it must not be wrapped in another scroll
    // view — see showAppSheet.
    scrollable: false,
    // Pinned so it is reachable without scrolling the whole catalogue — and only
    // while browsing: once a food is picked it was a second, competing action under
    // the one the screen is about.
    footerVisible: browsing,
    footer: (ctx) => SecondaryButton('Add your own food',
        icon: Icons.edit_note_rounded, onTap: () => key.currentState?.openCustom()),
    // Not disposed when the future completes: that happens at pop, while the footer
    // is still mounted for the exit animation and still listening. It holds nothing
    // but listeners, and goes with the sheet.
  );
}

const _monthsShort = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec', //
];

String dayLabel(String date) {
  final d = DateTime.parse(date);
  return '${dowShort[d.weekday % 7]} ${d.day} ${_monthsShort[d.month - 1]}';
}

class _FoodSheet extends StatefulWidget {
  final Store s;
  final int consumed;
  final double? target;
  final ValueNotifier<bool> browsing;
  final String? date;
  final Meal? meal;
  const _FoodSheet(this.s, this.consumed, this.target, this.browsing,
      {this.date, this.meal, super.key});
  @override
  State<_FoodSheet> createState() => _FoodSheetState();
}

class _FoodSheetState extends State<_FoodSheet> {
  void openCustom() {
    nameCtl.text = q;
    setState(() => customOpen = true);
  }

  String q = '';
  Food? pick;
  double qty = 1;
  SavedMeal? mealPick;
  bool customOpen = false;
  final nameCtl = TextEditingController();
  final kcalCtl = TextEditingController();
  final _search = TextEditingController();

  /// Which meal this goes under. It used to be whatever the clock said, unchangeable —
  /// so lunch logged at four o'clock filed itself as a snack, and a past day had no
  /// clock at all. Now it starts there and can be moved.
  late Meal _meal = widget.meal ?? mealFor(minutesOfDay(DateTime.now()));

  String get _today => isoOf(DateTime.now());
  String get _day => widget.date ?? _today;
  bool get _past => _day != _today;

  @override
  void dispose() {
    nameCtl.dispose();
    kcalCtl.dispose();
    _search.dispose();
    super.dispose();
  }

  void _done(String message, bool Function() undo, IconData icon) {
    Haptics.light();
    showUndo(context, message, undo, icon: icon);
    Navigator.pop(context);
  }

  String get _where => _past ? ' to ${dayLabel(_day)}' : '';

  Widget _mealChooser(Palette c) => SegControl<Meal>(
        compact: true,
        value: _meal,
        onChanged: (m) => setState(() => _meal = m),
        options: [for (final m in Meal.values) (m, m.label)],
      );

  /// Where this lands on its day, before it is committed.
  Widget _landing(Palette c, int kcal) {
    final after = widget.consumed + kcal;
    final target = _past ? null : widget.target;
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(color: c.sunken, borderRadius: BorderRadius.circular(12)),
      child: Column(children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('Adding', style: sans(c)),
          Num('$kcal kcal', size: 17),
        ]),
        if (target != null) ...[
          const SizedBox(height: 10),
          Meter(after / target * 100, over: after > target),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text.rich(TextSpan(children: [
              TextSpan(text: 'Takes you to ', style: sans(c, size: 12)),
              TextSpan(text: '$after', style: mono(c, size: 12)),
              TextSpan(text: ' of ', style: sans(c, size: 12)),
              TextSpan(text: target.round().toString(), style: mono(c, size: 12)),
            ])),
            Text(
              after > target ? 'over by ${after - target.round()}' : '${target.round() - after} left',
              style: sans(c, size: 12, color: after > target ? c.warn : c.ink2),
            ),
          ]),
        ] else if (_past) ...[
          const SizedBox(height: 6),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text('${dayLabel(_day)} becomes', style: sans(c, size: 12)),
            Text('$after kcal', style: mono(c, size: 12)),
          ]),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    // Told after the frame, never during it: the footer is built by the sheet around
    // this widget, and notifying it mid-build is a setState during build.
    final browse = pick == null && mealPick == null && !customOpen;
    if (widget.browsing.value != browse) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.browsing.value = browse;
      });
    }
    if (customOpen) return _custom(c);
    if (mealPick != null) return _mealView(c, mealPick!);
    if (pick != null) return _pickView(c, pick!);
    return _browse(c);
  }

  // ----------------------------------------------------------- your own food

  Widget _custom(Palette c) {
    final kc = int.tryParse(kcalCtl.text) ?? 0;
    return Padding(
      padding: _pad,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Add your own', style: _title(c)),
          const SizedBox(height: 14),
          // Cooked from parts? That is a recipe, and building it from its ingredients
          // once beats guessing the whole dish every time.
          Panel(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            onTap: () async {
              final food = await showRecipeSheet(context, widget.s, initialName: nameCtl.text.trim());
              if (!mounted || food == null) return;
              setState(() {
                customOpen = false;
                pick = food;
                qty = 1;
              });
            },
            child: Row(children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: Color.alphaBlend(c.accent.withValues(alpha: 0.10), c.surface),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.soup_kitchen_outlined, color: c.accent, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Build a recipe', style: cardTitle(c)),
                  Text('From its ingredients — for anything home-cooked',
                      style: sans(c, size: 12, color: c.ink2)),
                ]),
              ),
              Icon(Icons.chevron_right_rounded, color: c.ink3),
            ]),
          ),
          const SizedBox(height: 16),
          Text('Or a single food', style: sans(c, size: 12.5, color: c.ink3)),
          const SizedBox(height: 10),
          const Label('What is it'),
          const SizedBox(height: 8),
          TextField(
            controller: nameCtl,
            textCapitalization: TextCapitalization.sentences,
            decoration: _dec(c, 'Protein bar'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          const Label('Calories in one serving'),
          const SizedBox(height: 8),
          TextField(
            controller: kcalCtl,
            keyboardType: TextInputType.number,
            style: mono(c, size: 14),
            decoration: _dec(c, '160'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          Text(
            'Saved for reuse, so next time it is one tap. A rough number you use every '
            'time beats an exact number you re-guess — re-guessing biases the expenditure '
            'measurement.',
            style: sans(c, size: 12, color: c.ink3),
          ),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
              child: SecondaryButton('Back', onTap: () => setState(() => customOpen = false)),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: PrimaryButton(
                'Save and add',
                onTap: nameCtl.text.trim().isEmpty || kc <= 0
                    ? null
                    : () {
                        final name = nameCtl.text.trim();
                        final u = widget.s.undoable(() => widget.s
                            .addCustomFood(name, kc, date: widget.date, meal: _meal));
                        _done('Saved and added $name · $kc kcal$_where', u.revert,
                            Icons.restaurant_rounded);
                      },
              ),
            ),
          ]),
        ],
      ),
    );
  }

  // ----------------------------------------------------------- one food

  Widget _pickView(Palette c, Food f) {
    final kcal = (f.k * qty).round();
    final recipe = widget.s.recipeFor(f.n);
    final mine = widget.s.customFoods.any((x) => x.n == f.n);
    return Padding(
      padding: _pad,
      child: Column(
        // Shrink-wrapped: the sheet is sized by its content, and a full-height column
        // left the quantity step floating in a sheet built for the list.
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(f.n, style: _title(c)),
          if (_past) ...[
            const SizedBox(height: 2),
            Text('for ${dayLabel(_day)}', style: sans(c, size: 12.5, color: c.accent)),
          ],
          const SizedBox(height: 12),
          _mealChooser(c),
          const SizedBox(height: 16),
          _QtyStepper(qty: qty, unit: f.u, onChanged: (v) => setState(() => qty = v)),
          const SizedBox(height: 16),
          // Show where this lands before committing, so the decision is informed rather
          // than something you check afterwards and regret.
          _landing(c, kcal),
          if (recipe != null || mine) ...[
            const SizedBox(height: 4),
            Row(children: [
              if (recipe != null)
                TextButton.icon(
                  onPressed: () async {
                    final food = await showRecipeSheet(context, widget.s, recipe: recipe);
                    if (!mounted) return;
                    // Saved: carry on with the updated food. Deleted: back to the list.
                    setState(() => pick = food ?? (widget.s.recipeFor(f.n) == null ? null : f));
                  },
                  icon: Icon(Icons.edit_outlined, size: 17, color: c.accent),
                  label: Text('Edit recipe', style: sans(c, size: 13, color: c.accent)),
                ),
              const Spacer(),
              if (recipe == null && mine)
                TextButton(
                  onPressed: () {
                    final u = widget.s.undoable(() => widget.s.deleteCustomFood(f.n));
                    showUndo(context, 'Removed ${f.n} from your foods', u.revert,
                        icon: Icons.delete_outline_rounded);
                    setState(() => pick = null);
                  },
                  child: Text('Remove from your foods', style: sans(c, size: 12.5, color: c.ink3)),
                ),
            ]),
          ],
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: SecondaryButton('Back', onTap: () => setState(() => pick = null))),
            const SizedBox(width: 9),
            Expanded(
              child: PrimaryButton(
                'Add $kcal kcal',
                icon: Icons.add_rounded,
                onTap: () {
                  final u = widget.s
                      .undoable(() => widget.s.addEntry(f, qty, date: widget.date, meal: _meal));
                  _done('Added ${f.n} · $kcal kcal$_where', u.revert, Icons.restaurant_rounded);
                },
              ),
            ),
          ]),
        ],
      ),
    );
  }

  // ----------------------------------------------------------- a saved meal

  Widget _mealView(Palette c, SavedMeal m) => Padding(
        padding: _pad,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(m.name, style: _title(c)),
            const SizedBox(height: 2),
            Text(
              '${m.items.length} item${m.items.length == 1 ? '' : 's'}'
              '${_past ? ' · for ${dayLabel(_day)}' : ''}',
              style: sans(c, size: 12.5, color: _past ? c.accent : c.ink3),
            ),
            const SizedBox(height: 12),
            _mealChooser(c),
            const SizedBox(height: 12),
            for (final it in m.items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(it.name, style: TextStyle(fontSize: 14, color: c.ink)),
                      Text(
                          '${it.qty % 1 == 0 ? it.qty.toInt() : it.qty.toStringAsFixed(1)} × ${it.unit}',
                          style: sans(c, size: 11.5, color: c.ink3)),
                    ]),
                  ),
                  Text('${it.kcal}', style: mono(c, size: 13, color: c.ink2)),
                ]),
              ),
            const SizedBox(height: 10),
            _landing(c, m.kcal),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () {
                  final u = widget.s.undoable(() => widget.s.deleteSavedMeal(m.id));
                  showUndo(context, 'Deleted the saved meal “${m.name}”', u.revert,
                      icon: Icons.delete_outline_rounded);
                  setState(() => mealPick = null);
                },
                child: Text('Delete this meal', style: sans(c, size: 12.5, color: c.ink3)),
              ),
            ),
            Row(children: [
              Expanded(child: SecondaryButton('Back', onTap: () => setState(() => mealPick = null))),
              const SizedBox(width: 9),
              Expanded(
                child: PrimaryButton(
                  'Add ${m.items.length} · ${m.kcal} kcal',
                  icon: Icons.add_rounded,
                  onTap: () {
                    final u = widget.s.undoable(
                        () => widget.s.logSavedMeal(m, date: widget.date, meal: _meal));
                    _done('Logged “${m.name}” · ${m.kcal} kcal$_where', u.revert,
                        Icons.bookmark_added_rounded);
                  },
                ),
              ),
            ]),
          ],
        ),
      );

  // ----------------------------------------------------------- the list

  Widget _browse(Palette c) {
    final log = widget.s.loggedItems;
    // Repeating "last breakfast" is about now; offered on a past day it would file
    // yesterday's breakfast under the day being filled in, which is not what it says.
    final repeat = _past ? null : repeatableMeal(log, _meal, _today);
    final meals = matchMeals(q, widget.s.savedMeals);

    final groups = q.trim().isEmpty
        ? browseGroups(
            widget.s.recents,
            widget.s.customFoods,
            habitual: habitualFor(log, _meal),
            habitLabel: 'Usually at ${_meal.label.toLowerCase()}',
          )
        : [
            FoodGroup(
              'matches, lightest first',
              searchFoods(q, widget.s.recents, widget.s.customFoods),
            ),
          ];

    final rows = <_FoodRow>[
      if (meals.isNotEmpty) ...[
        const _FoodRow.header('Your meals'),
        for (final m in meals) _FoodRow.meal(m),
      ],
      for (final g in groups) ...[
        _FoodRow.header(g.label),
        for (final f in g.items) _FoodRow.item(f),
      ],
    ];

    return Padding(
      padding: _pad,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Add food', style: _title(c)),
          if (_past) ...[
            const SizedBox(height: 2),
            Text('to ${dayLabel(_day)} · ${_meal.label.toLowerCase()}',
                style: sans(c, size: 12.5, color: c.accent)),
          ],
          const SizedBox(height: 12),
          if (repeat != null && q.trim().isEmpty) ...[
            _RepeatMealCard(
              repeat: repeat,
              onTap: () {
                final u = widget.s.undoable(() => widget.s.repeatMeal(repeat));
                _done('Logged ${repeat.items.length} items again', u.revert, Icons.replay_rounded);
              },
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            decoration: _dec(c, 'Search dal, roti, coffee…').copyWith(
              prefixIcon: Icon(Icons.search_rounded, color: c.ink3, size: 21),
              suffixIcon: q.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear',
                      icon: Icon(Icons.close_rounded, color: c.ink3, size: 19),
                      onPressed: () {
                        _search.clear();
                        setState(() => q = '');
                      },
                    ),
            ),
            controller: _search,
            textInputAction: TextInputAction.search,
            onChanged: (v) => setState(() => q = v),
          ),
          const SizedBox(height: 12),
          // Windowed. The catalogue is a few hundred items and every one of them used
          // to be constructed on every rebuild — including every keystroke in the
          // search box, which is exactly when the frame budget matters. A builder only
          // makes the dozen rows actually on screen.
          Expanded(
            child: ListView.builder(
              padding: EdgeInsets.zero,
              itemCount: rows.length,
              itemBuilder: (ctx, i) {
                final row = rows[i];
                if (row.header != null) {
                  return Padding(
                    padding: EdgeInsets.fromLTRB(10, i == 0 ? 0 : 14, 10, 4),
                    child: Row(children: [
                      Label(row.header!),
                      const Spacer(),
                      // The unit lives in the header rather than on every row, where
                      // it would treble the ink in that column to repeat one word.
                      Text('KCAL', style: labelStyle(c)),
                    ]),
                  );
                }
                final m = row.meal;
                if (m != null) {
                  return InkWell(
                    onTap: () => setState(() => mealPick = m),
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
                      child: Row(children: [
                        Container(
                          width: 30,
                          height: 30,
                          margin: const EdgeInsets.only(right: 10),
                          decoration: BoxDecoration(
                            color: Color.alphaBlend(c.accent.withValues(alpha: 0.10), c.surface),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Icon(Icons.bookmark_rounded, size: 16, color: c.accent),
                        ),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(m.name, style: TextStyle(fontSize: 13.5, color: c.ink)),
                            Text(
                              m.items.map((e) => e.name).join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: sans(c, size: 11.5, color: c.ink3),
                            ),
                          ]),
                        ),
                        Num('${m.kcal}', size: 12.5, color: c.ink2),
                      ]),
                    ),
                  );
                }
                final f = row.food!;
                final recipe = widget.s.recipeFor(f.n) != null;
                return InkWell(
                  onTap: () => setState(() {
                    pick = f;
                    // What this person actually logs for it, not a blank 1.
                    qty = typicalQty(widget.s.loggedItems, f.n) ?? 1;
                  }),
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(f.n, style: TextStyle(fontSize: 13.5, color: c.ink)),
                          Text(recipe ? '${f.u} · your recipe' : f.u,
                              style: sans(c, size: 11.5, color: recipe ? c.accent : c.ink3)),
                        ]),
                      ),
                      Num('${f.k}', size: 12.5, color: c.ink2),
                    ]),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// One line of the food list: either a group heading or a food.
///
/// Flattening the groups is what lets a single `ListView.builder` window the whole
/// thing — a nested build per group would defeat the point.
class _FoodRow {
  final String? header;
  final Food? food;
  final SavedMeal? meal;
  const _FoodRow.header(this.header)
      : food = null,
        meal = null;
  const _FoodRow.item(this.food)
      : header = null,
        meal = null;
  const _FoodRow.meal(this.meal)
      : header = null,
        food = null;
}

// ------------------------------------------------------------- one entry

/// Change how much of a logged food was eaten, or take it out.
///
/// Swiping a row away on Today removes it too, but a swipe is undiscoverable on its
/// own — this sheet is what a plain tap on an entry opens, so both routes exist and
/// neither has to be known about in advance.
Future<void> showEntrySheet(BuildContext context, Store s, Entry e) =>
    showAppSheet(context, (ctx) => _EntrySheet(s, e));

class _EntrySheet extends StatefulWidget {
  final Store s;
  final Entry e;
  const _EntrySheet(this.s, this.e);
  @override
  State<_EntrySheet> createState() => _EntrySheetState();
}

class _EntrySheetState extends State<_EntrySheet> {
  late double qty = widget.e.qty;

  double get _perUnit => widget.e.qty > 0 ? widget.e.kcal / widget.e.qty : 0;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final e = widget.e;
    final kcal = (_perUnit * qty).round();
    final changed = qty != e.qty;
    return Padding(
      padding: _pad,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text(e.name, style: _title(c))),
            Num(e.meal.label.toUpperCase(), size: 11, color: c.ink3),
          ]),
          const SizedBox(height: 18),
          _QtyStepper(qty: qty, unit: e.unit, onChanged: (v) => setState(() => qty = v)),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: c.sunken, borderRadius: BorderRadius.circular(14)),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text(changed ? 'Becomes' : 'This entry', style: sans(c)),
              AnimatedNumber(kcal.toDouble(),
                  format: (v) => '${v.round()} kcal', style: display(c, size: 19)),
            ]),
          ),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
              child: SecondaryButton(
                'Remove',
                icon: Icons.delete_outline_rounded,
                onTap: () {
                  final u = widget.s.undoable(() => widget.s.removeEntry(e.id));
                  showUndo(context, 'Removed ${e.name}', u.revert,
                      icon: Icons.delete_outline_rounded);
                  Navigator.pop(context);
                },
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: PrimaryButton(
                changed ? 'Save' : 'Done',
                onTap: () {
                  if (changed) {
                    final u = widget.s.undoable(() => widget.s.updateEntryQty(e.id, qty));
                    showUndo(context, '${e.name} · now $kcal kcal', u.revert);
                  }
                  Navigator.pop(context);
                },
              ),
            ),
          ]),
        ],
      ),
    );
  }
}

/// −  quantity  +, with the number counting and the unit under it. Halves up to 2, then
/// whole steps — the same rule the food picker has always used, so a portion edited
/// later moves the way it moved when it was logged.
class _QtyStepper extends StatelessWidget {
  final double qty;
  final String unit;
  final ValueChanged<double> onChanged;
  const _QtyStepper({required this.qty, required this.unit, required this.onChanged});

  static double less(double q) => math.max(0.5, q <= 2 ? q - 0.5 : q - 1);
  static double more(double q) => math.min(20, q < 2 ? q + 0.5 : q + 1);

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    Widget round(IconData icon, String label, VoidCallback onTap) => Semantics(
          button: true,
          label: label,
          child: Pressable(
            onTap: () {
              Haptics.tick();
              onTap();
            },
            scale: 0.88,
            child: Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: c.sunken,
                border: Border.all(color: c.line),
              ),
              child: Icon(icon, color: c.ink, size: 22),
            ),
          ),
        );
    return Row(children: [
      round(Icons.remove_rounded, 'Less', () => onChanged(less(qty))),
      Expanded(
        child: Column(children: [
          AnimatedSwitcher(
            duration: motion(context, Dur.quick),
            transitionBuilder: (child, a) => FadeTransition(
              opacity: a,
              child: ScaleTransition(scale: Tween(begin: 0.85, end: 1.0).animate(a), child: child),
            ),
            child: Text(
              qty % 1 == 0 ? qty.toInt().toString() : qty.toStringAsFixed(1),
              key: ValueKey(qty),
              style: display(c, size: 34),
            ),
          ),
          const SizedBox(height: 2),
          Text('× $unit', style: sans(c, size: 12, color: c.ink3)),
        ]),
      ),
      round(Icons.add_rounded, 'More', () => onChanged(more(qty))),
    ]);
  }
}

// ------------------------------------------------------------ routine editor

Future<void> showRoutineSheet(BuildContext context, Store s, Routine r, bool isNew) {
  // Pinned, like the food picker's. The editor is long enough that Save sat below the
  // fold on a mid-size phone — the primary action of a screen should never need a
  // scroll to reach. Delete stays down in the content, where a destructive action
  // belongs, rather than pinned beside Save.
  final key = GlobalKey<_RoutineSheetState>();
  return showAppSheet(
    context,
    (ctx) => _RoutineSheet(s, r, isNew, key: key),
    footer: (ctx) => Row(children: [
      Expanded(child: SecondaryButton('Cancel', onTap: () => Navigator.pop(ctx))),
      const SizedBox(width: 9),
      Expanded(
        child: PrimaryButton(isNew ? 'Start routine' : 'Save changes', onTap: () {
          key.currentState?.save();
          Haptics.success();
          Navigator.pop(ctx);
          // The first routine is the moment notifications start to matter, so it is
          // when they are asked for — after the sheet has closed, so the OS prompt
          // lands on the Routines screen the routine now sits on.
          s.askForRemindersOnce();
        }),
      ),
    ]),
  );
}

class _RoutineSheet extends StatefulWidget {
  final Store s;
  final Routine r;
  final bool isNew;
  const _RoutineSheet(this.s, this.r, this.isNew, {super.key});
  @override
  State<_RoutineSheet> createState() => _RoutineSheetState();
}

class _RoutineSheetState extends State<_RoutineSheet> {
  late Routine d = widget.r;

  /// Called from the pinned footer, which lives outside this widget.
  void save() {
    widget.s.upsertRoutine(
      d.copyWith(
        name: nameCtl.text.trim().isEmpty
            ? '${d.type.label} reminder'
            : nameCtl.text.trim(),
        message:
            msgCtl.text.trim().isEmpty ? 'Time for this.' : msgCtl.text.trim(),
        // Ticks for times that no longer exist would be unreachable forever.
        done: d.done.where(d.times.contains).toList(),
      ),
    );
  }

  late final nameCtl = TextEditingController(text: d.name);
  late final msgCtl = TextEditingController(text: d.message);

  @override
  void dispose() {
    nameCtl.dispose();
    msgCtl.dispose();
    super.dispose();
  }

  Future<void> _pickTime(int i) async {
    final cur = minsOf(d.times[i]);
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: cur ~/ 60, minute: cur % 60),
    );
    if (t == null) return;
    setState(() {
      final times = [...d.times];
      times[i] = clockOf(t.hour * 60 + t.minute);
      times.sort();
      d = d.copyWith(times: times);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final report = widget.s.report();
    final wTarget = report.water.targetMl ?? waterTargetMl(70);
    final delivers = d.times.length * d.amountMl;
    final dense = d.times.length > 6;

    return Padding(
      padding: _pad,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.isNew ? 'New routine' : 'Edit routine', style: _title(c)),
          const SizedBox(height: 24),

          const Label('Type'),
          const SizedBox(height: 8),
          SegControl<RoutineType>(
            value: d.type,
            // Create mode loads the template whole; edit mode changes only the type, so an
            // existing schedule is never silently overwritten.
            onChanged: (t) => setState(() {
              if (widget.isNew) {
                final fresh = widget.s.newRoutine(t);
                d = fresh.copyWith();
                nameCtl.text = fresh.name;
                msgCtl.text = fresh.message;
              } else {
                d = d.copyWith(type: t);
              }
            }),
            options: RoutineType.values.map((t) => (t, t.label)).toList(),
          ),
          if (widget.isNew) ...[
            const SizedBox(height: 8),
            Text(
              'Picking a type fills in a ready-made schedule. Change anything below.',
              style: sans(c, size: 12, color: c.ink3),
            ),
          ],
          const SizedBox(height: 24),

          const Label('Name'),
          const SizedBox(height: 8),
          TextField(
            controller: nameCtl,
            decoration: _dec(c, '${d.type.label} reminder'),
            onChanged: (v) => d = d.copyWith(name: v),
          ),
          const SizedBox(height: 24),

          const Label('Remind me at'),
          const SizedBox(height: 8),
          // Times are values, not actions, so they read as chips that flow — six of them
          // used to be six full-width buttons each with its own delete button beside it,
          // which filled the sheet with a column of identical boxes and pushed Days and
          // Duration below the fold. The same six now take two lines.
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < d.times.length; i++)
                _TimeChip(
                  label: ampm(d.times[i]),
                  onTap: () => _pickTime(i),
                  onRemove: d.times.length > 1
                      ? () =>
                            setState(() => d = d.copyWith(times: [...d.times]..removeAt(i)))
                      : null,
                ),
              _AddTimeChip(
                onTap: () => setState(() {
                  final last = d.times.isEmpty ? '09:00' : d.times.last;
                  d = d.copyWith(
                    times: [...d.times, clockOf(math.min(1380, minsOf(last) + 120))]
                      ..sort(),
                  );
                }),
              ),
            ],
          ),
          const SizedBox(height: 24),

          // The three named patterns are the ones the app already says out loud
          // ("every day", "weekdays", "weekends" in `dayText`), so offering them here
          // makes the control speak the same vocabulary as the card that reports it —
          // and the common case becomes one tap instead of five.
          Row(
            children: [
              const Label('Days'),
              const Spacer(),
              for (final preset in const [
                ('Every day', [0, 1, 2, 3, 4, 5, 6]),
                ('Weekdays', [1, 2, 3, 4, 5]),
                ('Weekends', [0, 6]),
              ]) ...[
                _DayPreset(
                  label: preset.$1,
                  active:
                      d.days.length == preset.$2.length &&
                      preset.$2.every((x) => d.days.contains(x)),
                  onTap: () => setState(() => d = d.copyWith(days: [...preset.$2])),
                ),
                if (preset.$1 != 'Weekends') const SizedBox(width: 4),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (var i = 0; i < 7; i++) ...[
                Expanded(
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => setState(() {
                        final days = [...d.days];
                        if (days.contains(i)) {
                          // A routine with no days would never fire.
                          if (days.length > 1) days.remove(i);
                        } else {
                          days
                            ..add(i)
                            ..sort();
                        }
                        d = d.copyWith(days: days);
                      }),
                      borderRadius: BorderRadius.circular(12),
                      // The whole column is tappable even though only 36px of it is drawn
                      // — shrinking the circle should not shrink the thing you aim at.
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Center(
                          child: SizedBox(
                            width: 36,
                            height: 36,
                            child: Semantics(
                              selected: d.days.contains(i),
                              label: dowShort[i],
                              // Selected is a solid fill, unselected a quiet one, and neither
                              // has a border. Seven outlined boxes gave a routine's *schedule*
                              // more visual weight than anything it reports, which is the same
                              // mistake the week grid made with its empty cells.
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 170),
                                curve: Curves.easeOut,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: d.days.contains(i) ? c.accent : c.sunken,
                                  shape: BoxShape.circle,
                                ),
                                child: Text(
                                  dowInitial[i],
                                  style: sans(
                                    c,
                                    size: 12.5,
                                    color: d.days.contains(i) ? c.onAccent : c.ink3,
                                    weight: d.days.contains(i)
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (i != 6) const SizedBox(width: 4),
              ],
            ],
          ),

          if (d.type == RoutineType.water) ...[
            const SizedBox(height: 24),
            const Label('Each reminder logs'),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: TextEditingController(text: '${d.amountMl}'),
                    keyboardType: TextInputType.number,
                    style: mono(c, size: 14),
                    decoration: _dec(c, '500'),
                    onSubmitted: (v) =>
                        setState(() => d = d.copyWith(amountMl: int.tryParse(v) ?? 500)),
                  ),
                ),
                const SizedBox(width: 9),
                Text('ml, added to Today', style: sans(c, size: 13, color: c.ink3)),
              ],
            ),
            const SizedBox(height: 8),
            // A schedule that quietly under-delivers is worse than no schedule, because the
            // user believes hydration is handled and stops thinking about it.
            Notice(
              delivers >= wTarget
                  ? '${d.times.length} × ${d.amountMl} ml is ${(delivers / 1000).toStringAsFixed(2)} L '
                        'a day — covers your ${(wTarget / 1000).toStringAsFixed(2)} L recommended intake.'
                  : '${d.times.length} × ${d.amountMl} ml is only ${(delivers / 1000).toStringAsFixed(2)} L '
                        'a day, ${(delivers / wTarget * 100).round()}% of your '
                        '${(wTarget / 1000).toStringAsFixed(2)} L recommended intake. You would still need '
                        '${((wTarget - delivers) / 1000).toStringAsFixed(2)} L by hand — add a time, or '
                        'raise the amount.',
              tone: delivers >= wTarget ? 'accent' : 'warn',
            ),
          ],

          const SizedBox(height: 24),
          const Label('Notification text'),
          const SizedBox(height: 8),
          TextField(
            controller: msgCtl,
            decoration: _dec(c, 'Your own words'),
            onChanged: (v) => d = d.copyWith(message: v),
          ),

          const SizedBox(height: 12),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${d.times.length}',
                  style: mono(c, size: 12.5, color: dense ? c.warn : c.ink),
                ),
                TextSpan(
                  text: ' a day, ',
                  style: sans(c, size: 12.5, color: dense ? c.warn : c.ink2),
                ),
                TextSpan(
                  text: '${perWeek(d)}',
                  style: mono(c, size: 12.5, color: dense ? c.warn : c.ink),
                ),
                TextSpan(
                  text: dense
                      ? ' a week — dense enough that people usually mute it.'
                      : ' a week.',
                  style: sans(c, size: 12.5, color: dense ? c.warn : c.ink2),
                ),
              ],
            ),
          ),

          const SizedBox(height: 4),
          if (!widget.isNew) ...[
            const SizedBox(height: 10),
            Center(
              child: TextButton(
                onPressed: () {
                  widget.s.deleteRoutine(d.id);
                  Navigator.pop(context);
                },
                child: Text(
                  'Delete this routine',
                  style: TextStyle(
                    color: c.warn,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ settings

/// [focusQuietHours] scrolls straight to that section. The quiet-hours rule is met on
/// the Routines card, not here, so a tap from there that dropped the user at the top of
/// a long sheet would be an answer they still have to go looking for.
Future<void> showSettingsSheet(
  BuildContext context,
  Store s, {
  bool focusQuietHours = false,
  bool focusAbout = false,
  bool focusWeighIn = false,
}) =>
    showAppSheet(
  context,
  (ctx) => _SettingsSheet(s,
      focusQuietHours: focusQuietHours,
      focusAbout: focusAbout,
      focusWeighIn: focusWeighIn),
  // Pinned. `showAppSheet` already provides the scroll view, so Done must not live
  // inside the scrolling content — settings is long enough that it would sit below
  // the fold on every phone.
  footer: (ctx) => PrimaryButton('Done', onTap: () => Navigator.pop(ctx)),
);

class _SettingsSheet extends StatefulWidget {
  final Store s;
  final bool focusQuietHours;
  final bool focusAbout;
  final bool focusWeighIn;
  const _SettingsSheet(this.s,
      {this.focusQuietHours = false, this.focusAbout = false, this.focusWeighIn = false});
  @override
  State<_SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<_SettingsSheet> {
  final _quietKey = GlobalKey();
  final _aboutKey = GlobalKey();
  final _weighKey = GlobalKey();
  final _helpKey = GlobalKey();

  /// Briefly ringed after an arrival that scrolled here.
  ///
  /// Scrolling alone leaves the user to work out which of five near-identical panels
  /// they were sent for — the sheet looks the same whether it moved or not. A highlight
  /// that fades answers "this one" without leaving a permanent mark on the section.
  bool _flash = false;

  @override
  void initState() {
    super.initState();
    final target = widget.focusAbout
        ? _aboutKey
        : widget.focusWeighIn
            ? _weighKey
            : _quietKey;
    if (!widget.focusQuietHours && !widget.focusAbout && !widget.focusWeighIn) return;
    // After the first frame, so the section exists and the sheet's own scroll view is
    // attached. Guarded on mounted because the sheet can be dismissed before it runs.
    //
    // The ring waits: the callback runs on the sheet's *first* frame, while it is still
    // sliding up — starting the highlight there spends most of it behind the entry
    // animation, and the user watches it end rather than begin.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _reveal(target, settle: const Duration(milliseconds: 420)),
    );
  }

  /// Scroll to a section and ring it.
  void _reveal(GlobalKey target, {Duration settle = Duration.zero}) {
    final ctx = target.currentContext;
    if (!mounted || ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      duration: motion(context, const Duration(milliseconds: 320)),
      curve: Curves.easeOut,
      alignment: 0.1,
    ).then((_) async {
      if (settle > Duration.zero) await Future<void>.delayed(settle);
      if (mounted) setState(() => _flash = true);
    });
  }

  /// Set once the Help shortcut is used, so the ring lands on help rather than on
  /// whichever section the sheet was opened at.
  bool _toHelp = false;

  void _goToHelp() {
    setState(() {
      _toHelp = true;
      _flash = false;
    });
    _reveal(_helpKey);
  }

  /// The highlight itself: full strength on arrival, gone by two seconds.
  Widget _highlight({required bool active, required Widget child}) => _flash && active
      ? TweenAnimationBuilder<double>(
          tween: Tween(begin: 1, end: 0),
          duration: const Duration(milliseconds: 2200),
          // Holds at full strength for the first ~45%, then fades. A plain ease starts
          // decaying instantly, which reads as a flicker rather than as "this one".
          curve: const Interval(0.45, 1, curve: Curves.easeIn),
          // Tear the wrapper down once it has faded. Left in place it keeps its border
          // and padding — invisible, but 4.5px of inset that leaves this panel narrower
          // than every other one on the sheet for the rest of the session.
          onEnd: () {
            if (mounted) setState(() => _flash = false);
          },
          builder: (ctx, t, inner) {
            final c = AppTheme.of(ctx);
            return Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(17),
                border: Border.all(color: c.accent.withValues(alpha: t), width: 2.5),
                // A tint as well as a ring: on a white panel a hairline alone is easy to
                // miss in the second the eye spends arriving.
                color: c.accent.withValues(alpha: t * 0.07),
              ),
              padding: const EdgeInsets.all(2),
              child: inner,
            );
          },
          child: child,
        )
      : child;

  late final TextEditingController _height = TextEditingController(
    text: widget.s.profile.heightCm.round().toString(),
  );
  late final TextEditingController _born = TextEditingController(
    text: widget.s.profile.birthYear.toString(),
  );

  @override
  void dispose() {
    _height.dispose();
    _born.dispose();
    super.dispose();
  }

  /// Each group is its own panel with its own explanation.
  ///
  /// It used to be one flat column of controls 16px apart, which made three unrelated
  /// decisions look like one list — and a setting that changes your calorie target
  /// should not be indistinguishable from a theme toggle.
  Widget _group(Palette c, String title, String info, List<Widget> children,
          {Key? key}) =>
      Panel(
    key: key,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Label(title),
        const SizedBox(height: 4),
        Text(info, style: sans(c, size: 12, color: c.ink3)),
        const SizedBox(height: 14),
        ...children,
      ],
    ),
  );

  Future<void> _pickQuiet(bool from) async {
    final cur = minsOf(from ? widget.s.quietFrom : widget.s.quietTo);
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: cur ~/ 60, minute: cur % 60),
    );
    if (t == null) return;
    setState(
      () => widget.s.setQuietHours(
        from: from ? clockOf(t.hour * 60 + t.minute) : null,
        to: from ? null : clockOf(t.hour * 60 + t.minute),
      ),
    );
  }

  Future<void> _pickWeighTime() async {
    final cur = minsOf(widget.s.weighAt ?? '07:30');
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: cur ~/ 60, minute: cur % 60),
    );
    if (t == null) return;
    setState(() => widget.s.setWeighReminder(clockOf(t.hour * 60 + t.minute)));
  }

  /// What to say when a hand-off had nowhere to go. Inline, because a snackbar lands on
  /// the screen under this sheet, where it would be covered.
  String? _linkProblem;

  Future<void> _handOff(Future<bool> Function() open, String ifNot) async {
    final ok = await open();
    if (mounted) setState(() => _linkProblem = ok ? null : ifNot);
  }

  /// Last but for Your data, which holds the one thing here that cannot be undone and
  /// so stays furthest from the finger.
  Widget _helpGroup(Palette c) => Panel(
    key: _helpKey,
    padding: const EdgeInsets.fromLTRB(18, 14, 18, 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Label('Help and feedback'),
        const SizedBox(height: 4),
        _linkRow(c, Icons.help_outline_rounded, 'Common questions',
            () => showHelpSheet(context)),
        _linkRow(c, Icons.play_circle_outline_rounded, 'See the tour again',
            () => replayTour(context)),
        if (Links.available) ...[
          _linkRow(
            c,
            Icons.mail_outline_rounded,
            'Send feedback',
            () => _handOff(Links.sendFeedback,
                'No email app opened. You can write to $feedbackEmail.'),
          ),
          _linkRow(
            c,
            Icons.star_outline_rounded,
            'Rate on Google Play',
            () => _handOff(
                Links.openStore, 'Google Play did not open on this phone.'),
          ),
          _linkRow(
            c,
            Icons.share_outlined,
            'Share TrueBurn',
            () => _handOff(Links.share, 'Sharing did not open on this phone.'),
          ),
        ],
        if (_linkProblem case final problem?)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 10),
            child: Notice(problem, tone: 'warn'),
          ),
      ],
    ),
  );

  Widget _linkRow(Palette c, IconData icon, String label, VoidCallback onTap) => Semantics(
    button: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            Icon(icon, size: 20, color: c.ink2),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: sans(c, size: 14.5, color: c.ink, weight: FontWeight.w500),
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 20, color: c.ink3),
          ],
        ),
      ),
    ),
  );

  Future<void> _confirmErase() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete everything?'),
        content: const Text(
          'Every weigh-in, food entry and routine on this phone. There is no account '
          'and no backup, so this cannot be undone.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await widget.s.eraseAll();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final s = widget.s;
    final report = s.report();
    final kg = report.weight.trend ?? 75;
    final age = DateTime.now().year - s.profile.birthYear;
    final t = intakeTarget(s.profile, report.energy.tdee.kcal, kg, age);

    final goalKind = switch (s.profile.goal) {
      LoseGoal() => 'lose',
      GainGoal() => 'gain',
      MaintainGoal() => 'maintain',
    };
    final rate = switch (s.profile.goal) {
      LoseGoal(kgPerWeek: final r) => r,
      GainGoal(kgPerWeek: final r) => r,
      MaintainGoal() => 0.5,
    };

    return Padding(
      padding: _pad,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Help lives near the end of the sheet, after the settings people came to
          // change — so this is the way to it that needs no scrolling.
          Row(
            children: [
              Expanded(child: Text('Settings', style: _title(c))),
              Pill('Help', semanticLabel: 'Go to help and feedback', onTap: _goToHelp),
            ],
          ),
          const SizedBox(height: 14),
          _group(
            c,
            'Appearance',
            'Auto follows whatever your phone is set to, and changes with it through '
                'the day.',
            [
              SegControl<ThemeChoice>(
                value: s.theme,
                onChanged: (v) => setState(() => s.setTheme(v)),
                options: const [
                  (ThemeChoice.light, 'Light'),
                  (ThemeChoice.dark, 'Dark'),
                  (ThemeChoice.auto, 'Auto'),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),

          _highlight(
              active: !_toHelp && widget.focusAbout,
              child: _group(
            c,
            'About you',
            'Height and age feed the starting formula, and age also shapes the safety '
                'floor under your target. Nothing else uses them.',
            [
              Row(
                children: [
                  Expanded(
                    child: _field(
                      c,
                      'Height',
                      TextField(
                        controller: _height,
                        keyboardType: TextInputType.number,
                        decoration: _dec(c, 'Height').copyWith(suffixText: 'cm'),
                        onChanged: (v) {
                          final n = double.tryParse(v);
                          if (n != null && n >= 120 && n <= 230) {
                            s.setProfile(s.profile.copyWith(heightCm: n));
                          }
                        },
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _field(
                      c,
                      'Year of birth',
                      TextField(
                        controller: _born,
                        keyboardType: TextInputType.number,
                        decoration: _dec(c, 'Born').copyWith(suffixText: 'year'),
                        onChanged: (v) {
                          final n = int.tryParse(v);
                          final thisYear = DateTime.now().year;
                          if (n != null && n >= thisYear - 100 && n <= thisYear - 13) {
                            s.setProfile(s.profile.copyWith(birthYear: n));
                          }
                        },
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text('$age years old', style: sans(c, size: 12, color: c.ink3)),
            ],
            key: _aboutKey,
          )),
          const SizedBox(height: 12),

          _group(
            c,
            'Goal',
            'The rate sets how big a daily deficit TrueBurn aims for. Faster is not '
                'better — past about 1% of body weight a week, more of the loss is '
                'muscle.',
            [
              SegControl<String>(
                value: goalKind,
                onChanged: (v) => setState(
                  () => s.setProfile(
                    s.profile.copyWith(
                      goal: v == 'maintain'
                          ? const MaintainGoal()
                          : v == 'gain'
                          ? GainGoal(rate)
                          : LoseGoal(rate),
                    ),
                  ),
                ),
                options: const [
                  ('lose', 'Lose'),
                  ('maintain', 'Maintain'),
                  ('gain', 'Gain'),
                ],
              ),
              // Maintain has no rate, so this row leaves — but the panel resizing
              // under your finger mid-tap is disorienting, so it collapses instead.
              SmoothReveal(
                visible: goalKind != 'maintain',
                child: Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: SegControl<double>(
                    value: rate,
                    onChanged: (v) => setState(
                      () => s.setProfile(
                        s.profile.copyWith(
                          goal: goalKind == 'gain' ? GainGoal(v) : LoseGoal(v),
                        ),
                      ),
                    ),
                    options: const [
                      (0.25, '0.25 kg'),
                      (0.5, '0.5 kg'),
                      (0.75, '0.75 kg'),
                      (1.0, '1.0 kg'),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              // Before the first weigh-in there is no weight, so there is no
              // expenditure figure either — and this used to render it as "measured
              // expenditure 0", which is both false (nothing was measured) and absurd
              // (nobody burns nothing). The floor warning underneath then fired *because*
              // of that zero, so a brand-new install opened Settings to two alarming
              // sentences about numbers that did not exist yet.
              if (!s.hasWeight)
                const Notice(
                  'Your target appears once you log a weight — the whole calculation '
                  'starts from it.',
                )
              // The same zero by another road: a week without a weigh-in also leaves
              // the report empty, and this read "estimated expenditure 0" again.
              else if (report.weight.trend == null)
                const Notice(
                  'Your target comes back with your next weigh-in. The last one is more '
                  'than a week old, so TrueBurn does not lean on it.',
                )
              else ...[
                Notice(
                  'Your daily target is ${t.kcal?.round() ?? '—'} kcal — '
                  '${report.energy.tdee.mode == TdeeMode.measured ? 'measured' : 'estimated'} '
                  'expenditure ${report.energy.tdee.kcal.round()} minus the deficit for '
                  'this goal.',
                  tone: 'accent',
                ),
                for (final w in t.warnings) ...[
                  const SizedBox(height: 8),
                  Notice(w, tone: 'warn'),
                ],
              ],
            ],
          ),
          const SizedBox(height: 12),

          _group(
            c,
            'Starting estimate',
            'Only used for about three weeks, until there are enough weigh-ins to '
                'measure you directly. Mifflin–St Jeor uses different constants for '
                'male and female bodies — the gap is around 200 kcal a day, which is why '
                'it is asked rather than assumed.',
            [
              // Was "Formula A" / "Formula B". Naming the input after the equation
              // instead of the thing it describes made the control unanswerable: nobody
              // knows which letter they are, and this is the single largest lever on the
              // starting estimate. Coyness here bought nothing and cost ~200 kcal.
              const Label('Body the formula assumes'),
              const SizedBox(height: 8),
              SegControl<FormulaVariant>(
                value: s.profile.formulaVariant,
                onChanged: (v) =>
                    setState(() => s.setProfile(s.profile.copyWith(formulaVariant: v))),
                options: const [
                  (FormulaVariant.mifflinMale, 'Male'),
                  (FormulaVariant.mifflinFemale, 'Female'),
                ],
              ),
              const SizedBox(height: 14),
              const Label('Daily activity'),
              const SizedBox(height: 8),
              SegControl<ActivityLevel>(
                value: s.profile.activityLevel,
                onChanged: (v) =>
                    setState(() => s.setProfile(s.profile.copyWith(activityLevel: v))),
                options: const [
                  (ActivityLevel.sedentary, 'Desk'),
                  (ActivityLevel.light, 'Light'),
                  (ActivityLevel.moderate, 'Active'),
                  (ActivityLevel.active, 'Hard'),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),

          _highlight(
              active: !_toHelp && widget.focusWeighIn,
              child: _group(
            c,
            'Weigh-in reminder',
            'One nudge each morning, skipped on days you have already weighed in. '
                'After a week with no weigh-in it switches itself off rather than keep '
                'asking. Quiet hours do not apply to it — you chose its time.',
            [
              Row(children: [
                Expanded(
                  child: Text(
                    s.weighAt == null ? 'Off' : 'Every morning at ${ampm(s.weighAt!)}',
                    style: sans(c, size: 14, color: s.weighAt == null ? c.ink3 : c.ink),
                  ),
                ),
                Switch(
                  value: s.weighAt != null,
                  onChanged: (on) {
                    setState(() => s.setWeighReminder(on ? '07:30' : null));
                    // Switching it on is the moment notifications start to matter.
                    if (on) s.askForRemindersOnce();
                  },
                ),
              ]),
              SmoothReveal(
                visible: s.weighAt != null,
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: _timeField(c, 'At', s.weighAt ?? '07:30', _pickWeighTime),
                ),
              ),
              // What Android is withholding, said where the reminder is set. Without
              // exact timing a 7:30 reminder can arrive at 8:25 — for a "before
              // breakfast" nudge that is most of its point — and without notifications
              // it never arrives at all. Only once the prompt has been answered: never
              // asked is not refused.
              if (s.weighAt != null && s.notifAsked)
                ValueListenableBuilder<({bool notifications, bool exact})>(
                  valueListenable: Notifications.permissions,
                  builder: (context, p, _) {
                    if (p.notifications && p.exact) return const SizedBox.shrink();
                    final off = !p.notifications;
                    return Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Notice(
                          off
                              ? 'Android is blocking notifications for TrueBurn, so the '
                                  'reminder cannot appear.'
                              : 'Android may hold it back by up to an hour unless exact '
                                  'timing is allowed.',
                          tone: off ? 'warn' : 'plain',
                        ),
                        const SizedBox(height: 8),
                        SecondaryButton(
                          off ? 'Turn on notifications' : 'Allow exact timing',
                          onTap: off
                              ? Notifications.openNotificationSettings
                              : Notifications.openExactAlarmSettings,
                        ),
                      ]),
                    );
                  },
                ),
            ],
            key: _weighKey,
          )),
          const SizedBox(height: 12),

          _highlight(
              active: !_toHelp && widget.focusQuietHours,
              child: _group(
            c,
            'Quiet hours',
            'Reminders inside this window are not sent at all. This is on by default, '
                'so a late reminder can go quiet without you ever having chosen it — '
                'widen or narrow the window to change what gets through.',
            [
              Row(
                children: [
                  Expanded(
                    child: _timeField(c, 'From', s.quietFrom, () => _pickQuiet(true)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: _timeField(c, 'To', s.quietTo, () => _pickQuiet(false))),
                ],
              ),
            ],
            key: _quietKey,
          )),
          const SizedBox(height: 12),

          _highlight(active: _toHelp, child: _helpGroup(c)),
          const SizedBox(height: 12),

          _group(
            c,
            'Your data',
            'There is no account and no server of ours — nothing is sent to us. Android '
                "includes it in your own Google Drive backup, so a new phone keeps your "
                'history. You can turn that off in Android Settings › Google › Backup.',
            [SecondaryButton('Delete all data', onTap: _confirmErase)],
          ),
        ],
      ),
    );
  }

  Widget _field(Palette c, String label, Widget child) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label.toUpperCase(), style: labelStyle(c)),
      const SizedBox(height: 6),
      child,
    ],
  );

  Widget _timeField(Palette c, String label, String value, VoidCallback onTap) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label.toUpperCase(), style: labelStyle(c)),
      const SizedBox(height: 6),
      Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
            decoration: BoxDecoration(
              color: c.sunken,
              border: Border.all(color: c.line),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Num(ampm(value), size: 13.5, color: c.ink),
          ),
        ),
      ),
    ],
  );
}

/// One scheduled time. Tap the label to change it, the cross to drop it.
///
/// The cross keeps its own 34px target inside the chip — a 12px glyph is not something
/// to make people aim at, and getting it wrong deletes a reminder.
class _TimeChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  const _TimeChip({required this.label, required this.onTap, this.onRemove});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: c.sunken,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              borderRadius: const BorderRadius.horizontal(left: Radius.circular(11)),
              child: Padding(
                padding: EdgeInsets.fromLTRB(14, 0, onRemove == null ? 14 : 8, 0),
                child: SizedBox(
                  height: 40,
                  child: Center(child: Num(label, size: 14, color: c.ink)),
                ),
              ),
            ),
          ),
          if (onRemove != null)
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onRemove,
                borderRadius: const BorderRadius.horizontal(right: Radius.circular(11)),
                child: Semantics(
                  button: true,
                  label: 'Remove the $label reminder',
                  child: SizedBox(
                    width: 34,
                    height: 40,
                    child: Icon(Icons.close_rounded, size: 15, color: c.ink3),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Sits inline with the times rather than below them, so adding one reads as extending
/// the row rather than as a separate decision.
class _AddTimeChip extends StatelessWidget {
  final VoidCallback onTap;
  const _AddTimeChip({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: c.accentSoft,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.accent.withValues(alpha: 0.35)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.add_rounded, size: 16, color: c.accent),
              const SizedBox(width: 5),
              Text(
                'Add time',
                style: sans(c, size: 13.5, color: c.accent, weight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A named day pattern. Quiet until it is the one in effect.
class _DayPreset extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  const _DayPreset({required this.label, required this.active, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 170),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: active ? c.accentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            label,
            style: sans(
              c,
              size: 11.5,
              color: active ? c.accent : c.ink3,
              weight: active ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

/// One tap to log the same meal again.
///
/// Most people eat repetitively, so re-entering yesterday's breakfast item by item is
/// the commonest wasted minute in the app — and §8.1 names logging *coverage*, not
/// accuracy, as the thing the whole measurement depends on.
class _RepeatMealCard extends StatelessWidget {
  final RepeatableMeal repeat;
  final VoidCallback onTap;
  const _RepeatMealCard({required this.repeat, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final n = repeat.items.length;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: c.accentSoft,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.accent.withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              Icon(Icons.replay_rounded, size: 18, color: c.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Repeat your last ${repeat.meal.label.toLowerCase()}',
                      style: sans(c, size: 13.5, color: c.accent,
                          weight: FontWeight.w700),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      // Names it, so this is never a blind tap.
                      repeat.items.map((e) => e.name).join(', '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: sans(c, size: 11.5, color: c.ink2),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Num('${repeat.kcal}', size: 13, color: c.accent),
              Text(n > 1 ? '  kcal · $n' : '  kcal',
                  style: sans(c, size: 10.5, color: c.ink3)),
            ],
          ),
        ),
      ),
    );
  }
}
