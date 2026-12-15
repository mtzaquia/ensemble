# Release notes

## Unreleased

See [Moving from Ensemble 3.1](docs/migrating-from-3.1.md) for changes to existing calls,
optional migrations and compatibility guidance.

- `@ViewDataSource(make:)` now accepts streams of plain values and `ViewDataChange` directly,
  alongside Swift `Result`. Custom `receive:` adapters still take precedence.
- Use `sink.set(value)` and `sink.fail(error)` in adapters and producers.
  `sink.receive(.success(value))` also works without specifying a failure type.
- `.asyncContentAnimations(phase:content:)` separates presentation changes from updates to
  visible content, including retained rows. Apply it to the enclosing list for native row motion.
  Use `.phaseTransition(_:)` to choose an insertion and removal effect.
- Deprecated `.phaseAnimation(_:)`, `ViewData.latestValueRevision` and `ViewDataLatestValueRevision`.
  The new phase choice follows visible presentation. The deprecated modifier follows lifecycle
  changes. See [migrating existing animations](docs/presentation-policies.md#migrate-existing-animations).
- `ViewData.load(_:)` skips work and leaves presentation untouched when its caller is already
  cancelled. Cancellation from a loading observer also prevents the operation from starting.
- **Behavior change** — New `AsyncContent` initializers default to `retaining: .always`.
  A call with just content and failure builders now selects a new initializer and keeps usable
  content after a failed refresh. Pass `retaining: .unlessFailure` to show the error and retry
  button instead. Both regular and `unwrapping:` forms accept `placeholder:` for first-load content.
- Deprecated the four `AsyncContent` initializers that take `loading:` and a failure policy.
  They keep their v3.1 defaults. See [migrating existing calls](docs/presentation-policies.md#migrate-existing-calls).
- `ViewDataProducer` accepts streams of values, Swift `Result`, or `ViewDataChange` directly.
  Implement `viewDataReceive(_:into:)` for custom events. Use `sink.replace(value:error:)`
  to publish a snapshot and refresh error in one update.
- Modern producers refresh a dormant seed when they connect, including caches cleared before
  subscription. Later reloads consume the stream without reading the seed again.
- Deprecated `ViewDataLoadableSource`, `ViewDataUpdate`, and `ViewDataSink.receive(_:)` for that enum.
  See [migrating a v3.1 producer](docs/source-backed-data.md#migrate-a-v31-producer).
- Ignore queued retries after a connection changes. Disabling reload preserves hot and cold startup.
- Defer value comparisons until the first read of `latestValueRevision`.
- Repeated `@ViewDataSource` reads reuse the stored data without reevaluating `allowsReload`.
- The first cold reload after an identity change now shares the pending fetch until its first
  update, avoiding a second subscription.
- Hot streams now create their iterator before `refresh:` runs, so streams that subscribe in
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
