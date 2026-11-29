/// Reminders, with Done reachable from the lock screen.
///
/// That last part is the product bet, not a nicety: if marking something done requires
/// opening the app, people stop marking it done and the data breaks (§7.2). Skip is
/// registered alongside Done and is equally prominent — a reminder you can dismiss
/// honestly is one you keep.
///
/// The awkward bit is that a lock-screen tap runs in a **separate isolate** with no
/// access to the app's state. So the handler does the smallest durable thing it can:
/// append the completion to a queue in shared_preferences. The app drains that queue on
/// launch and on resume. Trying to parse, mutate and rewrite the whole state blob from
/// a background isolate would race the foreground and lose writes.
library;

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show ValueNotifier, debugPrint;
import 'package:flutter/services.dart' show MethodChannel;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'domain/clock.dart';
import 'domain/routine.dart';

const channelId = 'routines';

/// Its own channel, so the morning nudge can be silenced in Android's settings without
/// silencing the routines the user built — they are different promises.
const weighChannelId = 'weigh_in';

/// The payload a weigh-in reminder carries: tapping it opens the weigh-in, not just
/// the app.
const weighPayload = 'weigh';
const actionDone = 'DONE';
const actionSnooze = 'SNOOZE';
const actionSkip = 'SKIP';

const _pendingKey = 'trueburn.pendingTicks.v1';

/// The iOS category that carries the action buttons. Android attaches actions to each
/// notification; iOS registers them once, up front, against a category identifier —
/// a notification with no matching registered category shows no buttons at all, and
/// fails silently rather than erroring.
const categoryId = 'ROUTINE';

/// v22 dropped the cross-platform facade in favour of the platform implementations, so
/// there is no single object to talk to — each platform is addressed directly.
final AndroidFlutterLocalNotificationsPlugin _android =
    AndroidFlutterLocalNotificationsPlugin();
final IOSFlutterLocalNotificationsPlugin _ios = IOSFlutterLocalNotificationsPlugin();

/// iOS refuses to hold more than **64** pending local notifications per app. Past that
/// it keeps the 64 soonest and drops the rest — no error, no callback, no log. A single
/// six-a-day water routine repeating weekly is already 42 requests, so two routines
/// would quietly lose their later reminders.
///
/// Two things keep this under control: every-day routines collapse to one daily-repeat
/// request instead of seven weekly ones (a 7x reduction, and exactly equivalent), and
/// what is left is scheduled soonest-first up to a ceiling that leaves headroom.
const _iosPendingLimit = 60;

/// `routineId|HH:MM` — enough for the app to apply the tick, small enough to be a
/// payload string.
String _payload(String routineId, String time) => '$routineId|$time';

/// Whether Android will currently let us set an exact alarm.
///
/// Was once a certainty: the app declared `USE_EXACT_ALARM`, which is granted at install
/// and cannot be revoked. Google restricts that permission to clock and calendar apps and
/// rejects everyone else at review, so it is gone and `SCHEDULE_EXACT_ALARM` — a normal,
/// revocable, *not* granted by default on Android 14+ — is what remains.
///
/// So exactness is now a runtime fact rather than a build-time one, and every schedule
/// has to ask. Scheduling exactly without the grant throws `exact_alarms_not_permitted`,
/// and an exception on this path is the expensive kind: the same shape of failure as the
/// stripped notification icon, which hung the splash screen forever.
bool _exactAllowed = false;

/// Exact when permitted, inexact when not — never an exception.
///
/// Inexact alarms carry a **one-hour** delivery window on Android (verified in
/// `dumpsys alarm`), so a 9 am reminder can arrive at 9:55. That is a real degradation
/// of the premise that a schedule means something, and it is still enormously better
/// than the alternative on this path, which is no reminder at all.
AndroidScheduleMode get _androidMode => _exactAllowed
    ? AndroidScheduleMode.exactAllowWhileIdle
    : AndroidScheduleMode.inexactAllowWhileIdle;

