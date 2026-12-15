# Moving from Ensemble 3.1

This guide compares [v3.1.0](https://github.com/mtzaquia/ensemble/tree/v3.1.0) with the
unreleased 3.x changes. Start by checking **what users see after a failed refresh**.
You can migrate source declarations and animations independently.

The package still requires Swift tools 6.3, iOS 17 or macOS 14. The product is still
`Ensemble`. Existing `ViewData` ownership, passive reads, model lifetime, connection identity
and reload entry points carry over. No new dependency or producer conformance is required.

## Check existing calls first

### A retry button can disappear

In 3.1 a failure builder replaced successful content after a failed refresh. A call with
only content and failure builders now selects a new initializer with `retaining: .always`.
That call compiles without a deprecation warning. When usable data remains, the content
stays visible and the failure builder, including any retry button inside it, stays hidden.
The error is still available through `data.phase`.

| Situation | 3.1 | Current default |
| --- | --- | --- |
| First load fails, failure builder provided | Failure view | Failure view |
| Refresh fails, usable data and failure builder | Failure view | Retained content |
| Refresh fails, usable data and no failure builder | Retained content | Retained content |
| Refresh in progress with usable data | Retained content | Retained content |

To keep the previous failure view, change just the initializer.

```swift
AsyncContent(model.entries, retaining: .unlessFailure) { entries, _ in
  EntryRows(entries)
} failure: { error, retry in
  Text(error.localizedDescription)
  if let retry { Button("Try again") { retry() } }
}
```

The same change applies to `unwrapping:`. A successful optional `nil` is a valid value
for the regular builder and leaves the unwrapping builder with no value to display.
An empty array is usable in either case.

Calls passing `loading:` or a `failure:` **policy** keep their original defaults through four
deprecated initializers. The policy enums themselves remain available. For a skeleton, move
`loading: .placeholder(rows)` to `placeholder: rows` and add `retaining: .unlessFailure` if
the failure builder should replace cached rows. There is no direct equivalent for
`loading: .hidden` during refresh. See the [policy migration table](presentation-policies.md#migrate-existing-calls).

### Loading and source fixes

| Existing code | What changes on upgrade |
| --- | --- |
| `await data.load { … }` | An already-cancelled caller skips the operation and the loading phase. Cancellation during the loading notification can also prevent the operation from starting. |
| Hot source with `allowsReload: false` | Connection subscribes without entering loading. Cold sources still start their work. Explicit reload and retry stay disabled. |
| A hot `refresh:` that publishes immediately | Ensemble now creates the iterator first. Sources that register later still need buffering or replay. |
| A cold reload just after an identity switch | The first reload can join the new pending fetch before its first update, avoiding a second subscription. |
| A queued retry followed by a source change | The stale retry can no longer request work on the replacement source. |
| Repeated property reads | The macro reuses its stored data and evaluates `allowsReload` on first access. Keep side effects out of configuration expressions. |
| Observation during a write | A write no longer creates a read dependency. An older load finishing cannot settle a newer loading transition started by an observer. |

Overlapping results still apply in arrival order. Cancel obsolete work when order matters.
`reset()` still clears presentation without cancelling a task or disconnecting a source.
Bare `reload()` can join producer startup. An explicit `reload(.automatic)` or
`reload(.userInitiated)` requests a refresh. See [reload behavior](sources-and-lifecycle.md#reload-sources).

## Simplify a source when useful

| What you have | 3.1 | Current choice |
| --- | --- | --- |
| A single async request | `ViewData.load(_:)` | Keep it |
| A Swift `Result` stream | `make:` | Keep it |
| A plain value stream | `make:` plus an adapter | Drop the adapter if it only forwards successes |
| A custom event stream | `make:` plus `receive:` | Keep the adapter. Use `sink.set(value)`, `sink.fail(error)` or `sink.reset()` |
| A cache, stream and load policy together | `ViewDataLoadableSource` | Migrate to `ViewDataProducer` and keep the `updates:` call |
| One event containing a snapshot and a refresh error | Two sink calls exposed an intermediate value | Use `sink.replace(value:error:)` or stream a `ViewDataChange.snapshot` |

Both `make:` and `ViewDataProducer` handle plain values, Swift results and `ViewDataChange`
directly. A custom receiver owns the mapping when supplied. A plain sequence needs no
cache or loading methods. No Continuum dependency is involved.

**When migrating a producer**, keep `availability`, `viewDataUpdates()` and `viewDataLoad(_:)`.
Move any custom `viewDataUpdate(for:)` mapping to `viewDataReceive(_:into:)`. The separate
`ViewDataChange` enum adds `.snapshot` without changing exhaustive switches over the old
`ViewDataUpdate` enum. Forward a change with `sink.apply(change)`. Only the
`sink.receive` overload taking `ViewDataUpdate` is deprecated. Swift results still use `sink.receive(result)`.

The original producer reads its cache once. The new producer rechecks its original cache after
creating the first iterator, so a reset between first read and connection can clear a stale
seed. Later reloads rely on the stream. A `make:` declaration still evaluates `initial:` once.

Both keyed and fixed legacy `updates:` declarations remain callable through deprecated
overloads. Their old `receive:` argument was already ignored in 3.1. Remove it when migrating.
See [producer migration](source-backed-data.md#migrate-a-v31-producer).

## Separate visibility from content updates

The deprecated `.phaseAnimation(_:)` follows lifecycle changes. The new phase animation
follows changes between hidden, placeholder, content and failure presentations. Loading
over retained rows can change lifecycle without changing the visible presentation.

| Intent | Use on the enclosing list |
| --- | --- |
| Animate sections appearing and disappearing | `.asyncContentAnimations(phase: .default)` |
| Animate row changes within visible content | `.asyncContentAnimations(content: .default)` |
| Animate both | `.asyncContentAnimations(phase: .default, content: .default)` |

An omitted choice preserves the caller’s animation. The nearest configuration replaces
both choices. SwiftUI controls native list motion, so neighboring rows can still move.
Outside a list, use `.phaseTransition(.opacity)` to choose the effect. An animation attached
to the transition controls that effect’s timing. See [timing and inheritance](presentation-policies.md#control-timing-and-inheritance).

Remove `.animation(..., value: data.latestValueRevision)` for these updates.
`latestValueRevision` and `ViewDataLatestValueRevision` are deprecated. The compatibility
path starts comparing values only after the first revision read. The new modifiers avoid
whole-value equality checks. For a specific field, animate that field directly.

## Verify the upgrade

1. Exercise a failed first load and a failed refresh with cached data. Check where retry appears.
2. For a migrated producer, clear its cache between first read and connection. Confirm that
   a snapshot with an error produces a single presentation change.
3. Check section insertion and row reordering separately in the [sample app](../SampleApp/README.md#animated-reordering).
   Omit `UI_TESTING` when inspecting motion.

The [public consumer tests](../Tests/EnsembleConsumerTests) compile representative 3.1 calls
and exercise the current defaults. See the [release notes](../CHANGELOG.md#unreleased) for the full change list.
