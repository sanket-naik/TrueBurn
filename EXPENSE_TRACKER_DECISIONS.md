# ExpenseBeacon — Build Decisions (v1)

*ExpenseBeacon — Expense Tracker & Bills.* Android, offline-first, no account.

Companion to `Offline_First_Expense_Tracker_PRD_UX_Guide.docx` (v1.0, 29 Oct 2026).
The PRD is the requirements contract. **This document is the decisions layer the PRD
deliberately left open** — §14 of it says to inspect the repository before choosing a
stack, and Appendix A lists ten choices to lock before coding. This is that inspection
and those locks, plus the places where I think the PRD is too cautious.

Where this disagrees with the PRD, this wins and the reason is stated. Everything not
mentioned here is adopted from the PRD as written.

> **This is a different product from TrueBurn.** It lives in this repo only because the
> stack decision was made by reading TrueBurn's source. The project itself is scaffolded
> at `~/Documents/ExpenseBeacon`, and this document is mirrored there as `DECISIONS.md`.
> That copy is the one that evolves; this one is the record of how the call was made.

---

## 0. What the PRD already gets right

Listed so nobody re-litigates it:

- Money as integer minor units, never floating point.
- Totals derived from source records through one calculation service — never cached
  per screen, never hand-edited.
- `transaction_date` separate from `created_at`; a timezone change never rewrites history.
- Bill *definitions* separate from bill *occurrences*; generation idempotent.
- Mark-paid refuses to create a second expense when one is already linked.
- Income does not raise the budget. Refunds reduce net spending exactly once.
- Overspend is shown, never clamped to zero.
- No data hostage-taking: records and basic export stay free forever.

---

## 1. Stack — decided

| Decision | Reason |
|---|---|
| **Flutter**, **Android only** | The hard parts of this PRD are the parts TrueBurn already solved once: lock-screen notification actions, timezone-correct scheduling, isolate-safe background handlers, runtime exact-alarm permission, a non-Material design system, CustomPainter charts, headless motion tests. The second app in a stack is a fraction of the first. See the honesty note below — Android-only makes this a closer call than it was. |
| **Drift (SQLite)** for persistence | See §2. This is the one deliberate break from TrueBurn and the most important decision in this document. |
| **`in_app_purchase`** for billing | Official plugin, covers Play Billing and StoreKit one-time non-consumables with restore. |
| **`flutter_local_notifications` + `timezone` + `flutter_timezone`** | Same three as TrueBurn, same versions, same lessons already paid for. See §5. |
| **`intl`** for all money and date formatting | Not optional — see the lakh/crore note in §4. |
| Pure `lib/core/` + `lib/domain/` with no Flutter imports | Exactly what PRD §14 asks for under "domain services", and the discipline that makes TrueBurn's engine provable without a device. |
| **Supabase** — optional layer only, never the datastore | Already running for usesignal and funnudge. Earns its place for encrypted sync, attachments and receipt validation; it does **not** replace the local database and does not appear before Phase 4. See §2.1. |

### Considered and rejected

**React Native / Expo** — the abandoned `app/` folder. Genuinely much better now: New
Architecture is default, `expo-sqlite` is solid, Reanimated is smooth, and `src/core/`
is already TypeScript. Rejected because the shipped, Play-reviewed artifact is Flutter
and every notification/exact-alarm/isolate lesson in this repo is Flutter-specific.
Switching back spends all of that to gain nothing this PRD asks for.

**Native Kotlin + Compose** — and this is now a genuinely close call, so it is written
down rather than waved through.

The original argument for Flutter leaned partly on one codebase across two platforms.
**Android-only removes half of that argument.** Room would give migrations natively, and
**Glance makes home-screen widgets a first-class Compose surface** instead of a
Kotlin/RemoteViews chore — which matters more here than usual, because §7 schedules the
widget as a retention surface rather than a nice-to-have.

Flutter still wins, on one remaining ground: everything in §5 is knowledge this studio
has already paid for *in Flutter*. The isolate-safe notification queue, the 64-request
ceiling, the exact-alarm runtime dance, the design-system approach, the headless motion
tests — all of it transfers as working code and working judgement, and none of it
transfers to Compose. Rebuilding that in a new stack costs more than Glance saves.

**The cost is real and should be stated:** the widget will be Kotlin and RemoteViews,
not Glance. If the widget turns out to be the product rather than a feature, this is the
decision to revisit first.

### The honest cost of Flutter here

