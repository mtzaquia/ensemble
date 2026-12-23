# Ensemble sample app

The sample app is a UI/platform showcase for `ViewData` and `AsyncContent`. Each catalog screen
keeps its state local, uses deterministic fixtures, and places the explanation beside the behavior
it demonstrates.

All stream-backed models declare their sources with `@ViewDataSource`. Property reads are passive;
`AsyncContent` requests a connection for the model’s lifetime. Other consumers use `connect()`. Models reload
directly through their data properties. One-shot examples use
`await entries.load(...)`. Screen replacement uses `refresh: .resubscribe` to await a new
finite request. Cached refresh uses `refresh: .perform` to await work while observing updates.

## Run a scenario

The sample builds Ensemble from the parent directory. Use the same checkout for both.
The `AsyncContentContext` and `AsyncContentFailure` examples use [Ensemble 4.0.0-beta.4](../README.md#install).

Open `SampleApp/SampleApp.xcodeproj` and run the `SampleApp` scheme on an iOS 17 or newer
simulator. For a direct launch into one screen, pass:

```text
UI_TESTING --scenario=animated-reordering
```

The `UI_TESTING` flag disables platform animations for deterministic final-state assertions. Omit it
for manual inspection of transitions.

## Source lifecycle

Launch `UI_TESTING --scenario=source-lifecycle` or select **Source lifecycle** from the catalog.
Both models declare their sources with `@ViewDataSource`. The selected source uses `id: \.isSecond`;
changing that observable identity automatically rebinds the subscription. Source construction is
untracked. The badge and conditional gate demonstrate explicit model startup without rendering.

1. The first source exposes cached rows immediately.
2. Choose **Swap source**. The model keeps its successful value in the same instance, and the
   view keeps showing those rows. Connecting the new source does not request a refresh.
   Choose **Reload** to enter loading with a Retained badge instead of placeholders.
3. Choose **Fail response** to retain those rows through failure, then **Reload** and
   **Deliver response** to recover with the new source's rows.
4. Choose **Read badge**. The unseeded badge reads zero and the connection count stays zero.
5. Choose **Show macro source**. The data gate waits for a response and stays passive too.
   Choose **Connect macro source** to call the model's synchronous `start()` method. Its connection
   count becomes one without a refresh. **Deliver macro response** opens the gate and updates the badge to three.
6. Hide the consumer. The connection count stays one because the model still lives.
7. Choose **Release macro model**. The previous source’s active connection count reaches zero,
   and the replacement model stays dormant until connected.

| Promise | Evidence | Primary proof |
| --- | --- | --- |
| Seeds are synchronous; factories are lazy | Cached rows before connection; macro count starts at zero | Package tests and sample UI test |
| Reads stay passive; explicit startup supports badges and closed gates | Zero connections until Connect; badge updates and gate opens afterward | Package, hosted SwiftUI, and sample UI tests |
| Identity changes retain real model data | Old rows remain available in the model throughout the request | Package, hosted List, and sample UI tests |
| Hidden consumers keep the model-owned source | Hide and restore content without creating another connection | Package, hosted SwiftUI, and sample UI tests |
| Owner release cancels even when data is retained | Previous active connections reach zero after releasing the model | Package and sample UI tests |

The macro owns initialization and binding. Supply a seed through `initial: { owner in ... }`;
it runs once before the first rendering. In an `@Observable` class, put `@ObservationIgnored`
after the macro annotation.
See [Source-backed data](../docs/source-backed-data.md) for policies, lifecycle, and migration.

## Loadable sources

Select **Loadable sources** or launch with `--scenario=loadable-sources`. The model declares
`@ViewDataSource(id:producer:)` and returns a local `ViewDataProducer` with a cached snapshot.
Its stream emits `Result<[SampleEntry], SampleFailure>` directly.

1. The snapshot row reads the personal cache while the producer is dormant.
2. Choose **Show entries**. Rendering `AsyncContent` subscribes and requests the initial load.
3. Choose **Reload** to simulate a failure. The snapshot row keeps the loaded value. The entries
   section uses `retaining: .unlessFailure` to show the error and **Retry** in place of the rows.
   Retry refreshes the same producer.
4. Choose **Switch account**. The work producer begins with an unavailable seed and loads its own
   entries. Switch back to repeat the personal account flow.

The sample relies on `AsyncContent` to start `.initial`. An extra `.task { await data.reload() }`
would request `.reload(.automatic)`, which can overlap startup. The button and retry both
request `.reload(.userInitiated)`.

The UI test exercises the cached first read, automatic startup, retry, and account switch.
Package tests also cover request completion, cancellation, reset, and rebinding with either seed.

## Animated reordering

Open **Animated reordering** without `UI_TESTING` to observe motion. The list uses
`.asyncContentAnimations(phase:content:)`. Each toggle switches one argument between
`.default` and `nil`.

1. The placeholder appears on first layout. Its replacement is immediate with phase animation off.
2. Choose **Update sibling and rows**. Existing rows move by stable ID and one row is replaced.
   Turn **Animate row changes** off and repeat.
3. Try **Hide rows**, **Restore rows**, and **Replay placeholder loading** with **Animate phase
   changes** off and on. The row setting stays independent.
4. Watch the sibling counter update alongside the rows. It has no local animation.

**Hide rows** loads a successful `nil`. With `unwrapping:` this hides the section, so
**Restore rows** changes the presentation. An empty array would keep the content visible.
The list shares one animation across simultaneous changes. When both choices request
motion, phase takes precedence.

The independent sections screen applies `.asyncContentAnimations(phase: .default)` once to the
list. UI tests check final state. Hosted SwiftUI tests also sample native row movement.
See [animation patterns](../docs/presentation-policies.md#own-animation-at-the-right-boundary)
for standalone views, transition timing and caller transactions.

## Independent sections and batch reload

Launch `UI_TESTING --scenario=independent-sections`. This screen declares passive update streams
and calls `await Ensemble.reload(reason, activity, account, tip)`. Startup passes `.automatic`.
Pull-to-refresh and the **Reload every section** button pass `.userInitiated`.
Activity streams plain arrays. Account and Tip stream Swift `Result` values so they can
report failures and recover. All three declarations use `stream:` without an adapter.

1. Cached account rows are ready on the first paint.
2. The initial batch requests all three sections concurrently. Activity succeeds while account and
   tip fail. Activity renders immediately. The default `.always` retention keeps the cached
   account rows visible even though the section has a failure builder.
3. Retry the tip alone. Its request recovers without changing account or activity.
4. Choose **Reload every section** or pull to refresh. The next batch recovers the account too.

The batch runs each `data.reload(reason)` concurrently and waits for all three actions.
The model keeps receiving updates afterward. Each section has its own state and retry action.

| Promise | Evidence | Primary proof |
| --- | --- | --- |
| Different value types reload together | Entry arrays and a text tip share one batch call | Package tests and sample UI test |
| Partial failure leaves siblings running | Activity succeeds while account and tip fail | Package tests and sample UI test |
| Per-section retry remains independent | Tip recovery leaves cached account rows visible | Package tests and sample UI test |
| Cancellation stops requests while hot updates continue | Model-owned connection still accepts later updates | Package tests |

## Cached refresh

Launch `UI_TESTING --scenario=cached-refresh` for deterministic UI assertions, or open Cached
refresh from the catalog without `UI_TESTING` for normal interaction. The sample starts with seeded
successful rows and uses `placeholder: .value(SampleEntry.placeholders)` with the default retention of `.always`.
The sample uses `context.isLatest` for the Latest badge, including the initial seed.

1. Choose **Manual**, then **Refresh successfully**. The source badge becomes Retained. Read and
   tap the existing rows: they stay visible and interactive for the entire request, with no timer
   turning them into skeletons. The row-tap count confirms interaction.
2. Choose **Deliver pending response**. The new result appears immediately with the Latest badge.
3. Choose **Fast** and refresh again, then compare with **Slow** (two seconds). Both retain the
   previous value until the producer publishes a result. These timings simulate source latency;
   they do not delay results or control loading presentation inside Ensemble.
4. Choose **Manual**, then **Load empty result** and deliver it. Refresh successfully again: the
   confirmed-empty message remains visible with Retained until you deliver the populated result.
   An empty collection is a successful value, not a reason to bring back placeholders.
5. Choose **Refresh with failure** and deliver it. The rows or empty result stay visible.
   Choose **Try again** beside the error. The button stays disabled while the retry is pending.
   Deliver the response to replace the rows and clear the error.
6. Choose **Invalidate and reload** in Manual mode. This action explicitly calls `reset()`;
   placeholders and their badge appear immediately and placeholder row buttons are disabled.
   Deliver the result to restore real, interactive content. Ordinary refresh never calls `reset()`.
7. **Load one value** exercises an immediate one-shot load into the same destination without
   replacing the long-lived subscription. Response timing applies only to the stream controls.
   A stream update that arrives during a pending one-shot load takes precedence over its result.

The List and controls stay mounted through content changes. The builder redacts and disables rows
only when `context.isPlaceholder` is true. The same `SampleInlineFailure` renders
`context.latestFailure` and the failure builder’s `AsyncContentFailure`. The retry button uses
`failure.retry` and `context.isLoading`. In an app, reset only
when the previous value is unsuitable, and cancel obsolete producers before they can publish into
the invalidated destination. Do not redact retained rows based on the loading phase or elapsed time.
See [the presentation guide](../docs/presentation-policies.md#keep-successful-content-visible-throughout-refresh)
for the consumer pattern and troubleshooting.

UI tests hold manual responses to inspect retained populated and empty content, row interaction,
failure, recovery, and invalidation before completion. They also exercise immediate stream results.
For transient flashes, record Fast and Slow refreshes without `UI_TESTING` and inspect intermediate
frames. Settled screenshots and final-state assertions alone do not prove that no flash occurred.

## Validation

Use the package tests for state, snapshot, and rendered-category semantics, then use XcodeBuildMCP
for the SampleApp build and serial UI suite. The simulator acceptance scenario is deterministic and
uses only local fixtures; no network or account state is required.
