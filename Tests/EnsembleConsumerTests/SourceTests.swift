//
//  Copyright (c) 2026 @mtzaquia
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy
//  of this software and associated documentation files (the "Software"), to deal
//  in the Software without restriction, including without limitation the rights
//  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
//  copies of the Software, and to permit persons to whom the Software is
//  furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in all
//  copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
//  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
//  SOFTWARE.
//

import Ensemble
import Observation
import Testing

@Suite("Public source declarations")
@MainActor
struct SourceTests {
    @Test("Streams map plain values and typed results automatically")
    func automaticMapping() async {
        let model = Feed()
        defer { withExtendedLifetime(model) {} }
        #expect(model.scores.latestValue == .available([]))
        #expect(model.subscriptions == 0)

        await Ensemble.reload(model.scores, model.optional, model.result)
        #expect(model.subscriptions == 1)
        #expect(model.scores.latestValue == .available([42]))
        #expect(model.optional.latestValue == .available(nil))
        #expect(model.result.latestValue == .available(42))
    }

    @Test("A result can be the value itself or an input to a custom adapter")
    func explicitMapping() async {
        let model = Feed()
        defer { withExtendedLifetime(model) {} }
        await Ensemble.reload(.userInitiated, model.payload, model.transformed, model.count)
        #expect(model.payload.latestValue == .available(.failure(.offline)))
        #expect(model.payload.phase.kind == .success)
        #expect(model.transformed.latestValue == .available("42"))
        #expect(model.count.latestValue == .available(1))
    }

    @Test("A stream adapter can publish a value and error together")
    func snapshot() async {
        let model = Feed()
        defer { withExtendedLifetime(model) {} }
        let data = model.snapshot
        #expect(data.latestValue == .available(7))
        await data.reload()
        #expect(data.latestValue == .available(13))
        #expect(data.phase.kind == .failure)
    }

    @Test("A typed mapping can reset a value without supplying a replacement")
    func invalidation() async {
        let model = Feed()
        defer { withExtendedLifetime(model) {} }
        let data = model.invalidated
        await data.load { [42] }
        await data.reload()
        #expect(data.phase.kind == .empty)
        #expect(data.latestValue == .unavailable)
    }

    @Test("Disabled streams skip batch reload and a throwing refresh retains the cached value")
    func refreshPolicies() async {
        let model = Feed()
        defer { withExtendedLifetime(model) {} }
        await Ensemble.reload(.userInitiated, model.observed, model.refreshable)
        #expect(model.subscriptions == 0)
        #expect(model.observed.phase.kind == .empty)
        #expect(model.refreshReasons == [.userInitiated])
        #expect(model.refreshable.latestValue == .available(7))
        guard case .failure(FetchError.offline) = model.refreshable.phase else {
            Issue.record("Expected the error thrown by the refresh action")
            return
        }
        await model.refreshable.reload()
        #expect(model.refreshReasons == [.userInitiated, .automatic])
        #expect(model.refreshable.phase.kind == .failure)
    }

    @Test("A newer load that cancels or fails keeps the older result obsolete", arguments: [false, true])
    func supersededLoad(cancelNewer: Bool) async {
        let data = ViewData(.available(7))
        await data.load {
            await data.load {
                if cancelNewer { throw CancellationError() }
                throw FetchError.offline
            }
            return 99
        }
        #expect(data.phase.kind == (cancelNewer ? .success : .failure))
        #expect(data.latestValue == .available(7))
    }

    @Test("A silent refresh supersedes a pending load and still allows a later load")
    func refreshDuringLoad() async {
        let model = Feed()
        defer { withExtendedLifetime(model) {} }
        let data = model.refreshable
        await data.load {
            await data.reload()
            return 99
        }
        #expect(model.refreshReasons == [.automatic])
        #expect(data.phase.kind == .success)
        #expect(data.latestValue == .available(7))

        await data.load { 42 }
        #expect(data.latestValue == .available(42))
    }

    @Test("An already cancelled caller skips a one-shot operation")
    func cancelledLoad() async {
        let data = ViewData<Int>(.available(7))
        let started = await Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            var started = false
            await data.load {
                started = true
                return 42
            }
            return started
        }.value
        #expect(!started)
        #expect(data.latestValue == .available(7))
        #expect(data.phase.kind == .success)
    }

    @Test("The label selects the lifecycle when a producer is also a sequence")
    func dualSource() async {
        let model = Feed()
        defer { withExtendedLifetime(model) {} }
        #expect(model.asStream.latestValue == .unavailable)
        #expect(model.asProducer.latestValue == .available(7))
        await model.asStream.reload()
        #expect(model.asStream.latestValue == .available(42))
        #expect(model.resultsStore.requests.isEmpty)
        await model.asProducer.reload()
        #expect(model.resultsStore.requests == [.reload(.automatic)])
    }

    @Test("A producer can omit its cache and filter native updates")
    func uncachedProducer() {
        let store = EventStore()
        #expect(store.availability == .unavailable)
        #expect(store.viewDataChange(for: nil) == nil)
        guard case .set(7) = store.viewDataChange(for: "7"),
              case .fail(FetchError.offline) = store.viewDataChange(for: "offline") else {
            Issue.record("Expected one change per accepted event")
            return
        }
    }

    @Test("A producer rechecks a dormant cache and receives distinct load requests")
    func producer() async {
        let model = Feed()
        defer { withExtendedLifetime(model) {} }
        let data = model.current
        #expect(data.latestValue == .available(7))
        model.store.availability = .unavailable
        await data.reload()
        #expect(data.latestValue == .unavailable)
        await data.reload(.userInitiated)
        #expect(model.store.requests == [.reload(.automatic), .reload(.userInitiated)])
        await model.selected.reload(.automatic)
        #expect(model.store.requests.last == .reload(.automatic))
    }
}

