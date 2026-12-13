# Beer Debt

## Product Summary

Beer Debt is a deliberately simple iPhone app that creates an accountability economy between drinking beer and running.

The core rule:

**Drink beer → owe miles.  
Run miles → pay for beer.  
Ignore debt → it grows.  
Bank too much credit → it fades.**

The app is meant to be funny, lightweight, and slightly punitive. It is not a general fitness tracker, calorie tracker, sobriety app, or health dashboard.

The MVP should focus exclusively on:

**Beer ↔ running miles**

The underlying model may eventually support arbitrary vices/rewards, but do not generalize the UI or architecture unnecessarily for MVP.

---

# 1. Core Experience

The app has a balance.

The balance can exist in one of three states:

### Credit

The user has run more miles than required and has prepaid for future beers.

Example:

**🍺 2.4 BEERS BANKED**

Credit is capped and decays over time so users cannot accumulate an effectively permanent beer allowance.

### Even

The user owes nothing and has no meaningful credit.

Example:

**BOOKS ARE CLEAN**

### Debt

The user has consumed more beer than their available credit covers.

Example:

**7.3 MI OWED**

Debt accrues interest after a configurable grace period.

Running automatically pays down debt.

---

# 2. Default Rules

Start with these defaults but make them configurable in Settings.

| Setting | Default |
|---|---:|
| Miles per beer | 1.0 mi |
| Maximum beer credit | 3 beers |
| Credit decay | 10% / week |
| Debt grace period | 24 hours |
| Debt interest | 10% / week |
| Running source | Apple Health |
| Debt repayment | Oldest debt first |

Exact interest/decay implementation should be deterministic and calculated from stored events rather than requiring background timers.

---

# 3. Adding a Beer

The primary user action is a large:

**🍺 + BEER**

button.

Tapping it immediately records one beer.

Do not require additional confirmation for the normal case.

If the user has credit, consume credit first.

Example:

Current credit:

**2.0 beers**

Tap + Beer:

**1.0 beer banked**

If the user has no credit:

Current balance:

**0**

Tap + Beer:

**1.0 mi owed**

If partially covered:

Current credit:

**0.4 beers**

Tap + Beer:

0.4 beer is covered by credit and the remaining 0.6 creates debt equivalent to:

**0.6 mi owed**

The transaction should be recorded with a timestamp.

---

# 4. Running

Running is imported from Apple Health / HealthKit.

The user cannot manually enter repayment miles.

This is intentional: the app should keep the user honest.

Only actual running workouts should count. Do not use general walking/running distance because normal daily walking should not accidentally repay beer debt.

(Calorie mode, §28, lets every workout pay by calories burned. Runs remain the default. Passive activity, like step counts and all-day energy, never pays in either mode.)

For each imported workout store enough information to prevent the same HealthKit workout from being applied twice.

Example:

**🏃 3.2 mi**
Sep 12 · 7:31 AM  
Applied to Beer Debt

Running should be applied in this order:

1. Pay outstanding debt.
2. If debt reaches zero, convert remaining running distance into beer credit.
3. Stop earning credit once the configured credit cap is reached.
4. Excess running beyond the cap disappears; do not maintain hidden/unlimited credit.

Example:

Debt = 1.0 mi

User runs = 3.0 mi

Miles per beer = 1.0

Result:

- 1.0 mi pays debt
- remaining 2.0 mi becomes 2 beers of credit

---

# 5. Debt Model

Beer debt should retain enough information to know when the debt originated.

Conceptually:

```text
BeerDebt
- id
- createdAt
- originalMiles
- remainingPrincipal
```

Interest begins after the configured grace period.

Example:

Beer added Monday at 8 PM.

Grace period = 24 hours.

No interest until Tuesday at 8 PM.

After that, outstanding debt accrues according to the configured interest rules.

Interest should only apply to unpaid debt.

Do not mutate balances every hour/day with background jobs.

Instead, calculate the effective current debt from:

- creation timestamp
- repayment events
- configured interest rules
- current time

Persist transactions/events rather than repeatedly updating a derived balance.

The implementation should remain deterministic so rebuilding the ledger produces the same balance.

---

# 6. Debt Repayment

Runs pay the oldest outstanding beer debt first: FIFO.

Example:

```text
Beer #39    1.00 mi
Beer #40    1.10 mi
Beer #41    1.21 mi
```

