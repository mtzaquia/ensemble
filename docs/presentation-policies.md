# Presentation policies

`ViewData.phase` tells you what is happening. `ViewData.latestValue` tells you what data is
available to show. `AsyncContent` applies the policies you choose for each view.

| Phase | What `latestValue` can contain |
| --- | --- |
| `.empty` | No value yet, or the previous value was cleared. |
| `.loading` | A retained value while refreshing, or no value during an initial load. |
| `.success` | An available value, including an empty collection or a successful `nil`. |
| `.failure` | A retained value alongside the error, or no value. |

For example, a failed refresh can leave the last rows on screen. A retry changes the phase
to `.loading`. If it finishes without an update, the previous failure becomes current again.

## Resolve the rendered category

`AsyncContent` can show content, show a failure, or render nothing. It adds no layout container.
The content builder receives a value and an `AsyncContentContext` from the same snapshot.
Both regular and `unwrapping:` calls use the same context.

- `context.isPlaceholder` identifies a fallback supplied by the view. Use it for redaction.
- `context.isLatest` is true when the phase is `.success`, including a cached seed.
  During a refresh or after a failure, `latestValue` can still hold the same value
  while `isLatest` is false.
- `context.isLoading` tracks a load or refresh in progress. Use it for progress indicators.
- `context.latestFailure` carries the last unresolved error and its optional retry action
  together as an `AsyncContentFailure`. The failure builder receives that same type.

Placeholders are never stored in `ViewData.latestValue`. An empty collection is still a successful
value and belongs in the content builder.

### Choose loading behavior

The `placeholder:` argument takes an `AsyncContentPlaceholder<Value>`. Omit it or pass
`.none` to show nothing until there is content. Pass `.value(…)` to render skeletons
immediately. Both retention choices keep usable content visible during refresh.

```swift
AsyncContent(
  viewModel.entries,
  placeholder: .value(Entry.placeholders)
) { entries, context in
  EntryRows(entries)
    .redacted(reason: context.isPlaceholder ? .placeholder : [])
}
```

The placeholder participates in the first layout pass before a source starts. If a failure
view is already visible when retry begins, it stays in place until the next result arrives.

### Keep successful content visible throughout refresh

A placeholder is a fallback when no suitable successful value exists. It does not replace
retained content when a refresh starts, even when the request is slow. Both `load(_:)` and
`reload()` preserve the destination's latest successful value while changing its phase to loading.

Redact and disable only placeholders. Retained values are successful data and can stay
interactive during refresh or after a failure.

```swift
AsyncContent(
  viewModel.entries,
  placeholder: .value(Entry.placeholders)
) { entries, context in
  List {
    if entries.isEmpty {
      Text("No entries")
    }

    ForEach(entries) { entry in
      Button {
        viewModel.select(entry)
      } label: {
        EntryRow(entry: entry)
      }
      .redacted(reason: context.isPlaceholder ? .placeholder : [])
      .disabled(context.isPlaceholder)
      .accessibilityHidden(context.isPlaceholder)
    }
  }
}
```

