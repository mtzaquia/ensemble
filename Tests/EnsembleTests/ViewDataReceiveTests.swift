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

import Observation
import Testing
@testable import Ensemble

@Suite("Adapted sources and async reload")
struct ViewDataReceiveTests {
    @Test("A plain stream stays dormant, accepts nil, and rebinds by identity")
    func plainValues() async throws {
        let model = StreamModel()
        defer { withExtendedLifetime(model) {} }
        let data = model.selected
        #expect(data.latestValue == .available(7))
        #expect(model.subscriptions.isEmpty)
        data.connect()
        data.connect()
        try #require(await eventually { model.subscriptions.count == 1 })
        model.subscriptions[0].yield(nil)
        try #require(await eventually { data.latestValue == .available(nil) })
        #expect(data.phase.kind == .success)
        model.selection += 1
        try #require(await eventually { model.subscriptions.count == 2 })
        #expect(model.selected === data)
        #expect(data.latestValue == .available(nil))
        model.subscriptions[1].yield(42)
        #expect(await eventually { data.latestValue == .available(42) })
    }

    @Test("An explicit adapter applies a snapshot once, then accepts resets and results")
    func adaptedChanges() async throws {
        let model = StreamModel()
        defer { withExtendedLifetime(model) {} }
        let data = model.changes
        data.connect()
        try #require(await eventually { model.events != nil })
        let events = try #require(model.events)
        let observation = AsyncContentObservation()
        observation.bind(to: .value(data))
        let baseline = observation.revision
        events.yield(.snapshot(value: .available(42), error: AdaptedFailure.offline))
        try #require(await eventually { data.phase.kind == .failure })
        #expect(data.latestValue == .available(42))
        #expect(observation.revision == baseline + 1)
        events.yield(.reset)
        try #require(await eventually { data.phase.kind == .empty })
        #expect(data.latestValue == .unavailable)
        events.yield(.result(.success(9)))
        #expect(await eventually { data.latestValue == .available(9) })
    }

    @Test("A custom adapter overrides the default and a result can itself be a value")
    func destinationMapping() async {
        let model = StreamModel()
        defer { withExtendedLifetime(model) {} }
        await model.count.reload()
        #expect(model.count.latestValue == .available(3))
        await model.outcome.reload()
        #expect(model.outcome.phase.kind == .success)
        guard case .available(.failure(.offline)) = model.outcome.latestValue else {
            Issue.record("Expected the result as the successful payload")
            return
        }
    }

    @Test("A macro adapter preserves successful, failed, and reset outcomes")
    func macroUpdates() async {
        let source = AdaptedSource()
        let model = AdaptedModel(source: source)
        defer { withExtendedLifetime(model) {} }
        #expect(model.data.latestValue == .available(7))
        #expect(source.connections == 0)
        model.data.connect()
        #expect(await eventually { source.connections == 1 })
        #expect(source.requests.isEmpty)
        source.emit(.result(.failure(.offline)))
        #expect(await eventually { model.data.phase.kind == .failure })
        #expect(model.data.latestValue == .available(7))
        source.emit(.reset)
        #expect(await eventually { model.data.latestValue == .unavailable })
        source.emit(.result(.success(42)))
        #expect(await eventually { model.data.latestValue == .available(42) })
    }

    @Test("Macro adapters skip updates after the owning model is released")
    func ownerInitializer() async {
        let source = AdaptedSource()
        var model: AdaptedModel? = AdaptedModel(source: source)
        weak var weakModel: AdaptedModel?
        weakModel = model
        let data = model!.data
        data.connect()
        #expect(await eventually { source.connections == 1 })
        model = nil
        #expect(weakModel == nil)
        source.emit(.reset)
        source.emit(.result(.success(42)))
        source.continuations[0].finish()
        #expect(await eventually { data.binding?.isRunning == false })
        #expect(data.latestValue == .available(7))
    }

    @Test("Sink shortcuts publish one outcome and accept inferred results")
    func sinkOutcomes() throws {
        var changes: [ViewDataChange<Int?>] = []
        let sink = ViewDataSink<Int?> { changes.append($0) }
        sink.set(nil)
        sink.fail(AdaptedFailure.offline)
        sink.receive(.success(13))
        sink.receive(.failure(AdaptedFailure.offline))
        try #require(changes.count == 4)
        guard case .result(.success(nil)) = changes[0],
              case .result(.failure(AdaptedFailure.offline)) = changes[1],
              case .result(.success(13)) = changes[2],
              case .result(.failure(AdaptedFailure.offline)) = changes[3] else {
            Issue.record("Expected two successes and two incremental failures in order")
            return
        }
    }

