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

// MARK: - Value streams

/// Declares a model-owned stream of values, Swift results or ``ViewDataChange`` elements.
///
/// ```swift
/// @ViewDataSource(make: { (model: Self) in model.repository.values() })
/// var entries: ViewData<[Entry]>
/// ```
///
/// A stream of `[Entry]` supplies successive successes. A stream of `Result<[Entry], Failure>`
/// can also report recoverable failures. A stream of `ViewDataChange<[Entry]>` can additionally
/// replace a snapshot or reset the presentation. Supply `receive:` to customize the mapping.
///
/// Use an instance `var` on a main-actor class. In an `@Observable` model, put
/// `@ObservationIgnored` after this macro. The first read creates and seeds a stable,
/// get-only ``ViewData``. ``AsyncContent`` or ``ViewData/connect()`` starts the subscription
/// outside rendering. It stays connected until the model is released or the stream ends.
///
/// Use inline closures and access the model through the supplied parameter. Annotate one
/// parameter with `Self` so Swift can infer the others. Ensemble holds the model weakly
/// between callbacks. Returned streams manage their own captures and cancellation.
///
/// Source construction runs outside observation tracking. Add `id:` to rebind automatically.
/// Ensemble creates the iterator before calling `refresh`. If observation starts later,
/// buffer or replay updates so an immediate refresh can publish safely.
///
/// - Parameters:
///   - initial: An optional synchronous seed, evaluated once in the first reader's context.
///   - make: Creates a fresh subscription on connection.
///   - refresh: Requests a reload from a hot source. Omit it to resubscribe on reload.
///   - allowsReload: Enables explicit reloads and failure retries. Evaluated on first read.
@attached(accessor, names: named(get))
@attached(peer, names: prefixed(_))
public macro ViewDataSource<Owner: AnyObject, Source: AsyncSequence>(
    initial: (@MainActor (Owner) -> ViewDataAvailability<Source.Element>)? = nil,
    make: @escaping @MainActor (Owner) -> Source,
    refresh: (@MainActor (Owner, ViewDataReloadReason) async -> Void)? = nil,
    allowsReload: Bool = true
) = #externalMacro(module: "EnsembleMacros", type: "ViewDataSourceMacro")

/// Declares a value stream that rebinds when the observable `id` key path changes.
///
/// Rebinding preserves the latest value without reevaluating `initial:`.
/// Use `refresh:` for ongoing streams.
@attached(accessor, names: named(get))
@attached(peer, names: prefixed(_))
public macro ViewDataSource<Owner: AnyObject, ID: Equatable, Source: AsyncSequence>(
    id: KeyPath<Owner, ID>,
    initial: (@MainActor (Owner) -> ViewDataAvailability<Source.Element>)? = nil,
    make: @escaping @MainActor (Owner) -> Source,
    refresh: (@MainActor (Owner, ViewDataReloadReason) async -> Void)? = nil,
    allowsReload: Bool = true
) = #externalMacro(module: "EnsembleMacros", type: "ViewDataSourceMacro")

// MARK: - Result streams

/// Declares a model-owned stream of `Result` values.
///
/// A failure retains the last successful value. A later success recovers the same
/// subscription. Supply `receive:` to override the default mapping for each result.
@attached(accessor, names: named(get))
@attached(peer, names: prefixed(_))
public macro ViewDataSource<Owner: AnyObject, Value, Source: AsyncSequence, SourceError: Error>(
    initial: (@MainActor (Owner) -> ViewDataAvailability<Value>)? = nil,
    make: @escaping @MainActor (Owner) -> Source,
    refresh: (@MainActor (Owner, ViewDataReloadReason) async -> Void)? = nil,
    allowsReload: Bool = true,
    receive: (@MainActor (Owner, Source.Element, ViewDataSink<Value>) -> Void)? = nil
) = #externalMacro(module: "EnsembleMacros", type: "ViewDataSourceMacro")
where Source.Element == Result<Value, SourceError>