A successfully loaded empty collection stays an empty state during refresh; it is not a reason to
show skeleton rows. With `unwrapping:`, a successful `nil` cannot supply content to the builder,
so an explicit placeholder can still be used while loading. See [Render optional values](#render-optional-values).

With a placeholder and the default retention, a typical refresh goes through these states.

| State | Builder value | `isPlaceholder` | `isLoading` | `latestFailure` |
| --- | --- | --- | --- | --- |
| Before the first load or after reset | Placeholder | true | false | nil |
| Initial load | Placeholder | true | true | nil |
| Success | New value | false | false | nil |
| Refresh, including a previous empty collection | Previous value | false | true | nil |
| Failed refresh | Previous value | false | false | Failure |
| Retry in progress | Previous value | false | true | Same failure |
| Successful retry | New value | false | false | nil |

Keep the same `ViewData` instance across refreshes and observed source changes. Reload the
existing source to keep the previous success available. When the connection identity changes,
`stream:` retains the last success and `producer:` replaces it with the new producer’s cache,
which can be unavailable. See [rebinding](source-backed-data.md#rebind-through-connection-identity).
Avoid resetting or supplying an artificial empty success merely because another request starts.
Use `reset()` when the old value is no longer suitable, such as when switching accounts. That
deliberate invalidation removes retention and restores the initial fallback immediately. Reset
discards pending one-shot results but leaves work running. Connected sources can still publish,
so cancel or supersede obsolete producers when switching accounts. See [Sources and lifecycle](sources-and-lifecycle.md#model-lifetime-and-reset).

Redacting on `context.isLoading` or an app-owned loading flag hides retained content
even though Ensemble still supplies it. Do not replace a retained empty result with placeholders
based on `entries.isEmpty`.

An optional refresh spinner or pagination indicator is separate from the retained content. A short,
cancellable presentation grace can suppress flashes of that additional indicator, but it should
not delay requests or results, postpone initial placeholders, or turn retained rows into skeletons.
For pagination, keep existing rows interactive and place any loading feedback in a separate region.
Ensemble does not impose a feedback delay or a minimum spinner duration.

The sample app's [Cached refresh scenario](../SampleApp/README.md#cached-refresh) demonstrates fast,
slow, and manually completed refreshes, retained empty results, failure, and explicit invalidation.

### Choose failure behavior

Use `retaining:` to decide whether an error should replace successful content in this view.
Both choices leave the stored value in `ViewData` intact.

| Situation | `.always` | `.unlessFailure` |
| --- | --- | --- |
| Loading without usable content | Placeholder or nothing | Placeholder or nothing |
| Failure without usable content | Failure view or nothing | Failure view or nothing |
| Loading with usable content | Retained content | Retained content |
| Failure with usable content | Retained content | Failure view or nothing |

The new initializers default to `.always`, with or without a placeholder or failure builder. The failure
builder still handles a failed first load when there is no usable value. If a refresh fails,
the view keeps the last usable value and `ViewData.phase` reports the failure.

### Show a failure alongside retained content

Read `context.latestFailure` inside the content builder to offer recovery without hiding the
previous result. The same failure view can handle the first load when there is no usable value.

```swift
AsyncContent(viewModel.entries) { entries, context in
  EntryRows(entries)
  if let failure = context.latestFailure {
    FailureNotice(failure: failure)
      .disabled(context.isLoading)
  }
} failure: { failure in
  FailureNotice(failure: failure)
}

struct FailureNotice: View {
  let failure: AsyncContentFailure

  var body: some View {
    Text(failure.error.localizedDescription)
    if let retry = failure.retry {
      Button("Try again") { retry() }
    }
  }
}
```

Retry keeps the failure available while the request runs. A silent refresh preserves it.
A new error replaces it, and success or `reset()` clears it. A snapshot can supply both a value
and a failure in one update. One-shot data and streams with disabled reload have no retry action.

### Replace content on failure

Choose `.unlessFailure` when an error should replace the previous result.

```swift
AsyncContent(
  viewModel.profile,
  placeholder: .value(Profile.placeholder),
  retaining: .unlessFailure
) { profile, context in
  ProfileCard(profile)
    .redacted(reason: context.isPlaceholder ? .placeholder : [])
} failure: { failure in
  ContentUnavailableView {
    Text("Profile unavailable")
  } description: {
    Text(failure.error.localizedDescription)
  } actions: {
    if let retry = failure.retry {
      Button("Try again") {
        retry()
      }
    }
  }
}
```

Connected sources that support reload supply an optional retry action. It uses
the binding's [reload behavior](sources-and-lifecycle.md#reload-sources).

### Migrate existing calls

**Behavior change since v3.1.** By default, `AsyncContent` keeps usable content after a failed
refresh, so a retry button inside the failure builder stays hidden. Add
`retaining: .unlessFailure` to show the error and retry button on every failure.
This applies to both regular and `unwrapping:` calls.

Version 4.0 removes the `loading:` and `failure:` policy arguments. The trailing
`failure:` view builder now takes a single `AsyncContentFailure` with `error` and optional `retry`.

| v3.1 arguments | 4.0 arguments |
| --- | --- |
| No policies or just `loading: .retained`, with a failure builder | `retaining: .unlessFailure` |
| `loading: .retained` without a failure builder | Omit the argument |
| `loading: .placeholder(value)` without a failure builder | `placeholder: .value(value)` |
| `loading: enabled ? .placeholder(value) : .hidden` | `placeholder: enabled ? .value(value) : .none` controls the fallback. A retained value stays visible during refresh. |
| `loading: .placeholder(value), failure: .retained` | `placeholder: .value(value)` |
| `loading: .placeholder(value)` with a failure builder | `placeholder: .value(value), retaining: .unlessFailure` |
| `failure: .retained` | `retaining: .always` |
| `failure: .failureContent` with a builder or `failure: .hidden` without one | `retaining: .unlessFailure` |

There is no direct replacement for `loading: .hidden` during refresh. For a section that
should only show the latest successful result, use `retaining: .unlessFailure` and wrap
the section in `if !context.isLoading` inside the content builder. Omit the placeholder.

## Render optional values

For `ViewData<Value?>`, the regular builder receives `Value?`, including a successful `nil`.
Pass `placeholder: .value(nil)` to call that builder with `nil` and `context.isPlaceholder == true`.
Pass `.none` or omit the argument to skip the placeholder.

Use `unwrapping:` to give the builder a non-optional value. Both forms let you choose
the fallback at runtime with a single builder.

```swift
AsyncContent(
  unwrapping: viewModel.profile,
  placeholder: viewModel.isProfileEnabled ? .value(.placeholder) : .none
) { profile, context in
  ProfileCard(profile: profile, context: context)
} failure: { failure in
  Text(failure.error.localizedDescription)
}
```

The outer `.none` always disables the placeholder. For a builder that takes an enum
such as `Status`, `.value(.none)` supplies `Status.none`. If the builder takes `Status?`,
write `.value(Status.none)` to distinguish the domain case from `.value(nil)`.

With the default `.always`, a failed refresh keeps the last non-`nil` profile visible if it
is still the latest value. A successful `nil` clears the visible profile and leaves the phase
at `.success`. With the placeholder disabled, the card stays hidden during initial loading
and each refresh after a successful `nil`. If that refresh fails, the failure builder appears
because there is no profile to retain. Pass `retaining: .unlessFailure` to
show the failure view even when a profile is available.

Inspect `phase` for lifecycle and `latestValue` for successful-result availability.
`.available(nil)` means the source succeeded with no domain value; `.unavailable` means no
successful result is retained.

## Own animation at the right boundary

Apply `asyncContentAnimations(phase:content:)` to the view that owns the layout.
The two choices default to `nil`. Ensemble supplies no animation on first render.

- **Phase** covers a switch between hidden, placeholder, real content and failure views.
  A successful `nil` from `unwrapping:` can remove visible content even though the data's
  lifecycle phase stays at `.success`.
- **Content** covers a value written while real content stays visible. Latest and retained
  values share identity. Starting a refresh with retained rows requests no animation.
  A new value that reorders those rows uses the content animation.

A single update that both supplies a value and changes the presentation uses the phase choice.
For example, the first nonempty result replacing a placeholder uses phase. Inserting the first
row into an already presented successful empty collection uses content.

### Animate a list

Put the modifier on the `List` that lays out the rows. Give each row a stable ID across updates.

```swift
List {
  AsyncContent(viewModel.pinned) { entries, _ in
    Section("Pinned") {
      ForEach(entries) { entry in EntryRow(entry: entry) }
    }
  }

  AsyncContent(viewModel.recent) { entries, _ in
    Section("Recent") {
      ForEach(entries) { entry in EntryRow(entry: entry) }
    }
  }
}
.asyncContentAnimations(phase: .default, content: .default)
```

| Desired list behavior | Modifier on the list |
| --- | --- |
| Let the caller control all motion | Omit the modifier |
| Animate entire regions appearing or disappearing | `.asyncContentAnimations(phase: .default)` |
| Animate changes to rows in existing regions | `.asyncContentAnimations(content: .default)` |
| Animate both | `.asyncContentAnimations(phase: .default, content: .default)` |

The list shares one animation for changes SwiftUI renders together. If Pinned appears as
Recent reorders, both can move even with only one choice enabled. If both request an
animation, `phase` wins regardless of write order. SwiftUI controls native list timing.

For a detail inside a row, use SwiftUI's `.animation(.snappy, value: entry.isFavorite)`
on the view that draws the detail. Use separate containers for independent structural
animations. An ancestor that inserts or removes an entire `AsyncContent` controls that change.

If a row presents a sheet, apply `.asyncContentAnimations(phase:content:)` inside the sheet
to animate its content. A separate hosting controller that copies the list’s environment
also keeps receiving data updates. Give it its own modifier to animate those changes.

### Choose a transition outside a list

Apply the modifier to each card for independent animations. The nearest configuration
replaces both inherited choices. Use `.asyncContentAnimations()` to clear them for a subtree.
Set the insertion and removal effect independently of the timing for changes within the card.

```swift
AsyncContent(viewModel.profile, placeholder: .value(Profile.placeholder)) { profile, context in
  ProfileCard(profile: profile, context: context)
} failure: { failure in
  Text(failure.error.localizedDescription)
}
.phaseTransition(.opacity)
.asyncContentAnimations(phase: .easeInOut, content: .snappy)
```

The placeholder fades into the card. Later edits to the visible card use `.snappy`. An initial
failure fades in the error view. A failed refresh keeps the card by default. Use
`retaining: .unlessFailure` to transition to the error view instead.

Without an explicit transition the placeholder and real value share the same content subtree.
Setting a transition gives the placeholder a separate identity, so its local view state ends
when real content appears. Latest and retained content still share state. Set
`.phaseTransition(nil)` to clear an inherited transition. Changing whether a transition is
installed can recreate the subtree.

### Control timing and inheritance

```swift
.phaseTransition(.opacity.animation(.snappy))
.asyncContentAnimations(phase: .easeInOut, content: .linear)
```

Here the fade uses `.snappy`, other animatable changes in the phase transaction use
`.easeInOut`, and later updates to visible content use `.linear`. A plain `.opacity` uses
the phase transaction. An explicit `.opacity.animation(nil)` makes the fade immediate.

A `nil` animation means Ensemble supplies no animation for that choice. A caller's
`withAnimation` or a transition's own animation can still animate the change.
To suppress animation for a synchronous update, disable it on that update's SwiftUI transaction.

```swift
var transaction = Transaction(animation: nil)
transaction.disablesAnimations = true
withTransaction(transaction) {
  viewModel.entries.reset()
}
```

This applies to the synchronous reset. A later asynchronous result has its own transaction.
When a producer receives a value and a refresh error together, return one
`.snapshot(value:error:)`. Splitting one snapshot into two writes can give the native
list an intermediate transaction and cause a jump.

### Migrate existing animations

Remove `.animation(..., value: data.latestValueRevision)` from the list and replace the old
`.phaseAnimation(...)` with one `.asyncContentAnimations(phase:content:)` on the list.
Version 4.0 removes both the revision and the lifecycle animation modifier.

| Previous intent | Replacement |
| --- | --- |
| Animate appearances, disappearances and placeholder replacement | `.asyncContentAnimations(phase: .default)` |
| Animate reorders, including retained refreshes | `.asyncContentAnimations(content: .default)` |
| Observe every lifecycle change, including loading over retained rows | Use `data.phase.kind` on the view that displays lifecycle state |
| Animate only changes in a particular field | Use SwiftUI's `.animation(_:value:)` on that field's view |

In 3.1, the phase modifier followed the data lifecycle and the revision compared whole values.
In 4.0, phase animation follows visible presentation. Ensemble does not compare payloads,
require `Equatable`, or force replacement of rows with stable IDs.

## Compose independent regions

Place separate `AsyncContent` values in a shared container when regions resolve independently:

```swift
List {
  AsyncContent(viewModel.activity) { activity, context in
    ActivitySection(activity: activity, context: context)
  }

  AsyncContent(viewModel.account) { account, context in
    AccountSection(account: account, context: context)
  }
}
```

The list stays mounted while each region resolves its own presentation. Apply
`.asyncContentAnimations(phase:content:)` to the list to animate structural changes across
both sections.

Keep a region's source badge in the same content builder when possible, as the Cached refresh
sample does. Separate `AsyncContent` instances resolve their own policies; a badge describing
another instance must match its loading and failure rules, including whether it has a failure
builder. Otherwise the badge can report placeholders during retry while the actual region still
shows its previous failure.

Next: [Getting started](getting-started.md) · [Sources and lifecycle](sources-and-lifecycle.md)
