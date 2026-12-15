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

import Observation
@testable import Ensemble

// Typed fixtures exercise the same generated declarations as clients. Keep each fixture alive
// for the source's lifetime; ViewData deliberately holds its owning model weakly.
final class SourceFixture<Value, Source: AsyncSequence> {
    let initial: ViewDataAvailability<Value>
    private var makeSource: @MainActor () -> Source
    private let inputs = SourceFixtureInputs()
    private let refreshAction: (@MainActor () async throws -> Void)?
    private let adapter: @MainActor (SourceFixture<Value, Source>, Source.Element, ViewDataSink<Value>) -> Void

    var sourceID: Int { inputs.revision }

    var factory: @MainActor () -> Source {
        get { makeSource }
        set {
            makeSource = newValue
            inputs.revision += 1
        }
    }

    @ViewDataSource(
        id: \.sourceID,
        initial: { (model: Self) in model.initial },
        stream: { model in model.factory() },
        refresh: .resubscribe,
        receive: { model, element, sink in model.adapter(model, element, sink) }
    )
    private var cold: ViewData<Value>

    @ViewDataSource(
        id: \.sourceID,
        initial: { (model: Self) in model.initial },
        stream: { model in model.factory() },
        refresh: .perform { model, _ in try await model.refreshAction?() },
        receive: { model, element, sink in model.adapter(model, element, sink) }
    )
    private var hot: ViewData<Value>

    @ViewDataSource(
        id: \.sourceID,
        initial: { (model: Self) in model.initial },
        stream: { model in model.factory() },
        refresh: .disabled,
        receive: { model, element, sink in model.adapter(model, element, sink) }
    )
    var passive: ViewData<Value>

    var data: ViewData<Value> {
        refreshAction == nil ? cold : hot
    }

    convenience init<Failure: Error>(
        _ initial: ViewDataAvailability<Value> = .unavailable,
        make: @escaping @MainActor () -> Source,
        refresh: (@MainActor () async throws -> Void)? = nil,
        receive: (@MainActor (SourceFixture<Value, Source>, Source.Element, ViewDataSink<Value>) -> Void)? = nil
    ) where Source.Element == Result<Value, Failure> {
        self.init(
            initial, make: make, refresh: refresh,
            receive: receive ?? { _, result, sink in sink.receive(result) }
        )
    }

    init(
        _ initial: ViewDataAvailability<Value> = .unavailable,
        make: @escaping @MainActor () -> Source,
        refresh: (@MainActor () async throws -> Void)? = nil,
        receive: @escaping @MainActor (SourceFixture<Value, Source>, Source.Element, ViewDataSink<Value>) -> Void
    ) {
        self.initial = initial
        self.makeSource = make
        self.refreshAction = refresh
        self.adapter = receive
    }
}

@Observable
private final class SourceFixtureInputs {
    var revision = 0
}