/// Declares a `Result` stream that rebinds when its identity changes.
///
/// ```swift
/// @ViewDataSource(id: \Self.filter, make: { $0.repository.values(for: $0.filter) })
/// @ObservationIgnored
/// var entries: ViewData<[Entry]>
/// ```
///
/// Only the key path is observed. Include every input that selects the subscription
/// in its `Equatable` value. Equal identities preserve the connection, sinks, and retry.
/// A change replaces the subscription and keeps the last success without reapplying
/// the seed or requesting a refresh. Call ``ViewData/reset()`` before changing identities
/// if the previous value should be discarded.
///
/// - Parameters:
///   - id: A key-path literal selecting the subscription. Use `\Self` as its root to infer the model.
///   - initial: An optional synchronous seed, evaluated once on first read.
///   - make: Creates a fresh subscription for the current identity.
///   - refresh: Requests a reload from a hot source. Omit it to resubscribe on reload.
///   - allowsReload: Enables explicit reloads and failure retries.
///   - receive: Overrides the default handling of each `Result`.
@attached(accessor, names: named(get))
@attached(peer, names: prefixed(_))
public macro ViewDataSource<Owner: AnyObject, ID: Equatable, Value, Source: AsyncSequence, SourceError: Error>(
    id: KeyPath<Owner, ID>,
    initial: (@MainActor (Owner) -> ViewDataAvailability<Value>)? = nil,
    make: @escaping @MainActor (Owner) -> Source,
    refresh: (@MainActor (Owner, ViewDataReloadReason) async -> Void)? = nil,
    allowsReload: Bool = true,
    receive: (@MainActor (Owner, Source.Element, ViewDataSink<Value>) -> Void)? = nil
) = #externalMacro(module: "EnsembleMacros", type: "ViewDataSourceMacro")
where Source.Element == Result<Value, SourceError>

// MARK: - Change streams

/// Declares a stream of ``ViewDataChange`` elements, applied one at a time to the destination.
///
/// Use a snapshot to deliver availability and an error in a single presentation update.
@attached(accessor, names: named(get))
@attached(peer, names: prefixed(_))
public macro ViewDataSource<Owner: AnyObject, Value, Source: AsyncSequence>(
    initial: (@MainActor (Owner) -> ViewDataAvailability<Value>)? = nil,
    make: @escaping @MainActor (Owner) -> Source,
    refresh: (@MainActor (Owner, ViewDataReloadReason) async -> Void)? = nil,
    allowsReload: Bool = true,
    receive: (@MainActor (Owner, Source.Element, ViewDataSink<Value>) -> Void)? = nil
) = #externalMacro(module: "EnsembleMacros", type: "ViewDataSourceMacro")
where Source.Element == ViewDataChange<Value>

/// Declares a ``ViewDataChange`` stream that rebinds when the observable `id` key path changes.
///
/// Rebinding preserves the last successful value until the new stream replaces or clears it.
@attached(accessor, names: named(get))
@attached(peer, names: prefixed(_))
public macro ViewDataSource<Owner: AnyObject, ID: Equatable, Value, Source: AsyncSequence>(
    id: KeyPath<Owner, ID>,
    initial: (@MainActor (Owner) -> ViewDataAvailability<Value>)? = nil,
    make: @escaping @MainActor (Owner) -> Source,
    refresh: (@MainActor (Owner, ViewDataReloadReason) async -> Void)? = nil,
    allowsReload: Bool = true,
    receive: (@MainActor (Owner, Source.Element, ViewDataSink<Value>) -> Void)? = nil
) = #externalMacro(module: "EnsembleMacros", type: "ViewDataSourceMacro")
where Source.Element == ViewDataChange<Value>

// MARK: - Custom streams