A 2.5-mile run should completely pay Beer #39, completely or partially pay Beer #40 depending on calculated interest, and then continue to Beer #41 if mileage remains.

The exact accounting implementation can differ if a simpler event-ledger approach produces equivalent behavior.

The important user-visible behavior is:

**oldest beer debt disappears first.**

---

# 7. Beer Credit

When the user runs without debt, miles become beer credit.

Credit should be represented to the user primarily in beers rather than miles.

Example:

**🍺 2.5 BEERS BANKED**

Internally it may be easier to keep everything in miles.

Given:

```text
milesPerBeer = 1
creditMiles = 2.5
```

display:

```text
2.5 beers
```

If:

```text
milesPerBeer = 0.5
creditMiles = 1.0
```

display:

```text
2 beers
```

---

# 8. Credit Cap

Users cannot bank unlimited running.

Default:

**Maximum credit = 3 beers**

If the user already has 3 beers banked and runs another 5 miles, the additional mileage does not create additional credit.

This is intentional.

The app is aimed at someone who drinks somewhat regularly and wants a fun accountability mechanism.

It is not designed to reward a high-mileage runner with months of prepaid beer.

---

# 9. Credit Decay

Unused beer credit should gradually lose value.

Default:

**10% per week**

This prevents someone from accumulating credit and sitting on it indefinitely.

The calculation should be timestamp-based and deterministic, just like debt interest.

Do not require scheduled background execution for correctness.

The UI can communicate this as:

**2.4 beers banked**

*Credit slowly expires.*

Potential future UI:

**Run or drink soon — 0.2 beer credit expires this week.**

Do not build elaborate notifications for MVP unless trivial.

---

# 10. Home Screen

This is the primary product.

Keep it extremely simple.

### Debt state

```text
BEER DEBT

7.3 MI
OWED

6.5 principal
0.73 a day

[ 🍺 + BEER ]

🏃 3.2 mi paid this week

Your tab is getting expensive.
```

The second figure is the **rate**, not the running total: what one compounding
period adds to the open tab at the rate in force, which is the outstanding
amount times the interest rate. It carries the period's own words, so a weekly
setting reads "a week". Interest-to-date is a number that barely moves once it
is there; what standing still costs is the thing the product is about, and it
is what a run prevents.

While today is interest-protected by a running streak (§25) the figure is
struck through and lit with the flame, so it reads as what the streak just
saved. The condition is *today* being protected, not merely having a streak
alive: a streak carried from yesterday pauses nothing until today has its
mile, and showing the charge live is exactly the nudge the streak card
underneath then spells out.

The standing totals (principal, interest to date) move to **Your Debt**, in a
panel above the list, next to the beers they came from.

On **Your Debt**'s paid tab, each beer shows the **miles actually run to clear
it**, not what it cost at the bar. A beer's price never changes, so the old
figure read 1.00 for every row however long the beer had sat; the number worth
seeing is what the run had to be once interest had its turn. A beer settled out
of banked credit therefore reads 0.00, with "from credit" beside it, because no
running went into it.

The figure is coloured by how dear it turned out: under two miles is quiet,
**two or more** takes a caution amber, **three or more** takes the debt red,
and both of those carry a little extra weight. The bands are absolute miles
rather than a multiple of the price, because what the reader is judging is the
run they had to go on. Amber deliberately is not the brand gold, which in this
app means earned.

### Credit state

```text
BEER DEBT

🍺 2.4
BEERS BANKED

[ 🍺 + BEER ]

🏃 5.7 mi run this week

You've earned a couple.
```

### Even state

```text
BEER DEBT

0

BOOKS ARE CLEAN

[ 🍺 + BEER ]

Drink now. Run later.
```

The balance should visually dominate the screen.

Do not clutter the home screen with charts, calories, streaks, health metrics, etc.

---

# 11. Add Beer Feedback

After adding a beer, show brief feedback.

Example:

```text
🍺

Beer added!

That's +1.0 mi
(for now...)

If you don't run it off,
interest starts tomorrow.
```

This could be a sheet, animation, toast, or transient overlay.

Do not make the user dismiss multiple screens every time they drink.

Adding a beer should remain fast enough to do from a bar.

---

# 12. The Ledger

Secondary screen:

**The Ledger**

Show chronological beer and running transactions.

Examples:

```text
TODAY

🍺 Beer
+1.0 mi debt
8:13 PM

🏃 Run
-3.2 mi debt
7:21 AM
Apple Health


YESTERDAY

🍺 Beer
PAID
9:42 PM
```