Home-screen widgets are **native work on both platforms**: an Android App Widget in
Kotlin, an iOS WidgetKit extension in Swift, with `home_widget` bridging only the data.
The widget UI gets written twice. Budget for it deliberately (§7) rather than letting
it drift, because for an app whose whole premise is *capture it before I forget*, the
widget is the highest-leverage retention surface there is.

Rendering is not a concern: Impeller is default on iOS and Android API 29+, with an
OpenGL fallback below. `minSdk 24` means some old devices take the fallback path.

---

## 2. Persistence — the one change from TrueBurn

TrueBurn stores **the entire app state as one JSON blob in SharedPreferences**,
re-encoded on every mutation (`mobile/lib/store.dart:351`). For TrueBurn that is
correct: the data is bounded — weigh-ins, a day's entries, a handful of routines — and
the whole-document write is what makes its single-source-of-truth choke point honest.

**Do not carry that pattern into this app.** For a ledger it is a data-loss bug with a
performance cliff attached:

| Problem | Consequence |
|---|---|
| Every save rewrites the whole ledger | At ~5,000 transactions that is ~1MB of JSON encode plus a file write per tap. The PRD's "save in seconds" promise dies. SharedPreferences was never designed for megabyte values. |
| No atomicity across records | PRD §14 *requires* "database transactions for operations that update a bill occurrence and linked transaction together". SharedPreferences cannot provide this at any price. |
| No index, no range query, no paging | PRD §08 requires search, date-range filters and efficient rendering over large histories. It hand-waves this as "if the framework supports pagination" — it is an architecture decision, not a preference. |
| Migrations are hand-written branches | PRD §14 requires versioned migrations *with tests from the previous released schema*. |

Drift answers all four, and `drift_dev schema validate` / `make-migrations` give the
migration test harness §14 asks for. Tests run against an in-memory database, which
keeps the data layer as provable off-device as `lib/core/` already is.

Current as of writing: drift 2.35.x on Flutter 3.44. `sqlite3_flutter_libs` is no
longer needed — `drift_flutter` 0.3.x bundles SQLite through build hooks.

### What SQL buys that the PRD asks for but cannot enforce

Push the financial invariants into the storage layer, where app code cannot violate them:

```sql
-- Occurrence generation becomes idempotent by construction, not by convention.
UNIQUE (bill_definition_id, scheduled_due_date, generated_from_rule_version)

-- A refund cannot be its own parent; amounts cannot be negative or zero.
CHECK (amount_minor > 0)
CHECK (refund_parent_id IS NULL OR refund_parent_id <> id)

-- An occurrence can hold at most one linked expense.
UNIQUE (linked_transaction_id)
```

PRD §15 asks for idempotent generation and no duplicate linked expenses as *behaviour*.
These make them impossible. That is a stronger guarantee than the document requests.

**Keep from TrueBurn:** the single mutation choke point, the pure core, the
`Palette`/`AppTheme` design system with bundled Inter + RobotoMono, the CustomPainter
charts, the test discipline. Only the storage engine changes.


### 2.1 Supabase — where it fits, and where it does not

Raised because usesignal and funnudge already run on it. That is a real argument: the
ops knowledge, the auth patterns and the billing relationship are already paid for, and
reusing them beats standing up Firebase or a bespoke backend for the third time.

**It does not replace Drift.** The local SQLite database stays the source of truth and
Phase 1 ships with no network code at all. Making Supabase the datastore would break
three things the PRD treats as non-negotiable: no mandatory account (§02, §12), core
function without connectivity (§12), and no transaction amounts leaving the device
(§12, §17).

**Three places it earns its keep — all optional, none in P0:**

| Use | Shape |
|---|---|
| **Encrypted backup + multi-device sync — the Pro feature** | Account created only when the user asks for sync, never at first run. The ledger is **encrypted client-side** before upload, so Supabase stores ciphertext and "we cannot read your transactions" is a fact rather than a marketing line. Postgres + RLS + Auth is exactly this shape. |
| **Receipt / attachment storage** | If photo receipts ever ship, Supabase Storage is the natural home. Same encryption rule, same opt-in. |
| **Store receipt validation** | PRD §13 requires Pro granted "only after the platform billing result is verified", with entitlements kept apart from the ledger. One edge function validating Play and App Store receipts does that and keeps entitlement state somewhere it cannot be trivially spoofed on device. Cheap, and the infrastructure is already running. |

**The part that gets underestimated:** Supabase has no offline-first sync engine. There
is no Drift↔Postgres replication in the box. For one user syncing their own devices,
last-write-wins per record against a monotonic `updated_at` is usually enough — but you
are writing it, including the change log and every conflict case. If sync becomes a
product commitment rather than a backup, **PowerSync** does Postgres↔SQLite offline sync
and works with both Supabase and Drift. It is paid, and it is the serious option.

