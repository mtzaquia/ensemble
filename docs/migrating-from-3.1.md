# Moving from Ensemble 3.1

Moving from [v3.1.0](https://github.com/mtzaquia/ensemble/tree/v3.1.0) to
[4.0.0-beta.4](../README.md#install) requires source changes. Pin the beta and check
that `Package.resolved` lists `4.0.0-beta.4` for `ensemble`. Start by checking
**what users see after a failed refresh**, even in views that still compile.

| Removed in 4.0 | Migration |
| --- | --- |
| `AsyncContentSource` | Receive `{ value, context in … }`. Use `context.isPlaceholder` for redaction, `context.isLoading` for progress, and `context.latestFailure` for a retained error. |
| `failure: { error, retry in … }` | Receive `failure: { failure in … }` and use `failure.error` and `failure.retry`. |
| `AsyncContentLoadingPolicy`, `AsyncContentFailurePolicy`, `AsyncContentFailureFallbackPolicy` and four initializers | Use [`placeholder:` and `retaining:`](presentation-policies.md#migrate-existing-calls). Update wrappers that expose these types too. |
| `@ViewDataSource(make:)` with or without `id:` | Rename `make:` to `stream:`. Choose a [refresh policy](#update-source-declarations). Keep `initial:` and convert `receive:` to `map:`. |
| `ViewDataLoadableSource` and `@ViewDataSource(updates:)` with or without `id:` | Rename `updates:` to `producer:`. Conform to [`ViewDataProducer`](source-backed-data.md#migrate-a-v31-producer) and move custom mapping into the producer. |
| `ViewDataSink` and `ViewDataUpdate` | Return one `ViewDataChange` or `nil` from `map:` or `viewDataChange(for:)`. Convert `.result(result)` to `ViewDataChange(result)`. |
| `.phaseAnimation(_:)`, `latestValueRevision` and `ViewDataLatestValueRevision` | [Configure phase and content animation](#separate-visibility-from-content-updates) on the container. |

The package still requires Swift tools 6.3, iOS 17 or macOS 14. The product is still
`Ensemble`. Existing `ViewData` ownership, passive reads, model lifetime, connection identity
and reload entry points carry over. Plain sequences need no additional conformance.

## Check existing calls first

### Update both builders

For regular and `unwrapping:` calls, change the second content parameter to `AsyncContentContext`
and the failure parameter to `AsyncContentFailure`. These changes also apply when updating
from beta.3. A content builder that ignores its second parameter can keep `{ value, _ in … }`.

Replace `source == .latest` with `context.isLatest`. This is true for a successful cache seed
and becomes false when a refresh starts, even if the same rows stay visible.

In 3.1 a failure builder replaced successful content after a failed refresh. With the new default
`retaining: .always`, usable content stays visible. Show the retry button alongside those rows
using [`context.latestFailure`](presentation-policies.md#show-a-failure-alongside-retained-content).

| Situation | 3.1 | 4.0 default |
| --- | --- | --- |
| First load fails, failure builder provided | Failure view | Failure view |
| Refresh fails, usable data and failure builder | Failure view | Retained content |
| Refresh fails, usable data and no failure builder | Retained content | Retained content |
| Refresh in progress with usable data | Retained content | Retained content |

To replace the rows on every failure, pass `retaining: .unlessFailure`.

```swift
AsyncContent(model.entries, retaining: .unlessFailure) { entries, _ in
  EntryRows(entries)
} failure: { failure in
  Text(failure.error.localizedDescription)
  if let retry = failure.retry { Button("Try again") { retry() } }
}
```

The same change applies to `unwrapping:`. A successful optional `nil` is a valid value
for the regular builder and leaves the unwrapping builder with no value to display.
An empty array is usable in either case.

For a skeleton, change `loading: .placeholder(rows)` to `placeholder: .value(rows)`.
Add `retaining: .unlessFailure` if the failure builder should replace cached rows.
For both regular and `unwrapping:` calls, use `placeholder: enabled ? .value(rows) : .none`
to choose the fallback at runtime. The 3.1 policy `loading: .hidden` also hid retained content.
In 4.0, `.none` leaves usable content visible during refresh. Migrate an intentional
`loading: .placeholder(nil)` on optional data to `placeholder: .value(nil)`.
See the [policy migration table](presentation-policies.md#migrate-existing-calls).

### Loading and source fixes

| Existing code | What changes on upgrade |
| --- | --- |
| `await data.load { … }` | An already-cancelled caller skips the operation and the loading phase. Cancellation during the loading notification can also prevent the operation from starting. |
| A `.perform` action that publishes immediately | Ensemble now creates the iterator first. Sources that register later still need buffering or replay. |
| A `.resubscribe` reload just after an identity switch | The first reload can join the new pending fetch before its first update, avoiding a second subscription. |
| A queued retry followed by a source change | The stale retry can no longer request work on the replacement source. |
| Repeated property reads | The macro reuses its stored data and evaluates the refresh policy on first access. Keep side effects out of configuration expressions. |
| Observation during a write | A write no longer creates a read dependency. An older load finishing cannot settle a newer loading transition started by an observer. |

**Overlapping loads have changed.** In 3.1, the last completion could overwrite a newer
result. In 4.0, [a one-shot load](sources-and-lifecycle.md#load-one-value) can publish only
while its loading state is current. A newer load, an accepted source update or `reset()`
discards the pending value or error. Cancelling a newer load never revives an older one.

If your app depends on merging every completion, coordinate those results upstream and
publish them through one source. `reset()` leaves tasks running and subscriptions connected.
Cancel obsolete tasks separately to save work.

### Check producer reloads at startup

In 3.1, `reload()` could start or join a producer’s initial request. In 4.0, `reload()` and
`reload(.automatic)` both send `.reload(.automatic)`. This also applies to `Ensemble.reload(...)`.
If the reload establishes the connection, it supplies the only request. If `.initial` has
already started, the producer receives both requests and decides whether to share work.

Remove `.task { await data.reload() }` when you only want `AsyncContent` to start the producer.
For model-only startup, call `data.connect()`. If your producer uses different cache policies
for startup and refresh, check the first request in each flow.
See [reload behavior](sources-and-lifecycle.md#reload-sources).

## Update source declarations

Choose the label by what the closure returns. A stream supplies a fresh subscription.
A producer also owns the cache and loading. If a producer conforms to `AsyncSequence`,
`producer:` uses its cache and load methods while `stream:` only iterates the sequence.

```swift
@ViewDataSource(stream: { (model: Self) in model.repository.events() }, refresh: .resubscribe)
var events: ViewData<[Event]>

@ViewDataSource(id: \Self.accountID, producer: { $0.store(for: $0.accountID) })
var entries: ViewData<[Entry]>
```

Keep any existing `id:` key path. Both forms accept a fixed source or an observable
`Equatable` identity.

Every `stream:` declaration requires `refresh:`. Remove `allowsReload:` and choose a policy.

| 3.1 stream declaration | 4.0 policy |
| --- | --- |
| No refresh action, reload enabled | `refresh: .resubscribe` |
| `refresh: { model, reason in … }`, reload enabled | `refresh: .perform { model, reason in … }` |
| `allowsReload: false`, with or without an action | `refresh: .disabled` |

**Disabled streams now always subscribe passively.** If a disabled stream previously entered
loading on connection, its factory still runs, but the phase stays empty or seeded until an
update arrives. There is no separate loading-on-connect option for disabled streams.

A `.perform` action may throw to report a failure. A normal return without an update preserves
the preceding state, including any error. Publish a successful stream update to clear the error.
A `producer:` declaration continues to use `viewDataLoad(_:)` without a refresh argument.

| What you have | 3.1 | 4.0 |
| --- | --- | --- |
| A single async request | `ViewData.load(_:)` | Keep it |
| A Swift `Result` stream | `make:` | Use `stream:` |
| A plain value stream | `make:` plus an adapter | Use `stream:`. Drop the adapter if it only forwards successes |
| A custom event stream | `make:` plus `receive:` | Use `stream:` with `map:`. Return a change or `nil` |
| A cache, stream and load policy together | `ViewDataLoadableSource` | Return a `ViewDataProducer` from `producer:` |
| One event containing a snapshot and a refresh error | Two sink calls exposed an intermediate value | Return `.snapshot(value:error:)` |

Both `stream:` and `producer:` handle plain values and Swift results directly. Only producers
apply `ViewDataChange` automatically. An explicit mapping overrides these defaults.
A plain sequence needs no cache or loading methods. No Continuum dependency is involved.

**When migrating a producer**, keep `viewDataUpdates()` and `viewDataLoad(_:)`.
Keep `availability` for a synchronous cache or omit it for `.unavailable`.
Move `viewDataUpdate(for:)` or `viewDataReceive(_:into:)` to `viewDataChange(for:)`.

**When migrating a sink**, return `.set(value)`, `.fail(error)`, `.reset` or
`ViewDataChange(result)`. Return `nil` to skip an element. Ensemble applies the change
after the mapping returns, so reads during mapping still see the previous presentation.
Emit separate source elements for delayed or multiple changes. Use one `.snapshot(value:error:)`
when the value and error belong together.

Version 3.1 read the cache once. Version 4.0 rechecks the original producer’s cache after
creating the first iterator, so a reset between first read and connection can clear a stale
seed. Later reloads rely on the stream. A `stream:` declaration still evaluates `initial:` once.

Remove the `receive:` argument when migrating an `updates:` declaration. Version 3.1 already ignored it.
See [producer migration](source-backed-data.md#migrate-a-v31-producer).

## Separate visibility from content updates

In 3.1, `.phaseAnimation(_:)` followed lifecycle changes. The new phase animation
follows changes between hidden, placeholder, content and failure presentations. Loading
over retained rows can change lifecycle without changing the visible presentation.

| Intent | Use on the enclosing list |
| --- | --- |
| Animate sections appearing and disappearing | `.asyncContentAnimations(phase: .default)` |
| Animate row changes within visible content | `.asyncContentAnimations(content: .default)` |
| Animate both | `.asyncContentAnimations(phase: .default, content: .default)` |

An omitted choice requests no animation. The caller or another section can still animate
the list. Simultaneous changes share one animation. When both choices request motion, `phase` wins. Use SwiftUI’s
`.animation(_:value:)` for details inside a row.

Outside a list, use `.phaseTransition(.opacity)` to choose the effect. An animation attached
to the transition controls that effect’s timing. See [timing and inheritance](presentation-policies.md#control-timing-and-inheritance).

Remove `.animation(..., value: data.latestValueRevision)` for these updates.
Ensemble no longer compares payloads. A write can animate even if the new value compares
equal to the old one. To animate only changes to a specific field, animate that field directly.

## Verify the upgrade

1. Exercise a failed first load and a failed refresh with cached data. Check where retry appears.
2. For `unwrapping:`, turn off a conditional placeholder. Verify that the view stays hidden
   during the first load and when refreshing a successful `nil`.
3. For a migrated producer, clear its cache between first read and connection. Confirm that
   a snapshot with an error produces a single presentation change.
4. Check section insertion and row reordering separately in the [sample app](../SampleApp/README.md#animated-reordering).
   Omit `UI_TESTING` when inspecting motion.

The [public consumer tests](../Tests/EnsembleConsumerTests) exercise 4.0 declarations and defaults. See the [release notes](../CHANGELOG.md) for the full change list.