A totals panel sits above the list: total owed, then principal, interest to
date, and the per-period rate. In credit it reads banked beers, the miles
behind them, and what expires this week; on clean books, just that.

Individual beer debts can optionally expose:

- original principal
- accrued interest
- current amount
- age
- paid / unpaid status

Keep this secondary to the main balance.

---

# 13. Settings

MVP settings:

### Pay With

Runs (default) or Calories. See §28.

### Miles per Beer

Default:

**1 beer = 1.0 mile**

Allow reasonable presets and/or custom entry.

Examples:

- 0.5 mi
- 1.0 mi
- 2.0 mi
- Custom

### Debt Interest

Default:

**10% weekly**

Allow disabling interest.

### Grace Period

Default:

**24 hours**

Possible options:

- None
- 24 hours
- 48 hours
- 7 days

### Maximum Credit

Default:

**3 beers**

### Credit Decay

Default:

**10% weekly**

Allow disabling decay if desired.

### Apple Health

Display connection/authorization state.

Explain:

**Only running workouts count toward your balance.** (In calorie mode:
**Every workout counts, by calories burned.**, §28.)

---

# 14. HealthKit Requirements

Use HealthKit to retrieve running workouts and associated distance.

The app needs permission to read the minimum required HealthKit data.

Do not request unnecessary health permissions.

Important requirements:

- Count running workouts only (in runs mode; calorie mode, §28, reads every
  workout type plus active energy, and asks for it only when chosen).
- Capture HealthKit workout identifiers to prevent duplicate processing.
- Handle HealthKit authorization denial gracefully.
- Sync newly available workouts when the app becomes active.
- Reconciliation should be idempotent.
- Distances should be normalized internally to a consistent unit.
- Display miles for MVP.

The balance should never accidentally change because the same workout was imported twice.

---

# 15. Local-First Architecture

MVP should be local-first.

Do not add:

- authentication
- Firebase
- backend APIs
- accounts
- cloud databases
- subscriptions

unless a technical requirement emerges that makes one necessary.

The app should work entirely on the user's iPhone.

Use local persistence appropriate to the selected iOS architecture.

HealthKit is the external source of truth for running workouts.

---

# 16. Ledger / Event Model

Prefer an event-driven model rather than storing only the current balance.

Potential events:

```text
BeerAdded
RunImported
SettingsChanged
```

Possible persisted models:

```text
BeerEntry
- id
- createdAt
- milesPerBeerAtCreation

RunEntry
- id
- healthKitWorkoutId
- startedAt
- distanceMiles
- importedAt

Settings
- milesPerBeer
- debtInterestRate
- debtGracePeriod
- maximumBeerCredit
- creditDecayRate
```

Important: consider whether settings changes should affect historical transactions.

Recommended behavior:

**Snapshot relevant rules at transaction creation when changing them retroactively would produce surprising results.**

For example, changing miles per beer from 1.0 to 2.0 should not suddenly double the debt from beers consumed last week.

The same principle should be considered for interest and decay rules.

Choose a deterministic implementation and document the behavior.

---

# 17. Balance Engine

Keep financial/accounting calculations isolated from UI code.

Something conceptually like:

```text
BalanceEngine
    calculateBalance(
        beers,
        runs,
        settings,
        at: Date
    ) -> Balance
```

Possible output:

```text
Balance
- state: credit | even | debt
- debtMiles
- principalMiles
- interestMiles
- creditMiles
- creditBeers
```

The balance engine should be pure enough to unit test extensively.

Tests are especially important for:

- partial debt repayment
- multiple beers
- FIFO repayment
- interest
- grace periods
- credit generation
- credit cap
- credit decay
- partial credit consumption
- crossing from credit → debt
- crossing from debt → credit
- settings changes
- duplicate HealthKit workouts
- time-zone/date edge cases

---

# 18. Design Direction

The app should feel like a ridiculously serious financial app for an unserious liability.

Think:

**personal finance app × running app × neighborhood bar**

Visual language can use:

- beer gold
- dark green
- cream
- bold typography
- subtle outdoors/running imagery
- financial terminology

Avoid making it look like a frat-house drinking app.

The humor should come primarily from treating beer mileage like legitimate financial debt.

Useful language:

**Beer Debt**

**The Ledger**

**Principal**

**Interest**

**Credit**

**Your tab**

**Books are clean**

**Debt free**

