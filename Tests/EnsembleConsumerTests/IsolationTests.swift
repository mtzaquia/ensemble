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

import Ensemble
import Testing

// Synthesized conformances must work in a consumer without main-actor isolation.
private nonisolated struct CacheKey: Hashable, Sendable {
    var value: ViewDataAvailability<Int>
    var source: AsyncContentSource = .latest
    var retention: AsyncContentRetention = .always
    var placeholder: AsyncContentPlaceholder<Int?> = .none
    var reason: ViewDataReloadReason = .automatic
    var request: ViewDataLoadRequest = .initial
}

private nonisolated struct Diagnostics: Equatable, Sendable {
    var phase: ViewData<Int>.Phase.Kind
    var level: Ensemble.DebugLogLevel
}

@Test("Consumers can derive equality and hashing outside the main actor")
nonisolated func nonisolatedValueTypes() {
    let keys: Set<CacheKey> = [
        CacheKey(value: .available(0)),
        CacheKey(value: .unavailable),
    ]
    #expect(keys.count == 2)
    #expect(!keys.contains(CacheKey(value: .available(0), placeholder: .value(nil))))
    #expect(keys.contains(CacheKey(value: .available(0))))

    let loading = Diagnostics(phase: .loading, level: .trace)
    #expect(loading == Diagnostics(phase: .loading, level: .trace))
    #expect(loading != Diagnostics(phase: .failure, level: .trace))
}
