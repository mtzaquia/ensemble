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
    /// Performs a one-shot operation and publishes its outcome only while its load is current.
    ///
    /// If the caller is already cancelled, this method leaves presentation unchanged and skips
    /// `operation`. Otherwise, loading begins before the operation runs. A success replaces
    /// the latest value. A failure preserves it and presents the error.
    ///
    /// A newer load, a published source update, or ``reset()`` supersedes this load. Its value
    /// or error is then ignored, even if the newer load is later cancelled. Superseding a load
    /// leaves its operation running in the caller's task.
    ///
    /// If the caller cancels during loading or the operation throws `CancellationError`, the
    /// load discards its result. It restores the previous outcome only if its loading transition
    /// is still current. An operation that ignores cancellation can keep running until it returns.
    ///
    /// The operation leaves any source subscription and retry action intact. It does not
    /// install a retry action of its own.
    ///
    /// - Parameter operation: The one-shot asynchronous operation to perform.
    public func load(_ operation: () async throws -> Value) async {
        guard !Task.isCancelled else { return }
        let identifier = ObjectIdentifier(self)
        ensembleLog.ensembleDebug(.loadStarted(destination: identifier))
        let loadingToken = beginLoading()
        let result: Result<Value, any Error>

        do {
            // A synchronous presentation observer can cancel the caller during beginLoading().
            try Task.checkCancellation()
            let value = try await operation()
            try Task.checkCancellation()
            result = .success(value)
        } catch where error is CancellationError || Task.isCancelled {
            finishLoading(loadingToken)
            ensembleLog.ensembleDebug(.loadCancelled(destination: identifier))
            return
        } catch {
            result = .failure(error)
        }

        guard untrackedPresentation.loadingToken == loadingToken else {
            ensembleLog.ensembleDebug(.loadSuperseded(destination: identifier))
            return
        }
        switch result {
        case .success(let value):
            set(value)
            ensembleLog.ensembleDebug(.loadSucceeded(destination: identifier))
        case .failure(let error):
            fail(error)
            ensembleLog.ensembleDebug(.loadFailed(destination: identifier, error: error))
        }
    }
}