**You've earned one.**

**Your drinking is currently outpacing your running.**

**This beer is getting expensive.**

---

# 19. Working Product Copy

Tagline:

**Drink now. Run later.**

Alternate:

**Every beer has a price. Yours is measured in miles.**

Debt:

**7.3 MI OWED**

Credit:

**2.4 BEERS BANKED**

Zero:

**BOOKS ARE CLEAN**

Debt-free celebration:

**DEBT FREE**

**Nice work. Your tab is paid.**

---

# 20. MVP Screens

Build only:

1. **Home**
2. **The Ledger**
3. **Settings**
4. Minimal HealthKit onboarding/permission flow

Sheets/modals can handle adding beer feedback and transaction details.

Do not create a large tab-bar architecture unless it improves the implementation.

---

# 21. Explicitly Out of Scope

Do NOT build these during the initial weekend MVP:

- Multiple vice types
- Food tracking
- Alcohol unit calculations
- Calorie calculations
- BAC estimation
- Social feed
- Friends
- Challenges
- Leaderboards
- Accounts
- Cloud sync
- Android
- Apple Watch app
- Strava
- Achievements
- Complex notifications
- AI
- Monetization
- Subscription infrastructure

These are future possibilities, not MVP requirements.

---

# 22. Future Possibilities

Do not implement yet, but avoid making them unnecessarily impossible:

### Other vice contracts

Examples:

```text
🍕 Pizza → running
🍩 Donut → running
🍺 Beer → cycling
```

The eventual abstraction could be:

**Vice → consequence**

But Beer Debt should remain opinionated for launch.

### Widgets

Home Screen / Lock Screen:

```text
🍺 BEER DEBT

7.3 mi owed

+0.6 mi interest
```

### Notifications

Examples:

**Your beer debt just grew. You're now at 7.8 mi.**

**Run 2.1 mi today before interest hits.**

### Apple Watch

Potential quick Beer button and balance complication.

Do not build for MVP. Built after it: see §30.

---

# 23. MVP Acceptance Criteria

The MVP is successful when the following flow works reliably:

1. Fresh install.
2. User configures or accepts default rules.
3. User grants HealthKit access.
4. User taps **+ Beer**.
5. Balance becomes 1 mile of debt.
6. User adds more beers and debt increases correctly.
7. Time passes and interest is reflected correctly.
8. User records a legitimate running workout.
9. App imports that workout from HealthKit.
10. Running automatically pays debt.
11. Extra running becomes beer credit.
12. Credit cannot exceed its configured cap.
13. Credit diminishes correctly over time.
14. Drinking consumes existing credit before creating debt.
15. The same HealthKit workout can never be counted twice.
16. Killing/reopening the app produces exactly the same calculated balance.

If those sixteen things work and the UI feels fun, **ship the TestFlight build.**

---

# 24. Implementation Principle

When choosing between:

**more features**

and

**making + Beer → debt → interest → run → repayment feel delightful**

choose the second one.

This app succeeds or fails on that loop.

The weekend version should be small enough that the developer actually uses it at a bar Saturday night and sees their run automatically pay the tab Sunday morning.

# 25. Running Streaks

Added 2026-09-12 from the "Running Streaks" handoff. Rewards consistency
without touching what is owed.

- A **streak day** is a local calendar day with at least 1.0 mile of verified
  running (HealthKit / Health Connect; runs on the same day add up; a metre of
  GPS slack is allowed, so a watch that says 1.00 mi counts).
- Day one starts the streak. From day two on, each qualifying day is
  **interest-protected**: interest postings that fall on that day are
  skipped. Nothing already accrued is refunded, principal is untouched, credit
  decay continues, and runs still repay debt as before.
- A day under a mile ends the streak; the next qualifying day is day one
  again, unless a **streak freeze** covers it (§25.1). No other rest days or
  manual fixes.
- Days follow the user's calendar, not 24-hour windows. The streak is
  derived from the runs on the books every time the ledger is replayed, so a
  late import or a deleted run simply changes the answer, including for
  earlier today (a run this evening removes the posting that landed this
  morning).
- Protection is a rule (`streakProtection`) so it switches on forward-only:
  ledgers from before the feature keep their history and turn it on at
  upgrade. Not user-tunable.
- Streaks live alongside debt and credit: they survive a zero balance, a
  credit balance, and a new beer.

