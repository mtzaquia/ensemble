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

extension Ensemble {
    /// Reloads each distinct source concurrently and waits for every request.
    ///
    /// Each source follows ``ViewData/reload()``, including sharing startup work.
    /// Failures stay local to each source. Caller cancellation propagates to outstanding
    /// requests. Streamed updates may arrive after the batch returns.
    ///
    /// ```swift
    /// await Ensemble.reload(model.profile, model.activity, model.notifications)
    /// ```
    ///
    /// - Parameter sources: Independent sources, which may hold different value types.
    @MainActor
    public static func reload<each Value>(_ sources: repeat ViewData<each Value>) async {
        await reload(trigger: .standard, repeat each sources)
    }

    /// Reloads each distinct source concurrently with the same explicit reason.
    ///
    /// Each source follows ``ViewData/reload(_:)``. The batch waits for every request.
    ///
    /// - Parameters:
    ///   - reason: The reason to pass to each producer or refresh action.
    ///   - sources: Independent sources, which may hold different value types.
    @MainActor
    public static func reload<each Value>(
        _ reason: ViewDataReloadReason,
        _ sources: repeat ViewData<each Value>
    ) async {
        await reload(trigger: .explicit(reason), repeat each sources)
    }

    @MainActor
    private static func reload<each Value>(
        trigger: EnsembleReloadTrigger,
        _ sources: repeat ViewData<each Value>
    ) async {
        guard !Task.isCancelled else { return }
        await withTaskGroup(of: Void.self) { group in
            var identities: Set<ObjectIdentifier> = []
            for source in repeat each sources {
                guard let binding = source.binding, binding.canReload else { continue }
                guard identities.insert(ObjectIdentifier(source)).inserted else { continue }
                group.addTask { await binding.reload(trigger) }
            }
        }
    }
}