    @Test("Adapters become obsolete when factory inputs change")
    func adapterRebinding() async throws {
        let source = AdaptedSource()
        var oldSink: ViewDataSink<Int>?
        let dataFixture = SourceFixture<Int, _>(.available(7), make: source.values, refresh: source.reload) { _, update, sink in
            oldSink = sink
            apply(update, sink)
        }
        defer { withExtendedLifetime(dataFixture) {} }
        let data = dataFixture.data
        data.connect()
        #expect(await eventually { source.connections == 1 })
        source.emit(.result(.success(10)))
        #expect(await eventually { data.latestValue == .available(10) })
        let sink = try #require(oldSink)
        let observation = AsyncContentObservation()
        observation.bind(to: .value(data))
        sink.replace(value: .available(11), error: AdaptedFailure.offline)
        #expect(data.phase.kind == .failure)
        #expect(data.latestValue == .available(11))
        #expect(observation.revision == 1)
        let replacement = AdaptedSource()
        dataFixture.factory = replacement.values
        try #require(await eventually { replacement.connections == 1 })
        let revision = observation.revision
        sink.set(9)
        sink.fail(AdaptedFailure.offline)
        sink.reset()
        sink.receive(Result<Int, AdaptedFailure>.success(999))
        sink.replace(value: .unavailable, error: nil)
        #expect(observation.revision == revision)
        #expect(data.latestValue == .available(11))
        replacement.emit(.reset)
        #expect(await eventually { data.latestValue == .unavailable })
        replacement.emit(.result(.success(20)))
        #expect(await eventually { data.latestValue == .available(20) })
    }

    @Test("Result adapters are optional and can override the default mapping")
    func resultAdapter() async {
        let (stream, producer) = AsyncStream<Result<Int, AdaptedFailure>>.makeStream()
        let dataFixture = SourceFixture<Int, _>(make: { stream }, receive: { _, result, sink in
            sink.receive(result.map { $0 * 2 })
        })
        defer { withExtendedLifetime(dataFixture) {} }
        let data = dataFixture.data
        data.connect()
        producer.yield(.success(21))
        #expect(await eventually { data.latestValue == .available(42) })
    }

    @Test("Immediate refresh publishes to the iterator created for that subscription")
    func iteratorBeforeRefresh() async throws {
        let source = IteratorSource()
        let model = SourceFixture<Int, _>(make: { source }, refresh: source.refresh)
        defer { withExtendedLifetime(model) {} }
        let data = model.data
        #expect(source.iterators == 0)
        await data.reload()
        try #require(source.iteratorsAtRefresh == [1])
        try #require(await eventually { data.latestValue == .available(1) })

        await data.reload(.userInitiated)
        try #require(await eventually { data.latestValue == .available(2) })
        source.finish()
        try #require(await eventually { data.binding?.isRunning == false })
        await data.reload()
        #expect(source.iteratorsAtRefresh == [1, 1, 2])
        #expect(await eventually { data.latestValue == .available(3) })
    }

    @Test("Changing identity during iterator registration skips the obsolete refresh")
    func identityChangesDuringRegistration() async throws {
        let original = IteratorSource()
        let replacement = IteratorSource()
        let model = SourceFixture<Int, _>(make: { original }, refresh: original.refresh)
        defer { withExtendedLifetime(model) {} }
        original.onRegister = { [weak model] in model?.factory = { replacement } }
        let data = model.data
        await data.reload()
        try #require(await eventually { replacement.iterators == 1 })
        #expect(original.iteratorsAtRefresh.isEmpty)
        replacement.refresh()
        #expect(await eventually { data.latestValue == .available(1) })
    }

    @Test("Async macro refresh waits for producer work and publishes through receive")
    func asyncMacroRefresh() async {
        let source = AdaptedSource()
        let model = AdaptedModel(source: source)
        defer { withExtendedLifetime(model) {} }
        model.data.connect()
        #expect(await eventually { source.connections == 1 })
        var returned = false
        let reload = Task {
            await model.data.reload()
            returned = true
        }
        #expect(await eventually { source.requests.count == 1 })
        #expect(!returned)
        #expect(model.data.phase.kind == .loading)
        #expect(model.data.latestValue == .available(7))
        source.requests[0].finish()
        await reload.value
        #expect(returned)
        #expect(await eventually { model.data.latestValue == .available(1) })
    }