**Copy.** The bank's voice, not a fitness app's: "5 day streak", "0% APR —
earned", "Interest paused", "Run 1+ mile tomorrow to unlock 0% APR", "Start a
streak". Never "You're crushing it".

**Screens.** A streak card on Home under the balance (no streak: quiet and
dashed; day one: lit, nothing earned yet; two or more: earned). Tapping it
opens **Your Streak**: the count, what it has earned, this calendar week as
seven circles, longest streak, total streak days, and the rule in four
lines. Beer Added mentions an earned streak. Run rows in Runs get a "Day N" tag once their streak
reached two days (a lone mile is tagged nothing). The run notification adds a streak line, and the moment day two
activates protection gets its own sheet (the running-shoe art), paired with
Debt Free.

**Out of scope for now:** streak on the widget and in the weekly summary,
reminders when a streak is at risk, any reward beyond the paused interest.

## 25.1 Streak Freezes

Added 2026-09-17 from APPS-6. An earned rest day: **five qualifying running
days earn one freeze, which the user may spend on a single missed day.** The
principle is that the user earns permission to rest, not credit for running
they did not do.

- **Earning.** One freeze per five qualifying running days. Inventory is
  capped at **one** — while a freeze is held, further qualifying days bank
  nothing toward the next, and after one is spent it takes five *new*
  qualifying days to earn another. A frozen day is not a running day, so it
  never counts toward the five.
  - The five need not be consecutive. Earning tracks running done, not streak
    continuity, so a broken streak costs the streak and not the progress.
- **Spending.** Never automatic. Two days can be chosen, and no others:
  **today**, while a streak is alive and today's mile is not yet run; or the
  **single missed day that broke the streak**. Arbitrary history editing is
  out for MVP. A freeze cannot be spent on a day before it was earned.
- **One day each.** One freeze covers one calendar day. If two days were
  missed, repairing the first buys nothing — the streak breaks at the second
  — so the offer is withheld.
- **Effect.** A frozen day preserves streak continuity and keeps interest
  paused for that day. It does **not** increment streak length, add mileage,
  repay debt, earn credit, pause credit decay, or count toward the next
  freeze.
- **Derived, like the streak itself.** The only thing stored is the user's
  decision: which days they chose to freeze. How many are earned, which
  applications were honoured, and which were refunded are all recomputed from
  the runs at every replay.
  - **Late Health data refunds automatically.** If an import brings a frozen
    day to a mile, the day qualifies on its own, its application stops being
    honoured, and the freeze is back in hand. No refund event and no
    reconciliation pass, so stored state cannot disagree with the runs.
  - An application the engine cannot honour — no freeze was in hand on that
    day — is ignored rather than trusted.
  - Applications are keyed to **midday** of the chosen local day, not
    midnight, so a user who crosses a time zone between the tap and the replay
    does not see the freeze slide onto the day before.

**Copy.** Cool where the streak is warm: "Rest day", "12 day streak
protected", "Streak freeze earned", "Taking today off?", "Use Freeze Today".
Never "streak saver" or anything that sounds bought.

**Screens.** A "🧊 1 Freeze" badge on the Home streak card and on Your
Streak. A freeze section on Your Streak carrying whichever applies: the offer
to spend it on today, the offer to repair the day that broke the streak,
progress toward the next one, or the rest-day state. This week's seven
circles show a frozen day in frost with an ice cube, never a tick. A sheet
when the fifth running day earns one, quietest of the three celebrations.

**Out of scope:** more than one freeze, purchased freezes, automatic
consumption, configurable requirements, gifting, tiers, multi-day
resurrection.

---

# 26. Bankruptcy

Added 2026-10-03. A way out for a tab that got away from the user, in
Settings › Fresh Start, and offered on Home once the tab passes 100 miles
(§29). The only destructive act in the app.

- **What it does.** Writes off everything on the books and reopens them at
  that instant: beers, runs, and freeze applications all go, and the streak
  goes with the runs, since it is derived from them. No undo.
- **The rules survive.** A tuned economy is not a liability. Rules history
  collapses to a single opening entry carrying the rules in force, so replay
  never reaches back past the wipe.
- **Health is untouched.** Nothing is written to or deleted from Apple
  Health; the runs simply stop counting here. Their workout IDs join
  `Ledger.excludedWorkoutIDs`, as a run taken off the books by hand does, so
  opening the books earlier afterwards (§13, Settings › About) cannot
  re-import them as pure credit with the beers that paid for them gone.