Future<void> _queue(String payload) async {
  final prefs = await SharedPreferences.getInstance();
  // This isolate may hold a stale cache of what the app wrote.
  await prefs.reload();
  final q = prefs.getStringList(_pendingKey) ?? <String>[];
  if (!q.contains(payload)) {
    q.add(payload);
    await prefs.setStringList(_pendingKey, q);
  }
}

/// Runs in its own isolate — no store, no widgets, nothing but plugins.
@pragma('vm:entry-point')
void onBackgroundResponse(NotificationResponse r) {
  if (r.actionId != actionDone) return;
  final p = r.payload;
  if (p == null || !p.contains('|')) return;
  // Skip and snooze deliberately record nothing: a skipped reminder shows as missed,
  // which is information rather than failure.
  _queue(p);
}

void _onForegroundResponse(NotificationResponse r) {
  if (r.payload == weighPayload) {
    Notifications.openWeighIn.value++;
    return;
  }
  if (r.actionId != actionDone) return;
  final p = r.payload;
  if (p != null && p.contains('|')) _queue(p);
}

class Notifications {
  static bool _ready = false;

  /// Set up notifications, or give up quietly.
  ///
  /// Everything in here is best-effort on purpose: reminders are a feature, but weight
  /// and food tracking are the product, and neither needs a notification channel. An
  /// unhandled throw here propagates into `_boot`, which then never completes and
  /// leaves the app on its splash screen forever — which is exactly what a stripped
  /// notification icon did in release. A tracker that cannot remind you is degraded; a
  /// tracker that will not open is broken.
  static Future<void> init() async {
    try {
      await _init();
    } catch (e) {
      // Deliberately swallowed. `_ready` stays false, so every scheduling call becomes
      // a no-op and the rest of the app carries on.
      debugPrint('Notifications unavailable: $e');
    }
  }

  static Future<void> _init() async {
    if (_ready) return;

    tzdata.initializeTimeZones();
    try {
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(info.identifier));
    } catch (_) {
      // A wrong zone would fire reminders at the wrong hour, so fall back to UTC
      // rather than guessing at the user's offset.
      tz.setLocalLocation(tz.getLocation('UTC'));
    }

    if (Platform.isAndroid) {
      await _android.initialize(
        // Must be a white-on-transparent silhouette: Android discards the colour
        // and tints the alpha, so a launcher icon renders as a solid blob.
        settings: const AndroidInitializationSettings('@drawable/ic_notification'),
        onDidReceiveNotificationResponse: _onForegroundResponse,
        onDidReceiveBackgroundNotificationResponse: onBackgroundResponse,
      );

      await _android.createNotificationChannel(const AndroidNotificationChannel(
        channelId,
        'Routines',
        description: 'Reminders you created.',
        importance: Importance.defaultImportance,
      ));
      await _android.createNotificationChannel(const AndroidNotificationChannel(
        weighChannelId,
        'Weigh-in reminder',
        description: 'One nudge each morning, skipped once you have weighed in.',
        importance: Importance.defaultImportance,
      ));
      // Read, not requested: this only reports what Android already allows. The ask
      // belongs with the notification prompt, where the user has context.
      _exactAllowed = await _android.canScheduleExactNotifications() ?? false;
      permissions.value = (
        notifications: await _android.areNotificationsEnabled() ?? true,
        exact: _exactAllowed,
      );

      // The permission is *not* requested here — see `requestPermission` below.
    } else if (Platform.isIOS) {
      await _ios.initialize(
        settings: DarwinInitializationSettings(
          // Deferred, like Android's — asked for explicitly once the user has been told
          // what reminders are for.
          requestAlertPermission: false,
          requestBadgePermission: false,
          // Sound off to match Android: a reminder you asked for should not also be a
          // noise you did not.
          requestSoundPermission: false,
          defaultPresentSound: false,
          notificationCategories: <DarwinNotificationCategory>[
            DarwinNotificationCategory(
              categoryId,
              actions: <DarwinNotificationAction>[
                // `foreground` is deliberately absent: Done must not open the app, or
                // the product bet in this file's header is lost. Without it iOS runs
                // the action in the background isolate, which is what we want.
                DarwinNotificationAction.plain(actionDone, 'Done'),
                DarwinNotificationAction.plain(actionSnooze, 'In 30 min'),
                DarwinNotificationAction.plain(actionSkip, 'Skip'),
              ],
              options: const {DarwinNotificationCategoryOption.hiddenPreviewShowTitle},
            ),
          ],
        ),
        onDidReceiveNotificationResponse: _onForegroundResponse,
        onDidReceiveBackgroundNotificationResponse: onBackgroundResponse,
      );
    }
    _ready = true;

