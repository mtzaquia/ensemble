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
The content builder receives an `AsyncContentSource` that identifies the value it was given.

- `.latest` is the current successful value.
- `.retained` is a successful value shown during loading or failure.
- `.placeholder` is a fallback provided by the view.

Placeholders are never stored in `ViewData.latestValue`. An empty collection is still a successful
value and belongs in the content builder.

### Choose loading behavior

The development branch adds `placeholder:` and `retaining:`. Both keep renderable content
visible during refresh. For a first load, omit the placeholder to show nothing or supply
a value to render skeletons immediately.

```swift
AsyncContent(
  viewModel.entries,
  placeholder: Entry.placeholders
) { entries, source in
  EntryRows(entries)
    .redacted(reason: source == .placeholder ? .placeholder : [])
}
```

The placeholder participates in the first layout pass before a source starts. If a failure
view is already visible when retry begins, it stays in place until the next result arrives.

### Keep successful content visible throughout refresh

A placeholder is a fallback when no suitable successful value exists. It does not replace
retained content when a refresh starts, even when the request is slow. Both `load(_:)` and
`reload()` preserve the destination's latest successful value while changing its phase to loading.

Redact and disable only content whose `source` is `.placeholder`. A `.retained` value is real,
successful data and can remain readable and interactive during refresh or recoverable failure:

```swift
AsyncContent(
  viewModel.entries,
  placeholder: Entry.placeholders
) { entries, source in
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
      .redacted(reason: source == .placeholder ? .placeholder : [])
      .disabled(source == .placeholder)
      .accessibilityHidden(source == .placeholder)
    }
  }
}
```