/// Declares a stream of plain values or custom events with an explicit adapter.
///
/// ```swift
/// @ViewDataSource(
///     make: { (model: Self) in model.repository.batches() },
///     receive: { _, entries, sink in sink.set(entries.count) }
/// )
/// var count: ViewData<Int>
/// ```
///
/// The adapter runs synchronously on the main actor. Its ``ViewDataSink`` accepts
/// changes only while the subscription is current.
///
/// - Parameters:
///   - initial: An optional synchronous seed, evaluated once on first read.
///   - make: Creates a fresh subscription on connection.
///   - refresh: Requests a reload from a hot source. Omit it to resubscribe on reload.
///   - allowsReload: Enables explicit reloads and failure retries.
///   - receive: Applies each element using the model and the current subscription's sink.
@attached(accessor, names: named(get))
@attached(peer, names: prefixed(_))
public macro ViewDataSource<Owner: AnyObject, Value, Source: AsyncSequence>(
    initial: (@MainActor (Owner) -> ViewDataAvailability<Value>)? = nil,
    make: @escaping @MainActor (Owner) -> Source,
    refresh: (@MainActor (Owner, ViewDataReloadReason) async -> Void)? = nil,
    allowsReload: Bool = true,
    receive: @escaping @MainActor (Owner, Source.Element, ViewDataSink<Value>) -> Void
) = #externalMacro(module: "EnsembleMacros", type: "ViewDataSourceMacro")

/// Declares a custom stream that rebinds when its identity changes.
///
/// Changing the identity invalidates the old sink and preserves the last success.
///
/// - Parameters:
///   - id: A key-path literal selecting the subscription.
///   - initial: An optional synchronous seed, evaluated once on first read.
///   - make: Creates a fresh subscription for the current identity.
///   - refresh: Requests a reload from a hot source. Omit it to resubscribe on reload.
///   - allowsReload: Enables explicit reloads and failure retries.
///   - receive: Applies each element using the model and the current subscription's sink.
@attached(accessor, names: named(get))
@attached(peer, names: prefixed(_))
public macro ViewDataSource<Owner: AnyObject, ID: Equatable, Value, Source: AsyncSequence>(
    id: KeyPath<Owner, ID>,
    initial: (@MainActor (Owner) -> ViewDataAvailability<Value>)? = nil,
    make: @escaping @MainActor (Owner) -> Source,
    refresh: (@MainActor (Owner, ViewDataReloadReason) async -> Void)? = nil,
    allowsReload: Bool = true,
    receive: @escaping @MainActor (Owner, Source.Element, ViewDataSink<Value>) -> Void
) = #externalMacro(module: "EnsembleMacros", type: "ViewDataSourceMacro")

// MARK: - Producers

/// Declares a ``ViewDataProducer`` that owns its cache, stream, and loading policy.
///
/// ```swift
/// @ViewDataSource(updates: { (model: Self) in model.store })
/// var entries: ViewData<[Entry]>
/// ```
///
/// The first read seeds the data from the producer. Connecting subscribes, checks the
/// cache again, and normally requests the initial load. A first reload with an explicit
/// reason requests `reload(reason)` instead. Reload and retry reuse the producer,
/// resubscribing if its stream has ended.
///
/// - Parameter updates: Returns the producer without starting work.
@attached(accessor, names: named(get))
@attached(peer, names: prefixed(_))
public macro ViewDataSource<Owner: AnyObject, Source: ViewDataProducer>(
    updates: @escaping @MainActor (Owner) -> Source
) = #externalMacro(module: "EnsembleMacros", type: "ViewDataSourceMacro")

/// Selects a ``ViewDataProducer`` by its observable identity.
///
/// Each new identity replaces the previous presentation with the selected producer's
/// cached availability, even when unavailable. A connected source requests an initial load
/// unless a reload with an explicit reason selected the new identity.
///
/// - Parameters:
///   - id: A key-path literal selecting the producer, such as `\Self.accountID`.
///   - updates: Returns the producer for the current identity without starting work.
@attached(accessor, names: named(get))
@attached(peer, names: prefixed(_))
public macro ViewDataSource<Owner: AnyObject, ID: Equatable, Source: ViewDataProducer>(
    id: KeyPath<Owner, ID>,
    updates: @escaping @MainActor (Owner) -> Source
) = #externalMacro(module: "EnsembleMacros", type: "ViewDataSourceMacro")
