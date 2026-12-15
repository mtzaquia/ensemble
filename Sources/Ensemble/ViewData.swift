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

import Foundation
import Observation

/// An opaque comparison value for successful-data changes in one ``ViewData`` instance.
///
/// After the first read, the revision advances when an available value replaces an unequal
/// available value, even if a snapshot also reports an error. Changes to availability, phase,
/// or retry alone leave it unchanged. Equal replacements still retain the new instance.
///
/// Values without `Equatable` conformance are treated as changed after their first successful
/// value. Optional values distinguish unavailable state from an available `nil`. Values from
/// separate `ViewData` instances always compare unequal.
///
/// Use `asyncContentAnimations(phase:content:)` on the container for visible content changes.
@available(*, deprecated, message: "Use asyncContentAnimations(phase:content:) for presentation updates or compare domain values directly.")
public struct ViewDataLatestValueRevision: Equatable, Sendable {
    fileprivate let sourceID: UUID
    fileprivate let revision: UInt
}

// Identifies every accepted presentation or builder-input change for one ViewData instance.
struct ViewDataPresentationRevision: Equatable, Sendable {
    fileprivate let sourceID: UUID
    fileprivate let revision: UInt
}

// Views can forward an accepted update through their own transaction without changing the
// transaction used by other observers of the same presentation state.
protocol ViewDataPresentationObserver: AnyObject {
    func viewDataDidUpdate(phaseChanged: Bool, valueWritten: Bool)
}

protocol ViewDataPresentationSource: AnyObject {
    func addPresentationObserver(_ observer: any ViewDataPresentationObserver)
    func removePresentationObserver(_ observer: any ViewDataPresentationObserver)
}

private struct WeakViewDataPresentationObserver {
    weak var value: (any ViewDataPresentationObserver)?
}

/// The availability of a successful value retained by ``ViewData``.
///
/// Availability is independent of ``ViewData/phase``. Loading and failure can retain an available
/// value, and an optional value can be available even when its successful result is `nil`.
public nonisolated enum ViewDataAvailability<Value> {
    /// There is no retained value.
    case unavailable

    /// A successful value has been supplied and retained.
    case available(Value)
}

extension ViewDataAvailability: Equatable where Value: Equatable {}
extension ViewDataAvailability: Hashable where Value: Hashable {}
extension ViewDataAvailability: Sendable where Value: Sendable {}

/// Observable presentation state for an initial value, a managed source, or one-shot loads.
///
/// Loading and failed results retain the latest successful value. A source snapshot replaces
/// the retained value and error together.
/// `@ViewDataSource` declares a source that connects through `AsyncContent` or ``connect()`` and
/// lives with its model. An optional identity key path controls automatic rebinding.
///
/// ``reset()`` clears presentation state without cancelling work. A later accepted update from a
/// load or binding can supply another value.
///
/// `ViewData` and its mutations are main actor-isolated.
@Observable
public final class ViewData<Value> {
    /// The current lifecycle phase of a ``ViewData`` value.
    public enum Phase {
        /// The case-only lifecycle identity of a ``ViewData`` phase.
        public nonisolated enum Kind: Equatable, Sendable {
            /// No successful value has been supplied, or the state was explicitly cleared.
            case empty

            /// The state is waiting for its next update.
            case loading

            /// A successful value is available.
            case success

            /// The latest update contained an error.
            case failure
        }

        /// No successful value has been supplied, or the state was explicitly cleared.
        case empty

        /// The state is waiting for its next update.
        ///
        /// The previous successful value, if one exists, remains available through ``latestValue``.
        case loading

        /// A successful value is available through ``ViewData/latestValue``.
        case success

        /// The latest update contained an error.
        ///
        /// A subsequent successful update recovers the state without requiring a new binding.
        case failure(any Error)

        /// The case-only identity of this phase, without its associated error.
        public var kind: Kind {
            switch self {
            case .empty: .empty
            case .loading: .loading
            case .success: .success
            case .failure: .failure
            }
        }
    }

    struct Presentation {
        var latestValue: ViewDataAvailability<Value>
        var error: (any Error)?
        var loadingToken: UInt?
        var retryAction: ViewDataRetryAction?
        let sourceID = UUID()
        var latestValueRevision: UInt = 0
        var presentationRevision: UInt = 0

        // Starting a load leaves the last outcome intact. A silent completion reveals it again.
        var phase: Phase {
            if loadingToken != nil { return .loading }
            if let error { return .failure(error) }
            switch latestValue {
            case .unavailable: return .empty
            case .available: return .success
            }
        }

        var revision: ViewDataPresentationRevision {
            ViewDataPresentationRevision(
                sourceID: sourceID,
                revision: presentationRevision
            )
        }
    }

    @ObservationIgnored private(set) var untrackedPresentation: Presentation
    @ObservationIgnored private var presentationObservers: [WeakViewDataPresentationObserver] = []
    @ObservationIgnored private var tracksLatestValueRevision = false

    // Public reads observe one coherent snapshot. AsyncContent forwards updates through
    // its own observation so each view keeps its own transaction.
    private var presentation: Presentation {
        access(keyPath: \.presentation)
        return untrackedPresentation
    }

    /// The current lifecycle phase, including the latest error when the phase is failed.
    public var phase: Phase {
        presentation.phase
    }

    /// The availability of the most recently supplied successful value.
    ///
    /// Loading and failed results preserve this availability. A snapshot replaces it even when
    /// reporting an error. ``reset()`` clears it. When `Value` is optional, `.available(nil)`
    /// represents a successful result whose domain value is absent.
    public var latestValue: ViewDataAvailability<Value> {
        presentation.latestValue
    }

