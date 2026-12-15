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

/// A presentation change emitted by a loadable producer or translated from its native updates.
@available(*, deprecated, message: "Use ViewDataChange and handle its snapshot case.")
public nonisolated enum ViewDataUpdate<Value> {
    /// Replaces the value on success or presents a failure while retaining the latest success.
    case result(Result<Value, any Error>)

    /// Clears presentation, including the latest successful value.
    case reset
}

@available(*, deprecated)
extension ViewDataUpdate: Sendable where Value: Sendable {}

/// A result or reset producer using the original 3.x mapping contract.
@available(*, deprecated, message: "Use ViewDataProducer. Adapt custom elements in viewDataReceive(_:into:).")
public nonisolated protocol ViewDataLoadableSource<Value> {
    associatedtype Value
    associatedtype Updates: AsyncSequence

    @MainActor var availability: ViewDataAvailability<Value> { get }
    @MainActor func viewDataUpdates() -> Updates
    @MainActor func viewDataReceive(_ element: Updates.Element, into sink: ViewDataSink<Value>)
    @MainActor func viewDataLoad(_ request: ViewDataLoadRequest) async

    /// Translates a native element into a legacy result or reset.
    @MainActor func viewDataUpdate(for element: Updates.Element) -> ViewDataUpdate<Value>
}

@available(*, deprecated)
extension ViewDataLoadableSource {
    public func viewDataReceive(_ element: Updates.Element, into sink: ViewDataSink<Value>) {
        sink.receive(viewDataUpdate(for: element))
    }
}

@available(*, deprecated)
extension ViewDataLoadableSource where Updates.Element == ViewDataUpdate<Value> {
    /// Applies native Ensemble updates directly.
    public func viewDataUpdate(for element: Updates.Element) -> ViewDataUpdate<Value> { element }
}

@available(*, deprecated)
extension ViewDataLoadableSource where Self: AsyncSequence, Updates == Self {
    public func viewDataUpdates() -> Self { self }
}

/// Declares a fixed producer using the original 3.x protocol.
@available(*, deprecated, message: "Migrate to ViewDataProducer. Any receive: closure is ignored. The producer's viewDataReceive(_:into:) handles updates.")
@attached(accessor, names: named(get))
@attached(peer, names: prefixed(_))
public macro ViewDataSource<Owner: AnyObject, Source: ViewDataLoadableSource>(
    updates: @escaping @MainActor (Owner) -> Source,
    receive: (@MainActor (Owner, Source.Updates.Element, ViewDataSink<Source.Value>) -> Void)? = nil
) = #externalMacro(module: "EnsembleMacros", type: "ViewDataSourceMacro")

/// Selects a producer by identity using the original 3.x protocol.
@available(*, deprecated, message: "Migrate to ViewDataProducer. Any receive: closure is ignored. The producer's viewDataReceive(_:into:) handles updates.")
@attached(accessor, names: named(get))
@attached(peer, names: prefixed(_))
public macro ViewDataSource<Owner: AnyObject, ID: Equatable, Source: ViewDataLoadableSource>(
    id: KeyPath<Owner, ID>,
    updates: @escaping @MainActor (Owner) -> Source,
    receive: (@MainActor (Owner, Source.Updates.Element, ViewDataSink<Source.Value>) -> Void)? = nil
) = #externalMacro(module: "EnsembleMacros", type: "ViewDataSourceMacro")

// Adding an inherited protocol to ViewDataLoadableSource breaks conditional conformances.
// Bridge at the macro boundary so both APIs share the same subscription and lifetime.
@available(*, deprecated)
struct LegacyProducer<Source: ViewDataLoadableSource>: ViewDataProducer {
    let source: Source

    var availability: ViewDataAvailability<Source.Value> { source.availability }
    func viewDataUpdates() -> Source.Updates { source.viewDataUpdates() }
    func viewDataReceive(_ element: Source.Updates.Element, into sink: ViewDataSink<Source.Value>) {
        source.viewDataReceive(element, into: sink)
    }
    func viewDataLoad(_ request: ViewDataLoadRequest) async { await source.viewDataLoad(request) }
}
