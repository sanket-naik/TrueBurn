/// The daily weigh-in reminder's rules. Pure — the clock is passed in.
///
/// §7.1: "Once daily at a user-set morning time. Suppressed if already logged." The weigh-
/// in is the one input the whole measurement is built on, and before this nothing
/// reminded anyone to do it unless they built a custom routine by hand.
///
/// "Suppressed if already logged" cannot be a daily repeating notification: a repeat
/// fires whether or not you have weighed in. So the reminder is scheduled as one-off
/// notifications for the next week, today's left out once today has a weigh-in, and
/// the plan is rebuilt whenever the app opens or a weight is logged.
///
/// A week ahead, and no further, is deliberate. Someone who stops opening the app gets
/// seven reminders and then silence — the app does not nag an absent user forever.
/// Someone who opens it but stops weighing is caught by [shouldMuteWeighIn].
library;

import '../core/dates.dart';
import 'clock.dart';

/// How many days ahead the reminder is scheduled.
const weighInDaysAhead = 7;

/// The times the reminder should fire, soonest first: [at] ('HH:MM') on each of the
/// next [days] days, starting today — skipping today if it already has a weigh-in or
/// the time has passed.
List<DateTime> weighInPlan(
  DateTime now,
  String at, {
  required bool loggedToday,
  int days = weighInDaysAhead,
}) {
  final m = minsOf(at);
  final out = <DateTime>[];
  for (var i = 0; out.length < days && i <= days; i++) {
    final t = DateTime(now.year, now.month, now.day + i, m ~/ 60, m % 60);
    if (i == 0 && (loggedToday || !t.isAfter(now))) continue;
    out.add(t);
  }
  return out;
}

/// Whether to switch the reminder off because it is being ignored.
///
/// §7.1: a channel auto-mutes after seven consecutive ignores and says that it did. For a
/// once-a-day reminder that is a week with it switched on and no weigh-in. It needs
/// both: a last weigh-in from a month ago does not mute a reminder switched on
/// yesterday — that person is trying to start again.
bool shouldMuteWeighIn({
  required String? lastWeighIn,
  required String onSince,
  required String today,
}) {
  if (onSince.isEmpty) return false;
  final now = dayNumber(today);
  if (now - dayNumber(onSince) < 7) return false;
  return lastWeighIn == null || now - dayNumber(lastWeighIn) >= 7;
}
