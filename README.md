# 👯 Ensemble

[![Tests](https://github.com/mtzaquia/ensemble/actions/workflows/tests.yml/badge.svg?branch=main)](https://github.com/mtzaquia/ensemble/actions/workflows/tests.yml)
[![Swift 6.3](https://img.shields.io/badge/Swift-6.3-orange.svg)](https://www.swift.org/)
[![iOS 17+](https://img.shields.io/badge/iOS-17%2B-blue.svg)](https://github.com/mtzaquia/ensemble/blob/main/Package.swift)
![Class B](https://img.shields.io/badge/class-B-silver)

<a href="https://www.buymeacoffee.com/mtzaquia" target="_blank"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy Me a Coffee" style="height: 30px !important;" ></a>

`Ensemble` is a SwiftUI presentation-state library for composing self-contained, reloadable
features.

A `ViewData` value remembers successful data and its current lifecycle phase. Declare its source
with `@ViewDataSource`. `AsyncContent` connects it for the model’s lifetime. An optional `id` key
path selects when to rebuild the source while preserving the same `ViewData` instance.
One-shot operations use `await entries.load(...)` on ordinary `ViewData`.

- Seed presentation state immediately, load one value, or bind a stream of updates.
- Distinguish not-yet-loaded, loaded-but-empty, and reset observable state.
- Keep useful data visible while a refresh is loading or fails.
- Recover after a failure without terminating the stream.
- Choose how each stream refreshes, including observation without reload or retry.
- Animate presentation changes independently of updates to visible content.

```swift
AsyncContent(viewModel.entries) { entries, _ in
  List(entries) { entry in
    EntryRow(entry: entry)
  }
}
```

## Install

These guides cover [Ensemble 4.0.0-beta.4](CHANGELOG.md#v400-beta4). The beta requires
Swift 6.3 or later and supports iOS 17+ and macOS 14+. For the stable release, use the
[3.1 installation instructions and guides](https://github.com/mtzaquia/ensemble/tree/v3.1.0#readme).

In Xcode, add `https://github.com/mtzaquia/ensemble.git` as a package dependency.
Choose **Exact Version** and enter `4.0.0-beta.4`. In `Package.swift`, pin the same version.

```swift
dependencies: [
  .package(url: "https://github.com/mtzaquia/ensemble.git", exact: "4.0.0-beta.4"),
]
```

Add the `Ensemble` product to your target and `import Ensemble`. In a Swift package,
use `.product(name: "Ensemble", package: "ensemble")` in the target’s dependencies.
Source properties use the `EnsembleMacros` compiler plugin. Approve Xcode’s macro trust
prompt and configure macro trust for unattended builds.

**Upgrading from 3.1?** Follow the [migration guide](docs/migrating-from-3.1.md) to
update builders, source declarations, placeholders and animations. By default, `AsyncContent`
keeps usable content visible after a failed refresh. Use `context.latestFailure` to show a
retry button alongside that content.

## Five-minute start

Declare a synchronous seed and a lazy source beside the presentation property:

```swift
import Ensemble

struct Entry: Identifiable, Sendable {
  let id: Int
  let title: String
}

enum EntryFailure: Error, Sendable {
  case unavailable
}

@MainActor
final class EntriesUseCase {
  let cachedEntries = [Entry(id: 1, title: "Cached entry")]

  func values() -> AsyncStream<Result<[Entry], EntryFailure>> {
    AsyncStream { continuation in
      continuation.yield(.success([Entry(id: 1, title: "The latest value")]))
      continuation.finish()
    }
  }
}

@MainActor
final class EntriesViewModel {
  let useCase: EntriesUseCase

  @ViewDataSource(
    initial: { (model: Self) in .available(model.useCase.cachedEntries) },
    stream: { model in model.useCase.values() },
    refresh: .resubscribe
  )
  var entries: ViewData<[Entry]>

  init(useCase: EntriesUseCase) {
    self.useCase = useCase
  }
}
```

The seed is immediately available. Creating the model starts no source work. Render the property
directly; source-backed data connects automatically even when the initial content is hidden:

```swift
import SwiftUI

struct EntriesView: View {
  @State private var viewModel: EntriesViewModel

  init(useCase: EntriesUseCase) {
    _viewModel = State(initialValue: EntriesViewModel(useCase: useCase))
  }

  var body: some View {
    List {
      AsyncContent(viewModel.entries) { entries, _ in
        ForEach(entries) { entry in
          Text(entry.title)
        }
      }
    }
  }
}
```

## Choose how data arrives

| What your app already has | Where to start |
| --- | --- |
| One async operation | Keep a `ViewData<Value>()` and [call `await data.load { try await fetch() }`](docs/sources-and-lifecycle.md#load-one-value). |
| A stream of values or Swift `Result` | Return a fresh subscription from [`stream:`](docs/source-backed-data.md#declare-the-source-once). |
| A stream of custom events | Add [`map:`](docs/source-backed-data.md#adapt-source-specific-updates) to `stream:`. Return one change or `nil` to skip an event. |
| An object that manages subscriptions and loading | Return a [`ViewDataProducer`](docs/source-backed-data.md#loadable-sources) from `producer:`. Its cache is optional. |

A one-shot `load` can publish only while its loading state is current. Starting a newer load,
receiving a source update or calling `reset()` discards the older value or error. Cancel the
caller's task if you also want to stop the work.

For custom events, `map:` on a stream and `viewDataChange(for:)` on a producer return
the same [`ViewDataChange`](docs/source-backed-data.md#handle-updates). Use `.set(value)`,
`.fail(error)` or `.reset`. Return `.snapshot(value:error:)` to update both together.

Every `stream:` declaration requires a [refresh policy](docs/sources-and-lifecycle.md#reload-sources).

| Choose | When |
| --- | --- |
| `refresh: .resubscribe` | A fresh subscription starts a finite request. |
| `refresh: .disabled` | You only observe updates. Reload does nothing and retry is unavailable. |
| `refresh: .perform { model, reason in try await model.refresh(reason) }` | You observe updates and have a separate refresh action. |

With `.perform`, the stream supplies values. Throwing reports a refresh failure while keeping
the last value. Returning without an update leaves any previous failure visible.

The [loadable sources guide](docs/source-backed-data.md#loadable-sources) covers cache changes,
refresh failures, migration from v3.1.0, and an optional Continuum adapter.

## Connect and reload

Source properties are get-only and seeded on first read. Reads stay passive. `AsyncContent`
requests connection when rendered; badges and conditional gates can connect from model startup:

```swift
func start() {
  profile.connect()
  activity.connect()
  notifications.connect()
}
```

`data.connect()` is synchronous and idempotent. It schedules startup outside the current call stack.
`.disabled` and `.perform` only subscribe on connection. Once connected, all consumers share
the connection until the model is released.
Macro callbacks receive the weakly held model. In `@Observable` models, put
`@ObservationIgnored` after `@ViewDataSource`.

`await entries.reload()` means `await entries.reload(.automatic)`. For a user gesture,
call `await entries.reload(.userInitiated)`. The same choices apply to a whole screen.

Rendering `AsyncContent` already starts a producer's initial load. Add a reload only when
you want a refresh. If startup is running, the producer decides whether to share work.
A `.resubscribe` stream can still share its pending initial subscription.

```swift
await Ensemble.reload(viewModel.profile, viewModel.activity, viewModel.notifications)
```

The batch reloads each distinct source concurrently, waits for every action, and propagates
caller cancellation. Each source handles its own failures. Stream updates can arrive after
the batch returns. Pass a [reload reason](docs/sources-and-lifecycle.md#reload-reasons) as
the first argument to send it to every source that accepts one.

## Change the source

Add `id:` to rebuild the source when an input changes. Writing `\Self.filter` lets Swift
infer the model type in the callbacks.

```swift
@ViewDataSource(
  id: \Self.filter,
  stream: { $0.repository.values(for: $0.filter) },
  refresh: .resubscribe
)
@ObservationIgnored
var entries: ViewData<[Entry]>
```

Only the `id` projection is observed. An unequal identity rebuilds the connection; equal identities
preserve it, including pending work and retry. `stream` runs untracked, including producer internals.
Without `id`, source changes do not trigger automatic rebinding. Reload and retry keep their
configured refresh policy. Use a computed `Equatable` identity for multiple inputs,
including mutable producer identity.
With `stream:`, rebinding keeps successful content. Use `reset()` before changing an account when
the previous value should be discarded. With `producer:`, the new producer supplies its own seed.
See [Source-backed data and v3 migration](docs/source-backed-data.md).

## Present and animate content

The `AsyncContent` initializers default to `retaining: .always`. Pass
`retaining: .unlessFailure` to replace usable content with the failure view on a failed refresh.

The content builder receives the value and an `AsyncContentContext`. Redact only when
`context.isPlaceholder` is true and show progress with `context.isLoading`. To keep retry
available after a failed refresh, [read `context.latestFailure`](docs/presentation-policies.md#show-a-failure-alongside-retained-content).
It supplies the same `AsyncContentFailure` type as the failure builder, including `error` and
an optional `retry` action.

Use `context.isLatest` to check for the success phase. A cached seed qualifies. A value
retained during refresh or failure does not.

Pass `placeholder: .value(rows)` for skeletons.
Use `placeholder: enabled ? .value(rows) : .none` to choose at runtime, including with
[`unwrapping:`](docs/presentation-policies.md#render-optional-values).
Successful empty collections and successful optional `nil` remain distinct from unavailable data.
Apply `.asyncContentAnimations(phase: .default, content: .default)`
to a `List` to animate both section visibility and row updates. Sections share one
animation per list update. If both request motion, `phase` wins. Use `.animation(_:value:)` for details inside
a row. Outside lists, `.phaseTransition(.opacity)` gives the incoming and outgoing
views a fade. See [animation patterns and migration](docs/presentation-policies.md#own-animation-at-the-right-boundary).

## Documentation

- [Getting started](docs/getting-started.md) — connect a source, choose its reload behavior, and
  render the first result.
- [Source-backed data and v3 migration](docs/source-backed-data.md) — lazy activation, property
  macros, connection identity, and lifetime boundaries.
- [Presentation policies](docs/presentation-policies.md) — choose placeholder, retained, hidden,
  and failure-content behavior per view.
- [Sources and lifecycle](docs/sources-and-lifecycle.md) — adapt source update types and understand
  reload, reset, completion, and cancellation.
- [Testing](docs/testing.md) — test passive seeds, connect source harnesses, and synchronize updates.
- [Dependency context](docs/dependency-context.md) — understand callback timing and dependency propagation.
- [Diagnostics](docs/diagnostics.md) — inspect load, binding, reload, and cancellation activity.
- [LLM guide](llms.txt) — choose APIs for an app's resolved version and find examples and tests.

## Sample app

Open [`SampleApp/SampleApp.xcodeproj`](SampleApp/SampleApp.xcodeproj) to explore dedicated failure
content, seeded content retained through refresh, independently loading sections, and the
placeholder-first stable-ID animation scenario. The Cached refresh screen compares fast and slow
requests, retained empty results, and deliberate invalidation. See [`SampleApp/README.md`](SampleApp/README.md)
for the scenario guide and manual animation checks.

## License

Copyright (c) 2026 @mtzaquia

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
