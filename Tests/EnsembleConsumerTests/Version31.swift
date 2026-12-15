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
import SwiftUI

// Keep this compile fixture usable with both v3.1.0 and the current package.
// The deprecated context keeps expected warnings out of the modern examples.
@available(*, deprecated)
@MainActor
private final class Version31Store: ViewDataLoadableSource {
    var availability: ViewDataAvailability<Int> { .available(7) }
    func viewDataUpdates() -> AsyncStream<ViewDataUpdate<Int>> { AsyncStream { $0.finish() } }
    func viewDataLoad(_ request: ViewDataLoadRequest) async {}

    func viewDataReceive(_ update: ViewDataUpdate<Int>, into sink: ViewDataSink<Int>) {
        switch update {
        case .result(let result): sink.receive(result)
        case .reset: sink.receive(update)
        }
    }
}

@available(*, deprecated)
@MainActor
private final class Version31Model {
    let store = Version31Store()
    var filter = 0

    func values() -> AsyncStream<Result<Int, Never>> { AsyncStream { $0.finish() } }

    @ViewDataSource(make: { (model: Self) in model.values() })
    var results: ViewData<Int>

    @ViewDataSource(
        id: \Self.filter, initial: { _ in .available(7) }, make: { $0.values() },
        refresh: { model, reason in await model.store.viewDataLoad(.reload(reason)) },
        allowsReload: true, receive: { _, result, sink in sink.receive(result) }
    )
    var adapted: ViewData<Int>

    @ViewDataSource(updates: { (model: Self) in model.store })
    var fixed: ViewData<Int>

    @ViewDataSource(id: \Self.filter, updates: { $0.store })
    var selected: ViewData<Int>

    @ViewDataSource(updates: { (model: Self) in model.store }, receive: { _, _, _ in })
    var legacyFixed: ViewData<Int>

    @ViewDataSource(id: \Self.filter, updates: { $0.store }, receive: { _, _, _ in })
    var legacySelected: ViewData<Int>
}

@available(*, deprecated)
private struct Version31Screen: View {
    let score: ViewData<Int>
    let optional: ViewData<Int?>

    var body: some View {
        List {
            AsyncContent(score, loading: .hidden) { _, _ in Text("Score") }
            AsyncContent(score, loading: .placeholder(0), failure: .retained) { _, _ in
                Text("Score")
            } failure: { _, _ in Text("Offline") }
            AsyncContent(unwrapping: optional, failure: .hidden) { _, _ in Text("Score") }
            AsyncContent(unwrapping: optional, failure: .failureContent) { _, _ in
                Text("Score")
            } failure: { _, _ in Text("Offline") }
        }
        .phaseAnimation(.default)
        .animation(.default, value: score.latestValueRevision)
    }
}
