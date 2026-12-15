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

/// Applies a source-specific binding update to presentation state.
///
/// Ensemble supplies a sink to a loadable producer or a `@ViewDataSource(make:)` adapter.
/// Its actions are ignored after source inputs change or the connection is cancelled.
@MainActor
public struct ViewDataSink<Value> {
    private let deliver: @MainActor (ViewDataChange<Value>) -> Void

    init(apply: @escaping @MainActor (ViewDataChange<Value>) -> Void) {
        self.deliver = apply
    }

    /// Applies one change synchronously if this connection is still current.
    public func apply(_ change: ViewDataChange<Value>) {
        deliver(change)
    }

    /// Publishes a success, including a successful `nil` when `Value` is optional.
    public func set(_ value: Value) {
        apply(.result(.success(value)))
    }

    /// Publishes a failure while retaining the latest success and keeping the subscription alive.
    ///
    /// Use ``replace(value:error:)`` when the same event also supplies a new value.
    public func fail(_ error: any Error) {
        apply(.result(.failure(error)))
    }

    /// Replaces the value and error in one presentation change.
    ///
    /// An unavailable value clears any previous success. With no error, the resulting phase
    /// is empty or successful according to availability. An error always enters failure.
    public func replace(value: ViewDataAvailability<Value>, error: (any Error)?) {
        apply(.snapshot(value: value, error: error))
    }

    /// Applies a success or failure without ending the binding.
    ///
    /// A success replaces the latest value. A failure enters the failure phase while preserving
    /// the latest successful value.
    ///
    /// Pass an existing typed `Result` here. For a plain value, use ``set(_:)``.
    ///
    /// - Parameter result: The accepted result to apply.
    public func receive<Failure: Error>(_ result: Result<Value, Failure>) {
        switch result {
        case .success(let value): set(value)
        case .failure(let error): fail(error)
        }
    }

    /// Accepts a result such as `sink.receive(.success(value))` without a typed failure.
    public func receive(_ result: Result<Value, any Error>) {
        apply(.result(result))
    }

    /// Applies a loadable source's result or reset.
    @available(*, deprecated, message: "Use apply(_:) with ViewDataChange.")
    public func receive(_ update: ViewDataUpdate<Value>) {
        switch update {
        case .result(let result): receive(result)
        case .reset: reset()
        }
    }

    /// Returns presentation state to empty without ending the binding.
    public func reset() {
        apply(.reset)
    }
}

// The macro expands in the caller's module. Keep overload selection on the typed sink
// so a Result or ViewDataChange can itself be the destination's value.
extension ViewDataSink {
    /// Forwards a plain source element from a generated `@ViewDataSource` adapter.
    public func _receive(_ value: Value) { set(value) }

    /// Forwards a result from a generated `@ViewDataSource` adapter.
    public func _receive<Failure: Error>(_ result: Result<Value, Failure>) { receive(result) }

    /// Forwards a presentation change from a generated `@ViewDataSource` adapter.
    public func _receive(_ change: ViewDataChange<Value>) { apply(change) }
}
