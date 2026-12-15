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
    @Test("One declaration accepts values, typed results and atomic changes")
    func automaticMapping() async {
        let model = Feed()
        defer { withExtendedLifetime(model) {} }
        #expect(model.scores.latestValue == .available([]))
        #expect(model.subscriptions == 0)

        await Ensemble.reload(model.scores, model.optional, model.result, model.snapshot)
        #expect(model.subscriptions == 1)
        #expect(model.scores.latestValue == .available([42]))
        #expect(model.optional.latestValue == .available(nil))
        #expect(model.result.latestValue == .available(42))
        #expect(model.snapshot.latestValue == .available(13))
        #expect(model.snapshot.phase.kind == .failure)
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

    @Test("An unkeyed change stream can reset a previous success")
    func changes() async {
        let model = Feed()
        defer { withExtendedLifetime(model) {} }
        let data = model.changes
        await data.load { 7 }
        #expect(data.latestValue == .available(7))
        await data.reload()
        #expect(model.changes.latestValue == .unavailable)
        #expect(model.changes.phase.kind == .empty)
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
        #expect(model.store.requests == [.initial, .reload(.userInitiated)])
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
    var selection = 1
    var subscriptions = 0

    func values() -> AsyncStream<[Int]> {
        subscriptions += 1
        return once([42])
    }

    func results() -> AsyncStream<Result<Int, FetchError>> { once(.success(42)) }

    @ViewDataSource(initial: { _ in .available([]) }, make: { (model: Self) in model.values() })
    @ObservationIgnored var scores: ViewData<[Int]>

    @ViewDataSource(id: \Self.selection, make: { _ in once(Int?.none) })
    @ObservationIgnored var optional: ViewData<Int?>

    @ViewDataSource(make: { (model: Self) in model.results() }, receive: nil)
    @ObservationIgnored var result: ViewData<Int>

    @ViewDataSource(make: { (_: Self) in once(ViewDataChange<Int>.reset) })
    @ObservationIgnored var changes: ViewData<Int>

    @ViewDataSource(
        id: \Self.selection,
        initial: { _ in .available(7) },
        make: { _ in once(ViewDataChange<Int>.snapshot(value: .available(13), error: FetchError.offline)) }
    )
    @ObservationIgnored var snapshot: ViewData<Int>

    @ViewDataSource(make: { (_: Self) in once(Result<Int, FetchError>.failure(.offline)) })
    @ObservationIgnored var payload: ViewData<Result<Int, FetchError>>

    @ViewDataSource(
        make: { (model: Self) in model.results() },
        receive: { _, result, sink in
            switch result {
            case .success(let value): sink.set(String(value))
            case .failure(let error): sink.fail(error)
            }
        }
    )
    @ObservationIgnored var transformed: ViewData<String>

    @ViewDataSource(
        id: \Self.selection, make: { $0.values() },
        receive: { _, values, sink in sink.receive(.success(values.count)) }
    )
    @ObservationIgnored var count: ViewData<Int>

    @ViewDataSource(updates: { (model: Self) in model.store })
    @ObservationIgnored var current: ViewData<Int>

    @ViewDataSource(id: \Self.selection, updates: { $0.store })
    @ObservationIgnored var selected: ViewData<Int>
}

@MainActor
private final class Store: ViewDataProducer {
    var availability: ViewDataAvailability<Int> = .available(7)
    var requests: [ViewDataLoadRequest] = []

    func viewDataUpdates() -> AsyncStream<Int> { AsyncStream { _ in } }
    func viewDataLoad(_ request: ViewDataLoadRequest) async { requests.append(request) }
}

// These conformances must compile without a custom receiver. The sequence also uses
// the public default for viewDataUpdates().
private nonisolated struct ResultStore: ViewDataProducer, AsyncSequence {
    typealias Element = Result<Int, FetchError>
    var availability: ViewDataAvailability<Int> { .unavailable }
    func makeAsyncIterator() -> AsyncStream<Element>.Iterator {
        once(Element.success(42)).makeAsyncIterator()
    }
    func viewDataLoad(_ request: ViewDataLoadRequest) async {}
}

private struct SnapshotStore: ViewDataProducer {
    var availability: ViewDataAvailability<Int> { .unavailable }
    func viewDataUpdates() -> AsyncStream<ViewDataChange<Int>> { once(.reset) }
    func viewDataLoad(_ request: ViewDataLoadRequest) async {}
}