    /// The current ``ViewDataLatestValueRevision`` for this instance.
    ///
    /// The first read establishes the baseline. Only subsequent replacements need equality checks.
    @available(*, deprecated, message: "Apply asyncContentAnimations(phase:content:) to the container instead of animating latestValueRevision.")
    public var latestValueRevision: ViewDataLatestValueRevision {
        tracksLatestValueRevision = true
        let snapshot = presentation
        return ViewDataLatestValueRevision(sourceID: snapshot.sourceID, revision: snapshot.latestValueRevision)
    }

    var presentationRevision: ViewDataPresentationRevision { presentation.revision }
    var retryAction: ViewDataRetryAction? { presentation.retryAction }

    @ObservationIgnored private var nextLoadingToken: UInt = 0

    // One binding owns this value's source configuration and active subscription.
    @ObservationIgnored var binding: ViewDataBinding<Value>?

    /// Creates empty presentation state.
    public init() {
        untrackedPresentation = Presentation(latestValue: .unavailable)
    }

    /// Creates presentation state from an initial value's availability.
    ///
    /// An available value is immediately exposed through ``latestValue`` with a successful
    /// ``phase``. This includes empty collections and successful `nil` results for optional values.
    /// A later load preserves the value while loading. Unavailable input
    /// creates empty presentation state, just like ``init()``.
    ///
    /// - Parameter initialValue: The successful value, if any, to expose from creation.
    public init(_ initialValue: ViewDataAvailability<Value>) {
        untrackedPresentation = Presentation(latestValue: initialValue)
    }

    // Work around swiftlang/swift#90385.
    @_optimize(none)
    deinit {}

    func set(_ value: Value) {
        replace(value: .available(value), error: nil)
    }

    func replace(value: ViewDataAvailability<Value>, error: (any Error)?) {
        updatePresentation(replacing: value) {
            $0.loadingToken = nil
            $0.error = error
        }
    }

    func fail(_ error: any Error) {
        updatePresentation {
            $0.loadingToken = nil
            $0.error = error
        }
    }

    @discardableResult
    func beginLoading(seed: ViewDataAvailability<Value>? = nil) -> UInt {
        nextLoadingToken &+= 1
        // An observer can start another load before this call returns.
        let token = nextLoadingToken
        updatePresentation(replacing: seed) { $0.loadingToken = token }
        return token
    }

    /// Removes the latest value and returns the presentation to ``Phase/empty``.
    ///
    /// Resetting presentation state does not cancel an active load or binding. A later accepted
    /// update can replace the empty state. The source remains connected for its model's lifetime.
    /// Cancel the task awaiting ``load(_:)`` to stop a one-shot load.
    public func reset() {
        replace(value: .unavailable, error: nil)
    }
}

extension ViewData {
    func installRetryAction(_ action: ViewDataRetryAction) {
        updatePresentation {
            $0.retryAction = action
        }
    }

    func removeRetryAction() {
        guard untrackedPresentation.retryAction != nil else { return }
        updatePresentation {
            $0.retryAction = nil
        }
    }

    func finishLoading(_ token: UInt) {
        guard untrackedPresentation.loadingToken == token else { return }
        updatePresentation { $0.loadingToken = nil }
    }

    private func valuesAreEqual(_ lhs: Value, _ rhs: Value) -> Bool {
        func compare<EquatableValue: Equatable>(
            _ lhs: EquatableValue,
            _ rhs: Any
        ) -> Bool {
            guard let rhs = rhs as? EquatableValue else { return false }
            return lhs == rhs
        }

        guard let lhs = lhs as? any Equatable else { return false }
        return compare(lhs, rhs)
    }

    private func updatePresentation(
        replacing value: ViewDataAvailability<Value>? = nil,
        _ update: (inout Presentation) -> Void
    ) {
        var next = untrackedPresentation
        if let value {
            if tracksLatestValueRevision,
               case .available(let previous) = next.latestValue,
               case .available(let replacement) = value,
               !valuesAreEqual(previous, replacement) {
                next.latestValueRevision &+= 1
            }
            next.latestValue = value
        }
        update(&next)
        next.presentationRevision &+= 1
        let phaseChanged = untrackedPresentation.phase.kind != next.phase.kind

        // Publish the whole snapshot atomically. Intermediate states previously triggered
        // extra SwiftUI transactions that intermittently broke animations. When revisiting
        // phase and value animations, verify that a single update never exposes a partial state.
        withMutation(keyPath: \.presentation) {
            untrackedPresentation = next
        }

        guard !presentationObservers.isEmpty else { return }
        if presentationObservers.count == 1, let observer = presentationObservers[0].value {
            observer.viewDataDidUpdate(phaseChanged: phaseChanged, valueWritten: value != nil)
            return
        }
        // Snapshot live observers before delivery; a callback may reconfigure its registration.
        var observers: [any ViewDataPresentationObserver] = []
        observers.reserveCapacity(presentationObservers.count)
        for entry in presentationObservers {
            if let observer = entry.value { observers.append(observer) }
        }
        if observers.count != presentationObservers.count {
            presentationObservers.removeAll { $0.value == nil }
        }
        for observer in observers {
            observer.viewDataDidUpdate(phaseChanged: phaseChanged, valueWritten: value != nil)
        }
    }
}

extension ViewData: ViewDataPresentationSource {
    func addPresentationObserver(_ observer: any ViewDataPresentationObserver) {
        presentationObservers.removeAll { $0.value == nil }
        guard !presentationObservers.contains(where: { $0.value === observer }) else { return }
        presentationObservers.append(WeakViewDataPresentationObserver(value: observer))
    }

    func removePresentationObserver(_ observer: any ViewDataPresentationObserver) {
        presentationObservers.removeAll { $0.value == nil || $0.value === observer }
    }
}
