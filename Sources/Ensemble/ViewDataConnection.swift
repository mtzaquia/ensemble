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

import os

// A connection survives the end of iteration so its sinks and retry action still work.
// Replacement cancels the subscription and all producer loads. Hot refreshes run in the caller.
final class ViewDataConnection<Value> {
    let generation: UInt
    private weak var destination: ViewData<Value>?
    // Only an awaited cold request can revoke this connection off the main actor.
    private var coldRequest: SourceValidity?
    private var isCancelled = false
    private(set) var needsRebind = false

    var subscription: Task<Void, Never>?
    var canJoinInitialLoad = false
    private(set) var loadingToken: UInt?
    private var loads: [UInt: Task<Void, Never>] = [:]
    private(set) var initialLoad: Task<Void, Never>?

    init(generation: UInt, destination: ViewData<Value>) {
        self.generation = generation
        self.destination = destination
    }

    var isValid: Bool { !needsRebind && !isCancelled && coldRequest?.isValid != false }
    var needsSubscription: Bool { subscription == nil || !isValid }

    func invalidateIdentity() {
        needsRebind = true
    }

    @discardableResult
    func beginLoading(seed: ViewDataAvailability<Value>? = nil) -> UInt? {
        loadingToken = destination?.beginLoading(seed: seed)
        return loadingToken
    }

    func finishLoading(_ token: UInt, error: (any Error)? = nil) {
        guard loadingToken == token else { return }
        loadingToken = nil
        destination?.finishLoading(token, error: error)
    }

    func track(_ load: Task<Void, Never>, token: UInt, request: ViewDataLoadRequest) {
        loads[token] = load
        if request == .initial { initialLoad = load }
    }

    func finishLoad(_ request: ViewDataLoadRequest, token: UInt) {
        loads[token] = nil
        if request == .initial { initialLoad = nil }
        finishLoading(token)
    }

    func finishSubscription(settleLoading: Bool) {
        subscription = nil
        canJoinInitialLoad = false
        if settleLoading, let loadingToken { finishLoading(loadingToken) }
    }

    func waitForColdRequest() async {
        guard let subscription else { return }
        let validity = SourceValidity()
        coldRequest = validity
        await withTaskCancellationHandler {
            await subscription.value
        } onCancel: {
            // Revoke retained sinks immediately, even before the main actor resumes.
            validity.invalidate()
            subscription.cancel()
        }
        if !validity.isValid { isCancelled = true }
        coldRequest = nil
    }

    func cancel() {
        isCancelled = true
        subscription?.cancel()
        for load in loads.values { load.cancel() }
        loads.removeAll()
        initialLoad = nil
        destination?.removeRetryAction()
        finishSubscription(settleLoading: true)
    }
}

// Observation notifications and cancellation can arrive on any executor. Copies share the lock.
nonisolated struct SourceValidity: Sendable {
    private let validity = OSAllocatedUnfairLock(initialState: true)

    var isValid: Bool { validity.withLock { $0 } }

    @discardableResult
    func invalidate() -> Bool {
        validity.withLock { valid in
            guard valid else { return false }
            valid = false
            return true
        }
    }
}
