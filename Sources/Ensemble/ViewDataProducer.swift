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

/// One presentation change applied synchronously to a connected destination.
public nonisolated enum ViewDataChange<Value> {
    /// A success supplies a value. A failure keeps the destination's last successful value.
    case result(Result<Value, any Error>)

    /// Replaces availability and error together. Unavailable input clears any previous value,
    /// even when the snapshot reports a failure. An available optional `nil` remains available.
    case snapshot(value: ViewDataAvailability<Value>, error: (any Error)?)

    /// Clears the previous value and error while keeping the subscription alive.
    case reset
}

extension ViewDataChange: Sendable where Value: Sendable {}

/// A source that owns its cache, update sequence, and loading policy.
///
/// Return a producer from `@ViewDataSource(producer:)`. The default receiver handles streams
/// of `Value`, `Result<Value, Failure>`, or ``ViewDataChange``. Implement ``viewDataReceive(_:into:)``
/// to adapt custom elements, filter updates, or publish several changes.
///
/// For a sequence of values or Swift results alone, use `@ViewDataSource(stream:refresh:)`.
/// A producer that also conforms to `AsyncSequence` can use itself as its update sequence.
public nonisolated protocol ViewDataProducer<Value> {
    /// The successful value presented by the destination's ``ViewData``.
    associatedtype Value

    /// The sequence returned for each subscription. Its elements can differ from ``Value``.
    associatedtype Updates: AsyncSequence

    /// The successful value already held by the producer, if any.
    ///
    /// Ensemble reads this on first access and again after creating the first iterator, before
    /// requesting work. An identity change creates a producer at connection time and reads it once.
    @MainActor var availability: ViewDataAvailability<Value> { get }

    /// Supplies an independent subscription to the producer's updates.
    ///
    /// Ensemble creates its iterator before calling ``viewDataLoad(_:)``. Register at sequence or
    /// iterator creation, or buffer or replay updates until the subscription is ready.
    @MainActor func viewDataUpdates() -> Updates

    /// Applies an accepted element on the main actor.
    ///
    /// Skip an element by returning without calling the sink. Each call publishes separately.
    /// Use ``ViewDataSink/replace(value:error:)`` to apply availability and error together.
    @MainActor func viewDataReceive(_ element: Updates.Element, into sink: ViewDataSink<Value>)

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

extension ViewDataProducer where Updates.Element == Value {
    /// Presents each value as a success.
    public func viewDataReceive(_ value: Value, into sink: ViewDataSink<Value>) {
        sink.set(value)
    }
}

extension ViewDataProducer {
    /// Presents a success or a failure that retains the last successful value.
    public func viewDataReceive<Failure: Error>(_ result: Result<Value, Failure>, into sink: ViewDataSink<Value>)
    where Updates.Element == Result<Value, Failure> {
        sink.receive(result)
    }
}

extension ViewDataProducer where Updates.Element == ViewDataChange<Value> {
    /// Applies the producer's presentation change directly.
    public func viewDataReceive(_ change: ViewDataChange<Value>, into sink: ViewDataSink<Value>) {
        sink.apply(change)
    }
}
