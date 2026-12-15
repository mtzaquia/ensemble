# Sources and lifecycle

A `@ViewDataSource` declaration owns stable presentation state and a source connection for its
model's lifetime once connected. Views, badges, and derived conditions read the same
data without subscription tasks, observation modifiers, or consumer leases.

## Connect when needed

```swift
@ViewDataSource(
  initial: { (model: Self) in model.useCase.cachedAvailability },
  make: { model in model.useCase.values() },
  refresh: { model, _ in await model.useCase.reload() }
)
@ObservationIgnored
var entries: ViewData<[Entry]>
```

Constructing the model starts no work. The first property access evaluates the seed synchronously
and creates dormant data. `AsyncContent` requests connection when its body renders, including when
the initial presentation is hidden. The factory must return promptly; expensive work belongs to
its producer. Every later read returns the same data.

A badge can read `model.entries.latestValue` directly without starting work. For badges or conditions
that prevent `AsyncContent` from being constructed, call `connect()` on each needed `ViewData`
from model startup. This schedules startup outside the current call stack. Repeated calls share
one connection without awaiting initial data or invoking hot refresh. `reload()` ensures startup
itself before requesting work.

Connect explicitly for any source that needs updates before its `AsyncContent` renders, including
nested sections starting alongside a parent and tests without a view. See the
[startup table](source-backed-data.md#connect-without-rendering). Callback execution does not restore
the model's creation environment; see [Dependency context](dependency-context.md).

## Model lifetime and reset

Once connected, hiding a section, navigating away, or finishing a reload does not disconnect its
source while the model is retained. Choose model scope deliberately: a retained tab model or an
application-wide model keeps its connected sources running. Entering the background does not release
that model. Producer-specific suspension and background execution remain application concerns.

Releasing the model cancels its subscription and retry work and invalidates pending identity
callbacks. This also happens when another object retains its `ViewData`, sink, or retry action.
The retained data keeps its presentation, but source reload becomes inert. Models released before
scheduled activation runs start no source work.

Callbacks receive a weakly held owner and temporarily retain it while running, including an awaited
refresh. A task invoking an async model method can also keep that model alive until it returns.
Factories and returned sequences must avoid retaining their model for an endless subscription.
Cancellation is cooperative with the producer.

`reset()` clears presentation while leaving the model-owned source connected. Later updates may
replace the empty state. Successful empty collections and optional `nil` count as available values.

## Reload sources

Call `await data.reload()` to request data for the current identity. Ensemble connects if
needed and shares startup work when possible. What you await depends on the declaration.

| Declaration | On connection or identity change | What `reload()` waits for |
| --- | --- | --- |
| `make:` | Start the sequence. | Sequence completion. The first reload can join startup before the first update. Later reloads replace the sequence. |
| `make:` with `refresh:` | Subscribe without requesting work. | The refresh action, called with `.automatic`. |
| `updates:` | Subscribe and request `.initial`. | The initial request if pending, otherwise a new `.reload(.automatic)` on the same producer. |

A refresh or producer action may return before the stream delivers its outcome. Observe
`phase` and `latestValue` for presentation. Reloading keeps the last success available.
An identity change for a [producer](source-backed-data.md#loadable-sources) replaces it
with the new producer's cache.

For ongoing streams, supply `refresh:` and await the actual work inside it. Ensemble creates
the iterator before calling `refresh:` or `viewDataLoad(_:)`. Register for updates in the
factory or in `makeAsyncIterator()`. If registration happens in `next()` or asynchronously,
buffer or replay updates until the subscription is ready.

If the action returns while the data is still loading, Ensemble restores the preceding
failure, retained success, or empty state. A completed stream resubscribes before a new refresh.

### Reload reasons

Use `reload(.userInitiated)` for a gesture. Retry sends the same reason. Use
`reload(.automatic)` when the app wants to request a refresh even during producer startup.

For `updates:`, passing either reason explicitly sends `.reload(reason)`. On first connection
it replaces the initial request. If `.initial` is already running, the producer decides how
to handle overlap. Use `reload()` to join that initial request.

A `refresh:` closure receives the reason directly. Use `{ model, _ in … }` when both
reasons use the same policy. Cold sequences have no reason parameter and follow the
same subscription rules for all three calls.

```swift
@ViewDataSource(
  make: { (model: Self) in model.useCase.updates() },
  refresh: { model, reason in await model.useCase.refresh(reason) }
)
@ObservationIgnored
var entries: ViewData<[Entry]>
```

## Reload several sources together

```swift
await Ensemble.reload(model.profile, model.activity, model.notifications)
await Ensemble.reload(.userInitiated, model.profile, model.activity, model.notifications)
```

Sources can hold different value types. Each distinct source follows the same rules as an
individual call. The batch runs requests concurrently and waits for every action. A failure
stays local to its source. Streamed outcomes can arrive after the batch returns.

Caller cancellation propagates to outstanding actions and cold requests. Unmanaged data,
reload-disabled sources, an empty batch, and already-cancelled calls perform no reload work.
`AsyncContent` and `connect()` still connect reload-disabled sources normally.

### Overlapping requests

Hot and loadable sources can run multiple reload requests. Their producer decides how to handle
overlap. A cold reload after the initial request has been joined cancels and replaces the earlier
request. Awaiting that earlier request can finish while the newer request continues.

## Adapt source-specific updates

Use the `make:` macro's `receive` adapter to translate application-defined update types.

```swift
enum EntriesUpdate {
  case result(Result<[Entry], EntryFailure>)
  case invalidate
}

@ViewDataSource(
  make: { (model: Self) in model.useCase.updates() },
  refresh: { model, _ in await model.useCase.reload() },
  receive: { _, update, sink in
    switch update {
    case .result(let result): sink.receive(result)
    case .invalidate: sink.reset()
    }
  }
)
@ObservationIgnored
var entries: ViewData<[Entry]>
```

The handler runs on the main actor after the binding accepts the element. Its `ViewDataSink` is scoped
to that connection: retaining it does not let obsolete work update a replacement connection. Reset
clears presentation without stopping the source. A later source result can recover it.

Adapters receive the owner, element, and sink. Use `_` for an unused owner. Sink changes apply
synchronously, and reads made by the adapter do not become source-selection dependencies.
Set `allowsReload: false` on a `make:` declaration to suppress programmatic reload and failure retry.
On connection and automatic rebinding, a source with `refresh:` still subscribes without entering
loading or calling the action. A source without `refresh:` still starts its cold load.

## Track connection identity

Pass `id: \Self.selectedFilter` or a key path to a computed composite `Equatable` ID to the macro. Only that projection
is observed; factory construction runs untracked, including producer-internal reads. Equal IDs
renew dependencies without replacing sinks, retries, connections, or running requests. Changed IDs
reject obsolete callbacks and rebuild on the main actor. The same data survives. Sources declared
with `make:` retain successful content, and hot sources reconnect without invoking refresh.
Sources declared with `updates:` seed from the new producer and then request its initial load.
Omit `id` for a fixed connection.

Dependency tracking is renewed after notifications, including conditional branches. Completed
sequences still track identity changes while their model lives. Unconnected declarations stay dormant;
connecting selects the current identity. Owner teardown disarms pending callbacks and prevents
further connections.

For a `make:` source, use `reset()` before changing a domain identity when the old value is
no longer appropriate. Its `initial:` seed runs only on first access. See
[Source-backed data](source-backed-data.md#rebind-through-connection-identity).

## Completion, errors, and cancellation

A failure element enters failure without ending the subscription, so a later success can recover
it. A thrown iteration error enters failure and completes the subscription. Producer cancellation
is not presented as a failure. Empty completion or cancellation settles loading to its preceding
failure, retained success, or empty state. A previously emitted result keeps its phase.

Reload can reconnect a completed sequence. Cancelling an awaited cold reload immediately
invalidates its retained sinks. If `next()` takes time to stop, the caller waits for it to
return and Ensemble discards the late result before calling the adapter. Identity tracking
remains active for future changes.
Cancelling a hot refresh or an awaited loadable request leaves its model-owned subscription
intact. Owner teardown removes retry and settles only that connection's loading transition.
Connection revisions reject obsolete updates without settling a newer one-shot load or replacement
request.

## Load one value

```swift
await entries.load {
  try await useCase.fetch()
}
```

A load runs in the caller's task. It leaves any source subscription and retry action intact.
A returned value becomes the latest success. An error enters failure while preserving successful
data. An already-cancelled caller skips the operation and leaves presentation unchanged.

Overlapping loads and bound sources publish results in arrival order. If load A starts first
and finishes after load B, A's result becomes current. Cancel A's task if its result is obsolete.
`reset()` clears presentation and leaves pending work running.

Cancellation is cooperative. If the operation ignores cancellation, `load` waits for it to
finish and discards its value or error. Throwing `CancellationError` has the same effect.
Cancellation restores the previous failure, successful value, or empty state only while that
load still owns the loading transition. A newer load or source update stays untouched.

Next: [Source-backed data and macros](source-backed-data.md) · [Diagnostics](diagnostics.md)
