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
import Testing

@Suite("Public SwiftUI presentation")
@MainActor
struct PresentationTests {
    @Test("A conditional unwrapping placeholder can change without branching around the builder")
    func conditionalPlaceholder() throws {
        struct Summary {
            let title: String
            static let placeholder = Summary(title: "Loading")
        }
        let data = ViewData<Summary?>()
        var contexts: [AsyncContentContext] = []
        func card(enabled: Bool) -> some View {
            AsyncContent(unwrapping: data, placeholder: enabled ? .value(.placeholder) : .none) { summary, context in
                contexts.append(context)
                return Text(summary.title)
            }
        }

        let renderer = ImageRenderer(content: card(enabled: false).frame(width: 100, height: 40))
        try #require(renderer.cgImage != nil)
        #expect(contexts.isEmpty)
        renderer.content = card(enabled: true).frame(width: 100, height: 40)
        try #require(renderer.cgImage != nil)
        #expect(contexts.last?.isPlaceholder == true)
        contexts.removeAll()
        renderer.content = card(enabled: false).frame(width: 100, height: 40)
        try #require(renderer.cgImage != nil)
        #expect(contexts.isEmpty)
    }

    @Test("Only a successful nil is latest when both builder values are nil")
    func latestOptionalValue() async throws {
        let data = ViewData<Int?>()
        var latest: Bool?
        func render() -> some View {
            AsyncContent(data, placeholder: .value(nil)) { _, context in
                latest = context.isLatest
                return Text("Value")
            }
        }

        let renderer = ImageRenderer(content: render())
        try #require(renderer.cgImage != nil)
        #expect(latest == false)
        await data.load { nil }
        renderer.content = render()
        try #require(renderer.cgImage != nil)
        #expect(latest == true)
    }

    @Test("A domain case named none can be a placeholder")
    func domainNone() throws {
        enum Status { case none, active }
        let data = ViewData<Status?>()
        var rendered = false
        let view = AsyncContent(unwrapping: data, placeholder: .value(.none)) { status, context in
            rendered = status == .none && context.isPlaceholder
            return Text("Status")
        }
        try #require(ImageRenderer(content: view).cgImage != nil)
        #expect(rendered)
    }

    @Test("Both builders receive the same failure for different retention policies")
    func failedRefresh() async throws {
        enum Offline: Error { case disconnected }
        let data = ViewData<Int>()
        await data.load { 42 }
        await data.load { throw Offline.disconnected }
        #expect(data.phase.kind == .failure)

        var retainedValue: Int?
        var inline: AsyncContentFailure?
        var replacement: AsyncContentFailure?
        let views = VStack {
            AsyncContent(data) { value, context in
                retainedValue = value
                inline = context.latestFailure
                return Text(String(value))
            } failure: { _ in
                Text("Offline")
            }
            AsyncContent(data, retaining: .unlessFailure) { value, _ in
                Text(String(value))
            } failure: { failure in
                replacement = failure
                return Text("Offline")
            }
        }
        let renderer = ImageRenderer(content: views)
        try #require(renderer.cgImage != nil)
        #expect(retainedValue == 42)
        #expect(inline?.error as? Offline == .disconnected)
        #expect(replacement?.error as? Offline == .disconnected)
        #expect(inline?.retry == nil)
        #expect(replacement?.retry == nil)
    }
}

// Compile every current initializer shape, including an explicit nil placeholder.
// Passing Int to String.init here also checks the unwrapped builder's value type.
private struct ScoreList: View {
    let score: ViewData<Int>
    let optional: ViewData<Int?>

    var body: some View {
        List {
            AsyncContent(score) { value, _ in Text(String(value)) }
            AsyncContent(score) { value, _ in Text(String(value)) } failure: { failure in
                if let retry = failure.retry { Button("Retry") { retry() } }
            }
            AsyncContent(score, placeholder: .value(0)) { value, _ in Text(String(value)) }
            AsyncContent(score, placeholder: .value(0), retaining: .always) { value, _ in
                Text(String(value))
            } failure: { _ in Text("Offline") }

            AsyncContent(optional, placeholder: .value(nil)) { value, _ in Text(String(value ?? 0)) }
            AsyncContent(unwrapping: optional) { value, _ in Text(String(value)) }
            AsyncContent(unwrapping: optional) { value, _ in
                Text(String(value))
            } failure: { _ in Text("Offline") }
            AsyncContent(unwrapping: optional, placeholder: .none) { value, _ in
                Text(String(value))
            } failure: { _ in Text("Offline") }
            AsyncContent(unwrapping: optional, placeholder: .value(0)) { value, _ in Text(String(value)) }
            AsyncContent(unwrapping: optional, placeholder: .value(0), retaining: .unlessFailure) { value, _ in
                Text(String(value))
            } failure: { _ in Text("Offline") }
        }
        .asyncContentAnimations(phase: .default, content: .snappy)
        .phaseTransition(.opacity.animation(.easeInOut))
    }
}
