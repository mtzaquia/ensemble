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
import SwiftUI
import Testing
@testable import Ensemble

@Suite("Model-owned source lifetime")
struct ViewDataSourceTests {
    @Test("Reads seed synchronously and stay passive until connection is requested")
    func lazyConstruction() async {
        let useCase = SourceUseCase()
        let model = SourceModel(useCase: useCase, initial: .available(41))
        defer { withExtendedLifetime(model) {} }
        let data = model.value
        #expect(model.value === data)
        #expect(data.latestValue == .available(41))
        #expect(data.phase.kind == .success)
        let content = AsyncContent(data, placeholder: .value(0)) { value, _ in Text("\(value)") }
        guard case .content(41, let context) = content.rendering,
              !context.isPlaceholder, !context.isLoading, context.latestFailure == nil else {
            Issue.record("The first presentation must use the seed")
            return
        }
        for _ in 0..<10 { await Task.yield() }
        #expect(useCase.connections == 0)
        data.connect()
        #expect(useCase.connections == 0)
        #expect(await eventually { useCase.connections == 1 })
        #expect(useCase.refreshes == 0)
        #expect(data.phase.kind == .success)
    }

    @Test("Reading an installed source skips its configuration arguments")
    func configurationRunsOnce() {
        let before = ConfigurationModel.reads
        let model = ConfigurationModel()
        let first = model.value
        #expect(model.value === first)
        #expect(model.value === first)
        #expect(ConfigurationModel.reads == before + 1)
    }

    @Test("Repeated connection requests share the model's source")
    func sharedConnection() async {
        let useCase = SourceUseCase()
        let model = SourceModel(useCase: useCase)
        defer { withExtendedLifetime(model) {} }
        let data = model.value
        data.connect()
        data.connect()
        #expect(useCase.connections == 0)
        #expect(await eventually { useCase.connections == 1 })
        for _ in 0..<10 {
            #expect(model.value === data)
            data.connect()
            _ = AsyncContent(data) { value, _ in Text("\(value)") }
            await Task.yield()
        }
        useCase.continuations[0].yield(.success(42))
        #expect(await eventually { data.latestValue == .available(42) })
        #expect(useCase.connections == 1)
        #expect(useCase.refreshes == 0)
    }

    @Test("Badge and conditional-gate reads stay passive; model startup connects them")
    func derivedReads() async {
        let useCase = SourceUseCase()
        let model = SourceModel(useCase: useCase)
        defer { withExtendedLifetime(model) {} }
        #expect(model.badgeCount == 0)
        #expect(!model.canShowContent)
        for _ in 0..<10 { await Task.yield() }
        #expect(useCase.connections == 0)
        model.start()
        #expect(await eventually { useCase.connections == 1 })
        useCase.continuations[0].yield(.success(42))
        #expect(await eventually { model.badgeCount == 42 && model.canShowContent })
    }

    @Test("Injected presentation and assertions do not start domain sources")
    func injectedPresentationStaysPassive() async {
        let useCase = SourceUseCase()
        let model = SourceModel(useCase: useCase)
        defer { withExtendedLifetime(model) {} }
        await model.value.load { 99 }
        #expect(model.value.latestValue == .available(99))
        #expect(model.value.phase.kind == .success)
        for _ in 0..<10 { await Task.yield() }
        #expect(useCase.connections == 0)
        #expect(useCase.refreshes == 0)
    }

    @Test("Connecting multiple sources leaves hot refresh actions idle")
    func declaredSeeds() async {
        let useCase = SourceUseCase()
        let model = SourceModel(useCase: useCase)
        defer { withExtendedLifetime(model) {} }
        #expect(model.seeded.latestValue == .available(7))
        #expect(model.empty.latestValue == .unavailable)
        model.seeded.connect()
        model.empty.connect()
        #expect(useCase.connections == 0)
        #expect(await eventually { useCase.connections == 2 })
        #expect(useCase.refreshes == 0)
        #expect(model.empty.phase.kind == .empty)
    }

