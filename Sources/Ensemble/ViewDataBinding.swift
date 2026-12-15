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

// A standard reload can share producer startup. An explicit reason must reach the producer,
// even when that reason is automatic. Retry always represents a user action.
enum EnsembleReloadTrigger: Equatable, Sendable {
    case standard
    case explicit(ViewDataReloadReason)
    case retry

    var reason: ViewDataReloadReason {
        switch self {
        case .standard: .automatic
        case .explicit(let reason): reason
        case .retry: .userInitiated
        }
    }
}

// The binding lives with the model. Identity observation and the selected producer survive
// subscription completion. Each new subscription gets its own connection and request state.
final class ViewDataBinding<Value> {
    private typealias Connection = ViewDataConnection<Value>
    private typealias Connect = @MainActor (ViewDataBinding, Connection) -> Bool

    // Resolve weak owners before entering loading, then retain them only for the request.
    private enum ReloadBehavior {
        case resubscribe
        case disabled
        case perform(@MainActor (ViewDataReloadReason) -> (@MainActor () async throws -> Void)?)
        case loadable

        var logMode: EnsembleReloadMode {
            switch self {
            case .resubscribe: .resubscribe
            case .disabled: .disabled
            case .perform: .refresh
            case .loadable: .loadable
            }
        }
    }

    private struct LoadableSource {
        let subscribe: @MainActor (ViewDataBinding, Connection) -> Void
        let load: @MainActor (ViewDataLoadRequest) async -> Void
        var dormantSeed: (@MainActor () -> ViewDataAvailability<Value>)?
    }

    private let makeConnection: Connect
    private let observeIdentity: @MainActor (@escaping @Sendable () -> Void) -> Bool?
    private let reloadBehavior: ReloadBehavior
    private let logSource: EnsembleLogSource
    private weak var destination: ViewData<Value>?
    private var activationTask: Task<Void, Never>?
    private var isActive = true
    private var identityObservation: SourceValidity?
    private var loadableSource: LoadableSource?
    private var connection: Connection?

    // A retry may replace the subscription it originated from, so it belongs to the binding.
    private var retryTask: Task<Void, Never>?

    var isConnected: Bool { connection != nil }
    var isRunning: Bool { connection?.subscription != nil }
    var canReload: Bool {
        if case .disabled = reloadBehavior { return false }
        return isActive
    }

    convenience init<Owner: AnyObject, ID: Equatable, Source: AsyncSequence>(
        destination: ViewData<Value>,
        owner: Owner,
        declaration: String,
        id: @escaping @MainActor (Owner) -> ID,
        stream: @escaping @MainActor (Owner) -> Source,
        refresh: ViewDataRefresh<Owner>,
        receive: @escaping @MainActor (Owner, Source.Element, ViewDataSink<Value>) -> Void
    ) {
        let reloadBehavior: ReloadBehavior
        switch refresh {
        case .resubscribe: reloadBehavior = .resubscribe
        case .disabled: reloadBehavior = .disabled
        case .perform(let action):
            reloadBehavior = .perform { [weak owner] reason in
                guard let owner else { return nil }
                return { try await action(owner, reason) }
            }
        }
        let connect = Self.subscription(make: { [weak owner] in owner.map(stream) }) { [weak owner] element, sink in
            guard let owner else { return }
            receive(owner, element, sink)
        }
        self.init(destination: destination, owner: owner, declaration: declaration, id: id,
                  reloadBehavior: reloadBehavior, makeConnection: connect)
    }

