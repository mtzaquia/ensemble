# Test source-backed models

Macro property reads create and seed presentation data without connecting the source. Tests choose
whether they are exercising presentation alone or the producer's updates. No SwiftUI host is needed
for model, adapter, identity, reload, or ownership tests.

## Check the public API

Run `swift test --filter EnsembleConsumerTests` to exercise the [consumer target](../Tests/EnsembleConsumerTests).
It imports `Ensemble` normally and uses Swift 6's default isolation with explicit main-actor
annotations. It also runs as part of `swift test`.

The tests cover source inference, producer requests, cancellation and SwiftUI failure rendering.
The [isolation test](../Tests/EnsembleConsumerTests/IsolationTests.swift) also compiles
nonisolated models with synthesized equality and hashing. Run the test target when changing
public conformances. Swift can report isolation errors during code generation even when
type checking succeeds.
The SwiftUI examples also check initializer and modifier availability at compile time.
Use the [sample app](../SampleApp/README.md) to inspect native list motion.

## Keep presentation tests passive

Read `latestValue` or `phase` to assert a seed. A one-shot load can exercise success and
failure without connecting the declared producer. For example, in a main-actor Swift Testing test
with `import Ensemble` and `import Testing`, check that a failed refresh keeps the last success.

```swift
enum FetchError: Error { case offline }
let data = ViewData<Int>()
await data.load { 42 }
await data.load { throw FetchError.offline }
#expect(data.phase.kind == .failure)
#expect(data.latestValue == .available(42))
data.reset()
#expect(data.phase.kind == .empty)
```

To test overlapping loads, suspend the first operation until the second starts. Release the
first and check that the second is still loading. Repeat with the second finishing first and
verify that its value survives both a late success and a late failure from the first operation.

For a `stream:` source, `initial:` runs synchronously once on the first property read. Set up
its cache snapshot and dependency overrides before that read, including reads inside assertions
or derived properties.
The seed is not reevaluated after reset or connection. If it creates dependencies dynamically,
follow the [dependency-context guide](dependency-context.md).

## Connect a source harness

Use a fresh, deterministic sequence for every factory call. This complete finite-source example
shows passive assertions, explicit startup, and awaiting the initial request with `.resubscribe`.

```swift
import Ensemble
import Testing

@MainActor
private final class EntriesHarness {
  private(set) var subscriptions = 0

  @ViewDataSource(
    initial: { _ in .available([1]) },
    stream: { (model: Self) in model.values() },
    refresh: .resubscribe
  )
  var entries: ViewData<[Int]>

  func start() { entries.connect() }

  private func values() -> AsyncStream<Result<[Int], Never>> {
    subscriptions += 1
    return AsyncStream { continuation in
      continuation.yield(.success([2]))
      continuation.finish()
    }
  }
}

@MainActor
@Test
func sourceStartsWhenRequested() async {
  let model = EntriesHarness()
  defer { withExtendedLifetime(model) {} }

  #expect(model.entries.latestValue == .available([1]))
  #expect(model.entries.phase.kind == .success)
  #expect(model.subscriptions == 0)

  model.start()
  #expect(model.subscriptions == 0) // Startup is scheduled, not inline.

  // The first reload joins the pending initial request and awaits its completion.
  await model.entries.reload()
  #expect(model.subscriptions == 1)
  #expect(model.entries.latestValue == .available([2]))
}
```

When refresh is enabled, calling `reload()` before startup also connects the source. Direct and batch reloads have the same
behavior. `Ensemble.reload(...)` runs independent requests concurrently.

## Synchronize ongoing streams with the fixture

For an ongoing stream, call `connect()` and await a fixture-controlled subscription or update signal
before asserting. A signal from `map:` or `viewDataChange(for:)` precedes the presentation update.
Wait for the expected `phase` and `latestValue` with a deadline so a missed update fails the test.
Avoid sleeps and assumptions about how many executor turns an update needs.

Returning from synchronous `connect()` does not mean the producer is ready. With `.perform`, `reload()` awaits
the action, but streamed outcomes can be processed afterward. Wait for the expected presentation
after that action. Do not await completion of an endless
sequence. Give it a `.perform` action when testing requests.

For a throwing refresh, check the failure and retained value after `reload()` returns.
Retry without emitting and check that the failure remains. Then emit a success and check
recovery. For `.disabled`, call `connect()` to subscribe and verify that `reload()` starts no work.

Keep the owning model alive throughout a source test. Retaining only its `ViewData` does not retain
the source's lifetime. To test teardown, release the model deliberately and verify that late
updates and retained retries can no longer change its data.

## Test loadable producers

Use a generic fixture that records factory calls, availability reads, subscriptions, and load
requests. Gate each `viewDataLoad(_:)` so tests can wait for it to start, emit outcomes independently,
and decide when it returns. Give the fixture's signals deadlines to make missing callbacks fail
instead of hanging.

- Read the property and assert its seed before connecting. The factory and availability should
  each be read once, with zero subscriptions and load requests.
- Change or clear the cache before connection, without replaying an update. For a
  `ViewDataProducer`, verify the loading phase shows the current cache. Later reloads
  should preserve streamed values without rereading the cache.
- Reload before connecting and verify the producer receives only `.reload(.automatic)`.
- In a fresh model, connect and hold `.initial` open. Check that `reload()` and
  `reload(.automatic)` each send `.reload(.automatic)` on the same subscription.
  Cancel one caller and verify that startup and the other request can finish independently.
- Switch identities while a request is gated. Assert the new producer's seed, including
  `.unavailable`, then verify both the old subscription and its loads are cancelled. Release
  the owner while retaining `ViewData` to exercise teardown separately.
- Signal accepted updates before checking presentation. A failed result keeps the most recent
  success. A snapshot replaces availability even when it carries an error. Completing a load
  can precede delivery of either outcome.

## Test identity and rendering separately

Start the source, await its initial subscription, and mutate observable identity inputs on the main
actor. When several inputs form one update, change them in one synchronous operation. An intervening
`await`, reload, or reentrant callback can observe a partially updated model.

Check that an unequal ID selects the new producer and rejects stale updates, while an equal ID preserves
the subscription, pending work, and retry. A `stream:` declaration retains success on rebinding.
A `producer:` declaration replaces it with the new producer's availability.

Use hosted SwiftUI or sample UI tests for automatic `AsyncContent` startup, conditional rendering,
retained rows, transactions, and animation behavior. Constructing an `AsyncContent` value alone does
not render its body or request connection.

Next: [Choose startup](source-backed-data.md#connect-without-rendering) · [Dependency context](dependency-context.md) · [Diagnostics](diagnostics.md)
