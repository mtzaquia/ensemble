# Release notes

## Unreleased

This branch targets **4.0**. See [Moving from Ensemble 3.1](docs/migrating-from-3.1.md)
for required edits and behavior changes in calls that still compile.

### Breaking changes

- Removed the four `AsyncContent` initializers with loading and failure policies and all three
  policy types. Use [`placeholder:` and `retaining:`](docs/presentation-policies.md#migrate-existing-calls).
  Both retention choices keep usable content during refresh.
- `AsyncContent` defaults to `retaining: .always`, including `unwrapping:` and calls with a
  failure builder. Pass `retaining: .unlessFailure` to replace cached content with the failure
  view and its retry button.
- In `@ViewDataSource`, rename `make:` to `stream:` for an async sequence and `updates:` to
  `producer:` for a cache, stream and load action. Both accept an optional `id:` key path.
- Replaced `ViewDataSink` with a single returned change. Convert `receive:` on streams to
  `map:` and `viewDataReceive(_:into:)` on producers to `viewDataChange(for:)`.
  Return `nil` to skip an element. Changes apply after mapping returns. Emit separate
  elements for delayed or multiple updates.
- Every stream requires `refresh: .resubscribe`, `.disabled` or `.perform { model, reason in … }`.
  Remove `allowsReload:`. Disabled streams now always subscribe without entering loading.
  They ignore reloads and provide no failure retry. Producers keep their own loading policy.
- A [one-shot load](docs/sources-and-lifecycle.md#load-one-value) can only resolve the loading
  state it started. A newer load, a published source update or `reset()` discards the older
  value or error, even if the newer load is cancelled. The caller still owns task cancellation.
  Connected sources can continue publishing after a reset.
- `reload()` now means `reload(.automatic)` for individual and batch calls. A producer
  receives `.reload(.automatic)` even on first use or during startup. A reload that establishes
  the connection sends only the reload request. Producers decide whether to share work.
  Remove redundant startup reloads from views already rendering `AsyncContent`.
- Replaced `ViewDataLoadableSource` with `ViewDataProducer`. Replace `ViewDataUpdate` with
  `ViewDataChange` and convert `.result(result)` to `ViewDataChange(result)`.
  See [migrating a v3.1 producer](docs/source-backed-data.md#migrate-a-v31-producer).
- Removed `.phaseAnimation(_:)`, `ViewData.latestValueRevision` and `ViewDataLatestValueRevision`.
  Phase animation now follows visible presentation. Ensemble no longer compares payloads.
  See [migrating existing animations](docs/presentation-policies.md#migrate-existing-animations).

### Features and fixes

- All four `AsyncContent` initializers take `AsyncContentPlaceholder`. Omit `placeholder:`
  for `.none` or pass `.value(rows)`. Choose at runtime with `enabled ? .value(rows) : .none`.
  For an optional payload, `.value(nil)` supplies a nil placeholder.
- Swift 6 consumers can synthesize equality outside the main actor for models storing
  `ViewDataAvailability`, `ViewData.Phase.Kind`, `ViewDataLoadRequest`, `ViewDataReloadReason`,
  `AsyncContentSource`, `AsyncContentRetention` or `Ensemble.DebugLogLevel`. Existing
  `Hashable` conformances also work outside the main actor.
- `@ViewDataSource(stream:refresh:)` accepts streams of plain values alongside Swift `Result`.
  Custom `map:` closures take precedence.
- `.asyncContentAnimations(phase:content:)` separates presentation changes from updates to
  visible content, including retained rows. Apply it to the enclosing list for native row motion.
  Use `.phaseTransition(_:)` to choose an insertion and removal effect.
- `ViewData.load(_:)` skips work and leaves presentation untouched when its caller is already
  cancelled. Cancellation from a loading observer also prevents the operation from starting.
- `ViewDataProducer` accepts streams of values, Swift `Result`, or `ViewDataChange` directly.
  Its `availability` defaults to `.unavailable` for producers without a cache.
- Return `.set(value)`, `.fail(error)` or `.reset` for incremental changes. Return
  `.snapshot(value:error:)` to publish a value and refresh error in one update.
- Producers refresh a dormant seed when they connect, including caches cleared before
  subscription. Later reloads consume the stream without reading the seed again.
- Ignore queued retries after a connection changes.
- Repeated `@ViewDataSource` reads reuse the stored data without reevaluating the refresh policy.
- With `.resubscribe`, the first reload after an identity change can share a pending fetch
  until its first update, avoiding a second subscription.
- A `.perform` action can throw to present an error while retaining the last value. Returning
  without an update leaves the previous outcome, including any failure, in place.
- Streams now create their iterator before `.perform` runs, so streams that subscribe in
  `makeAsyncIterator()` can receive an immediate refresh.
- Writing presentation state no longer registers an observation dependency. An earlier
  load cannot settle a newer load started by a presentation observer.

## v3.1.0

- Loadable sources can implement `viewDataReceive(_:into:)` to apply multiple presentation
  changes for one element, such as a retained value followed by a refresh failure.
- The `receive:` argument on `@ViewDataSource(updates:)` and `@ViewDataSource(id:updates:)`
  is deprecated and ignored. Move element handling to the source's `viewDataReceive(_:into:)`
  or derive presentation state from the property's `latestValue` and `phase`.

## v3.0.0

- Declare model-owned sources with `@ViewDataSource`, with automatic connection from
  `AsyncContent`, explicit startup through `connect()`, and identity-driven rebinding.
- Adapt producers with `ViewDataLoadableSource` to reuse their cached values, updates, and
  `viewDataLoad(_:)` action across initial loading, reload, and retry.
- Reload individual sources or independent batches with `.automatic` or `.userInitiated`.
  Hot `refresh:` closures receive the owner and reason. Retry is user-initiated.
- Replace `ViewDataContext` registrations with source declarations and direct `ViewData`
  load and reload methods. Seed ordinary data with `ViewData(.available(value))`.
- Configure phase animations with `.phaseAnimation(...)`.
- Follow the [v2 migration guide](docs/source-backed-data.md#migrate-from-v2) when upgrading.

## v3.0.0-beta.3

- Rename the loadable producer requirement to `viewDataLoad(_:)`.
- Pass `.automatic` or `.userInitiated` to individual or batch reloads. Loadable producers
  receive the reason in `ViewDataLoadRequest.reload(_:)`. Retry is user-initiated.
- Update hot-source `refresh:` closures to take the owner and reload reason. Use
  `{ owner, _ in … }` when the refresh behaves the same for both reasons.

## v3.0.0-beta.2

- Declare a producer with `@ViewDataSource(updates:)` or `@ViewDataSource(id:updates:)`.
  A `ViewDataLoadableSource` supplies the first value, its native update sequence, and its
  initial and reload actions.
- Loadable sources reuse the producer for reload and retry. An identity change uses the new
  producer's cache and cancels the previous subscription and loads.
- Translate a third-party producer's results and resets once in its conformance. See
  [Loadable sources](docs/source-backed-data.md#loadable-sources) for a Continuum example.
- Replace `Ensemble.connect(...)` with individual `ViewData.connect()` calls in model startup.
- A hot refresh that returns without an update settles loading while its subscription stays active.