- **Two phases, one sheet.** The *filing* states the tab in line items —
  beers, outstanding, banked credit, runs, streak — and names what goes and
  what stays. Seeing the number is most of the warning. Confirming stamps the
  books **WRITTEN OFF** and offers "Start fresh", so the reset gets a moment
  of its own instead of dropping the user back into Settings with a changed
  number.
- **A failed write says so.** If the fresh books don't reach disk the sheet
  stays on the filing with "Try again" rather than claiming a clean start
  (§15, and the `isPersisted` contract in decisions §D).

**Copy.** Deadpan paperwork, never a scolding; the warning lives in the line
items, not in the tone. "Chapter 7 · Section Beer", "Declare Bankruptcy",
"Wipe the tab and open fresh books. No judgment here — some tabs are better
closed than run off.", "Gone for good", "Untouched", "Write it all off",
"Never mind", "Written off", "Books are clean." Nothing that says the user
should have run more.

---

# 27. Mile Markers

Added 2026-10-03. One screen for the whole history, reached from Home. Read
only: it changes nothing and stores nothing.

- **Range picker** — 1M / 3M / 1Y / All, pinned above the list so it never
  scrolls away. "All" opens at the first thing on the books, which may predate
  `booksOpenedAt` because a beer can be backdated behind it.
- **The Tab** — the balance over time: total owed as a filled line with
  principal dashed underneath, so the space between the two *is* the interest.
  Stretches where the streak was pausing interest are washed in faint gold
  behind the curve, and a day bought with a freeze gets a frost band, so the
  places the curve flattens carry their own explanation. Both are named in the
  key only when there are any. A marker lane along the top of the plot carries
  a flame for every streak of three days or more and a snowflake for every
  freeze, each centred on its own span: the wash says how long, the lane says
  when. Freezes sit on the row below, because a frozen day is inside the
  stretch it protects and would otherwise land on that streak's own flame. Under it, two flow strips sharing the x-axis:
  miles run, and beers. Then a few dated lines for the days that explain the
  shape — the big night, the streak that started, the rest day, the low point.
- **Over the range** — miles run, beers added, and interest charged, plus the
  line only this app can write: **what the streak waived**, from replaying the
  same ledger with `streakProtection` off and taking the difference.
- **Keeping Up?** — cumulative beer miles against cumulative miles run. The
  crossover is the story. It compares *principal*, so when interest is running
  the section says so in its own line; without that it contradicts the tab
  above, since you can out-run every beer you ever drank and still be buried.
- **Running Days** — a contribution grid, a column per week: warm where you
  ran, frost where a freeze covered the day, dark where nothing happened.
  Current / longest / total streak days and freezes held and spent. Records
  are all-time, not range-scoped.
- **Notable** — priciest beer (the one that accrued the most interest),
  longest run, biggest day, longest dry spell.

**Scale.** The default rules compound at 10% a day (decisions §A.1), so a tab
left alone reaches five and six figures within months. Numbers are formatted
compactly (`Format.compact`: "4.8k mi") and the balance axis switches to a log
scale, saying so, once the readings span more than two orders of magnitude. A
linear axis on an exponential tab is a flat line followed by a wall.

**Copy.** "The Tab", "on the tab", "books are clean", "Keeping Up?", "Run 4.2
mi more than you drank", "Interest put 1.2k mi on top of that", "Your streak
waived 340 mi of interest", "Priciest beer", "Longest dry spell".

---

# 28. Calorie Mode

Added 2026-10-04. Runs stay the default. A user who also rides, swims or lifts
can switch the books to **calories**, in Settings or during onboarding, and
any workout in Apple Health then pays down the tab from then on. Switching
back is always possible, and what was already paid stays paid.

### The two modes

- **Runs** (default). Exactly today's behaviour: only running workouts pay,
  by distance.
- **Calories.** Every workout type pays. A **run** still pays by distance,
  converted at the calorie rate, so a mile is worth the same in either mode.
  Any **other workout** pays its **active** energy (`activeEnergyBurned`),
  converted back at the same rate. Total energy is never used, because it
  includes resting burn and would pay the user for being alive. A non-run
  workout with no energy recorded pays nothing, and its card says so.

### One unit underneath

The engine keeps working in miles. Calorie mode is a conversion at the edges:

- **Calories per mile** — the rate. Default **100 kcal**, about what a mile of
  running burns, so a 1-mile run pays one beer in either mode and switching
  modes is not a hidden change of price. User-adjustable.
