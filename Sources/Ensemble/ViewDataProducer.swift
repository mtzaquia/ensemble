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

/// What prompted a request to refresh a source.
public nonisolated enum ViewDataReloadReason: Hashable, Sendable {
    /// A refresh requested by the application, such as when a view reappears.
    ///
    /// This is the default for ``ViewData/reload()``, including during producer startup.
    case automatic

    /// A refresh requested by the user, such as pull-to-refresh or retry.
    case userInitiated
}

/// The request Ensemble sends to a loadable producer.
public nonisolated enum ViewDataLoadRequest: Hashable, Sendable {
    /// Startup work for the selected identity when connection or rebinding starts the load.
    case initial

    /// A refresh or failure retry. When it establishes a connection, it replaces `.initial`.
    case reload(ViewDataReloadReason)
}

/// The single presentation update for a source element. Return `nil` from a mapping to skip it.
public nonisolated enum ViewDataChange<Value> {
    /// Publishes a success, including a successful `nil` when `Value` is optional.
    case set(Value)

    /// Publishes a failure while retaining the last successful value.
    case fail(any Error)

    /// Replaces availability and error together. Unavailable input clears any previous value,
    /// even when the snapshot reports a failure. An available optional `nil` remains available.
    case snapshot(value: ViewDataAvailability<Value>, error: (any Error)?)

    /// Clears the previous value and error while keeping the subscription alive.
    case reset

    /// Converts a Swift result into a success or a failure that retains the last success.
    public init<Failure: Error>(_ result: Result<Value, Failure>) {
        switch result {
        case .success(let value): self = .set(value)
        case .failure(let error): self = .fail(error)
        }
    }
}

extension ViewDataChange: Sendable where Value: Sendable {}

/// A source that owns its update sequence, loading policy, and optional cache.
///
/// Return a producer from `@ViewDataSource(producer:)`. The default mapping handles streams
/// of `Value`, `Result<Value, Failure>`, or ``ViewDataChange``. Implement ``viewDataChange(for:)``
/// to adapt custom elements or filter updates.
///
/// For a sequence of values or Swift results alone, use `@ViewDataSource(stream:refresh:)`.
/// A producer that also conforms to `AsyncSequence` can use itself as its update sequence.
public nonisolated protocol ViewDataProducer<Value> {
    /// The successful value presented by the destination's ``ViewData``.
    ///
    /// When using the default cache and mapping, Swift infers the entire element as `Value`.
    /// For `Result<Int, Failure>` or `ViewDataChange<Int>` updates, declare `typealias Value = Int`
    /// to present the underlying value.
    associatedtype Value

    /// The sequence returned for each subscription. Its elements can differ from ``Value``.
    associatedtype Updates: AsyncSequence

    /// The successful value already held by the producer. Defaults to `.unavailable`.
    ///
    /// Ensemble reads this on first access and again after creating the first iterator, before
    /// requesting work. An identity change creates a producer at connection time and reads it once.
    @MainActor var availability: ViewDataAvailability<Value> { get }

    /// Supplies an independent subscription to the producer's updates.
    ///
    /// Ensemble creates its iterator before calling ``viewDataLoad(_:)``. Register at sequence or
    /// iterator creation, or buffer or replay updates until the subscription is ready.
    @MainActor func viewDataUpdates() -> Updates

    /// Maps an element synchronously on the main actor. Return `nil` to skip it.
    ///
    /// Ensemble applies the change after this method returns if the connection is still current.
    /// Use `.snapshot(value:error:)` to replace availability and error together.
    @MainActor func viewDataChange(for element: Updates.Element) -> ViewDataChange<Value>?

    /// Requests work and awaits its completion. Publish outcomes through the update sequence.
    ///
    /// A reload can arrive while `.initial` is running. The producer decides whether to
    /// share work. Cancelling a reload cancels that call's task. Replacing the connection
    /// or releasing the model cancels all of its outstanding requests.
    @MainActor func viewDataLoad(_ request: ViewDataLoadRequest) async
}

extension ViewDataProducer where Self: AsyncSequence, Updates == Self {
    /// Uses the producer itself when it already provides an independent async iterator.
    public func viewDataUpdates() -> Self { self }
}

extension ViewDataProducer {
    /// Starts without a cached value unless the producer supplies one.
    public var availability: ViewDataAvailability<Value> { .unavailable }

    /// Maps a Swift result to a success or a failure that retains the last success.
    public func viewDataChange<Failure: Error>(for result: Result<Value, Failure>) -> ViewDataChange<Value>?
    where Updates.Element == Result<Value, Failure> {
        ViewDataChange(result)
    }
}

extension ViewDataProducer where Updates.Element == Value {
    /// Presents each value as a success.
    public func viewDataChange(for value: Value) -> ViewDataChange<Value>? { .set(value) }
}

extension ViewDataProducer where Updates.Element == ViewDataChange<Value> {
    /// Passes through a change supplied by the producer.
    public func viewDataChange(for change: ViewDataChange<Value>) -> ViewDataChange<Value>? { change }
}
