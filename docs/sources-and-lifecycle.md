# Sources and lifecycle

A `@ViewDataSource` declaration owns stable presentation state and a source connection for its
model's lifetime once connected. Views, badges, and derived conditions read the same
data without subscription tasks, observation modifiers, or consumer leases.

## Connect when needed

```swift
@ViewDataSource(
  initial: { (model: Self) in model.useCase.cachedAvailability },
  stream: { model in model.useCase.values() },
  refresh: .perform { model, _ in await model.useCase.reload() }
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
one connection without awaiting initial data or invoking a `.perform` action. A reload can also
start the connection unless refresh is disabled.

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

Call `await data.reload()` to request data for the current identity. Every `stream:` declaration
requires a `refresh:` policy. A `producer:` declaration delegates loading to the producer.

| Declaration | On connection or identity change | What `reload()` waits for |
| --- | --- | --- |
| `refresh: .resubscribe` | Subscribe and enter loading. | Sequence completion. The first reload can join startup before the first update. Later reloads replace the sequence. |
| `refresh: .disabled` | Subscribe passively. | Nothing. Reload never starts a connection and retry is unavailable. |
| `refresh: .perform { … }` | Subscribe passively. | The refresh action, called with `.automatic`. |
| `producer:` | Subscribe and request `.initial`. | The producer’s `.reload(.automatic)` request, even during startup. |

A refresh or producer action may return before the stream delivers its outcome. Observe
`phase` and `latestValue` for presentation. Reloading keeps the last success available.
An identity change for a [producer](source-backed-data.md#loadable-sources) replaces it
with the new producer's cache.

For ongoing streams with a separate refresh action, await the actual work inside `.perform`.
Ensemble creates the iterator before calling the action or `viewDataLoad(_:)`. Register for updates in the
factory or in `makeAsyncIterator()`. If registration happens in `next()` or asynchronously,
buffer or replay updates until the subscription is ready.

The stream decides when a failure clears. If `.perform` returns without an update, Ensemble
restores the preceding failure, success or empty state. A retry can therefore finish before a
new value arrives. Throwing reports a failure and retains the last successful value.
Cancellation, including `CancellationError`, restores the preceding state.

A stream update, reset, identity change or newer request supersedes the pending refresh.
Finishing that action cannot overwrite the new state. If iteration ends during the action,
Ensemble still awaits the action and can present its error. A later refresh resubscribes first.

### Reload reasons

`reload()` and `reload(.automatic)` are equivalent for individual and batch calls.
Use `reload(.userInitiated)` for a gesture. Retry sends the same reason.

For `producer:`, a reload that creates the connection sends only `.reload(reason)`.
This also applies if `connect()` scheduled startup but the connection has yet to start.
If `.initial` is already running, Ensemble forwards the reload independently. The producer
decides whether to share work. Cancelling a reload cancels its own request and leaves
other requests running.

A `.perform` closure receives the reason directly. Use `{ model, _ in … }` when both
reasons use the same policy. `.resubscribe` streams have no reason parameter and follow the
same subscription rules for all three calls.

```swift
@ViewDataSource(
  stream: { (model: Self) in model.useCase.updates() },
  refresh: .perform { model, reason in try await model.useCase.refresh(reason) }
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

Caller cancellation propagates to outstanding actions and `.resubscribe` requests. Unmanaged data,
reload-disabled sources, an empty batch, and already-cancelled calls perform no reload work.
`AsyncContent` and `connect()` still connect reload-disabled sources normally.

### Overlapping requests

A `.perform` action or producer can handle multiple requests concurrently. The data layer
decides how to handle overlap. With `.resubscribe`, reloading after joining startup replaces the earlier
request. Awaiting that earlier request can finish while the newer request continues.

## Adapt source-specific updates

Use the `stream:` macro's `receive` adapter to translate application-defined update types.

```swift
enum EntriesUpdate {
  case result(Result<[Entry], EntryFailure>)
  case invalidate
}

@ViewDataSource(
  stream: { (model: Self) in model.useCase.updates() },
  refresh: .perform { model, _ in await model.useCase.reload() },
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
The same adapter works with any refresh policy. With `.disabled`, the adapter still receives
updates on connection and after identity changes.

## Track connection identity

Pass `id: \Self.selectedFilter` or a key path to a computed composite `Equatable` ID to the macro. Only that projection
is observed; factory construction runs untracked, including producer-internal reads. Equal IDs
renew dependencies without replacing sinks, retries, connections, or running requests. Changed IDs
reject obsolete callbacks and rebuild on the main actor. The same data survives. Sources declared
with `stream:` retain successful content. Rebinding never invokes a `.perform` action.
Sources declared with `producer:` seed from the new producer and then request its initial load.
Omit `id` for a fixed connection.

Dependency tracking is renewed after notifications, including conditional branches. Completed
sequences still track identity changes while their model lives. Unconnected declarations stay dormant;
connecting selects the current identity. Owner teardown disarms pending callbacks and prevents
further connections.

For a `stream:` source, use `reset()` before changing a domain identity when the old value is
no longer appropriate. Its `initial:` seed runs only on first access. See
[Source-backed data](source-backed-data.md#rebind-through-connection-identity).

## Completion, errors, and cancellation

A failure element enters failure without ending the subscription, so a later success can recover
it. A thrown iteration error enters failure and completes the subscription. Producer cancellation
does not present a failure. With `.resubscribe`, empty completion or cancellation restores the
preceding failure, success or empty state. With `.perform`, an active refresh can outlive
iteration. A previously emitted result keeps its phase.

Reload can reconnect a completed sequence. Cancelling an awaited `.resubscribe` request immediately
invalidates its retained sinks. If `next()` takes time to stop, the caller waits for it to
return and Ensemble discards the late result before calling the adapter. Identity tracking
remains active for future changes.
Cancelling a `.perform` action or an awaited loadable request leaves its model-owned subscription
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
