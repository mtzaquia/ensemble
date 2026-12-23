# Release notes

## v4.0.0-beta.4

- **Breaking change** — Both regular and `unwrapping:` content builders receive
  `AsyncContentContext` in place of `AsyncContentSource`. Use `context.isPlaceholder` for
  redaction, `context.isLoading` for progress and `context.latestFailure` for inline recovery.
- Replace `source == .latest` with `context.isLatest`. This includes a successful cache seed
  and excludes placeholders and content retained during refresh or after failure.
- The failure builder takes one `AsyncContentFailure` with `error` and optional `retry`.
  [Share the same failure view](docs/presentation-policies.md#show-a-failure-alongside-retained-content)
  between a failed first load and a refresh that keeps earlier content visible.

[Migration from 3.1](docs/migrating-from-3.1.md) · [Full changelog](https://github.com/mtzaquia/ensemble/compare/v3.1.0...v4.0.0-beta.4)

## v4.0.0-beta.3

- Fixed `AsyncContent` getting stuck on an old value when a separate host copied an animated
  container’s environment. The host now displays new values and responds to resets.
  [Apply an animation modifier inside the host](docs/presentation-policies.md#animate-a-list)
  to animate its updates.

[Migration from 3.1](docs/migrating-from-3.1.md) · [Full changelog](https://github.com/mtzaquia/ensemble/compare/v3.1.0...v4.0.0-beta.3)

## v4.0.0-beta.2

- Fixed skipped row animations in a `List` directly inside a `NavigationStack`. Apply
  `.asyncContentAnimations(phase:content:)` once to the list. Simultaneous changes share
  one animation, with `phase` taking precedence when both request motion.
- Starting a refresh with retained content no longer requests a content animation.
  A new value can still animate the visible rows.
- Updating one animated section lets unchanged sections skip presentation work.

[Migration from 3.1](docs/migrating-from-3.1.md) · [Full changelog](https://github.com/mtzaquia/ensemble/compare/v3.1.0...v4.0.0-beta.2)

## v4.0.0-beta.1

Ensemble 4.0 separates how data arrives, what stays visible during refresh and which changes animate.

**Animation testing** — The [Swift 6.3.3 CI run](https://github.com/mtzaquia/ensemble/actions/runs/49764200765)
built successfully, but seven hosted tests missed expected list motion or transition frames.
All 224 tests passed locally on Swift 6.4.4. Check motion on your target OS before adopting the beta.

### Added

- Bind a fresh stream of plain values or Swift `Result` with `@ViewDataSource(stream:refresh:)`.
  Use `producer:` for a `ViewDataProducer` that owns loading and updates. Its `availability`
  defaults to `.unavailable`.
- Publish a value and a refresh error together with `.snapshot(value:error:)`. Both reach
  the view in one update, avoiding an intermediate presentation and animation.
- Choose a placeholder at runtime with `placeholder: enabled ? .value(rows) : .none`,
  including in `unwrapping:` calls. For optional data, `.value(nil)` passes a nil placeholder
  to the regular builder.
- Set `.asyncContentAnimations(phase:content:)` on a list to animate section insertion and
  removal independently of changes to visible rows. Use `.phaseTransition(_:)` to choose
  how a view appears and disappears outside a list.

### Changed

- `AsyncContent` keeps usable content visible during refresh and defaults to `retaining: .always`
  after failure. This can hide a failure builder and its retry button in calls that still compile.
- Stream refresh is explicit. Choose `.resubscribe` for a fresh subscription, `.disabled`
  for passive updates or `.perform` to refresh the active stream. A throwing action reports
  failure. Returning without an update preserves the previous outcome, including any error.
- Each mapped event returns one `ViewDataChange` or `nil` to skip it. Emit separate events
  for multiple or delayed changes. Producers can also emit `ViewDataChange` directly.
- `reload()` means `reload(.automatic)`, including batch reloads. A producer receives
  `.reload(.automatic)` even on first use or during startup and decides whether to share work.
- A newer `load(_:)`, a source update or `reset()` discards an older one-shot result or error.
  Cancelling the newer load cannot revive the older one. Callers still own task cancellation.
- Phase animations follow changes between hidden, placeholder, content and failure views.
  Content updates can animate even when the new value compares equal to the old one.

### Fixed

- Connecting a producer rechecks its cache so a reset between the first read and subscription
  clears a stale seed. Queued retries cannot start work on a replacement source.
- Disabled streams subscribe without entering loading and ignore reloads. Streams create their
  iterator before `.perform` runs so an iterator can register for immediate updates.
- With `.resubscribe`, a reload after an identity change can join the pending fetch before
  its first update. Repeated property reads reuse the stored refresh policy.
- `load(_:)` skips work for an already-cancelled caller. Writing presentation state no longer
  creates an observation dependency. An earlier load cannot settle a newer load started by an observer.
- Swift 6 consumers can synthesize equality and hashing outside the main actor for models
  containing `ViewDataAvailability` or `AsyncContentPlaceholder` when the payload supports them.

### Migration notes

- [Pin 4.0.0-beta.1](https://github.com/mtzaquia/ensemble/blob/v4.0.0-beta.1/README.md#install) and follow [Moving from Ensemble 3.1](docs/migrating-from-3.1.md).
  The package still requires Swift 6.3, iOS 17 or macOS 14.
- Replace loading and failure policies with [`placeholder:` and `retaining:`](docs/presentation-policies.md#migrate-existing-calls).
  Pass `retaining: .unlessFailure` to replace cached content with the failure view.
- Rename `make:` to `stream:` and replace `allowsReload:` with `refresh:`. Rename `updates:`
  to `producer:` and migrate `ViewDataLoadableSource` to [`ViewDataProducer`](docs/source-backed-data.md#migrate-a-v31-producer).
- Replace `ViewDataSink` and `ViewDataUpdate` with `ViewDataChange`. Move `receive:` to
  `map:` on streams and `viewDataReceive(_:into:)` to `viewDataChange(for:)` on producers.
- Replace `.phaseAnimation(_:)` and `latestValueRevision` with
  [`.asyncContentAnimations(phase:content:)`](docs/presentation-policies.md#migrate-existing-animations).
  Remove references to `ViewDataLatestValueRevision`.

[Full changelog](https://github.com/mtzaquia/ensemble/compare/v3.1.0...v4.0.0-beta.1)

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