    @Test("A thrown refresh error keeps the subscription and only a stream update clears it")
    func refreshFailure() async throws {
        let (stream, events) = AsyncStream<Result<Int, AdaptedFailure>>.makeStream()
        var attempts = 0
        let model = SourceFixture(.available(7), make: { stream }, refresh: {
            attempts += 1
            if attempts == 1 { throw AdaptedFailure.offline }
        })
        defer { withExtendedLifetime(model) {} }
        let data = model.data
        await data.reload()
        #expect(data.phase.kind == .failure)
        #expect(data.latestValue == .available(7))
        let retry = try #require(data.retryAction)
        retry()
        try #require(await eventually { attempts == 2 && data.phase.kind == .failure })
        events.yield(.success(42))
        #expect(await eventually { data.latestValue == .available(42) })
        #expect(data.phase.kind == .success)
    }

    @Test("A refresh can still fail after its subscription ends")
    func refreshAfterCompletion() async throws {
        var resume: CheckedContinuation<Void, Never>?
        let model = SourceFixture(.available(7), make: {
            AsyncStream<Result<Int, AdaptedFailure>> { $0.finish() }
        }, refresh: {
            await withCheckedContinuation { resume = $0 }
            throw AdaptedFailure.offline
        })
        defer { withExtendedLifetime(model) {} }
        let data = model.data
        let request = Task { await data.reload() }
        #expect(await eventually { resume != nil && data.binding?.isRunning == false })
        #expect(data.phase.kind == .loading)
        try #require(resume).resume()
        await request.value
        #expect(data.phase.kind == .failure)
        #expect(data.latestValue == .available(7))
    }

    enum SupersedingEvent: CaseIterable { case value, reset, reload, rebind, cancel }

    @Test("A late refresh error cannot replace newer state or report cancellation",
          arguments: SupersedingEvent.allCases)
    func staleRefresh(_ event: SupersedingEvent) async throws {
        let (stream, events) = AsyncStream<Result<Int, AdaptedFailure>>.makeStream()
        var resume: CheckedContinuation<Void, Never>?
        let model = SourceFixture(.available(7), make: { stream }, refresh: {
            if resume != nil { return }
            await withCheckedContinuation { resume = $0 }
            throw AdaptedFailure.offline
        })
        defer { withExtendedLifetime(model) {} }
        let data = model.data
        let request = Task { await data.reload() }
        try #require(await eventually { resume != nil })
        switch event {
        case .value:
            events.yield(.success(42))
            #expect(await eventually { data.latestValue == .available(42) })
        case .reset: data.reset()
        case .reload: await data.reload()
        case .rebind:
            model.factory = { AsyncStream { _ in } }
            #expect(await eventually { data.phase.kind == .success })
        case .cancel: request.cancel()
        }
        resume?.resume()
        await request.value
        #expect(data.phase.kind == (event == .reset ? .empty : .success))
        #expect(data.latestValue == (event == .reset ? .unavailable : .available(event == .value ? 42 : 7)))
    }

    @Test("Cancelling an awaited hot reload reaches the producer and settles loading")
    func cancelledHotRefresh() async {
        let source = AdaptedSource()
        let dataFixture = SourceFixture<Int, _>(.available(7), make: source.values, refresh: source.reload, receive: { _, update, sink in apply(update, sink) })
        defer { withExtendedLifetime(dataFixture) {} }
        let data = dataFixture.data
        data.connect()
        #expect(await eventually { source.connections == 1 })
        let reload = Task { await data.reload() }
        #expect(await eventually { source.requests.count == 1 })
        reload.cancel()
        await reload.value
        #expect(source.cancelledRequests == 1)
        #expect(data.phase.kind == .success)
        #expect(data.latestValue == .available(7))
    }