`supabase_flutter` is mature — the SDK is not the risk here. The schedule is. Keep it
out of Phases 1–3 entirely.

---

## 3. Product changes from the PRD

### 3.1 The Home hero is daily safe-to-spend, not remaining budget

**PRD (§06, Figure 2):** hero is "₹17,500 remaining of ₹30,000 — 41.7% used", with
"estimated available after bills" as a second card below it.

**Change:** one hero —

```
safe-to-spend/day = (budget − net spending − qualifying unpaid bills) ÷ days left in period
```

— with gross remaining demoted to the supporting line, and the separate green card
removed.

**Reason.** "₹17,500 remaining" has no sense of pace. On the 5th it is a crisis; on the
28th it is a surplus. The same figure means opposite things and the screen cannot say
which. "₹520 a day left" answers *can I buy this?* at the moment of purchase, which is
the only moment the number is consulted.

It also dissolves a problem the PRD already knows it has: §17 schedules usability
sessions where "participants explain the difference between remaining budget and
estimated available after bills". **If the research plan includes testing whether users
understand the dashboard, the dashboard has one number too many.**

All of the PRD's honesty rules survive intact — it is still not a bank balance, it
still carries the caveat line, it still refuses to compute without a defined budget,
and the over-budget state still shows the overrun rather than a floor of zero.

*Recompute at local midnight.* A per-day figure that is stale by a day is worse than
the number it replaced.

### 3.2 Expense entry is two taps

**PRD (§07, Figure 3):** Tap Add → amount → category → save, across a screen transition.

**Change, two parts:**

1. **One surface.** Numeric keypad and a horizontal row of recent-category chips coexist
   in a bottom sheet, Save on the keypad itself. No navigation, no keyboard animation,
   Home never leaves the screen.
2. **Predict the category from local history.** Rank the chips by
   `P(category | amount bucket, hour of day, weekday)` counted over past transactions.
   A ₹35 expense at 8am on a Tuesday is overwhelmingly the category it was the last
   twenty times.

**Reason.** The PRD's "select a sensible default only when safe" leaves the single
biggest speed win untaken. The prediction is counting, not machine learning — roughly
thirty lines, no network, no model, no privacy cost, and it lives in `lib/domain/` as a
pure function so it is testable like everything else.

Everything else in §07 stands: amount focused on open, optional fields never block save,
double-submit prevented, no blocking confirmation, Undo on the snackbar.

### 3.3 Bill reminders carry action buttons

**PRD (§15):** tapping a notification opens the occurrence; it never auto-marks paid.
Correct, but passive — every status change requires opening the app.

**Change:** the reminder carries **Mark paid** and **Paid + log expense** on the lock
screen. Tapping the body still opens the occurrence, and nothing ever auto-marks.

**Reason**, already written down in `mobile/lib/notifications.dart:3`:

> if marking something done requires opening the app, people stop marking it done and
> the data breaks

That is TrueBurn's §7.2 finding and it transfers to bills unchanged. A reminder you can
resolve honestly from the lock screen is one you keep. See §5 for the three constraints
this imposes.

### 3.4 Drop the free bill cap; move Pro off the daily loop

**PRD (§13):** free tier capped at five active recurring bill reminders.

**Change:** no cap on bills. Pro is **encrypted backup and multi-device sync** (§2.1)
first, then advanced reports and custom date ranges, category budgets, category
personalisation, PDF export, and the widget pack. Basic CSV export stays free.

Sync is the stronger hook. People running a local-only finance app are afraid of losing
two years of records to a lost phone, and *your data, encrypted, on every device you
own* is worth more to them than a date-range picker. It also reopens the price question
— see §8.

**Reason.** The cap throttles the exact feature that builds the habit loop, and users
hit it around month two — precisely when they are deciding whether the app is theirs.
It trains people that the app nags. The PRD's own north-star metrics (§17) are
first-value activation and logging cadence; anything gating the daily loop damages both
to buy a little early conversion.

The PRD's own principle — "Pro should charge for advanced convenience and insight, not
for core tracking" — argues for this. Bill reminders are core tracking.

*Decide the support story before launch.* "Lifetime" sets a lifetime support expectation
on a one-time ₹399 — and if sync ships, a recurring server bill behind a one-time price
is a losing trade. Settle this before the paywall is built, not after.


### 3.5 Many countries, one currency per ledger

**PRD (Appendix A):** "One currency per ledger in MVP."

