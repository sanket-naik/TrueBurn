/// Help answers, and the text the app hands to other apps.
///
/// Pure — no Flutter — so a test can hold the answers to the rules they describe. The
/// figures come from the engine's own constants rather than being typed again here: a
/// help page that says "12 days" after the engine moves to 14 is worse than none.
library;

import '../core/tdee.dart';

/// Where feedback goes. The studio's public address, the same one on the privacy page.
const feedbackEmail = 'funnudge.games@gmail.com';

const storeUrl = 'https://play.google.com/store/apps/details?id=com.funnudge.trueburn';

const shareText =
    'TrueBurn works out how many calories I actually burn from my weight and food log, '
    'instead of guessing from a formula. No account, no ads.\n$storeUrl';

typedef HelpTopic = ({String question, String answer});

final helpTopics = <HelpTopic>[
  (
    question: 'Why does it say Estimated?',
    answer:
        'There is not enough logged yet to measure your burn, so the number comes from '
        'a formula. The first measurement needs at least three weigh-ins, $minSpanDays '
        'days between the first and the last, and food logged on at least '
        '${(minCoverage * 100).round()}% of those days. After that it says Part measured, '
        'and with near-daily logging for about four weeks, Measured.',
  ),
  (
    question: 'My weight went up overnight. Is something wrong?',
    answer:
        'Almost certainly not. Water, salt and the food still in you move the scale by '
        'a kilo or two. TrueBurn keeps the number you enter but acts on the trend, so '
        'one heavy morning barely moves it.',
  ),
  (
    question: 'Do I have to weigh my food?',
    answer:
        'No. A rough amount you log every day is worth more than an exact one you give '
        'up on. The things most often missed are oils, drinks and small bites.',
  ),
  (
    question: 'How do I fix something I logged wrong?',
    answer:
        'Tap the entry to change how much it was, or swipe it away to remove it. Right '
        'after logging, Undo takes the last action back.',
  ),
  (
    question: 'I missed a day. Can I fill it in?',
    answer:
        'Yes. Open History, tap the day, and add its food or weight. Filled-in days '
        'count exactly like the rest.',
  ),
  (
    question: 'I eat the same things often. Is there a shortcut?',
    answer:
        'Save a whole meal with the bookmark beside its name and log it again in one '
        'tap. For something you cook, choose Add your own food and build a recipe from '
        'its ingredients.',
  ),
  (
    question: 'A reminder was late, or never came.',
    answer:
        'Check three things. Quiet hours, in Settings, hold back anything inside their '
        'window. Notifications must be allowed for TrueBurn in Android. And without '
        'exact timing allowed, Android may deliver a reminder up to an hour late.',
  ),
  (
    question: 'Where is my data?',
    answer:
        'On this phone. TrueBurn has no account and no internet permission, so it '
        'cannot send anything itself. Android may include it in your own Google backup. '
        'Delete all data, in Settings, removes it from this phone.',
  ),
];

/// The email a tester starts from. The details are in the body, in plain sight, so they
/// can be read and deleted before anything is sent — nothing is attached behind it.
({String subject, String body}) feedbackDraft({
  String version = '',
  String device = '',
  String os = '',
}) {
  final details = [
    if (version.isNotEmpty) 'TrueBurn $version',
    if (device.isNotEmpty) device,
    if (os.isNotEmpty) os,
  ].join(' · ');
  return (
    subject: version.isEmpty ? 'TrueBurn feedback' : 'TrueBurn $version feedback',
    body: 'What happened, or what would make it better?\n\n\n\n'
        '${details.isEmpty ? '' : '—\n$details\n(helps find the problem; delete it if you like)'}',
  );
}