    convenience init<Owner: AnyObject, ID: Equatable, Source: ViewDataProducer<Value>>(
        destination: ViewData<Value>,
        owner: Owner,
        declaration: String,
        id: @escaping @MainActor (Owner) -> ID,
        initialID: ID,
        source: Source,
        producer: @escaping @MainActor (Owner) -> Source
    ) {
        let prepare: @MainActor (Source) -> LoadableSource = { [weak owner] source in
            LoadableSource(
                subscribe: { binding, connection in
                    guard binding.accepts(connection) else { return }
                    binding.consume(source.viewDataUpdates(), on: connection) { element, sink in
                        guard let owner else { return }
                        withExtendedLifetime(owner) {
                            source.viewDataReceive(element, into: sink)
                        }
                    }
                },
                load: { request in await source.viewDataLoad(request) }
            )
        }
        self.init(
            destination: destination, owner: owner, declaration: declaration, id: id,
            initialID: .some(initialID), reloadBehavior: .loadable
        ) { [weak owner] binding, connection in
            if binding.loadableSource == nil {
                guard let owner else { return false }
                let source = producer(owner)
                let availability = source.availability
                guard binding.accepts(connection) else { return true }
                binding.loadableSource = prepare(source)
                binding.destination?.replace(value: availability, error: nil)
            }
            binding.loadableSource?.subscribe(binding, connection)
            return true
        }
        loadableSource = prepare(source)
        // Only the producer created by a passive first read can spend time dormant.
        // Replacements are already seeded when the new identity connects.
        loadableSource?.dormantSeed = { source.availability }
    }

    private init<Owner: AnyObject, ID: Equatable>(
        destination: ViewData<Value>,
        owner: Owner,
        declaration: String,
        id: @escaping @MainActor (Owner) -> ID,
        initialID: ID? = nil,
        reloadBehavior: ReloadBehavior,
        makeConnection: @escaping Connect
    ) {
        var previousIdentity = initialID
        self.observeIdentity = { [weak owner] onChange in
            guard let owner else { return nil }
            let identity = withObservationTracking({ id(owner) }, onChange: onChange)
            // Equality can itself read observable properties; keep it outside the tracked scope.
            let changed = previousIdentity.map { $0 != identity } ?? true
            previousIdentity = .some(identity)
            return changed
        }
        self.reloadBehavior = reloadBehavior
        self.makeConnection = makeConnection
        self.destination = destination
        self.logSource = EnsembleLogSource(declaration: declaration, destination: ObjectIdentifier(destination))
        ensembleLog.ensembleDebug(.sourceInstalled(source: logSource))
    }