private enum FetchError: Error, Equatable { case offline }

private nonisolated func once<Element: Sendable>(_ element: Element) -> AsyncStream<Element> {
    AsyncStream {
        $0.yield(element)
        $0.finish()
    }
}

@Observable
@MainActor
private final class Feed {
    let store = Store()
    let resultsStore = ResultStore()
    var selection = 1
    var subscriptions = 0
    var refreshReasons: [ViewDataReloadReason] = []

    @ViewDataSource(stream: { (model: Self) in model.values() }, refresh: .disabled)
    @ObservationIgnored var observed: ViewData<[Int]>

    @ViewDataSource(
        initial: { _ in .available(7) },
        stream: { (_: Self) in AsyncStream<Int> { _ in } },
        refresh: .perform { model, reason in
            model.refreshReasons.append(reason)
            if reason == .userInitiated { throw FetchError.offline }
        }
    )
    @ObservationIgnored var refreshable: ViewData<Int>

    func values() -> AsyncStream<[Int]> {
        subscriptions += 1
        return once([42])
    }

    func results() -> AsyncStream<Result<Int, FetchError>> { once(.success(42)) }

    @ViewDataSource(initial: { _ in .available([]) }, stream: { (model: Self) in model.values() }, refresh: .resubscribe)
    @ObservationIgnored var scores: ViewData<[Int]>

    @ViewDataSource(id: \Self.selection, stream: { _ in once(Int?.none) }, refresh: .resubscribe)
    @ObservationIgnored var optional: ViewData<Int?>

    @ViewDataSource(stream: { (model: Self) in model.results() }, refresh: .resubscribe, map: nil)
    @ObservationIgnored var result: ViewData<Int>

    @ViewDataSource(
        id: nil,
        stream: { (_: Self) in once(()) },
        refresh: .resubscribe,
        map: { _, _ -> ViewDataChange<[Int]>? in .reset }
    )
    @ObservationIgnored var invalidated: ViewData<[Int]>

    @ViewDataSource(
        id: \Self.selection,
        initial: { _ in .available(7) },
        stream: { _ in once((score: 13, error: FetchError.offline)) },
        refresh: .resubscribe,
        map: { _, update in .snapshot(value: .available(update.score), error: update.error) }
    )
    @ObservationIgnored var snapshot: ViewData<Int>

    @ViewDataSource(stream: { (_: Self) in once(Result<Int, FetchError>.failure(.offline)) }, refresh: .resubscribe)
    @ObservationIgnored var payload: ViewData<Result<Int, FetchError>>

    @ViewDataSource(
        stream: { (model: Self) in model.results() },
        refresh: .resubscribe,
        map: { _, result in
            switch result {
            case .success(let value): .set(String(value))
            case .failure(let error): .fail(error)
            }
        }
    )
    @ObservationIgnored var transformed: ViewData<String>

    @ViewDataSource(
        id: \Self.selection, stream: { $0.values() },
        refresh: .resubscribe,
        map: { _, values in .set(values.count) }
    )
    @ObservationIgnored var count: ViewData<Int>

    @ViewDataSource(producer: { (model: Self) in model.store })
    @ObservationIgnored var current: ViewData<Int>

    @ViewDataSource(id: \Self.selection, producer: { $0.store })
    @ObservationIgnored var selected: ViewData<Int>

    @ViewDataSource(stream: { (model: Self) in model.resultsStore }, refresh: .resubscribe)
    @ObservationIgnored var asStream: ViewData<Int>

    @ViewDataSource(producer: { (model: Self) in model.resultsStore })
    @ObservationIgnored var asProducer: ViewData<Int>
}

@MainActor
private final class Store: ViewDataProducer {
    var availability: ViewDataAvailability<Int> = .available(7)
    var requests: [ViewDataLoadRequest] = []

    func viewDataUpdates() -> AsyncStream<Int> { AsyncStream { _ in } }
    func viewDataLoad(_ request: ViewDataLoadRequest) async { requests.append(request) }
}

// These conformances must compile without a custom mapping. The sequence also uses
// the public default for viewDataUpdates().
private nonisolated final class ResultStore: ViewDataProducer, AsyncSequence {
    typealias Element = Result<Int, FetchError>
    @MainActor private(set) var requests: [ViewDataLoadRequest] = []
    var availability: ViewDataAvailability<Int> { .available(7) }
    func makeAsyncIterator() -> AsyncStream<Element>.Iterator {
        once(Element.success(42)).makeAsyncIterator()
    }
    @MainActor func viewDataLoad(_ request: ViewDataLoadRequest) async { requests.append(request) }
}

private struct SnapshotStore: ViewDataProducer {
    typealias Value = Int
    func viewDataUpdates() -> AsyncStream<ViewDataChange<Int>> { once(.reset) }
    func viewDataLoad(_ request: ViewDataLoadRequest) async {}
}

private struct EventStore: ViewDataProducer {
    func viewDataUpdates() -> AsyncStream<String?> { once("7") }
    func viewDataLoad(_ request: ViewDataLoadRequest) async {}

    func viewDataChange(for event: String?) -> ViewDataChange<Int>? {
        guard let event else { return nil }
        guard let value = Int(event) else { return .fail(FetchError.offline) }
        return .set(value)
    }
}
