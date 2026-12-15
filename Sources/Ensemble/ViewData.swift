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
/// The value describes domain equality, not collection identity. Use a stable-ID projection when
/// animation should respond only to insertion, removal, or reordering.
public struct ViewDataLatestValueRevision: Equatable, Sendable {
    fileprivate let sourceID: UUID
    fileprivate let revision: UInt

    fileprivate init(sourceID: UUID = UUID(), revision: UInt = 0) {
        self.sourceID = sourceID
        self.revision = revision
    }

    fileprivate func advanced() -> Self {
        Self(sourceID: sourceID, revision: revision &+ 1)
    }
}

// Identifies every accepted presentation or builder-input change for one ViewData instance.
struct ViewDataPresentationRevision: Equatable, Sendable {
    fileprivate let sourceID: UUID
    fileprivate let revision: UInt
}

// Views can forward an accepted update through their own transaction without changing the
// transaction used by other observers of the same presentation state.
protocol ViewDataPresentationObserver: AnyObject {
    func viewDataDidUpdate(phaseChanged: Bool)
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
public enum ViewDataAvailability<Value> {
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
        public enum Kind: Equatable, Sendable {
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

        fileprivate init(value: ViewDataAvailability<Value>, error: (any Error)? = nil) {
            if let error {
                self = .failure(error)
            } else {
                switch value {
                case .unavailable: self = .empty
                case .available: self = .success
                }
            }
        }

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
        var phase: Phase
        var latestValue: ViewDataAvailability<Value>
        var retryAction: ViewDataRetryAction? = nil
        var loadingFailure: (any Error)? = nil
        var latestValueRevision = ViewDataLatestValueRevision()
        var presentationRevision: UInt = 0

        var revision: ViewDataPresentationRevision {
            ViewDataPresentationRevision(
                sourceID: latestValueRevision.sourceID,
                revision: presentationRevision
            )
        }
    }

    @ObservationIgnored private var rawPresentation: Presentation
    @ObservationIgnored private var presentationObservers: [WeakViewDataPresentationObserver] = []
    @ObservationIgnored private var tracksLatestValueRevision = false

    // All public presentation reads still share one Observation key. AsyncContent's adapter reads
    // the untracked snapshot instead, so a raw update cannot overwrite its local transaction.
    private var presentation: Presentation {
        get {
            access(keyPath: \.presentation)
            return rawPresentation
        }
        set {
            withMutation(keyPath: \.presentation) {
                rawPresentation = newValue
            }
        }
    }

    var untrackedPresentation: Presentation { rawPresentation }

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
    public var latestValueRevision: ViewDataLatestValueRevision {
        tracksLatestValueRevision = true
        return presentation.latestValueRevision
    }

    var presentationRevision: ViewDataPresentationRevision {
        ViewDataPresentationRevision(
            sourceID: presentation.latestValueRevision.sourceID,
            revision: presentation.presentationRevision
        )
    }

    var retryAction: ViewDataRetryAction? {
        presentation.retryAction
    }

    var loadingFailure: (any Error)? {
        presentation.loadingFailure
    }

    @ObservationIgnored private var nextLoadingToken: UInt = 0
    @ObservationIgnored private var currentLoadingToken: UInt?

    // One binding owns this value's source configuration and active subscription.
    @ObservationIgnored var binding: ViewDataBinding<Value>?

    /// Creates empty presentation state.
    public init() {
        self.rawPresentation = Presentation(
            phase: .empty,
            latestValue: .unavailable
        )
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
        self.rawPresentation = Presentation(
            phase: Phase(value: initialValue),
            latestValue: initialValue
        )
    }

    // Work around swiftlang/swift#90385.
    @_optimize(none)
    deinit {}

    func set(_ value: Value) {
        replace(value: .available(value), error: nil)
    }

    func replace(value: ViewDataAvailability<Value>, error: (any Error)?) {
        currentLoadingToken = nil
        updatePresentation(
            advancingLatestValueRevision: shouldAdvanceLatestValueRevision(for: value)
        ) {
            $0.latestValue = value
            $0.phase = Phase(value: value, error: error)
            $0.loadingFailure = nil
        }
    }

    func fail(_ error: any Error) {
        currentLoadingToken = nil
        updatePresentation {
            $0.phase = .failure(error)
            $0.loadingFailure = nil
        }
    }

    @discardableResult
    func beginLoading(seed: ViewDataAvailability<Value>? = nil) -> UInt {
        nextLoadingToken &+= 1
        currentLoadingToken = nextLoadingToken
        updatePresentation(advancingLatestValueRevision: seed.map(shouldAdvanceLatestValueRevision) ?? false) {
            if let seed { $0.latestValue = seed }
            switch $0.phase {
            case .failure(let error):
                $0.loadingFailure = error
            case .loading:
                break // Preserve a failure retained by an overlapping reload.
            case .empty, .success:
                $0.loadingFailure = nil
            }
            $0.phase = .loading
        }
        return nextLoadingToken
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
        guard retryAction != nil else { return }
        updatePresentation {
            $0.retryAction = nil
        }
    }

    func finishLoading(_ token: UInt) {
        guard currentLoadingToken == token else { return }
        currentLoadingToken = nil
        updatePresentation {
            $0.phase = Phase(value: $0.latestValue, error: $0.loadingFailure)
            $0.loadingFailure = nil
        }
    }

    private func shouldAdvanceLatestValueRevision(for replacement: ViewDataAvailability<Value>) -> Bool {
        guard tracksLatestValueRevision, case .available(let value) = replacement,
              case .available(let latestValue) = presentation.latestValue else { return false }
        return valuesAreEqual(latestValue, value) == false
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
        advancingLatestValueRevision: Bool = false,
        _ update: (inout Presentation) -> Void
    ) {
        var nextPresentation = presentation
        update(&nextPresentation)
        if advancingLatestValueRevision {
            nextPresentation.latestValueRevision = nextPresentation.latestValueRevision.advanced()
        }
        nextPresentation.presentationRevision &+= 1
        let phaseChanged = presentation.phase.kind != nextPresentation.phase.kind
        presentation = nextPresentation
        presentationObservers.removeAll { $0.value == nil }
        // Snapshot live observers before delivery; a callback may reconfigure its registration.
        let observers = presentationObservers.compactMap(\.value)
        for observer in observers {
            observer.viewDataDidUpdate(phaseChanged: phaseChanged)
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