    @Test("A hot producer replays on activation without refreshing")
    func producerOwnsInitialEmission() async {
        let useCase = SourceUseCase()
        useCase.valueOnSubscription = 42
        let model = SourceModel(useCase: useCase)
        defer { withExtendedLifetime(model) {} }
        let data = model.value
        data.connect()
        #expect(await eventually { data.latestValue == .available(42) })
        #expect(useCase.refreshes == 0)
    }

    @Test("Observed inputs rebind without any view consumer and retain successful content")
    func activeRebinding() async throws {
        let original = SourceUseCase()
        let replacement = SourceUseCase()
        let model = SourceModel(useCase: original)
        defer { withExtendedLifetime(model) {} }
        let data = model.seeded
        data.connect()
        #expect(await eventually { original.connections == 1 })
        await data.reload()
        #expect(await eventually { data.latestValue == .available(1) })
        let obsoleteRetry = try #require(data.retryAction)
        let obsoleteProducer = original.continuations[0]
        model.useCase = replacement
        try #require(await eventually { replacement.connections == 1 })
        #expect(model.seeded === data)
        #expect(data.latestValue == .available(1))
        #expect(replacement.refreshes == 0)
        await data.reload()
        obsoleteProducer.yield(.success(999))
        obsoleteRetry()
        replacement.continuations[0].yield(.success(42))
        #expect(await eventually { data.latestValue == .available(42) })
        #expect(original.refreshes == 1)
    }

    @Test("Inputs changed before first access stay lazy; reset keeps the active source")
    func unreadInputs() async {
        let original = SourceUseCase()
        let replacement = SourceUseCase()
        let model = SourceModel(useCase: original, initial: .available(41))
        defer { withExtendedLifetime(model) {} }
        model.useCase = replacement
        for _ in 0..<10 { await Task.yield() }
        #expect(original.connections == 0 && replacement.connections == 0)
        let data = model.value
        data.connect()
        #expect(await eventually { replacement.connections == 1 })
        data.reset()
        #expect(data.latestValue == .unavailable)
        replacement.continuations[0].yield(.success(42))
        #expect(await eventually { data.latestValue == .available(42) })
        #expect(replacement.refreshes == 0)
    }

    @Test("Releasing the owner cancels a scheduled connection request")
    func releasedBeforeActivation() async {
        let useCase = SourceUseCase()
        var model: SourceModel? = SourceModel(useCase: useCase, initial: .available(41))
        weak let weakModel = model
        let data = model!.value
        data.connect()
        model = nil
        #expect(weakModel == nil)
        await data.reload()
        for _ in 0..<10 { await Task.yield() }
        #expect(useCase.connections == 0)
        #expect(useCase.refreshes == 0)
        #expect(data.latestValue == .available(41))
        #expect(data.retryAction == nil)
    }

    @Test("Owner release cancels a waiting stream even when ViewData is retained")
    func releasedOwnerCancelsSource() async {
        let useCase = SourceUseCase()
        var model: SourceModel? = SourceModel(useCase: useCase, initial: .available(41))
        weak let weakModel = model
        let data = model!.value
        data.connect()
        #expect(await eventually { useCase.connections == 1 })
        model = nil
        #expect(weakModel == nil)
        #expect(data.binding?.isConnected == false)
        #expect(data.binding?.isRunning == false)
        #expect(data.retryAction == nil)
        #expect(await eventually {
            if case .terminated = useCase.continuations[0].yield(.success(99)) { return true }
            return false
        })
        let revision = data.presentationRevision
        await data.reload()
        #expect(data.presentationRevision == revision)
        #expect(data.latestValue == .available(41))
    }

    @Test("A completed source stays complete across reads and reload starts fresh work")
    func completedSource() async {
        let model = ColdSourceModel()
        defer { withExtendedLifetime(model) {} }
        let data = model.value
        data.connect()
        #expect(await eventually { data.latestValue == .available(1) && data.binding?.isRunning == false })
        for _ in 0..<10 {
            _ = model.value
            data.connect()
            await Task.yield()
        }
        #expect(model.requests == 1)
        await data.reload()
        #expect(model.requests == 2)
        #expect(data.latestValue == .available(2))
    }

    @Test("Immediate cold reload shares initial activation instead of fetching twice")
    func immediateColdReload() async {
        let model = ColdSourceModel()
        defer { withExtendedLifetime(model) {} }
        await model.value.reload()
        #expect(model.requests == 1)
        #expect(model.value.latestValue == .available(1))
    }

    @Test("Self resolves generic owners without rewriting strings or metatypes")
    func genericOwnerInference() async {
        let model = GenericSourceModel<Int>()
        defer { withExtendedLifetime(model) {} }
        let data = model.value
        data.connect()
        #expect(await eventually { data.latestValue == .available(1) })
    }

    @Test("Ordinary state remains passive")
    func passiveData() async {
        let data = ViewData<Int>()
        await data.reload()
        #expect(data.phase.kind == .empty)
    }

    private func eventually(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<1_000 {
            if condition() { return true }
            await Task.yield()
        }
        return condition()
    }
}

