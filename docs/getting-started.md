# Getting started

[Install Ensemble 4.0.0-beta.4](../README.md#install) before trying these examples.
If your app uses 3.1, start with the [migration guide](migrating-from-3.1.md).

Declare a source with `@ViewDataSource`, then read its `ViewData` from views or model logic.
`AsyncContent` connects the source for its model’s lifetime and renders that state.
The `.resubscribe` example below starts on connection. It needs no separate observation task or startup reload.

## Declare presentation data

This example uses an `AsyncSequence` of `Result` values. A failure element can be followed by a
success. An error thrown by iteration ends that subscription and enters failure.
The same declaration works with streams of plain values.
For a single request, [load one value](#load-one-value). For custom events or an existing
producer, [choose a source declaration](source-backed-data.md#declare-the-source-once).

```swift
import Ensemble

@MainActor
final class EntriesViewModel {
  let useCase: EntriesUseCase

  @ViewDataSource(
    initial: { (model: Self) in model.useCase.cachedAvailability },
    stream: { model in model.useCase.values() },
    refresh: .resubscribe
  )
  var entries: ViewData<[Entry]>

  init(useCase: EntriesUseCase) {
    self.useCase = useCase
  }
}
```

The application supplies `cachedAvailability`. Its seed closure runs synchronously once on first
read, including successful empty collections or optional `nil`. Omit `initial:` to start unavailable.
The macro creates stable data without starting its source. Its factory must return promptly when
connected; expensive work belongs to the producer. Plain property reads stay passive.

Callbacks receive a weakly held owner. In an `@Observable` model, put `@ObservationIgnored` after
`@ViewDataSource`. See [Source-backed data](source-backed-data.md) for callback capture rules.

## Render the data

Pass `placeholder: .value(…)` to show skeleton rows while waiting for the first result.

```swift
List {
  AsyncContent(viewModel.entries, placeholder: .value(Entry.placeholders)) { entries, context in
    ForEach(entries) { entry in
      Text(entry.title)
        .redacted(reason: context.isPlaceholder ? .placeholder : [])
    }
  }
}
```

`AsyncContent` requests connection when rendered, even when its initial presentation is hidden.
Badge and conditional-gate reads stay passive. For those consumers, connect from model startup:

```swift
func start() {
  entries.connect()
}
```

Connection is scheduled outside the current call stack and repeated calls share one subscription.
The same startup choice applies to nested sections needed alongside their parent, conditional
charts needed before display, and model-only stream consumers. See the
[startup table](source-backed-data.md#connect-without-rendering) and [testing guide](testing.md).
The seed is immediately renderable. By default, `AsyncContent` keeps usable content through
refresh and failure, even with a failure builder. Pass `retaining: .unlessFailure` to show
the failure view instead. Empty collections are successes, so render their empty state inside
the content builder. Use `context.isLoading` for progress and `context.latestFailure` to
[show a retry alongside retained rows](presentation-policies.md#show-a-failure-alongside-retained-content).

Every consumer shares the property’s one connection. Hiding or removing content does not stop it
while its model lives. Releasing the model cancels the source even when something else retains its
`ViewData`. Choose model scope deliberately for retained tabs and application-wide state.

## Request another result

Choose a `refresh:` policy on every stream. The example above uses `.resubscribe` because each
subscription starts a finite request. For an ongoing stream, use `.disabled` to observe without
reload or retry, or `.perform` to run a separate action when someone requests a refresh.

```swift
@ViewDataSource(
  stream: { (model: Self) in model.useCase.values() },
  refresh: .perform { model, _ in try await model.useCase.refresh() }
)
var entries: ViewData<[Entry]>
```

Connecting subscribes without calling the action. Call `await entries.reload()` to request work,
even before a view renders. The action can throw to report failure while retaining the latest value.
Returning without an update preserves any previous failure until the stream publishes a new outcome.

For automatic rebinding, add `id: \Self.selectedFilter` to the macro, where the projected value is
`Equatable` and reads observable selection inputs. Only a changed identity rebuilds the connection;
`stream` runs untracked. Omit `id` for a fixed connection, or use a computed identity for multiple
inputs. A `stream:` declaration keeps successful content when rebinding. `.perform` and `.disabled` only
subscribe on rebind. Use `await entries.reload()` for an explicit request. Reset before changing domain identity
when the previous value should be cleared.

SwiftUI can await the producer's request directly:

```swift
.refreshable {
  await viewModel.entries.reload(.userInitiated)
}
```

The `.perform` action must await the actual work. With `.resubscribe`, reload waits for the
sequence to finish. For each identity, the first reload can join startup before the first
update. Later reloads resubscribe.

## Reload a screen's independent chunks

For a screen with several `.perform` actions, one method can pass the reason to all of them.

```swift
func reload(_ reason: ViewDataReloadReason) async {
  await Ensemble.reload(reason, profile, activity, notifications)
}
```

```swift
.task { await viewModel.reload(.automatic) }
.refreshable { await viewModel.reload(.userInitiated) }
```

The batch starts requests concurrently and waits for every action. Each chunk handles its own
success, failure, and retry UI. Caller cancellation propagates to outstanding requests.

`.resubscribe` streams and producers already load on connection. Skip the startup task for
those sources unless you want a refresh. Omitting the reason means `.automatic`, including
in a batch. Producers receive the refresh even during startup and decide whether to share work.

A successful batch return means the actions finished, not that every source succeeded. Stream
outcomes may be delivered separately; the model-owned connections continue receiving them
after batch completion. Repeated instances reload once; unmanaged or reload-disabled
data is ignored. See [Sources and lifecycle](sources-and-lifecycle.md) for overlapping requests.

## Load one value

For a single operation, keep ordinary `ViewData` on the model. The calling task owns the load.

```swift
@MainActor
final class ScoreModel {
  let score = ViewData<Int>()

  func refresh(using fetch: () async throws -> Int) async {
    await score.load(fetch)
  }
}
```

Render `AsyncContent(model.score)` and call `await model.refresh(using: fetch)` from a task
or a button action's task. Errors appear in `score.phase`. Use the same method to try again.
Ordinary data has no bound source for `reload()` or an automatic retry action.

An already-cancelled task skips the operation. Starting another load, accepting a source
update or calling `reset()` prevents a pending load from publishing its value or error. See
[Load one value](sources-and-lifecycle.md#load-one-value) for overlapping loads and cancellation.

Next: [Presentation policies](presentation-policies.md) · [Source-backed data](source-backed-data.md)