**Change:** the app ships to many countries and resolves the user's currency from their
device locale at first run, correctable in the budget step and in Settings. The
single-currency-per-ledger rule is **kept**.

**Reason.** These are two different features and only one of them is cheap:

| | Cost | Status |
|---|---|---|
| Available in many countries, each user in their own currency | A lookup table and locale-aware formatting | **In.** Done in `core/currencies.dart`. |
| One user holding INR and USD transactions together | A conversion policy, historical FX rates, a rule for which rate a six-month-old report uses, and a correct answer when a rate is revised | **Out**, exactly as the PRD argues. |

So `Money` carries its currency and arithmetic across two different ones **throws**
rather than converting at an invented rate. The failure is loud instead of possible.

Three things this makes load-bearing:

- **`decimals` is not always 2.** JPY and KRW have none; the Gulf dinars have three.
  A `× 100` assumption anywhere in a money path is a visible bug on first launch in
  those countries.
- **No currency picker on first run.** The device already knows the country, and PRD §05
  wants first-run setup as close to zero as possible. Show the resolved currency where
  it is correctable, do not ask for it.
- **A bare language tag cannot answer this.** `en` is spoken in India, the US, Nigeria
  and Australia. Those fall back to USD and the user corrects it in one tap — a visible
  default beats a confident guess.

**The open edge:** a user who changes country mid-life. Changing the currency must not
convert history (PRD §15 is explicit), but then old records read in the wrong symbol.
The `currency` column is per row, so the data survives either way; the *reporting* rule
for a mixed-currency ledger is still open — see §8.

---

## 4. What the PRD does not cover

| Gap | Decision |
|---|---|
| **Automatic local backup** | PRD has manual backup only, at P0. A local-only app with manual-only backup will lose somebody's two years of data. Keep 7 rolling daily snapshots in app-private storage, free, in addition to the manual export. Lands in Phase 1 (§7), not Phase 4 — before there is data to lose. |
| **Locale-aware grouping** | PRD correctly says never hardcode ₹, but every example is ₹ and it never mentions that grouping itself varies: `en_IN` groups in lakhs (₹1,00,000, not ₹100,000), `en_US` in thousands, and much of Europe swaps the separator and the decimal mark. `intl` knows all of them; hand-rolled grouping is how an app ships looking foreign. See §3.5. |
| **Backfill / batch entry** | People log on Sunday for the week. The PRD permits changing the date but does not design the flow. TrueBurn shipped exactly this in 1.2.0 — same lesson, same shape. |
| **"You haven't logged today"** | Offline trackers die of lapsed logging. Gentle evening nudge on zero-entry days, own notification channel so it can be silenced without silencing bills, **off by default**. |
| **Duplicate detection** | Same amount + same category within two minutes is a double-tap that beat the debounce. Soft flag on the row, never a block. |
| **Payment method is decorative** | The field exists but nothing reports on it, because there is no account/balance concept — correctly scoped out. Either make it a filter dimension in reports (cheap) or cut it from P0. Do not ship a field that goes nowhere. |

---

## 5. What carries over from TrueBurn unchanged

Three constraints already paid for in this repo. They are not advice; they are facts
about the platforms, and each one failed silently before it was understood.

| Constraint | Consequence for this app |
|---|---|
| **Lock-screen handlers run in a separate isolate** with no access to app state | A "Mark paid" tap cannot mutate the ledger. It appends to a durable queue the app drains on launch and resume. Parsing and rewriting state from a background isolate races the foreground and loses writes. |
| **iOS silently caps 64 pending local notifications** per app — *not live while Android-only* | Kept because the scheduler should be written against it from the start: collapse repeating schedules and schedule soonest-first under a ceiling with headroom. Retrofitting that after a few hundred users have twenty bills each is a migration, not a patch. Android has no equivalent cap. |
| **`USE_EXACT_ALARM` is restricted to clock and calendar apps** and is rejected at review | `SCHEDULE_EXACT_ALARM` is revocable and not granted by default on Android 14+. Exactness is a runtime fact: ask every time, exact when permitted, **inexact when not, never an exception**. Already hit in commit `f2fe392`. |

Also carried: iOS needs notification action categories registered up front, or the
buttons simply do not appear — silently, with no error.

---

## 6. Data model

Adopted from PRD §14 with the storage-layer constraints from §2 above. Money is
`int amount_minor` plus an ISO currency code, in a value type with no implicit
arithmetic across currencies. One *active* currency per ledger, resolved from the device
locale (§3.5); the column is per row so a country move does not corrupt history.