private enum SourceFailure: Error { case offline }

@Observable
private final class SourceModel {
    var sourceID: ObjectIdentifier { ObjectIdentifier(useCase) }
    var useCase: SourceUseCase

    var badgeCount: Int {
        if case .available(let count) = value.latestValue { count } else { 0 }
    }
    var canShowContent: Bool { badgeCount > 0 }
    func start() { value.connect() }
    let initial: ViewDataAvailability<Int>

    @ViewDataSource(
        id: \Self.sourceID,
        initial: { $0.initial },
        stream: { $0.useCase.values() },
        refresh: .perform { model, _ in model.useCase.reload() }
    )
    @ObservationIgnored
    var value: ViewData<Int>

    @ViewDataSource(
        id: \.sourceID,
        initial: { _ in .available(7) },
        stream: { (model: Self) in model.useCase.values() },
        refresh: .perform { (model: Self, _: ViewDataReloadReason) in model.useCase.reload() }
    )
    @ObservationIgnored
    var seeded: ViewData<Int>

    @ViewDataSource(
        id: \.sourceID,
        stream: { (model: Self) in model.useCase.values() },
        refresh: .perform { model, _ in model.useCase.reload() }
    )
    @ObservationIgnored
    var empty: ViewData<Int>

    init(useCase: SourceUseCase, initial: ViewDataAvailability<Int> = .unavailable) {
        self.useCase = useCase
        self.initial = initial
    }
}

private final class ConfigurationModel {
    static var reads = 0
    static var policy: ViewDataRefresh<ConfigurationModel> {
        reads += 1
        return .resubscribe
    }

    @ViewDataSource(
        stream: { _ in AsyncStream<Result<Int, SourceFailure>> { $0.finish() } },
        refresh: ConfigurationModel.policy
    )
    var value: ViewData<Int>
}

private final class ColdSourceModel {
    var requests = 0

    @ViewDataSource(stream: { (model: Self) in model.values() }, refresh: .resubscribe)
    var value: ViewData<Int>

    func values() -> AsyncStream<Result<Int, SourceFailure>> {
        requests += 1
        let request = requests
        return AsyncStream { continuation in
            continuation.yield(.success(request))
            continuation.finish()
        }
    }
}

private final class SourceUseCase {
    var connections = 0
    var refreshes = 0
    var valueOnSubscription: Int?
    var continuations: [AsyncStream<Result<Int, SourceFailure>>.Continuation] = []

    func values() -> AsyncStream<Result<Int, SourceFailure>> {
        connections += 1
        let (stream, continuation) = AsyncStream<Result<Int, SourceFailure>>.makeStream()
        continuations.append(continuation)
        if let valueOnSubscription { continuation.yield(.success(valueOnSubscription)) }
        return stream
    }

    func reload() {
        refreshes += 1
        continuations.last?.yield(.success(refreshes))
    }
}

private final class GenericSourceModel<Element> {
    @ViewDataSource(stream: { (model: Self) in
        // A comment mentioning self and a metatype must not be treated as captures.
        model.values(label: "self", type: Element.self)
    }, refresh: .resubscribe)
    var value: ViewData<Int>

    func values(label: String, type: Element.Type) -> AsyncStream<Result<Int, SourceFailure>> {
        AsyncStream { continuation in
            continuation.yield(.success(1))
            continuation.finish()
        }
    }
}