    @Test("A completed hot source enters loading before its refresh subscription is rebuilt")
    func completedHotRefresh() async throws {
        var phases: [ViewData<Int>.Phase.Kind] = []
        weak var observed: ViewData<Int>?
        let model = SourceFixture<Int, _>(make: {
            if let observed { phases.append(observed.phase.kind) }
            return AsyncStream<Result<Int, AdaptedFailure>> { $0.finish() }
        }, refresh: {})
        defer { withExtendedLifetime(model) {} }
        let data = model.data
        observed = data
        data.connect()
        try #require(await eventually { data.binding?.isConnected == true && data.binding?.isRunning == false })
        await data.reload()
        #expect(phases == [.empty, .loading])
        #expect(data.phase.kind == .empty)
    }

    @Test("A cancelled cold request rejects retained callbacks before the caller resumes")
    func cancelledColdCallbacks() async throws {
        let source = AdaptedSource()
        var lastSink: ViewDataSink<Int>?
        let model = SourceFixture<Int, _>(make: source.values) { _, update, sink in
            lastSink = sink
            apply(update, sink)
        }
        defer { withExtendedLifetime(model) {} }
        let data = model.data
        let request = Task { await data.reload() }
        defer { request.cancel() }
        try #require(await eventually { source.connections == 1 })
        source.emit(.result(.success(7)))
        try #require(await eventually { data.latestValue == .available(7) })
        let sink = try #require(lastSink)
        let retry = try #require(data.retryAction)

        request.cancel()
        sink.reset()
        retry()
        #expect(data.latestValue == .available(7))
        await request.value
        #expect(data.retryAction == nil)
        #expect(data.binding?.isConnected == true)
        #expect(data.binding?.isRunning == false)

        let next = Task { await data.reload() }
        defer { next.cancel() }
        try #require(await eventually { source.connections == 2 })
        sink.reset()
        retry()
        #expect(data.phase.kind == .loading)
        #expect(data.latestValue == .available(7))
        source.emit(.result(.success(8)))
        source.continuations[1].finish()
        await next.value
        #expect(data.latestValue == .available(8))
        #expect(source.connections == 2)
    }

    @Test("A cancelled reload discards a late iterator result before calling the adapter")
    func cancellationDuringNext() async throws {
        let source = SuspendedIterator()
        var deliveries = 0
        let model = SourceFixture<Int, _>(.available(7), make: { source }) { _, result, sink in
            deliveries += 1
            sink.receive(result)
        }
        defer { withExtendedLifetime(model) {} }
        let data = model.data
        let request = Task { await data.reload() }
        defer { request.cancel() }
        try #require(await eventually { source.pending != nil })
        request.cancel()
        source.pending?.resume(returning: .success(42))
        await request.value

        #expect(source.polls == 1)
        #expect(deliveries == 0)
        #expect(data.latestValue == .available(7))
        #expect(data.phase.kind == .success)
        #expect(data.retryAction == nil)
    }

    @Test("Cold reload waits for completion and cancellation stops that request")
    func coldRequestLifetime() async {
        var producers: [AsyncStream<Result<Int, AdaptedFailure>>.Continuation] = []
        let dataFixture = SourceFixture<Int, _>(make: {
            let (stream, producer) = AsyncStream<Result<Int, AdaptedFailure>>.makeStream()
            producers.append(producer)
            return stream
        })
        defer { withExtendedLifetime(dataFixture) {} }
        let data = dataFixture.data
        data.connect()
        #expect(await eventually { producers.count == 1 })
        producers[0].yield(.success(7))
        #expect(await eventually { data.latestValue == .available(7) })
        var returned = false
        let reload = Task { await data.reload(); returned = true }
        #expect(await eventually { producers.count == 2 })
        #expect(!returned)
        producers[1].yield(.success(42))
        producers[1].finish()
        await reload.value
        #expect(returned)
        #expect(data.latestValue == .available(42))
        let cancelled = Task { await data.reload() }
        #expect(await eventually { producers.count == 3 })
        cancelled.cancel()
        await cancelled.value
        #expect(data.phase.kind == .success)
        if case .terminated = producers[2].yield(.success(99)) {} else {
            Issue.record("Cancelling cold reload must stop its replacement subscription")
        }
    }

    private func eventually(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<1_000 {
            if condition() { return true }
            await Task.yield()
        }
        return condition()
    }
}

private enum AdaptedFailure: Error { case offline }

@Observable
private final class StreamModel {
    var selection = 0
    var subscriptions: [AsyncStream<Int?>.Continuation] = []
    var events: AsyncStream<ViewDataChange<Int>>.Continuation?