A successfully loaded empty collection stays an empty state during refresh; it is not a reason to
show skeleton rows. With `unwrapping:`, a successful `nil` cannot supply content to the builder,
so an explicit placeholder can still be used while loading. See [Render optional values](#render-optional-values).

| Situation with `placeholder:` | Builder input |
| --- | --- |
| Before the first result, including the first layout pass | Supplied placeholder, `.placeholder` |
| Refresh with a previous successful value, for the entire request | Previous value, `.retained` |
| Refresh with a previous successful empty collection | Empty collection, `.retained` |
| New successful result | New value, `.latest` |
| Explicit reset with no subsequent result | Supplied placeholder, `.placeholder` |

Keep the same `ViewData` instance across refreshes and observed source changes. Reload the existing
source or change its declared connection identity to rebind while keeping successful model
data available. Do not call `reset()` or supply an artificial empty success merely because another
request starts. See [Source-backed data](source-backed-data.md#rebind-through-connection-identity).
Use `reset()` when the old value is no longer suitable, such as when switching accounts. That
deliberate invalidation removes retention and restores the initial fallback immediately. Reset
does not cancel work; cancel or supersede obsolete producers so they cannot repopulate the destination
with an invalid value. See [Sources and lifecycle](sources-and-lifecycle.md#model-lifetime-and-reset).

If useful data appears to disappear on refresh, inspect the builder too: redacting on
`phase.kind == .loading`, `source != .latest`, or an app-owned loading flag hides retained content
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

Choose `.unlessFailure` when an error should replace the previous result.

```swift
AsyncContent(
  viewModel.profile,
  placeholder: Profile.placeholder,
  retaining: .unlessFailure
) { profile, source in
  ProfileCard(profile)
    .redacted(reason: source == .placeholder ? .placeholder : [])
} failure: { error, retry in
  ContentUnavailableView {
    Text("Profile unavailable")
  } description: {
    Text(error.localizedDescription)
  } actions: {
    if let retry {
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

**Behavior change since v3.1.** A call with just content and failure builders now selects
the new initializer. It keeps usable content after a failed refresh, so a retry button inside
the failure builder stays hidden. Add `retaining: .unlessFailure` to show the error and retry
button on every failure. This applies to both regular and `unwrapping:` calls.

Passing `loading:` or a `failure:` policy selects a deprecated initializer. These four
initializers keep their v3.1 defaults. With a failure builder they replace content on failure.
Without one they retain usable content. Explicit policy choices still take precedence.

| v3.1 arguments | Arguments that preserve v3.1 behavior |
| --- | --- |
| No policies, with a failure builder | `retaining: .unlessFailure` |
| `loading: .placeholder(value), failure: .retained` | `placeholder: value` |
| `loading: .placeholder(value)` with a failure builder | `placeholder: value, retaining: .unlessFailure` |
| `failure: .retained` | `retaining: .always` |
| `failure: .failureContent` with a builder or `failure: .hidden` without one | `retaining: .unlessFailure` |

There is no direct replacement for `loading: .hidden` during refresh. For a section that
should only show the latest successful result, use `retaining: .unlessFailure` and wrap
the section in `if source == .latest` inside the content builder.

## Render optional values

The standard initializer preserves the domain type. For `ViewData<Value?>`, its builder therefore
receives `Value?`, including a successful `nil`.

Use `unwrapping:` to give the builder a non-optional value. You can omit either the placeholder
or the failure builder, or both.

```swift
AsyncContent(
  unwrapping: viewModel.profile,
  placeholder: Profile.placeholder
) { profile, source in
  ProfileCard(profile: profile, source: source)
} failure: { error, _ in
  Text(error.localizedDescription)
}
```

With the default `.always`, a failed refresh keeps the last non-`nil` profile visible if it
is still the latest value. A successful `nil` clears the visible profile and leaves the phase
at `.success`. The next refresh can show the placeholder. If that refresh fails, the failure
builder appears because there is no profile to retain. Pass `retaining: .unlessFailure` to
show the failure view even when a profile is available.

Inspect `phase` for lifecycle and `latestValue` for successful-result availability.
`.available(nil)` means the source succeeded with no domain value; `.unavailable` means no
successful result is retained.

## Own animation at the right boundary

Phase changes and same-phase value updates have separate animation boundaries. Policy-driven
insertion and removal are phase changes too: hidden loading content becoming visible on success
uses the phase animation. When an ancestor independently inserts or removes the entire
`AsyncContent` instance, that ancestor owns the transaction.

### Opt into internal phase animation

Use `.phaseAnimation(_:)` to animate changes between the underlying data's empty, loading,
successful, and failed phases. No phase animation is supplied by default, preserving existing
placeholder-to-content behavior:

```swift
AsyncContent(
  viewModel.entries,
  placeholder: Entry.placeholders,
  retaining: .unlessFailure
) { entries, source in
  EntryRows(entries)
    .redacted(reason: source == .placeholder ? .placeholder : [])
} failure: { error, _ in
  Text(error.localizedDescription)
}
.phaseAnimation(.snappy)
```

The initial presentation does not receive a phase animation. Later phase changes—including
placeholder-to-success, success-to-loading with retained content, and failure recovery—receive
the configured animation inside this AsyncContent. Policy-selected rendering and lifecycle remain
distinct: a loading phase can still render retained rows, and retry can keep failure content
visible while the phase is loading.

The modifier is available on any `View`. Its configuration cascades through the environment to
descendant `AsyncContent` instances, including nested instances. Apply it directly to one instance
or to an enclosing container to configure a region:

```swift
VStack {
  AsyncContent(viewModel.profile) { profile, _ in
    ProfileSummary(profile)
  }
  AsyncContent(viewModel.entries) { entries, _ in
    EntryRows(entries)
  }
  .phaseAnimation(nil)
}
.phaseAnimation(.snappy)
```

Here the profile inherits `.snappy`; the entries clear that phase-animation configuration. The
nearest modifier wins, following normal SwiftUI environment precedence. Each instance supplies
an animated transaction only when its own phase changes. The presentation update is forwarded in
that transaction before the surrounding container performs its structural diff. A `List` can
therefore animate phase-driven insertions and removals without its own `.animation` modifier.
Rendered descendants can animate too. The container may reposition neighboring rows as it reflows;
unrelated presentation updates are not wrapped in that instance's phase-animation transaction.

A non-`nil` phase animation replaces the inherited animation for the presentation update when the
phase changes, including when that update inserts, removes, or replaces rendered views. Passing
`.phaseAnimation(nil)` supplies no phase animation and leaves the inherited transaction intact.
An explicit `nil` overrides inherited phase-animation configuration; it does not strip an animation
already supplied by an ancestor's transaction.
Updates within the same phase, including success-to-success value replacement, receive no phase
animation and preserve their inherited transaction.

This modifier preserves the existing content subtree identity and adds no layout container. It
does not choose a visual transition effect; SwiftUI `.transition` and `.contentTransition`
modifiers remain owned by the views that support them.

The former `transitionAnimation` initializer parameter has been removed. To migrate an explicit
animation, apply `.phaseAnimation(animation)` to the instance instead. Unlike the former parameter,
the modifier also covers placeholder replacement and phase changes that keep the rendering category
unchanged. Omitting it supplies no local animation, including for hidden/content/failure changes.

### Animate updates within successful content

The consumer owns successful-value animation because it knows the relevant identity and domain
fields. Attach array-replacement animation to the container that performs layout:

```swift
List {
  AsyncContent(viewModel.entries) { entries, _ in
    ForEach(entries) { entry in
      EntryRow(entry: entry)
        .animation(.snappy, value: entry.amount)
    }
  }
}
.animation(.snappy, value: viewModel.entries.latestValueRevision)
```

The first read enables equality checks. The revision advances when an available value replaces
an unequal available value, even when a snapshot also reports a refresh error. Equal `Equatable`
replacements retain the new instance without advancing. Non-`Equatable` replacements count as
changes. First availability, reset, phase changes alone, and retry changes leave the revision
unchanged. Values from different `ViewData` instances compare unequal.

`latestValueRevision` follows whole-value equality. To animate insertion, removal, and
reordering based on stable IDs, derive an ID array from `latestValue` and use it as the animation
key on the enclosing layout container. In a `List`, the container performs the structural diff.
A key derived directly from availability can also change on first success and reset. Use the
revision when those transitions should follow the separate phase-animation policy.

Use `phase.kind` separately when a larger view should respond to lifecycle rather than data.

## Compose independent regions

Place separate `AsyncContent` values in a shared container when regions resolve independently:

```swift
List {
  AsyncContent(viewModel.activity) { activity, source in
    ActivitySection(activity: activity, source: source)
  }

  AsyncContent(viewModel.account) { account, source in
    AccountSection(account: account, source: source)
  }
}
```

The container remains mounted while each region resolves its own category and animation boundary.

Keep a region's source badge in the same content builder when possible, as the Cached refresh
sample does. Separate `AsyncContent` instances resolve their own policies; a badge describing
another instance must match its loading and failure rules, including whether it has a failure
builder. Otherwise the badge can report placeholders during retry while the actual region still
shows its previous failure.

Next: [Getting started](getting-started.md) · [Sources and lifecycle](sources-and-lifecycle.md)
