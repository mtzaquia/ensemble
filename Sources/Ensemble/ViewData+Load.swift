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

extension ViewData {
    /// Performs one throwing asynchronous operation and applies its result to presentation state.
    ///
    /// If the caller is already cancelled, this method leaves presentation unchanged and skips
    /// `operation`. Otherwise, loading begins before the operation runs. A returned value becomes
    /// the latest successful value. A thrown error enters failure and preserves the latest value.
    ///
    /// If the caller cancels during loading or the operation throws `CancellationError`, the
    /// load discards its result. It restores the previous outcome only if its loading transition
    /// is still current. An operation that ignores cancellation can keep running until it returns.
    ///
    /// A load does not cancel or replace a binding for the same destination. Load completions and
    /// bound results are accepted in arrival order. The load follows the lifetime of the caller's
    /// task and does not install a retry action.
    ///
    /// - Parameter operation: The one-shot asynchronous operation to perform.
    public func load(_ operation: () async throws -> Value) async {
        guard !Task.isCancelled else { return }
        let identifier = ObjectIdentifier(self)
        ensembleLog.ensembleDebug(.loadStarted(destination: identifier))
        let loadingToken = beginLoading()

        do {
            // A synchronous presentation observer can cancel the caller during beginLoading().
            try Task.checkCancellation()
            let value = try await operation()
            try Task.checkCancellation()
            set(value)
            ensembleLog.ensembleDebug(.loadSucceeded(destination: identifier))
        } catch where error is CancellationError || Task.isCancelled {
            finishLoading(loadingToken)
            ensembleLog.ensembleDebug(.loadCancelled(destination: identifier))
        } catch {
            fail(error)
            ensembleLog.ensembleDebug(.loadFailed(destination: identifier, error: error))
        }
    }
}