    // Opened BY a weigh-in reminder, from cold: no response callback fires for that —
    // the launch itself is the tap — so it is read here and left for the Shell.
    try {
      final launch = Platform.isAndroid
          ? await _android.getNotificationAppLaunchDetails()
          : await _ios.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp == true &&
          launch?.notificationResponse?.payload == weighPayload) {
        openWeighIn.value++;
      }
    } catch (_) {
      // Only a shortcut; the app opens normally without it.
    }
  }

  /// Bumped when a weigh-in reminder is tapped. The Shell listens and opens the
  /// weigh-in sheet — the reminder's whole job is to get a number in, so it should
  /// land on the one control that does that.
  static final ValueNotifier<int> openWeighIn = ValueNotifier(0);

  /// Ask for the notification permission — deliberately *not* at init, and no longer
  /// on the app's first frame either.
  ///
  /// Requesting before the app has said what reminders are or why they exist is the
  /// reliable way to get denied: the user is answering a question they have no context
  /// for, and on both platforms a denial is close to permanent — the app cannot
  /// re-prompt, only send them to Settings. So this runs when the user creates their
  /// first routine, the one moment the answer obviously matters.
  ///
  /// It asks for notifications ONLY. It used to follow up by opening Android's "Alarms
  /// & reminders" settings page for exact timing, unprompted — a full-screen system
  /// page dropped on someone who had just tapped "Allow". Exact timing is now offered
  /// on the Routines screen, explained, behind a button the user presses themselves.
  /// Refusing either costs punctuality or display, never the schedule itself.
  static Future<void> requestNotifications() async {
    if (!_ready) return;
    if (Platform.isAndroid) {
      // Android 13+ requires an explicit grant; without it nothing ever appears.
      await _android.requestNotificationsPermission();
      _exactAllowed = await _android.canScheduleExactNotifications() ?? false;
      permissions.value = (
        notifications: await _android.areNotificationsEnabled() ?? true,
        exact: _exactAllowed,
      );
    } else if (Platform.isIOS) {
      await _ios.requestPermissions(alert: true, badge: true);
    }
  }

  /// What the OS currently permits. Read by the Routines screen, which is where the
  /// consequence of a refusal actually shows up.
  ///
  /// A notifier rather than a getter because both answers can change while the app is
  /// backgrounded — the user is sent to a system settings page to give either one — so
  /// anything displaying them has to be told, not asked once.
  static final ValueNotifier<({bool notifications, bool exact})> permissions =
      ValueNotifier((notifications: true, exact: true));

  /// Open this app's notification settings.
  ///
  /// Needed because a denied notification permission cannot be re-requested: Android
  /// returns false from the second prompt without showing anything, so the only route
  /// back is Settings. Handled by a channel in MainActivity — see the comment there.
  static Future<void> openNotificationSettings() async {
    if (!Platform.isAndroid) return;
    try {
      await const MethodChannel('trueburn/settings')
          .invokeMethod<bool>('openNotificationSettings');
    } catch (e) {
      // A settings page that will not open must not also take the app down.
      debugPrint('openNotificationSettings failed: $e');
    }
  }

  /// Send the user to the exact-alarm settings page. Returns once the page is launched,
  /// not once they have decided — [refreshExactAllowed] on resume is what notices that.
  static Future<void> openExactAlarmSettings() async {
    if (Platform.isAndroid) await _android.requestExactAlarmsPermission();
  }

  /// Re-read whether Android will allow exact alarms, reporting whether it changed.
  ///
  /// The grant is made on a *system settings page*, not in a dialog, so it happens while
  /// this app is backgrounded and nothing tells us about it. Without this the app keeps
  /// the answer it learned at startup: a user who follows the prompt, flips the toggle
  /// and comes back stays on inexact alarms until the next cold start — the grant looks
  /// like it did nothing, which is worse than never having asked. Verified on an
  /// emulator, where every alarm stayed at `window=+1h` after the toggle went on.
  static Future<bool> refreshExactAllowed() async {
    if (!_ready || !Platform.isAndroid) return false;
    final now = await _android.canScheduleExactNotifications() ?? false;
    permissions.value = (
      notifications: await _android.areNotificationsEnabled() ?? true,
      exact: now,
    );
    if (now == _exactAllowed) return false;
    _exactAllowed = now;
    return true;
  }

  /// Completions banked by the lock screen while the app was not running.
  static Future<List<({String routineId, String time})>> drainPending() async {
    final prefs = await SharedPreferences.getInstance();
    // Critical: shared_preferences caches in-memory per isolate. The queue was written
    // by the notification isolate while this one was alive, so without an explicit
    // reload the main isolate reads its own stale snapshot and silently drops every
    // completion tapped from the lock screen.
    await prefs.reload();
    final q = prefs.getStringList(_pendingKey) ?? <String>[];
    if (q.isEmpty) return const [];
    await prefs.remove(_pendingKey);
    return q
        .map((p) => p.split('|'))
        .where((parts) => parts.length == 2)
        .map((parts) => (routineId: parts[0], time: parts[1]))
        .toList();
  }

  /// Stable per (routine, weekday, time) so a reschedule replaces rather than duplicates.
  static int _id(String routineId, int dow, String time) =>
      ('$routineId|$dow|$time').hashCode & 0x7FFFFFFF;

  /// Quiet hours normally wrap midnight (22:00 → 07:00), so the inside test flips.
  /// Whether a reminder at [time] is inside quiet hours, and so will never be sent.
  ///
  /// Public because the schedule is not the only thing that needs the answer: a routine
  /// whose time falls in here is silently dropped from [syncAll], and a card that does
  /// not say so shows a reminder that will never arrive. Found the hard way — a 10:56 pm
  /// reminder scheduled nothing at all, with the card still reading "0 of 1 done today".
  static bool isQuiet(String time, String from, String to) =>
      _quiet(time, from, to);

  static bool _quiet(String time, String from, String to) {
    final t = minsOf(time);
    final f = minsOf(from);
    final q = minsOf(to);
    return f <= q ? (t >= f && t < q) : (t >= f || t < q);
  }

  /// How many reminders iOS could not be given room for. Zero on Android, and zero on
  /// iOS until someone builds a schedule denser than the OS will hold.
  static int droppedFromSchedule = 0;

  /// Next occurrence of a time, any day.
  static tz.TZDateTime _nextDaily(String time) {
    final now = tz.TZDateTime.now(tz.local);
    var d = tz.TZDateTime(
        tz.local, now.year, now.month, now.day, minsOf(time) ~/ 60, minsOf(time) % 60);
    if (!d.isAfter(now)) d = d.add(const Duration(days: 1));
    return d;
  }

  static tz.TZDateTime _nextInstance(int dow, String time) {
    final now = tz.TZDateTime.now(tz.local);
    var d = tz.TZDateTime(
        tz.local, now.year, now.month, now.day, minsOf(time) ~/ 60, minsOf(time) % 60);
    // Dart weekday is 1=Mon..7=Sun; routine days are 0=Sun.
    while (d.weekday % 7 != dow || !d.isAfter(now)) {
      d = d.add(const Duration(days: 1));
    }
    return d;
  }

  /// Rebuild the whole schedule from state.
  ///
  /// The OS schedule is a *projection* of the routines, never a thing mutated in place,
  /// so it can always be reconstructed from scratch. Cheap enough to run on any change.
  ///
  /// [weighIn] is the weigh-in reminder's plan (`domain/reminders.dart`): one-off times
  /// for the week ahead. Quiet hours do not apply to it — its time is one the user
  /// chose for exactly this, so dropping it for falling inside a window they set for
  /// something else would be a silent contradiction. Pause-all does apply.
  static Future<void> syncAll(
    List<Routine> routines, {
    required String quietFrom,
    required String quietTo,
    required bool paused,
    List<DateTime> weighIn = const [],
  }) async {
    if (!_ready) return;
    await cancelAll();
    if (paused) return;

    await _scheduleWeighIn(weighIn);

    var slots = <_Slot>[];
    for (final r in routines) {
      if (!r.active) continue;
      // An every-day routine is one daily repeat, not seven weekly ones. Identical
      // behaviour, a seventh of the pending requests — which is what keeps iOS under
      // its cap for any realistic set of routines.
      final daily = r.days.length == 7;
      for (final dow in daily ? const [0] : r.days) {
        for (final time in r.times) {
          if (_quiet(time, quietFrom, quietTo)) continue;
          slots.add(_Slot(r, dow, time, daily));
        }
      }
    }

    // The weigh-in reminders take their share of iOS's cap first: seven of them, every
    // day, matter more than the fiftieth routine slot.
    final limit = _iosPendingLimit - weighIn.length;
    if (Platform.isIOS && slots.length > limit) {
      // Soonest first, so what survives is what fires next. Truncating is not silent
      // here even though iOS would have done it silently: the count is exposed through
      // `droppedFromSchedule` for the UI to surface.
      slots.sort((a, b) => a.when.compareTo(b.when));
      droppedFromSchedule = slots.length - limit;
      slots = slots.take(limit).toList();
    } else {
      droppedFromSchedule = 0;
    }

    for (final s in slots) {
      final body = s.routine.type == RoutineType.water && s.routine.amountMl > 0
          ? '${s.routine.message} Marking done logs ${s.routine.amountMl} ml.'
          : s.routine.message;
      final payload = _payload(s.routine.id, s.time);
      final match =
          s.daily ? DateTimeComponents.time : DateTimeComponents.dayOfWeekAndTime;

      if (Platform.isAndroid) {
        await _android.zonedSchedule(
          id: s.id,
          title: s.routine.name,
          body: body,
          scheduledDate: s.when,
          notificationDetails: const AndroidNotificationDetails(
              channelId,
              'Routines',
              importance: Importance.defaultImportance,
              priority: Priority.defaultPriority,
              playSound: false,
              actions: [
                // Done first, but Skip is a full sibling — not tucked away.
                AndroidNotificationAction(actionDone, 'Done',
                    showsUserInterface: false, cancelNotification: true),
                AndroidNotificationAction(actionSnooze, 'In 30 min',
                    showsUserInterface: false, cancelNotification: true),
                AndroidNotificationAction(actionSkip, 'Skip',
                    showsUserInterface: false, cancelNotification: true),
              ]),
          payload: payload,
          // Exact when Android permits it — see `_androidMode`.
          scheduleMode: _androidMode,
          matchDateTimeComponents: match,
        );
      } else if (Platform.isIOS) {
        await _ios.zonedSchedule(
          id: s.id,
          title: s.routine.name,
          body: body,
          scheduledDate: s.when,
          // No exact-alarm question on iOS: a UNCalendarNotificationTrigger fires on
          // the minute without a permission, which is the one place iOS is simpler.
          notificationDetails: const DarwinNotificationDetails(
            categoryIdentifier: categoryId,
            presentSound: false,
            threadIdentifier: channelId,
          ),
          payload: payload,
          matchDateTimeComponents: match,
        );
      }
    }
  }

  static Future<void> _scheduleWeighIn(List<DateTime> times) async {
    for (final t in times) {
      final when = tz.TZDateTime(tz.local, t.year, t.month, t.day, t.hour, t.minute);
      final id = ('weigh|${isoOf(t)}').hashCode & 0x7FFFFFFF;
      // Plain wording, and nothing about streaks or "don't break the chain": §6 rule 4
      // forbids rewarding weigh-in frequency — for some people that pattern does harm.
      const title = 'Morning weigh-in';
      const body = 'Before breakfast is best. TrueBurn reads the trend, so one heavy '
          'morning is just one point.';
      if (Platform.isAndroid) {
        await _android.zonedSchedule(
          id: id,
          title: title,
          body: body,
          scheduledDate: when,
          notificationDetails: const AndroidNotificationDetails(
            weighChannelId,
            'Weigh-in reminder',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
            playSound: false,
          ),
          payload: weighPayload,
          scheduleMode: _androidMode,
        );
      } else if (Platform.isIOS) {
        await _ios.zonedSchedule(
          id: id,
          title: title,
          body: body,
          scheduledDate: when,
          notificationDetails: const DarwinNotificationDetails(
            presentSound: false,
            threadIdentifier: weighChannelId,
          ),
          payload: weighPayload,
        );
      }
    }
  }

  /// Fire one shortly, for checking the lock-screen actions without waiting for 9 am.
  static Future<void> fireTestIn(Duration d, Routine r, String time) async {
    if (!_ready) return;
    final at = tz.TZDateTime.now(tz.local).add(d);
    final body = '${r.message}  (test — tap Done, then reopen the app)';
    if (Platform.isAndroid) {
      await _android.zonedSchedule(
        id: 999001,
        title: r.name,
        body: body,
        scheduledDate: at,
        notificationDetails: const AndroidNotificationDetails(
          channelId,
          'Routines',
          importance: Importance.defaultImportance,
          playSound: false,
          actions: [
            AndroidNotificationAction(actionDone, 'Done',
                showsUserInterface: false, cancelNotification: true),
            AndroidNotificationAction(actionSkip, 'Skip',
                showsUserInterface: false, cancelNotification: true),
          ],
        ),
        payload: _payload(r.id, time),
        scheduleMode: _androidMode,
      );
    } else if (Platform.isIOS) {
      await _ios.zonedSchedule(
        id: 999001,
        title: r.name,
        body: body,
        scheduledDate: at,
        notificationDetails: const DarwinNotificationDetails(
          categoryIdentifier: categoryId,
          presentSound: false,
        ),
        payload: _payload(r.id, time),
      );
    }
  }

  static Future<int> scheduledCount() async => Platform.isAndroid
      ? (await _android.pendingNotificationRequests()).length
      : (await _ios.pendingNotificationRequests()).length;

  static Future<void> cancelAll() =>
      Platform.isAndroid ? _android.cancelAll() : _ios.cancelAll();
}

/// One scheduled reminder, resolved to its next fire time so the iOS cap can be applied
/// soonest-first rather than in whatever order the routines happen to be stored.
class _Slot {
  final Routine routine;
  final int dow;
  final String time;
  final bool daily;
  final tz.TZDateTime when;

  _Slot(this.routine, this.dow, this.time, this.daily)
      : when = daily ? Notifications._nextDaily(time) : Notifications._nextInstance(dow, time);

  int get id => Notifications._id(routine.id, daily ? -1 : dow, time);
}
