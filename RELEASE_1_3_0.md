# TrueBurn 1.3.0 (14): release text

1.3.0 (14) went live on the closed track on Nov 23, 2026. The store listing below was sent
for review on Nov 28, 2026, and the production application was submitted the same day (its
answers are at the end). Production access was granted, and 1.3.0 (14) was sent to
production on Nov 29, 2026 (full rollout, 177 countries plus rest of world) and is live on
Google Play. The bundle is `mobile/build/app/outputs/bundle/release/app-release.aab`.

## Release notes (closed testing, under 500 characters)

```
<en-US>
New in 1.3.0:
• Send feedback straight from Settings
• Answers to common questions, and the tour whenever you want it again
• Rate and Share, in Settings
• Coming back after a break: Today now asks for one weigh-in instead of showing zeros
• Fixes for large text on small phones
</en-US>
```

## Where each change came from

| Change | Source |
|---|---|
| Send feedback | Testers Community report, additional recommendations |
| Common questions | Testers Community report, additional recommendations |
| See the tour again | Report item 1. It said there is no walkthrough; there is one, shown once. It can now be replayed |
| Rate, Share | Report items 3 and 4 |
| Welcome back screen | Found while testing 1.3.0, not reported by a tester |
| Large-text fixes (tour picture, weight card, measuring card) | Found while testing 1.3.0, not reported by a tester |

Only the first four rows may be described to Google as tester feedback.

## Store listing (report item 2)

**App name** (30 of 30)

> TrueBurn: TDEE Calorie Tracker

**Short description** (75 of 80)

> Calorie counter that measures your real TDEE from your food and weight log.

**Full description:** keep the current text, with two changes.

1. Put this above the first paragraph, so the search terms come first:

> TrueBurn is a calorie counter and weight tracker that measures your TDEE (the calories
> you actually burn each day) from your own food and weight log.

2. Correct the section IT TELLS YOU WHEN IT IS GUESSING. It says there is nothing to
   measure for about three weeks. The engine starts blending after a 12-day span and is
   fully measured at about four weeks:

> For about the first two weeks there is not enough to measure, so TrueBurn uses the
> formula, and labels it "Estimated" so you know. As your weigh-ins accumulate it blends
> in the real measurement, then takes over completely at around four weeks of near-daily
> logging and switches the label to "Measured". You always know which number you are
> looking at.

Also keep "no barcode scanning": it stops people installing for a feature that is not
there.

## Before uploading

- Feedback goes to `funnudge.games@gmail.com`, the address on the privacy page. The
  closed-test track lists `1100sanket@gmail.com`. Watch both.
- The link in Share shows "not found" to anyone outside the test until production.
- On a test install, Rate opens the Play page where testers leave **private** feedback.
  Ask for it: Play's Testing feedback page is empty.
- `See the tour again` and `Common questions` need no network and no permission. 1.3.0
  adds no permission and no plugin.

## Production application, submitted Nov 28, 2026

Ease of recruiting: Very difficult. Expected first-year installs: 0 - 10K. The two "About
your app" answers were kept from the Oct 29 application.

| Question | Answer |
|---|---|
| How did you recruit testers? | First friends and family, invited by email. As that group could not hold 12 active testers, I then paid a testing provider (Testers Community), whose testers joined through a Google Group and tested from Nov 4 to Nov 20, 2026. |
| Engagement | Testers covered setup, food, weight and water logging, reminders and Settings. Use was lighter than a real user's: TrueBurn needs near-daily logging for weeks before it measures TDEE, while most testers used it in short sessions, so Play shows few daily active users. |
| Feedback summary | Collected through the provider's written report and, from friends, over WhatsApp. Main points: make the tour easy to find again, add in-app feedback, help, rate and share, and improve the store listing. Earlier rounds asked to edit logged food and fill in missed days. |
| Changes made | 1.3.0 (Nov 23) adds Send feedback, common questions and a replayable tour, Rate and Share in Settings, a welcome-back screen and large-text fixes. The store listing was rewritten to explain the app clearly. Earlier: edit or undo any log, fill missed days, saved meals. |
| Why it is ready | The engine is checked by a deterministic simulation (6 logger types, 120 days, 24 seeds), with the Dart port matching the TypeScript reference exactly, plus 115 automated tests. Play shows no crashes or ANRs. 1.3.0 was tested on an emulator, earlier builds on real phones. |
| What was different this time | Added a paid testing provider so at least 12 testers stayed opted in for the full 14 days, released 1.3.0 from their report, rewrote the store listing, and added in-app Send feedback so testers can reach me directly instead of only over WhatsApp. |

The Testers Community pre-filled answers were not used where untrue (testers "engaged
actively", surveys and usability sessions, outreach to fitness enthusiasts, a newly built
walkthrough).

If Google refuses: forward the refusal email and payment proof to
support@testerscommunity.com within 14 days, for a full refund or 14 more days of testing.