    func connect(reason: EnsembleConnectionReason = .connect) {
        guard isActive, !isConnected, activationTask == nil else { return }
        ensembleLog.ensembleDebug(.connectionScheduled(source: logSource, reason: reason))
        activationTask = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            self.activationTask = nil
            self.activate(reason: reason)
        }
    }

    private func activate(reason: EnsembleConnectionReason, startsInitialLoad: Bool = true) {
        updateIdentityIfNeeded()
        // Resolving the identity may have cancelled a queued retry. Leave the replacement
        // to the observation callback in that case.
        guard isActive, !Task.isCancelled, !isConnected || connection?.needsRebind == true else { return }
        activationTask?.cancel()
        activationTask = nil
        let reason: EnsembleConnectionReason = isConnected ? .identityChanged : reason
        switch reloadBehavior {
        case .resubscribe:
            reconnect(startsLoading: true, reason: reason)
            connection?.canJoinInitialLoad = isRunning
        case .perform, .disabled:
            reconnect(startsLoading: false, reason: reason)
        case .loadable:
            reconnect(startsLoading: false, reason: reason)
            if startsInitialLoad { startLoad(.initial) }
        }
    }

    func reload(_ trigger: EnsembleReloadTrigger) async {
        guard canReload, !Task.isCancelled else { return }
        activate(reason: .reload, startsInitialLoad: trigger == .standard)
        guard let connection, !connection.needsRebind, !Task.isCancelled else { return }
        ensembleLog.ensembleDebug(.reloadRequested(
            source: logSource, generation: connection.generation, mode: reloadBehavior.logMode, trigger: trigger
        ))
        switch reloadBehavior {
        case .resubscribe:
            await reloadCold(connection)
        case .disabled: return
        case .perform(let prepare):
            guard let refresh = prepare(trigger.reason) else { return }
            await reloadHot(connection, refresh: refresh)
        case .loadable:
            await reloadLoadable(connection, trigger: trigger)
        }
    }

    private func reloadCold(_ current: Connection) async {
        if current.isValid, current.canJoinInitialLoad {
            current.canJoinInitialLoad = false
            ensembleLog.ensembleDebug(.reloadJoinedInitial(source: logSource, generation: current.generation))
        } else {
            reconnect(startsLoading: true, reason: .coldReload)
        }
        guard let connection else { return }
        await connection.waitForColdRequest()
        if Task.isCancelled, self.connection === connection {
            ensembleLog.ensembleDebug(.bindingRequestCancelled(source: logSource, generation: connection.generation))
            connection.cancel()
        }
    }

    private func reloadHot(_ current: Connection, refresh: @MainActor () async throws -> Void) async {
        if current.needsSubscription {
            reconnect(startsLoading: true, reason: .completedSource)
        } else {
            current.beginLoading()
        }
        guard let connection, accepts(connection), let token = connection.loadingToken else { return }
        let failure: (any Error)?
        do {
            try Task.checkCancellation()
            try await refresh()
            failure = nil
        } catch where error is CancellationError || Task.isCancelled {
            failure = nil
        } catch {
            failure = error
        }
        if accepts(connection) { connection.finishLoading(token, error: failure) }
    }

    private func reloadLoadable(_ connection: Connection, trigger: EnsembleReloadTrigger) async {
        let request: Task<Void, Never>?
        if trigger == .standard, let initialLoad = connection.initialLoad, !initialLoad.isCancelled {
            ensembleLog.ensembleDebug(.reloadJoinedInitial(source: logSource, generation: connection.generation))
            request = initialLoad
        } else {
            if connection.needsSubscription {
                reconnect(startsLoading: false, reason: .completedSource)
            }
            request = startLoad(.reload(trigger.reason))
        }
        guard let request else { return }
        await withTaskCancellationHandler {
            await request.value
        } onCancel: {
            request.cancel()
        }
    }

    @discardableResult
    private func startLoad(_ request: ViewDataLoadRequest) -> Task<Void, Never>? {
        guard let connection, connection.subscription != nil, accepts(connection),
              let load = loadableSource?.load else { return nil }
        let seed = loadableSource?.dormantSeed?()
        if seed != nil {
            guard accepts(connection) else { return nil }
            loadableSource?.dormantSeed = nil
        }
        guard let token = connection.beginLoading(seed: seed) else { return nil }
        let loadTask = Task { [weak self] in
            defer {
                if self?.accepts(connection) == true { connection.finishLoad(request, token: token) }
            }
            guard !Task.isCancelled, self?.accepts(connection) == true else { return }
            await load(request)
        }
        connection.track(loadTask, token: token, request: request)
        return loadTask
    }

    func cancel() {
        guard isActive else { return }
        isActive = false
        activationTask?.cancel()
        activationTask = nil
        identityObservation?.invalidate()
        identityObservation = nil
        cancelRetry()
        disconnect(reason: .ownerReleased)
        loadableSource = nil
    }

    private func reconnect(startsLoading: Bool, reason: EnsembleConnectionReason) {
        let generation = (connection?.generation ?? 0) &+ 1
        disconnect(reason: .replaced)
        guard isActive, let destination else { return }
        let connection = Connection(generation: generation, destination: destination)
        self.connection = connection
        ensembleLog.ensembleDebug(.bindingStarted(
            source: logSource, generation: generation, reason: reason,
            reload: reloadBehavior.logMode
        ))
        if canReload {
            destination.installRetryAction(ViewDataRetryAction { [weak self] in
                self?.retry(connection)
            })
        }
        if startsLoading { connection.beginLoading() }
        if !makeConnection(self, connection), accepts(connection) { disconnect(reason: .ownerReleased) }
    }

    private func retry(_ connection: Connection) {
        guard accepts(connection) else { return }
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            guard let self else { return }
            // Cancelling the previous retry may already have stopped this cold subscription.
            // The next retry can replace it, but must never replace a newer connection.
            if self.connection === connection {
                await self.reload(.retry)
            }
            if !Task.isCancelled { self.retryTask = nil }
        }
    }

    private func disconnect(reason: EnsembleDisconnectionReason) {
        guard let connection else { return }
        self.connection = nil
        connection.cancel()
        ensembleLog.ensembleDebug(.bindingCancelled(source: logSource, generation: connection.generation, reason: reason))
    }

    private func accepts(_ candidate: Connection) -> Bool {
        guard connection === candidate else { return false }
        updateIdentityIfNeeded()
        return candidate.isValid
    }

    private func updateIdentityIfNeeded() {
        guard isActive, identityObservation?.isValid != true else { return }
        let observation = SourceValidity()
        identityObservation = observation
        let changed = observeIdentity { [weak self] in
            // Observation reports willSet. Compare after the setter, or before accepting a
            // subsequent callback. Equal IDs renew tracking without invalidating producer work.
            guard observation.invalidate() else { return }
            Task { @MainActor [weak self] in self?.activate(reason: .identityChanged) }
        }
        guard let changed else { cancel(); return }
        if changed {
            loadableSource = nil
            if let connection {
                connection.invalidateIdentity()
                cancelRetry()
            }
        } else if let connection {
            ensembleLog.ensembleDebug(.bindingIdentityUnchanged(source: logSource, generation: connection.generation))
        }
    }

    private static func subscription<Source: AsyncSequence>(
        make: @escaping @MainActor () -> Source?,
        receive: @escaping @MainActor (Source.Element, ViewDataSink<Value>) -> Void
    ) -> Connect {
        { binding, connection in
            guard let source = make() else { return false }
            guard binding.accepts(connection) else { return true }
            binding.consume(source, on: connection, receive: receive)
            return true
        }
    }

    private func consume<Source: AsyncSequence>(
        _ source: Source,
        on connection: Connection,
        receive: @escaping @MainActor (Source.Element, ViewDataSink<Value>) -> Void
    ) {
        let subscription = SourceSubscription(iterator: source.makeAsyncIterator())
        // Creating an iterator runs source code and can change the selected identity.
        guard accepts(connection) else { return }
        let sink = ViewDataSink<Value> { [weak self] change in
            guard let self, self.accepts(connection), let destination = self.destination else { return }
            connection.canJoinInitialLoad = false
            switch change {
            case .result(.success(let value)), .snapshot(.available(let value), nil):
                ensembleLog.ensembleDebug(.bindingReceivedValue(source: self.logSource, generation: connection.generation))
                destination.set(value)
            case .result(.failure(let error)):
                ensembleLog.ensembleDebug(.bindingReceivedFailure(source: self.logSource, generation: connection.generation, error: error))
                destination.fail(error)
            case .snapshot(let value, let error?):
                ensembleLog.ensembleDebug(.bindingReceivedFailure(source: self.logSource, generation: connection.generation, error: error))
                destination.replace(value: value, error: error)
            case .reset, .snapshot(.unavailable, nil):
                ensembleLog.ensembleDebug(.bindingReceivedReset(source: self.logSource, generation: connection.generation))
                destination.reset()
            }
        }
        connection.subscription = Task { [weak self] in
            defer {
                if let self, self.accepts(connection) {
                    // A passive subscription can end while its refresh action is still running.
                    if case .perform = self.reloadBehavior {
                        connection.finishSubscription(settleLoading: false)
                    } else {
                        connection.finishSubscription(settleLoading: true)
                    }
                    ensembleLog.ensembleDebug(.bindingCompleted(source: self.logSource, generation: connection.generation))
                }
            }
            do {
                try await subscription.consume { element in
                    guard self?.accepts(connection) == true else { return false }
                    receive(element, sink)
                    return true
                }
            } catch is CancellationError {
                // Producer cancellation settles loading without disabling the retry action.
            } catch {
                guard !Task.isCancelled else { return }
                sink.fail(error)
            }
        }
    }

    private func cancelRetry() {
        retryTask?.cancel()
        retryTask = nil
    }

    isolated deinit {
        cancel()
    }
}

// Register before a refresh or load can publish. Keep the iterator type explicit so
// for-await can use the same loop on systems predating next(isolation:).
private nonisolated struct SourceSubscription<AsyncIterator: AsyncIteratorProtocol>: AsyncSequence {
    let iterator: AsyncIterator

    func makeAsyncIterator() -> AsyncIterator { iterator }

    @MainActor
    func consume(_ receive: (AsyncIterator.Element) -> Bool) async throws {
        for try await element in self {
            guard !Task.isCancelled, receive(element) else { return }
        }
    }
}