- A non-run workout pays `activeKcal ÷ caloriesPerMile` miles.
- Every amount is displayed as `miles × caloriesPerMile` kcal: the balance,
  interest, credit, beer prices, run payments, streak thresholds.

### Switching applies from now on

Changed 2026-11-27 (decisions §B.10). The mode and the rate are forward-only,
like the rules (§13): a workout pays under the mode and rate in force when it
ended, and what it paid never changes afterwards.

- A walk that paid the tab in calorie mode stays paid after a switch back to
  runs. Walks that end after the switch pay nothing.
- Switching to calories does not reach back: a ride that ended while runs
  were in force never pays. (1.2 re-read the whole history on a switch; that
  backfill is gone.)
- A day a ride carried in calorie mode stays a streak day after a switch to
  runs, so a freeze spent on it is still refunded (§25.1).
- Changing calories per mile prices workouts that end afterwards. What
  earlier workouts paid is unchanged. Runs are unaffected either way.
- Switching moves nothing already on the books, so the balance doesn't jump
  and there is nothing to celebrate or notify.
- Amounts always display in the mode in force now, at the current rate.
- The mode chosen during onboarding, before anything is paid, applies from
  the day the books open.
- Ledgers from 1.2 read as having had their current mode and rate since the
  books opened, which is how 1.2 replayed them, so nobody's numbers move on
  upgrade.

### Health

- Calorie mode needs permission to read all workout types and active energy.
  It is asked for when the user picks calories, not before, so a runs-only
  user never sees the wider request.
- Once calories have been picked, the app reads every workout type from
  Health, even after a switch back to runs. That way a ride that ended in
  calorie mode but syncs late still pays, and deleting it in Health is still
  seen. A workout that the mode in force when it ended doesn't count is
  dropped at import and never reaches the books.
- If the user declines the energy permission, the switch still happens but
  only runs pay, and the Apple Health row says why.
- A runs-only user (calories never picked) is never read beyond their runs.
  Non-running workouts that ended in runs mode are never imported.
- Deleting a workout, in Health or in the app, and declaring bankruptcy (§26)
  apply to every workout type, not just runs.
- A workout recorded by two sources (Watch + a third-party app) is counted
  twice, as runs already are (decisions §C). More likely now; still out of
  scope.

### Display

- Calories are whole numbers ("345 kcal"), never decimals. Interest on a
  1-beer debt reads "+10 kcal a day".
- Calorie balances are about 100× the mile figure, so compact formatting
  ("12.4k kcal") kicks in much sooner. Home's hero number, stat tiles and
  every widget face must fit a four-figure calorie number at full size.
- Wherever copy says "run", calorie mode says "work out" or "burn": "Burn it
  off", "Workouts" for the Runs screen, "Your ride paid 120 kcal" in
  notifications, "Burn 100 kcal today" on the streak card. The finance tone
  stays.
- Mile Markers reads in calories: "Calories burned" for miles run, "Biggest
  burn" for longest run. Pace is hidden. The screen keeps its name.
- Workout cards show the activity's own SF Symbol and name.

### Settings

- **Pay with** — Runs / Calories, a segmented control at the top of the rules.
- **Calories per Mile** — shown only in calorie mode. Presets 80 / 100 / 120 /
  150 plus custom.
- **Miles per Beer** reads as **Calories per Beer** in calorie mode
  ("1 beer = 100 kcal"). It still edits `milesPerBeer` (forward-only, as
  today); the presets are the mile presets times the rate.
- **Apple Health** explains whichever mode is in force: "Only running
  workouts count" or "Every workout counts, by calories burned".

### Onboarding

The same Runs / Calories choice appears before the Health permission step, so
the user is asked for the right permissions the first time. Runs is
preselected.

**Copy.** "Pay with", "Runs", "Calories", "Every workout counts, by calories
burned.", "A mile of running is worth 100 kcal.", "Burn it off", "kcal owed",
"Books are clean."

---

# 29. Bankruptcy Offer

Added 2026-11-15. Fresh Start (§26) exists for a tab that got away, but it
sits in Settings, and the user who most needs it is the one who stopped
opening Settings months ago. Once a tab is past running off, Home offers it.

### When

- **Debt ≥ 100 miles**, measured on `Balance.debtMiles` (principal plus
  interest), in engine miles. Calorie mode changes how the number is shown,
  not when the offer appears: 100 mi is 10,000 kcal at the default rate.
  Miles per Beer does not move it either; the question is whether the tab can
  be run off, and that is measured in miles.