```
transaction        id, type, amount_minor, currency, category_id,
                   transaction_date (local YYYY-MM-DD), created_at, updated_at,
                   note, merchant, payment_method,
                   linked_bill_occurrence_id, refund_parent_id, deleted_at
category           id, name, icon_key, color_key, is_default, is_archived,
                   sort_order, created_at, updated_at
budget             id, period_type, amount_minor, currency, period_key,
                   created_at, updated_at
category_budget    id, period_key, category_id, amount_minor, enabled
bill_definition    id, name, amount_minor (nullable = variable), currency,
                   due_rule, recurrence_rule, rule_version, reminder_settings,
                   active, start_date, end_date, created_at, updated_at
bill_occurrence    id, bill_definition_id, scheduled_due_date, amount_minor,
                   status, paid_at, linked_transaction_id,
                   generated_from_rule_version, created_at, updated_at
preferences        currency, theme, warning_thresholds, notification_prefs,
                   onboarding_flags, locale_override
entitlement        store, product_id, verified_status, reference_id,
                   purchased_at, last_verified_at
notification_queue id, kind, payload, enqueued_at        -- drained on launch/resume
```

`notification_queue` is the isolate-safety mechanism from §5 — it is the only thing a
background handler is permitted to write.

Dates are local `YYYY-MM-DD`. Period assignment uses `transaction_date`, never
`created_at`. Entitlement is stored apart from the ledger and never requires financial
data to validate.

---

## 7. Build order

PRD §19's phases are sound. Four changes:

| Phase | Change from PRD |
|---|---|
| **1. Core daily loop** | **Automatic local backup moves here**, with the database — before there is user data to lose, not at Phase 4. Idempotency and duplicate-prevention tests move here too, since they are now storage-layer constraints (§2). |
| **3. Bills & notifications** | Add the three platform constraints from §5 as explicit test cases: isolate-queue drain, the 64-notification ceiling, and exact-alarm denial falling back to inexact without throwing. |
| **5. Pro and store billing** | Free bill cap is gone (§3.4), so the "limit reached" test suite is replaced by report-gating tests. Supabase receipt validation (§2.1) lands here — it is the one piece of backend that is worth having on day one of billing. |
| **Widgets** | Not "P1 where platform supports them". Schedule the native Android and iOS widget work explicitly, after Phase 3 and before Phase 6. It is two native UIs and it is the retention surface. |
| **Sync (new phase, after 6)** | Encrypted Supabase backup and multi-device sync (§2.1) is its own release, not a phase of this one. It needs a shipped, stable local schema underneath it — syncing a schema that is still moving is how you corrupt people's ledgers. |

`T-002`'s currency-safe Amount type is the first ticket, before any screen exists.

---

## 8. Open — decide before or during Phase 1

| Question | Note |
|---|---|
| Mixed-currency ledger after a country move | A user who moves and switches currency keeps rows in the old one. Options: filter reports to the active currency, group totals by currency, or offer a one-time "restate my history" that is explicit and irreversible. Not urgent — it needs one user to hit it — but decide before Settings ships the currency switch. |
| Which markets get store listings first? | Affects nothing in the code (§3.5 handles any of them) but decides which locales get a real formatting pass and screenshots. |
| Period = calendar month, or user-chosen start day? | PRD Appendix A says calendar month for MVP and that is right. Make sure every aggregate goes through one shared period resolver so the flexible start day is a later change, not a rewrite. |
| Is basic CSV export free? | PRD leaves this open. Recommendation: yes. It is the cheapest possible proof the privacy promise is real, and the PDF/report builder is the thing worth paying for. |
| Refund as its own type, or a signed adjustment linked to a parent? | PRD prefers linked. Agreed — it is what makes "reduces net spending exactly once" checkable at the storage layer. |
| Widget scope for v1 | Amount keypad only, or keypad plus remaining figure? Keypad alone is likely enough and halves the native work. |
| Does Pro become a subscription? | Only if sync ships (§2.1). A recurring server cost behind ₹399 lifetime does not survive contact with a few thousand users. Reports-only Pro can stay lifetime. |
| Build sync, or buy PowerSync? | Hand-rolled last-write-wins is fine for a single user's own devices and is a week of work plus a long tail of conflict bugs. PowerSync is paid and solved. Decide when sync is scheduled, not before. |

---

## 9. The rule when these conflict

Carried verbatim from the PRD, because it is the right one:

> When a choice improves the feature list but makes expense entry slower, the dashboard
> harder to understand, financial calculations less transparent, or recovery less
> reliable, choose the simpler and safer experience.
