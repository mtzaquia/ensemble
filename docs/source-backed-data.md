# Source-backed data

Declare a managed source with `@ViewDataSource`. The macro owns the stable data instance, synchronous
seed, weak-owner callbacks, and a connection that lives with the model after startup. `AsyncContent`
requests connection automatically; other consumers use `connect()`. An optional `id` key path
selects when to rebind.

## Declare the source once

| What you have | What to pass to `@ViewDataSource` |
| --- | --- |
| A stream of plain values or Swift `Result` | `stream:` returns the stream. |
| A stream of custom events | `stream:` returns the stream and [`receive:`](#adapt-source-specific-updates) applies each event to the sink. |
| A `ViewDataProducer` that owns its cache, stream, and loading policy | `producer:` returns the producer. |

The following declaration works whether `batches()` returns `AsyncStream<[Entry]>` or
`AsyncStream<Result<[Entry], StoreError>>`.

```swift
@ViewDataSource(stream: { (model: Self) in model.repository.batches() }, refresh: .resubscribe)
var entries: ViewData<[Entry]>
```

Swift selects the [mapping](#handle-updates) using the stream element and the declared
`ViewData` value type. A plain sequence needs no protocol conformance beyond `AsyncSequence`.
Each stream needs a [refresh policy](sources-and-lifecycle.md#reload-sources). Use
`.resubscribe` for a finite request, `.disabled` for observation alone, or `.perform` to
refresh an ongoing stream. Use `producer:` when a producer owns its cache and loading.

Both forms accept an optional `id:`. Supply a key-path literal to select a new source when an
observable input changes. The generated getter checks that the identity is `Equatable`.
Omitting `id:` or passing `nil` keeps the subscription fixed.

```swift
@MainActor
@Observable
final class EntriesModel {
  let repository: EntriesRepository
  var selectedFilter = EntryFilter.all

  @ViewDataSource(
    id: \Self.selectedFilter,
    initial: { $0.repository.cachedAvailability },
    stream: { $0.repository.values(for: $0.selectedFilter) },
    refresh: .perform { model, _ in await model.repository.reload(for: model.selectedFilter) }
  )
  @ObservationIgnored
  var entries: ViewData<[Entry]>

  init(repository: EntriesRepository) {
    self.repository = repository
  }
}
```

The declaration is the source configuration. The property must be a `var` explicitly typed as
`ViewData<Value>` on a main-actor class, with no property initializer. It becomes get-only; readers
always receive the same instance.

Writing `\Self.selectedFilter` gives Swift the model type for every callback. If you omit `id:`
or use `\.selectedFilter`, write `(model: Self)` on `initial:`, `stream:`, or `producer:`.
Use inline closures and access the model through the supplied parameter. The macro diagnoses
direct instance `self` and `super` captures. Helpers and returned sequences remain responsible
for their own captures and cooperative cancellation.

In an `@Observable` model, put `@ObservationIgnored` after `@ViewDataSource` to prevent competing
accessor expansions. The containing model needs Observation when its mutable properties are source
inputs. A fixed source can live on an ordinary main-actor class, and inputs can also belong to an
observable collaborator read by the identity projection.

Each invocation must support a fresh subscription after cancellation. Create a new `AsyncStream`
per invocation, or return a reusable sequence whose iterator establishes an independent subscription.
Reusing one cancellation-sensitive stream does not satisfy that contract.

## Seed the first render

`initial` returns application-owned `ViewDataAvailability<Value>`. It runs synchronously once on the
first property read, before returning the data. Reading creates a dormant binding; it does not
start the producer. Omit it to start unavailable, or provide a fixed seed with
`initial: { _ in .available(cachedValue) }`.

For a `stream:` declaration, the seed is the only application callback evaluated by a passive
first read. Keep it cheap by reading an already-held snapshot. A test assertion or derived property
can be that first reader, so install seed dependencies before accessing the property. See
[Testing source-backed models](testing.md) and [Dependency context](dependency-context.md).

An `initial:` seed runs only on first access.
Successful empty collections and optional `nil` are available successes. Caching policy and the
projection used to obtain the snapshot stay in the application or data layer.

For manually managed presentation or one-shot loads, ordinary `ViewData()` and
`ViewData(availability)` remain available. Do not assign those values to a macro property; supply
its seed through `initial:`.

## Loadable sources

Use `producer:` when one producer owns its cached value, stream, and loading policy.
The factory returns that producer for Ensemble to keep for the selected identity.

```swift
@ViewDataSource(
  id: \Self.cardID,
  producer: { $0.purchases(for: $0.cardID) }
)
@ObservationIgnored
var purchases: ViewData<[Purchase]>
```

Omit `id` for a fixed producer. In this checkout, a store that publishes values or Swift
`Result`s can conform to `ViewDataProducer` with three members.

```swift
extension PurchaseStore: ViewDataProducer {
  var availability: ViewDataAvailability<[Purchase]> { cachedPurchases }

  func viewDataUpdates() -> AsyncStream<Result<[Purchase], StoreError>> {
    updates()
  }

  func viewDataLoad(_ request: ViewDataLoadRequest) async {
    await loadPurchases(request)
  }
}
```

Each subscription needs an independent iterator. If the producer is itself an `AsyncSequence`,
Ensemble supplies `viewDataUpdates()` by returning `self`. Ensemble creates the iterator before
requesting work. Buffer or replay updates if subscription registration is asynchronous.

See the [loadable sources sample](../SampleApp/README.md#loadable-sources) for a complete
producer with a typed `Result` stream.

### Producer lifetime

| Moment | Behavior |
| --- | --- |
| First property read | Create the producer and display its cached availability. The producer stays dormant. |
| Connection from `AsyncContent` or `connect()` | Subscribe, check the current cache, and request `.initial`. |
| `reload()` or `reload(.automatic)` | Subscribe if needed and request `.reload(.automatic)`, even during startup. |
| `reload(.userInitiated)` | Subscribe if needed and request `.reload(.userInitiated)`. |
| Failure retry | Request `.reload(.userInitiated)` on the current producer, including when the initial request is still in flight. |
| Completed subscription | A new reload or retry creates another iterator on the same producer before loading. |
| Identity change | Cancel old work, select the new producer, seed, and subscribe. Start `.initial` unless a reload triggered the switch. A dormant source resolves its identity at connection. |
| Owner release | Cancel the subscription and all in-flight loads. Late outcomes and old sinks are ignored. |

If a reload establishes the connection, the producer receives just `.reload(reason)`.
Once `.initial` starts, each reload gets its own call to `viewDataLoad(_:)`. The producer
can share underlying work when appropriate. Cancelling a reload cancels only its own call.

Keep `availability` cheap and current. A cache can change while the model is dormant, even if
the stream only sends future changes. After creating the first iterator, Ensemble reads the
cache again and applies it in the same update that starts loading. A cleared cache drops the
old value. An available optional `nil` stays available.

Later reloads and retries rely on the stream. A change of identity creates a producer at
connection time and reads its cache once. For `stream:` sources, `initial:` runs only on first access.

Reload returns when the load action returns. Streamed results may arrive afterward.

### Handle updates

| Stream element | Default behavior |
| --- | --- |
| `Value` | Present the new value as a success, including an available optional `nil`. |
| `Result<Value, Failure>` | Present a success or report an error while keeping the previous value. |

Both `stream:` and `producer:` use these defaults. If the destination itself stores a result,
as in `ViewData<Result<Int, StoreError>>`, a matching result element is a successful payload,
even when that payload contains a failure.

Use `producer:` for automatic handling of `ViewDataChange<Value>`. A producer can publish a
`.result`, replace availability and error together with `.snapshot`, or clear both with `.reset`.

For other events, use [`receive:`](#adapt-source-specific-updates) with `stream:` or implement
`viewDataReceive(_:into:)` on the producer. For example, a failed refresh can
deliver updated purchases and an error together. One call publishes both without an intermediate
success.

```swift
@MainActor
func viewDataReceive(_ update: PurchaseUpdate, into sink: ViewDataSink<[Purchase]>) {
  sink.replace(value: update.availability, error: update.error)
}
```

A snapshot with `.unavailable` clears the previous value even when it reports an error.
Use `sink.receive(result)` for incremental updates and `sink.reset()` to clear the presentation.
The receiver can also override a default, skip an element by returning early, or send several
independent changes. Each call publishes separately. Obsolete sinks ignore further calls.

### Migrate a v3.1 producer

1. Change `ViewDataLoadableSource` to `ViewDataProducer`. Rename `updates:` to `producer:`.
2. Remove `viewDataUpdate(for:)`. For a custom mapping, move its logic into
   `viewDataReceive(_:into:)`. If you already implement that receiver, keep it.
3. For a `ViewDataUpdate` stream, switch to `ViewDataChange`. Existing `.result` and `.reset`
   emissions carry over. Handle `.snapshot` in exhaustive switches and use `sink.apply(change)`
   to forward a change.
4. Remove `receive:` when migrating an `updates:` declaration. Version 3.1 ignored this
   argument and 4.0 rejects it. Stream adapters still use `receive:`.

### Adapt Continuum

One app-local adapter can wrap a Continuum 3.0.0-beta.5 bucket, selected partition, or composition.
Ensemble has no dependency on Continuum.

```swift
import Continuum
import Ensemble

struct ContinuumProducer<Value: Sendable>: ViewDataProducer, AsyncSequence {
    typealias Element = Update<Value>
    let source: any Source<Value>

    @MainActor var availability: ViewDataAvailability<Value> { map(source.value) }

    nonisolated func makeAsyncIterator() -> AsyncStream<Element>.Iterator {
        source.makeAsyncIterator()
    }

    @MainActor func viewDataReceive(_ element: Element, into sink: ViewDataSink<Value>) {
        sink.replace(value: map(element.value), error: element.error)
    }

    @MainActor func viewDataLoad(_ request: ViewDataLoadRequest) async {
        await source.load()
    }

    private func map(_ value: Availability<Value>) -> ViewDataAvailability<Value> {
        switch value {
        case .available(let value): .available(value)
        case .unavailable: .unavailable
        }
    }
}
```

Return the wrapper from the model. Include the partition key in `id` when the selected partition
can change.

```swift
@ViewDataSource(producer: { (model: Self) in ContinuumProducer(source: model.entries) })
@ObservationIgnored
var data: ViewData<[Entry]>
```

This adapter uses the source's default load policy for every request. Switch on `request` in
`viewDataLoad(_:)` if a user refresh should request different work.

If a bucket resets before connection, the second cache read clears the old value even when the
bucket has no update to replay. As with any asynchronously registered stream, the producer
remains responsible for changes between iterator creation and registration.

## Rebind through connection identity

In the [declaration example](#declare-the-source-once), `id: \Self.selectedFilter` projects an
`Equatable` filter. Changing it selects a new connection.

```swift
model.selectedFilter = .favorites
```

Keep mutable source-selection state on the main actor, including inputs on observable collaborators.

From connection until owner release, Ensemble tracks only the identity projection. When a tracked
input changes, it evaluates the identity again and compares outside the tracking scope. An equal
value preserves the connection, running requests, sinks, and retry while renewing the dependencies,
including conditional branches. A changed identity rejects obsolete callbacks and schedules a
replacement connection on the main actor. Identity is checked before accepting subsequent results,
sinks, retries, or reloads. Several synchronous changes can coalesce into one replacement.

`stream` runs untracked, including synchronous reads and nested observation inside third-party
producers. Reads in `initial`, `refresh`, `receive`, `viewDataReceive`, and
asynchronous iteration do not become connection dependencies either. With no `id`, there is no
automatic rebinding. A `.resubscribe` reload uses the latest factory. A `.perform` action
uses the existing subscription, reconnecting if it has completed.

The same `ViewData` survives rebinding. A `stream:` source also retains its latest successful value.
On rebind, `.perform` and `.disabled` only subscribe. A `.resubscribe` stream starts loading.
A completed or failed sequence can rebind while its model remains alive.

Use a pure value identity containing every input that defines the subscription. For multiple inputs,
project a computed `Equatable` value:

```swift
struct ConnectionID: Equatable {
  let repository: ObjectIdentifier
  let filter: EntryFilter
}

var connectionID: ConnectionID {
  ConnectionID(repository: ObjectIdentifier(repository), filter: selectedFilter)
}
// Use id: \Self.connectionID on the declaration.
```

Include producer identity when the producer can be replaced. Ordinary or `@ObservationIgnored`
properties do not notify Observation. The projection must read the observable inputs that should
trigger reevaluation. For an upstream `ViewData`, project its domain ID rather than its phase:
loading, retained success, failure, and payload changes with the same ID then preserve the child
connection. An optional ID works when unavailable data has no selection.

Unconnected declarations start no work when their inputs change. After connection, tracking continues
through hidden UI and completed sequences. Releasing the model cancels the subscription and makes
pending callbacks inert, even if another object retains its `ViewData`. Ordinary reads never restart
a completed sequence.

## Change domain identity deliberately

Rebinding a `stream:` source preserves success. Clear presentation before switching accounts when
old content is no longer appropriate.

```swift
func selectAccount(_ accountID: Account.ID) {
  entries.reset()
  selectedAccountID = accountID
}
```

The identity projection must read the observable `selectedAccountID`. The seed is not reapplied to
the new account; its producer can replay an appropriate snapshot on subscription. Environment-dependent
collaborators can be assigned to observable model inputs from an installation action. Do not
publish model mutations from a view's `body`.

## Adapt source-specific updates

Add `receive:` to `stream:` when you want to transform, filter or interpret the stream.
An explicit adapter takes over the entire mapping. For example, a custom event can update
the list, report a recoverable failure or invalidate the displayed data.

```swift
@ViewDataSource(
  stream: { (model: Self) in model.repository.events() },
  refresh: .disabled,
  receive: { _, event, sink in
    switch event {
    case .updated(let entries): sink.set(entries)
    case .failed(let error): sink.fail(error)
    case .invalidated: sink.reset()
    }
  }
)
var entries: ViewData<[Entry]>
```

`set` publishes a success, including an optional `nil`. `fail` keeps the last successful value.
Use `sink.receive(result)` to forward a Swift result and `sink.apply(change)` for a
`ViewDataChange`. When a single event carries new data and an error, publish both in one
`sink.replace(value:error:)` call. Calling `set` followed by `fail` would publish two updates.

Swift can infer the destination type from `sink.set(entries)`. If the adapter only calls
`fail` or `reset`, type the sink explicitly. For example, a stream of invalidations can clear
an existing list with `receive: { (_, _, sink: ViewDataSink<[Entry]>) in sink.reset() }`.

Custom events can also update the owning model. Here the model is `@Observable` and the
stream stays open across refreshes.

```swift
@ViewDataSource(
  stream: { (model: Self) in model.displayUser.updates() },
  refresh: .perform { model, _ in await model.displayUser.reload() },
  receive: { model, update, sink in
    switch update {
    case .result(let result):
      sink.receive(result)
      model.updateActions()
    case .reset:
      sink.reset()
    }
  }
)
@ObservationIgnored
var user: ViewData<DisplayUser>
```

Sink updates apply synchronously, so subsequent model methods can read the new `latestValue`.
Use `_` for unused parameters. Callbacks are skipped after owner release, and a skipped refresh
leaves presentation unchanged. Retaining a sink or retry does not let obsolete work update a new
connection. An iteration error enters failure; a failure element can recover through later results.

Use `refresh: .disabled` on a `stream:` declaration to disable programmatic reload and
failure retry. Connection and identity-driven rebinding still work.

## Connect without rendering

Plain property, phase, and latest-value reads stay passive. Rendering `AsyncContent` requests
connection even if its initial presentation is hidden. Connect explicitly whenever updates must
start before that `AsyncContent` renders:

| Consumer or requirement | Startup |
| --- | --- |
| An `AsyncContent` that renders immediately | Automatic, including initially hidden presentation |
| A badge or other `latestValue`/`phase`-only consumer | `connect()` from model startup |
| Content behind a condition derived from the source | Connect before evaluating the gate |
| A nested section that should load alongside its parent | Connect both from model startup |
| A conditional chart or section that only needs updates when shown | Automatic when its `AsyncContent` renders |
| Data needed before the first render | Connect from model startup, or await `reload()` when requesting work |
| A test exercising a stream without rendering | Connect explicitly and synchronize with the fixture |
| A test exercising only a seed or injected presentation | Leave the source dormant |

Nesting alone does not require eager connection. Choose it when waiting for the parent or a
conditional branch to render would delay required updates. A warm seed can look correct while
its source remains dormant; reading it does not guarantee freshness.

```swift
func start() {
  entries.connect()
  badge.connect()
  permissions.connect()
}
```

`data.connect()` is synchronous and idempotent. Startup is scheduled
outside the current call stack; returning does not mean data has arrived or an arbitrary producer
is ready. Connection starts work for producers and `.resubscribe` streams. Other stream policies
only subscribe. If reload is enabled, `reload()` can start the connection before rendering.

Once connected, the source lives with the model. No consumer leases or view disappearance hooks
are needed. Repeated reads or connection requests do not restart a completed sequence.

Use `.onChange(of: data.latestValue)` for view-local reactions to `Equatable` state changes.
It does not connect the source and may coalesce updates. For per-element handling, use the
producer's `viewDataReceive(_:into:)` with `producer:`, or the `receive:` adapter with `stream:`.

## Migrate from v2

- Replace `ViewDataContext.bind(...)` registrations with `@ViewDataSource` declarations. Remove
  the context property and the tasks that installed those registrations.
- Move source-backed seeds into `initial: { owner in ... }`. For unmanaged data, replace
  `ViewData(value)` with `ViewData(.available(value))`; use `.unavailable` or `ViewData()` for empty state.
- Project observable selection inputs through `id`; keep source construction in untracked `stream`.
- Let `AsyncContent` request connection automatically, or use synchronous `connect()` from startup
  for updates needed before rendering. The owning model controls teardown; there is no context-level
  `cancel` or `cancelAll` registration API.
- Replace `await context.load(operation, to: data)` with `await data.load(operation)` and
  `context.reload(data)` with `await data.reload()`. Use `await Ensemble.reload(...)` for independent
  concurrent screen requests.
- Pass `refresh: .resubscribe` or `refresh: .disabled` explicitly. Replace `.refresh(action)`
  with `refresh: .perform { owner, _ in await owner.reload() }` and await the actual work.
- Replace `transitionAnimation:` on `AsyncContent` with `.asyncContentAnimations(phase:)` on
  the enclosing list or the instance. Add `content:` for changes within visible content.
  See [animation patterns](presentation-policies.md#own-animation-at-the-right-boundary).

The Source lifecycle sample changes an explicit source identity and lets Observation rebind it while rows
remain visible. Package tests cover dependency scope, input changes, stale callbacks, seeds, weak
owners, cancellation, reload, and hosted SwiftUI rendering.

Next: [Testing](testing.md) · [Dependency context](dependency-context.md) · [Sources and lifecycle](sources-and-lifecycle.md)
