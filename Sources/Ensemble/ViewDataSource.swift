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

@_exported import Observation

/// How a stream connects and responds to reload and failure retry.
///
/// Choose a policy for each `@ViewDataSource(stream:refresh:)` declaration.
/// All policies subscribe on connection and replace the subscription when its identity changes.
public nonisolated enum ViewDataRefresh<Owner: AnyObject> {
    /// Start loading on subscription. Reload subscribes again and awaits sequence completion.
    ///
    /// Use this for finite sequences. The first reload can join a pending initial subscription.
    case resubscribe

    /// Observe without entering loading. Ignore reload requests and offer no retry action.
    case disabled

    /// Observe passively and run an action on reload or retry.
    ///
    /// The stream supplies values and clears errors. Returning without an update or
    /// cancelling restores the preceding state, including any failure. Throw to report
    /// a failure while retaining the latest value. Newer updates or requests take precedence.
    case perform(@MainActor (Owner, ViewDataReloadReason) async throws -> Void)
}

/// Declares a stream of values owned by the model.
///
/// ```swift
/// @ViewDataSource(stream: { (model: Self) in model.repository.values() }, refresh: .resubscribe)
/// var entries: ViewData<[Entry]>
/// ```
///
/// Each value becomes a success. Swift `Result` streams also map automatically.
/// Supply `receive:` to adapt custom events. Use `producer:` for a ``ViewDataProducer``
/// that publishes ``ViewDataChange`` or manages its own cache and loading.
///
/// Declare a `var` on a main-actor class. In an `@Observable` model, put `@ObservationIgnored`
/// after this macro. The first read creates and seeds a stable, get-only ``ViewData``.
/// ``AsyncContent`` or ``ViewData/connect()`` requests the connection.
///
/// Use inline closures and access the model through the supplied parameter. Annotate one
/// parameter with `Self` or use a rooted key path such as `id: \Self.filter` to infer the model.
/// Ensemble holds the model weakly between callbacks. Returned streams manage their own
/// captures and cancellation.
///
/// Only the identity projection is tracked. Changing it replaces the subscription and
/// keeps the last success. Call ``ViewData/reset()`` before switching identities if the
/// previous value should be discarded.
///
/// - Parameters:
///   - id: A key-path literal to an observable `Equatable` identity. Omit for a fixed source.
///   - initial: A synchronous seed, evaluated once in the first reader's context.
///   - stream: Creates a fresh subscription on connection.
///   - refresh: A ``ViewDataRefresh`` policy for connection, reload and retry.
@attached(accessor, names: named(get))
@attached(peer, names: prefixed(_))
public macro ViewDataSource<Owner: AnyObject, Source: AsyncSequence>(
    id: PartialKeyPath<Owner>? = nil,
    initial: (@MainActor (Owner) -> ViewDataAvailability<Source.Element>)? = nil,
    stream: @escaping @MainActor (Owner) -> Source,
    refresh: ViewDataRefresh<Owner>
) = #externalMacro(module: "EnsembleMacros", type: "ViewDataSourceMacro")

/// Declares a stream of Swift `Result` values.
///
/// ```swift
/// @ViewDataSource(id: \Self.filter, stream: { $0.repository.results(for: $0.filter) }, refresh: .resubscribe)
/// @ObservationIgnored
/// var entries: ViewData<[Entry]>
/// ```
///
/// A failure retains the last success. A later success recovers the same subscription.
/// Supply `receive:` to override the default mapping. An optional `id:` key path to an
/// `Equatable` value selects the subscription. A change keeps the last success without
/// reapplying the seed or invoking `refresh:`.
@attached(accessor, names: named(get))
@attached(peer, names: prefixed(_))
public macro ViewDataSource<Owner: AnyObject, Value, Source: AsyncSequence, SourceError: Error>(
    id: PartialKeyPath<Owner>? = nil,
    initial: (@MainActor (Owner) -> ViewDataAvailability<Value>)? = nil,
    stream: @escaping @MainActor (Owner) -> Source,
    refresh: ViewDataRefresh<Owner>,
    receive: (@MainActor (Owner, Source.Element, ViewDataSink<Value>) -> Void)? = nil
) = #externalMacro(module: "EnsembleMacros", type: "ViewDataSourceMacro")
where Source.Element == Result<Value, SourceError>

/// Declares a stream with a custom adapter.
///
/// ```swift
/// @ViewDataSource(
///     stream: { (model: Self) in model.repository.batches() },
///     refresh: .disabled,
///     receive: { _, entries, sink in sink.set(entries.count) }
/// )
/// var count: ViewData<Int>
/// ```
///
/// The adapter runs synchronously on the main actor. Its ``ViewDataSink`` accepts
/// changes only while the subscription is current. If the adapter only fails or resets,
/// annotate the sink with its destination type.
///
/// - Parameters:
///   - id: A key-path literal to an observable `Equatable` identity. Omit for a fixed source.
///   - initial: A synchronous seed, evaluated once on first read.
///   - stream: Creates a fresh subscription for the current identity.
///   - refresh: A ``ViewDataRefresh`` policy for connection, reload and retry.
///   - receive: Applies each element using the model and the current subscription's sink.
@attached(accessor, names: named(get))
@attached(peer, names: prefixed(_))
public macro ViewDataSource<Owner: AnyObject, Value, Source: AsyncSequence>(
    id: PartialKeyPath<Owner>? = nil,
    initial: (@MainActor (Owner) -> ViewDataAvailability<Value>)? = nil,
    stream: @escaping @MainActor (Owner) -> Source,
    refresh: ViewDataRefresh<Owner>,
    receive: @escaping @MainActor (Owner, Source.Element, ViewDataSink<Value>) -> Void
) = #externalMacro(module: "EnsembleMacros", type: "ViewDataSourceMacro")

/// Declares a ``ViewDataProducer`` that owns its cache, stream and loading policy.
///
/// ```swift
/// @ViewDataSource(producer: { (model: Self) in model.store })
/// var entries: ViewData<[Entry]>
/// ```
///
/// The first read seeds the data from the producer. Connecting subscribes, checks the
/// cache again, and normally requests the initial load. A first reload with an explicit
/// reason requests `reload(reason)` instead. Reload and retry reuse the producer,
/// resubscribing if its stream has ended.
///
/// A change of identity selects a new producer and replaces the previous presentation
/// with its cached availability, even when unavailable.
///
/// - Parameters:
///   - id: A key-path literal to an observable `Equatable` identity, such as `\Self.accountID`.
///     Omit for a fixed producer.
///   - producer: Returns the producer for the current identity without starting work.
@attached(accessor, names: named(get))
@attached(peer, names: prefixed(_))
public macro ViewDataSource<Owner: AnyObject, Source: ViewDataProducer>(
    id: PartialKeyPath<Owner>? = nil,
    producer: @escaping @MainActor (Owner) -> Source
) = #externalMacro(module: "EnsembleMacros", type: "ViewDataSourceMacro")