- Only in debt. Credit and clean books never show it.
- The streak does not suppress it. A user running every day can still owe
  more than they will ever run.

### Where

- **A card on Home**, under the balance and above the streak card. Never on
  the widget, never as a notification, never in the weekly summary. It is
  something the user finds when they look at the tab, not something sent to
  find them.
- **"Fresh Start"** opens the existing bankruptcy sheet (§26) from Home.
  Filing, confirmation and the WRITTEN OFF stamp are unchanged; the offer
  only shortens the path to it.
- **"Not now"** dismisses it.
- While the card shows, it takes the place of Home's one line of copy (§10):
  past 100 mi the quip says the same thing, and Home has no room for both on
  a smaller phone.

### Not nagging

- The offer appears once per **tier**: 100 mi, 1,000 mi, 10,000 mi, and so
  on, each ten times the last. Dismissing it hides it until the debt reaches
  the next tier. At the default 10% a day an ignored tab grows tenfold in
  about 24 days, so a dismissed offer returns roughly once a month, and never
  sooner.
- Falling back under 100 mi forgets the dismissal, so a tab that recovers and
  then gets away again is offered afresh from the first tier.
- The dismissal is a per-device preference (UserDefaults), not part of the
  books. Declaring bankruptcy clears it along with everything else.

### Display past the offer

A user who says "Not now" keeps watching the number, so Home's hero must
show any size of tab in full width: it scales to fit on one line on both
platforms and is never clipped. From six displayed figures (≥ 100,000, so
1,000 mi in calorie mode at the default rate) the hero uses the compact form
(`174k`, `17M`). Smaller tabs keep their full number. The daily charge
beside it ("a day", §10) sits in a narrower tile and goes compact from four
displayed figures: `18k`, not `17,699.00`. Below that it keeps its decimals
(`0.10`).

**Copy.** Deadpan paperwork, as §26. Never says the user should have run
more. "This tab got away.", "You owe {amount}. Some tabs are better closed
than run off.", "Fresh Start", "Not now".

---

# 30. Apple Watch

Added 2026-12-12. The quick Beer button and balance complication from §22.
The bar is where beers happen and the wrist is closer than the phone.

### What it does

- **The tab, at a glance.** The hero number and its state (`mi owed`,
  `beers banked`, `BOOKS ARE CLEAN`), what leaving it costs (`+0.73 a day`,
  or `Interest paused` when today is protected, §25), and the streak.
  Interest posts on the wrist on schedule, even with the phone out of reach.
- **+ Beer.** One button, logs a beer at that moment, no confirmation
  (§3). Double tap works as the button. Brief feedback in §11's words
  ("Beer added!", "That's +1.0 mi (for now...)", or "Covered by your
  credit."), a **Remove it** button for an accidental tap, and it closes
  itself after a few seconds.
- **Complications** for every watch face slot (circular, corner,
  rectangular, inline), and the Smart Stack. Same words as the watch app.
- **"Log a Beer"** as an App Shortcut: Siri ("Log a beer in Beer Debt"),
  the Action button on Ultra, Shortcuts.

Not on the watch: settings, rules, the debt and run lists, streak freezes,
mile markers, bankruptcy, dating a beer earlier, onboarding. Those stay on
the phone. A watch that has never heard from the phone says "Open Beer Debt
on your iPhone."; one whose phone hasn't finished onboarding says "Finish
setting up on your iPhone."

### The phone owns the books

- The watch app is a companion: it ships inside the iPhone app and does not
  run without it. It reads nothing from Apple Health; the runs a Watch
  records reach the books through the phone's Health sync as before.
- The phone sends the whole ledger to the watch whenever the widgets
  refresh (every save, app active, every sync). The watch replays it with
  the same engine.
- A beer logged on the watch is queued for the phone with its own id and
  time, and delivered in order whenever the phone is reachable. Until the
  phone confirms it, the watch shows it on top of the phone's books and says
  "Sending to iPhone…". A late beer lands at the time it was drunk, so the
  balance comes out as if it had arrived at once.
- **A Fresh Start wins.** A watch beer dated before the books opened was
  logged against books that have since been written off (§26), and is
  dropped rather than carried onto the clean books.
- No streak, rules, or balance is ever computed differently on the watch,
  and nothing about the watch is stored in the ledger.