    @ViewDataSource(
        id: \Self.selection,
        initial: { _ in .available(7) },
        stream: { model in AsyncStream<Int?> { model.subscriptions.append($0) } },
        refresh: .resubscribe
    )
    @ObservationIgnored var selected: ViewData<Int?>

    @ViewDataSource(
        stream: { (model: Self) in AsyncStream<ViewDataChange<Int>> { model.events = $0 } },
        refresh: .resubscribe,
        receive: { _, change, sink in sink.apply(change) }
    )
    @ObservationIgnored var changes: ViewData<Int>

    @ViewDataSource(
        stream: { (_: Self) in
            AsyncStream<[Int]> {
                $0.yield([1, 2, 3])
                $0.finish()
            }
        },
        refresh: .resubscribe,
        receive: { _, values, sink in sink.set(values.count) }
    )
    @ObservationIgnored var count: ViewData<Int>

    @ViewDataSource(stream: { (_: Self) in
        AsyncStream<Result<Int, AdaptedFailure>> {
            $0.yield(.failure(.offline))
            $0.finish()
        }
    }, refresh: .resubscribe)
    @ObservationIgnored var outcome: ViewData<Result<Int, AdaptedFailure>>
}

// Simulate a single request that has already started and cannot be interrupted.
private final class SuspendedIterator: @MainActor AsyncSequence, @MainActor AsyncIteratorProtocol {
    typealias Element = Result<Int, AdaptedFailure>
    private(set) var pending: CheckedContinuation<Element?, Never>?
    private(set) var polls = 0

    func makeAsyncIterator() -> SuspendedIterator { self }

    func next() async -> Element? {
        polls += 1
        guard polls == 1 else { return nil }
        return await withCheckedContinuation { pending = $0 }
    }
}

// This stream starts observing only when the client creates an iterator. No replay.
private final class IteratorSource: @MainActor AsyncSequence {
    typealias Element = Result<Int, AdaptedFailure>
    private var continuation: AsyncStream<Element>.Continuation?
    var onRegister: (() -> Void)?
    private(set) var iterators = 0
    private(set) var iteratorsAtRefresh: [Int] = []

    func makeAsyncIterator() -> AsyncStream<Element>.Iterator {
        iterators += 1
        let pair = AsyncStream<Element>.makeStream()
        continuation = pair.continuation
        onRegister?()
        return pair.stream.makeAsyncIterator()
    }

    func refresh() {
        iteratorsAtRefresh.append(iterators)
        continuation?.yield(.success(iteratorsAtRefresh.count))
    }

    func finish() { continuation?.finish() }
}

private enum AdaptedUpdate {
    case result(Result<Int, AdaptedFailure>)
    case reset
}

private func apply(_ update: AdaptedUpdate, _ sink: ViewDataSink<Int>) {
    switch update {
    case .result(let result): sink.receive(result)
    case .reset: sink.reset()
    }
}

@Observable
private final class AdaptedModel {
    let source: AdaptedSource

    @ViewDataSource(
        initial: { _ in .available(7) },
        stream: { (model: Self) in model.source.values() },
        refresh: .perform { model, _ in await model.source.reload() },
        receive: { _, update, sink in
            switch update {
            case .result(let result): sink.receive(result)
            case .reset: sink.reset()
            }
        }
    )
    @ObservationIgnored
    var data: ViewData<Int>

    init(source: AdaptedSource) {
        self.source = source
    }
}

private final class AdaptedSource {
    var connections = 0
    var cancelledRequests = 0
    var requests: [AsyncStream<Void>.Continuation] = []
    var continuations: [AsyncStream<AdaptedUpdate>.Continuation] = []

    func values() -> AsyncStream<AdaptedUpdate> {
        connections += 1
        let (stream, producer) = AsyncStream<AdaptedUpdate>.makeStream()
        continuations.append(producer)
        return stream
    }

    func reload() async {
        let (gate, finish) = AsyncStream<Void>.makeStream()
        requests.append(finish)
        for await _ in gate {}
        guard !Task.isCancelled else { cancelledRequests += 1; return }
        emit(.result(.success(requests.count)))
    }

    func emit(_ update: AdaptedUpdate) {
        for producer in continuations { producer.yield(update) }
    }
}
