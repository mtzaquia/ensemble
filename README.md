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
- Reload cold sources by resubscribing or signal hot producers through a refresh action.
- Animate presentation changes independently of updates to visible content.

```swift
AsyncContent(viewModel.entries) { entries, _ in
  List(entries) { entry in
    EntryRow(entry: entry)
  }
}
```

## Install

Ensemble requires Swift 6.3 and supports iOS 17+ and macOS 14+. It is available through Swift
Package Manager.

```swift
dependencies: [
  .package(url: "https://github.com/mtzaquia/ensemble.git", from: "3.1.0"),
]
```

Add the `Ensemble` product to the app target, then `import Ensemble` where it is used. Source
properties use the `EnsembleMacros` compiler plugin; approve Xcode's macro trust prompt. Configure
macro trust in unattended build environments before building the app.

The five-minute example works with v3.1.0 and this checkout. Check the version in
`Package.resolved` before using the other examples. The [v3.1.0 guides](https://github.com/mtzaquia/ensemble/tree/v3.1.0/docs)
cover that release. This branch adds plain value streams, `ViewDataProducer`, new sink operations, `placeholder:`,
`retaining:`, `.phaseTransition(_:)` and `.asyncContentAnimations(phase:content:)`.
**A call with just content and failure builders now keeps usable content
after a failed refresh.** See [Moving from Ensemble 3.1](docs/migrating-from-3.1.md)
for the behavior changes and how to keep the previous presentation.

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
    make: { model in model.useCase.values() }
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
| A stream of values, Swift `Result` or `ViewDataChange` | Return a fresh subscription from [`make:`](docs/source-backed-data.md#declare-the-source-once). |
| A stream of custom events | Add [`receive:`](docs/source-backed-data.md#adapt-source-specific-updates) and call `sink.set(value)`, `sink.fail(error)` or `sink.reset()`. |
| An object that manages a cache, subscriptions and loading | Return a [`ViewDataProducer`](docs/source-backed-data.md#loadable-sources) from `updates:`. |

With `make:`, reload can resubscribe to a finite stream and wait for completion. For an ongoing
stream, add `refresh:` to request work through the existing subscription and await that action.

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
Hot sources only subscribe on connection. Once connected, all consumers share
the connection until the model is released.
Macro callbacks receive the weakly held model. In `@Observable` models, put
`@ObservationIgnored` after `@ViewDataSource`.

Use `await entries.reload()` to share pending startup work when possible. For a user gesture,
call `await entries.reload(.userInitiated)`. The same choices apply to a whole screen.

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
  make: { $0.repository.values(for: $0.filter) }
)
@ObservationIgnored
var entries: ViewData<[Entry]>
```

Only the `id` projection is observed. An unequal identity rebuilds the connection; equal identities
preserve it, including its sinks and retry. `make` runs untracked, including producer internals.
Without `id`, source changes do not trigger automatic rebinding. Reload and retry keep their
configured hot or cold behavior. Use a computed `Equatable` identity for multiple inputs,
including mutable producer identity.
With `make:`, rebinding keeps successful content. Use `reset()` before changing an account when
the previous value should be discarded. With `updates:`, the new producer supplies its own seed.
See [Source-backed data and v3 migration](docs/source-backed-data.md).

## Present and animate content

The new `AsyncContent` initializers default to `retaining: .always`. Pass
`retaining: .unlessFailure` to replace usable content with the failure view on a failed refresh.
Deprecated policy initializers keep their v3.1 defaults.

Pass `placeholder:` for skeletons and redact only `source == .placeholder`.
Successful empty collections and successful optional `nil` remain distinct from unavailable data.
On the development branch, apply `.asyncContentAnimations(phase: .default, content: .default)`
to a `List` to animate both section visibility and row updates. Omit either choice to leave
it to the caller. Outside lists, `.phaseTransition(.opacity)` gives the incoming and outgoing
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
