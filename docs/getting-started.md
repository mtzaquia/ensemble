# Getting started

Declare a source with `@ViewDataSource`, then read its `ViewData` from views or model logic.
`AsyncContent` connects the source for its model’s lifetime and renders that state;
no observation task or modifier is needed.

## Declare presentation data

This example uses an `AsyncSequence` of `Result` values. A failure element can be followed by a
success. An error thrown by iteration ends that subscription and enters failure.
The same declaration works with streams of plain values or `ViewDataChange` on this branch.
For a single request, [load one value](#load-one-value). For custom events or an existing
producer, [choose a source declaration](source-backed-data.md#declare-the-source-once).

```swift
import Ensemble

@MainActor
final class EntriesViewModel {
  let useCase: EntriesUseCase

  @ViewDataSource(
    initial: { (model: Self) in model.useCase.cachedAvailability },
    make: { model in model.useCase.values() }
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

The development branch supports `placeholder:`. In v3.1, use `loading: .placeholder(Entry.placeholders)`.

```swift
List {
  AsyncContent(viewModel.entries, placeholder: Entry.placeholders) { entries, source in
    ForEach(entries) { entry in
      Text(entry.title)
        .redacted(reason: source == .placeholder ? .placeholder : [])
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
the content builder. See [Presentation policies](presentation-policies.md) for failure UI and retry.

Every consumer shares the property’s one connection. Hiding or removing content does not stop it
while its model lives. Releasing the model cancels the source even when something else retains its
`ViewData`. Choose model scope deliberately for retained tabs and application-wide state.

## Request another result

Cold sources perform work when connected; `await entries.reload()` cancels and resubscribes. Hot sources
need a separate action that publishes through their existing subscription:

```swift
@ViewDataSource(
  make: { (model: Self) in model.useCase.values() },
  refresh: { model, _ in await model.useCase.refresh() }
)
var entries: ViewData<[Entry]>
```

Connecting calls the factory without invoking the refresh action. A hot source can passively
observe repository or use-case outcomes and replay a cached snapshot. The model requests initial
loading explicitly and chooses the data layer's caching policy. Explicit reload and failure retry
invoke the configured refresh action. Reload works immediately after first access, before a view
renders, and keeps the model-owned subscription alive afterward.

For automatic rebinding, add `id: \Self.selectedFilter` to the macro, where the projected value is
`Equatable` and reads observable selection inputs. Only a changed identity rebuilds the connection;
`make` runs untracked. Omit `id` for a fixed connection, or use a computed identity for multiple
inputs. A `make:` declaration keeps successful content when rebinding. A hot source only
subscribes on rebind. Use `await entries.reload()` for an explicit request. Reset before changing domain identity
when the previous value should be cleared.

SwiftUI can await the producer's request directly:

```swift
.refreshable {
  await viewModel.entries.reload(.userInitiated)
}
```

The refresh closure must await the actual work. A cold reload waits for the sequence to finish,
so ongoing streams should provide a refresh action. For each identity, the first cold reload
can join startup before the first update. Later reloads resubscribe.

## Reload a screen's independent chunks

For a screen of hot streams, one method can pass the reason to every refresh action.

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

Cold streams and `ViewDataProducer` already load on connection. For those sources, skip the
startup task or use `await Ensemble.reload(profile, activity, notifications)` to share pending
startup work. An explicit `.automatic` asks a producer for a separate refresh.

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

An already-cancelled task skips the operation. Loads and bound sources can update the same
data in arrival order. Cancel an obsolete load's task to discard its result. See
[Load one value](sources-and-lifecycle.md#load-one-value) for overlapping loads and cancellation.

Next: [Presentation policies](presentation-policies.md) · [Source-backed data](source-backed-data.md)
