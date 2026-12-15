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
    /// - Parameter result: The accepted result to apply.
    public func receive<Failure: Error>(_ result: Result<Value, Failure>) {
        switch result {
        case .success(let value): apply(.result(.success(value)))
        case .failure(let error): apply(.result(.failure(error)))
        }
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
