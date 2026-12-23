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
import SwiftUI
import Testing
@testable import Ensemble

@Suite("Async content")
struct AsyncContentTests {
    enum TestError: Error, Equatable {
        case expected
        case subsequent
    }

    @Test("The content and failure builder API composes")
    func buildersCompose() {
        let data = ViewData<Int>()

        _ = AsyncContent(data) { value, _ in
            Text("\(value)")
        }

        _ = AsyncContent(data) { value, _ in
            Text("\(value)")
        } failure: { failure in
            Text(failure.error.localizedDescription)
        }

        _ = AsyncContent(
            data,
            placeholder: .value(0),
            retaining: .unlessFailure
        ) { value, context in
            Text("\(value)").disabled(context.isLoading)
        } failure: { failure in
            Button(failure.error.localizedDescription) {
                failure.retry?()
            }
        }

        _ = AsyncContent(data, retaining: .always) { value, _ in
            Text("\(value)")
        }

        _ = AsyncContent(data, retaining: .always) { value, _ in
            Text("\(value)")
        } failure: { failure in
            Text(failure.error.localizedDescription)
        }

        _ = AsyncContent(data, retaining: .unlessFailure) { value, _ in
            Text("\(value)")
        }

        let optionalData = ViewData<Int?>(.available(42))

        _ = AsyncContent(unwrapping: optionalData) { value, _ in
            Text("\(value)")
        }

        _ = AsyncContent(unwrapping: optionalData) { value, _ in
            Text("\(value)")
        } failure: { failure in
            Text(failure.error.localizedDescription)
        }
    }

    @Test("The phase animation modifier composes across every initializer family")
    func phaseAnimationModifierComposes() {
        let data = ViewData<Int>()
        let optionalData = ViewData<Int?>(.available(42))

        for animation in [Animation.default, nil] {
            _ = AsyncContent(data) { value, _ in
                Text("\(value)")
            }
            .asyncContentAnimations(phase: animation)

            _ = AsyncContent(data) { value, _ in
                Text("\(value)")
            } failure: { failure in
                Text(failure.error.localizedDescription)
            }
            .asyncContentAnimations(phase: animation)

            _ = AsyncContent(unwrapping: optionalData) { value, _ in
                Text("\(value)")
            }
            .asyncContentAnimations(phase: animation)

            _ = AsyncContent(unwrapping: optionalData) { value, _ in
                Text("\(value)")
            } failure: { failure in
                Text(failure.error.localizedDescription)
            }
            .asyncContentAnimations(phase: animation)
        }
    }

    @Test("Constructing AsyncContent does not observe presentation state")
    func constructionDoesNotObservePresentation() {
        let data = ViewData(.available(1))
        let observation = ObservationCounter()

        observation.track {
            _ = AsyncContent(data) { value, _ in
                Text("\(value)")
            }
            .asyncContentAnimations(phase: .snappy)
        }

        data.reset()

        #expect(observation.cycles == 0)
    }

    @Test("Presentation writes do not register observation dependencies", arguments: [false, true])
    func writesDoNotObservePresentation(animated: Bool) {
        let data = ViewData(.available(1))
        let adapter = AsyncContentObservation()
        adapter.bind(
            to: .value(data),
            selection: animated ? AsyncContentAnimationSelection(
                AsyncContentAnimationCoordinator(), shown: .content, placeholder: 0, failure: .retainedOrFailure
            ) : nil
        )
        let observation = ObservationCounter()
        withExtendedLifetime(adapter) {
            observation.track {
                data.set(2)
                let token = data.beginLoading()
                data.finishLoading(token)
                data.reset()
            }
            data.set(3)
        }
        #expect(observation.cycles == 0)
    }

    @Test("AsyncContent observation forwards accepted presentation changes")
    func bodyObservesPresentation() {
        let data = ViewData(.available(1))
        let content = AsyncContentObservation()
        content.bind(to: .value(data))
        let observation = ObservationCounter()

        observation.track {
            _ = content.revision
        }

        data.reset()

        #expect(observation.cycles == 1)
    }

    @Test("AsyncContent observation rebinds without duplicate or stale notifications")
    func observationRebinding() {
        let first = ViewData(.available(1))
        let second = ViewData(.available(2))
        let observation = AsyncContentObservation()
        observation.bind(to: .value(first))
        observation.bind(to: .value(first))
        first.set(3)
        #expect(observation.revision == 1)

        observation.bind(to: .value(second))
        first.reset()
        #expect(observation.revision == 1)
        second.reset()
        #expect(observation.revision == 2)
    }

    @Test("The fallback only delivers updates missed by the container")
    func pendingPresentation() {
        let data = ViewData(.available(1))
        let observation = AsyncContentObservation()
        let selection = AsyncContentAnimationSelection(
            AsyncContentAnimationCoordinator(), shown: .content, placeholder: 0, failure: .retainedOrFailure
        )
        observation.bind(to: .value(data), selection: selection)
        data.set(2)
        // A normal render consumes the pending update before the fallback runs.
        observation.bind(to: .value(data), selection: selection)
        observation.deliverPendingUpdate()
        #expect(observation.revision == 0)

        // A copied environment can miss multiple writes before its next render.
        data.set(3)
        data.set(4)
        observation.deliverPendingUpdate()
        observation.deliverPendingUpdate()
        #expect(observation.revision == 1)

        data.reset()
        let replacement = ViewData(.available(5))
        observation.bind(to: .value(replacement), selection: selection)
        observation.deliverPendingUpdate()
        #expect(observation.revision == 1)
    }

    @Test("Presentation observation does not retain its view adapter or data")
    func observationLifetime() {
        let observation = AsyncContentObservation()
        weak var weakData: ViewData<Int>?
        do {
            let data = ViewData(.available(1))
            weakData = data
            observation.bind(to: .value(data))
        }
        #expect(weakData == nil)

        let data = ViewData(.available(1))
        weak var weakObservation: AsyncContentObservation?
        do {
            let temporary = AsyncContentObservation()
            weakObservation = temporary
            temporary.bind(to: .value(data))
        }
        #expect(weakObservation == nil)
        data.reset()
    }

    @Test("The animation reader distinguishes a successful nil from an unwrapped nil")
    func animationProjection() {
        let data = ViewData<Int?>(.available(nil))
        let direct = AsyncContentData.value(data).makeAnimationReader()
        let unwrapped = AsyncContentData.optionalValue(data).makeAnimationReader()
        let coordinator = AsyncContentAnimationCoordinator()
        let retained = AsyncContentAnimationSelection(
            coordinator, shown: .content, placeholder: 0, failure: .retainedOrFailure
        )
        let replacing = AsyncContentAnimationSelection(
            coordinator, shown: .content, placeholder: 0, failure: .failureContent
        )

        #expect(direct(retained) == .content)
        #expect(unwrapped(retained) == .hidden)
        data.beginLoading()
        #expect(direct(retained) == .content)
        #expect(unwrapped(retained) == .placeholder)
        data.replace(value: .available(2), error: TestError.expected)
        #expect(unwrapped(retained) == .content)
        #expect(unwrapped(replacing) == .failure)
        data.beginLoading()
        #expect(unwrapped(replacing) == .failure)
        data.reset()
        #expect(unwrapped(retained) == .placeholder)
    }

    @Test("Animated observation retains neither the source nor its placeholder")
    func animationLifetime() {
        final class Payload {}
        let observation = AsyncContentObservation()
        weak var weakData: ViewData<Payload>?
        weak var weakPlaceholder: Payload?
        let coordinator = AsyncContentAnimationCoordinator()
        do {
            let data = ViewData<Payload>()
            let placeholder = Payload()
            weakData = data
            weakPlaceholder = placeholder
            observation.bind(
                to: .value(data),
                selection: AsyncContentAnimationSelection(
                    coordinator, shown: .placeholder,
                    placeholder: placeholder, failure: .retainedOrHidden
                )
            )
            data.set(Payload())
        }
        #expect(weakData == nil)
        #expect(weakPlaceholder == nil)
        #expect(observation.revision == 0)
        #expect(coordinator.revisions.phase == 1)
    }

    @Test("AsyncContent resolves the current presentation")
    func resolvesCurrentPresentation() throws {
        let data = ViewData(.available(1))
        let content = AsyncContent(data) { value, _ in
            Text("\(value)")
        }

        data.set(2)

        #expect(try #require(content.rendering.content).value == 2)
    }

    @Test("Configured phase animation replaces the transaction animation")
    func configuredPhaseAnimation() {
        var transaction = Transaction(animation: .linear)

        applyAsyncContentAnimation(.snappy, to: &transaction)

        #expect(transaction.animation == .snappy)
    }

    @Test("Nil phase animation preserves inherited structural or consumer animation")
    func nilPhaseAnimationPreservesInheritedTransaction() {
        var transaction = Transaction(animation: .default)

        applyAsyncContentAnimation(nil, to: &transaction)

        #expect(transaction.animation == .default)
        #expect(transaction.disablesAnimations == false)
    }

    @Test("Phase animation respects transactions that disable animations")
    func disabledAnimationTransaction() {
        var transaction = Transaction()
        transaction.disablesAnimations = true

        applyAsyncContentAnimation(.snappy, to: &transaction)

        #expect(transaction.animation == nil)
        #expect(transaction.disablesAnimations)
    }

    @Test("Phase identity distinguishes placeholder-to-success without replacing content identity")
    func placeholderReplacementChangesPhase() {
        let data = ViewData<Int>()
        let content = AsyncContent(data, placeholder: .value(0)) { value, _ in
            Text("\(value)")
        }
        #expect(data.phase.kind == .empty)
        #expect(content.rendering.kind == .placeholder)

        data.beginLoading()
        #expect(data.phase.kind == .loading)
        #expect(content.rendering.kind == .placeholder)

        data.set(42)
        #expect(data.phase.kind == .success)
        #expect(content.rendering.kind == .content)

        data.set(43)
        #expect(data.phase.kind == .success)

        data.fail(TestError.expected)
        #expect(data.phase.kind == .failure)

        data.reset()
        #expect(data.phase.kind == .empty)
    }

    @Test("Optional rendering uses the underlying lifecycle phase even when hidden or retained")
    func optionalPresentationPhase() {
        let data = ViewData<Int?>(.available(nil))
        let content = AsyncContent(unwrapping: data) { value, _ in
            Text("\(value)")
        }
        #expect(data.phase.kind == .success)
        #expect(content.rendering.kind == .hidden)

        data.beginLoading()
        #expect(data.phase.kind == .loading)
        data.fail(TestError.expected)
        #expect(data.phase.kind == .failure)

        data.set(42)
        data.beginLoading()
        #expect(data.phase.kind == .loading)
        #expect(content.rendering.kind == .content)
        data.fail(TestError.expected)
        #expect(data.phase.kind == .failure)
        #expect(content.rendering.kind == .content)
    }

    @Test("Latest and retained share an animation category distinct from placeholders")
    func successfulPresentationCategories() {
        let data = ViewData<Int>()
        let view = AsyncContent(data, placeholder: .value(0)) { _, _ in Text("Value") }
        #expect(view.rendering.kind == .placeholder)
        data.set(1)
        #expect(view.rendering.kind == .content)
        data.beginLoading()
        #expect(view.rendering.kind == .content)
        data.fail(TestError.expected)
        #expect(view.rendering.kind == .content)
    }

    @Test("Retained content carries its failure through retry and silent completion")
    func retainedFailureContext() throws {
        let data = ViewData<Int>()
        let view = AsyncContent(data, placeholder: .value(0)) { _, _ in Text("Value") }
        let empty = try #require(view.rendering.content?.context)
        #expect(empty.isPlaceholder)
        #expect(!empty.isLoading)
        #expect(empty.latestFailure == nil)
        data.beginLoading()
        let loading = try #require(view.rendering.content?.context)
        #expect(loading.isPlaceholder && loading.isLoading)
        #expect(loading.latestFailure == nil)

        var retries = 0
        data.installRetryAction(ViewDataRetryAction { retries += 1 })
        data.replace(value: .available(7), error: TestError.expected)
        let retained = try #require(view.rendering.content)
        #expect(retained.value == 7)
        #expect(!retained.context.isPlaceholder && !retained.context.isLoading)
        let failure = try #require(retained.context.latestFailure)
        #expect(failure.error as? TestError == .expected)
        let retry = try #require(failure.retry)
        retry()
        #expect(retries == 1)

        let token = data.beginLoading()
        let retrying = try #require(view.rendering.content?.context)
        #expect(retrying.isLoading)
        #expect(retrying.latestFailure?.error as? TestError == .expected)
        data.finishLoading(token)
        #expect(view.rendering.content?.context.isLoading == false)
        #expect(view.rendering.content?.context.latestFailure?.error as? TestError == .expected)
        data.removeRetryAction()
        #expect(view.rendering.content?.context.latestFailure?.retry == nil)
        data.set(8)
        #expect(view.rendering.content?.context.latestFailure == nil)
        data.fail(TestError.subsequent)
        #expect(view.rendering.content?.context.latestFailure?.error as? TestError == .subsequent)
        data.reset()
        #expect(view.rendering.content?.context.isPlaceholder == true)
        #expect(view.rendering.content?.context.latestFailure == nil)
    }

    @Test("A placeholder keeps real content through refresh and failure by default")
    func placeholderDefaultsToAlways() {
        let data = ViewData<[Int]>()
        let rows = AsyncContent(data, placeholder: .value([0])) { _, _ in Text("Rows") } failure: { _ in
            Text("Failure")
        }
        let badge = AsyncContent(data, placeholder: .value([0])) { _, _ in Text("Badge") }
        #expect(rows.rendering.content?.context.isPlaceholder == true)
        #expect(badge.rendering.content?.context.isPlaceholder == true)

        data.set([])
        data.beginLoading()
        #expect(rows.rendering.content?.context.isLoading == true)
        #expect(rows.rendering.content?.value == [])
        data.fail(TestError.expected)
        #expect(rows.rendering.content?.context.latestFailure?.error as? TestError == .expected)
        #expect(badge.rendering.content?.context.latestFailure?.error as? TestError == .expected)
        data.reset()
        #expect(rows.rendering.content?.context.isPlaceholder == true)
    }

    @Test("Initializers retain content by default with a failure builder")
    func defaultRetentionWithFailureBuilder() {
        let data = ViewData<Int>()
        let rows = AsyncContent(data) { _, _ in Text("Rows") } failure: { _ in Text("Error") }

        data.fail(TestError.expected)
        #expect(rows.rendering.kind == .failure)
        data.beginLoading()
        #expect(rows.rendering.kind == .failure)
        data.set(42)
        data.beginLoading()
        data.fail(TestError.subsequent)
        #expect(data.phase.kind == .failure)
        #expect(rows.rendering.content?.context.latestFailure?.error as? TestError == .subsequent)
        #expect(rows.rendering.content?.value == 42)
    }

    @Test("Retention is local to each view during failure and retry")
    func retentionDuringFailureAndRetry() {
        let data = ViewData(.available(42))
        let retained = AsyncContent(data, retaining: .always) { _, _ in Text("Value") } failure: { _ in
            Text("Failure")
        }
        let replaced = AsyncContent(data, placeholder: .value(0), retaining: .unlessFailure) { _, _ in
            Text("Value")
        } failure: { _ in Text("Failure") }
        let hidden = AsyncContent(data, retaining: .unlessFailure) { _, _ in Text("Value") }
        let plain = AsyncContent(data) { _, _ in Text("Value") }

        data.beginLoading()
        #expect(replaced.rendering.content?.context.isLoading == true)
        #expect(hidden.rendering.content?.context.isLoading == true)
        data.fail(TestError.expected)
        #expect(retained.rendering.content?.context.latestFailure?.error as? TestError == .expected)
        #expect(replaced.rendering.kind == .failure)
        #expect(hidden.rendering.isHidden)
        #expect(plain.rendering.content?.context.latestFailure?.error as? TestError == .expected)
        #expect(data.latestValue == .available(42))

        data.beginLoading()
        #expect(replaced.rendering.kind == .failure)
        #expect(hidden.rendering.content?.context.isLoading == true)
        data.set(43)
        #expect(replaced.rendering.content?.value == 43)
        #expect(hidden.rendering.content?.context.isPlaceholder == false)
    }

    @Test("An explicit nil placeholder is distinct from no placeholder")
    func optionalPlaceholder() throws {
        let data = ViewData<Int?>()
        let hidden = AsyncContent(data, placeholder: .none) { _, _ in Text("Value") }
        let standard = AsyncContent(data, placeholder: .value(nil)) { _, _ in Text("Value") }
        #expect(hidden.rendering.isHidden)
        let placeholder = try #require(standard.rendering.content)
        #expect(placeholder.value == nil)
        #expect(placeholder.context.isPlaceholder)
        data.set(nil)
        #expect(hidden.rendering.content?.context.isPlaceholder == false)
        #expect(standard.rendering.content?.context.isPlaceholder == false)
    }

    @Test("Unwrapping with .none stays hidden through loading, nil success and refresh")
    func noUnwrappingPlaceholder() {
        let data = ViewData<Int?>()
        let plain = AsyncContent(unwrapping: data, placeholder: .none) { value, _ in Text(String(value)) }
        let withFailure = AsyncContent(unwrapping: data, placeholder: .none) { value, _ in
            Text(String(value))
        } failure: { _ in Text("Failure") }

        func expectHidden() {
            #expect(plain.rendering.isHidden)
            #expect(withFailure.rendering.isHidden)
        }

        expectHidden()
        data.beginLoading()
        expectHidden()
        data.set(nil)
        expectHidden()
        data.beginLoading()
        expectHidden()

        data.fail(TestError.expected)
        #expect(plain.rendering.isHidden)
        #expect(withFailure.rendering.kind == .failure)
        data.set(42)
        #expect(plain.rendering.content?.context.isPlaceholder == false)
        data.beginLoading()
        #expect(withFailure.rendering.content?.context.isLoading == true)
        #expect(withFailure.rendering.content?.value == 42)
    }

    @Test("Unwrapping only retains values the builder can display")
    func unwrappedRetention() {
        let data = ViewData<Int?>(.available(nil))
        let retained = AsyncContent(unwrapping: data, retaining: .always) { _, _ in
            Text("Value")
        } failure: { _ in Text("Failure") }
        let hidden = AsyncContent(unwrapping: data, retaining: .unlessFailure) { _, _ in Text("Value") }
        let fallback = AsyncContent(unwrapping: data, placeholder: .value(0)) { _, _ in Text("Value") }
        let defaultView = AsyncContent(unwrapping: data) { _, _ in Text("Value") } failure: { _ in
            Text("Failure")
        }
        #expect(fallback.rendering.isHidden)
        data.beginLoading()
        #expect(fallback.rendering.content?.context.isPlaceholder == true)
        data.fail(TestError.expected)
        #expect(retained.rendering.kind == .failure)
        #expect(defaultView.rendering.kind == .failure)
        data.replace(value: .available(42), error: TestError.expected)
        #expect(retained.rendering.content?.context.latestFailure?.error as? TestError == .expected)
        #expect(fallback.rendering.content?.value == 42)
        #expect(hidden.rendering.isHidden)
        #expect(defaultView.rendering.content?.context.latestFailure?.error as? TestError == .expected)
    }

    @Test("Retry changes update builder input without changing the rendering category")
    func retryChangesUpdateBuilderInput() {
        let data = ViewData<Int>()
        data.fail(TestError.expected)
        let content = AsyncContent(data) { value, _ in
            Text("\(value)")
        } failure: { failure in
            Button(failure.error.localizedDescription) { failure.retry?() }
        }
        let withoutRetry = content.rendering

        data.installRetryAction(ViewDataRetryAction {})

        let withRetry = content.rendering
        #expect(withoutRetry.failure?.retry == nil)
        #expect(withRetry.failure?.retry != nil)
        #expect(withoutRetry.kind == .failure)
        #expect(withRetry.kind == .failure)
    }

    @Test("Unwrapping renders a non-optional latest value")
    func unwrappingLatestValue() throws {
        let data = ViewData<Int?>(.available(42))
        let content = AsyncContent(unwrapping: data) { value, _ in
            Text("\(value)")
        }

        let presentation = try #require(content.rendering.content)
        #expect(presentation.value == 42)
        #expect(!presentation.context.isPlaceholder && !presentation.context.isLoading && presentation.context.latestFailure == nil)
    }

    @Test("Unwrapping omits a successful nil value")
    func unwrappingNilValue() {
        let data = ViewData<Int?>(.available(nil))
        let content = AsyncContent(unwrapping: data) { value, _ in
            Text("\(value)")
        }

        #expect(content.rendering.isHidden)
    }

    @Test("The standard initializer preserves a successful optional nil")
    func standardInitializerPreservesOptionalNil() throws {
        let data = ViewData<Int?>(.available(nil))
        let content = AsyncContent(data) { value, _ in
            Text("\(String(describing: value))")
        }

        let presentation = try #require(content.rendering.content)
        #expect(presentation.value == nil)
        #expect(!presentation.context.isPlaceholder && !presentation.context.isLoading && presentation.context.latestFailure == nil)
    }

    @Test("Empty presentation uses a supplied placeholder immediately")
    func emptyPresentationUsesPlaceholder() throws {
        let data = ViewData<Int>()

        let placeholderContent = AsyncContent(
            data,
            placeholder: .value(10)
        ) { value, _ in
            Text("\(value)")
        }
        let placeholder = try #require(placeholderContent.rendering.content)
        #expect(placeholder.value == 10)
        #expect(placeholder.context.isPlaceholder)

        let optionalData = ViewData<Int?>()
        let unwrappedContent = AsyncContent(
            unwrapping: optionalData,
            placeholder: .value(20)
        ) { value, _ in
            Text("\(value)")
        }
        let unwrappedPlaceholder = try #require(unwrappedContent.rendering.content)
        #expect(unwrappedPlaceholder.value == 20)
        #expect(unwrappedPlaceholder.context.isPlaceholder)

        let retainedContent = AsyncContent(data, retaining: .always) { value, _ in
            Text("\(value)")
        }
        #expect(retainedContent.rendering.isHidden)
    }

    @Test("Unwrapping treats a retained nil as unavailable while loading")
    func unwrappingRetainedNilWhileLoading() {
        let data = ViewData<Int?>(.available(nil))
        data.beginLoading()

        let content = AsyncContent(unwrapping: data) { value, _ in
            Text("\(value)")
        }
        #expect(content.rendering.isHidden)
    }

    @Test("Unwrapping can render an explicit placeholder for a retained nil")
    func unwrappingPlaceholderForNil() throws {
        let data = ViewData<Int?>(.available(nil))
        data.beginLoading()

        let content = AsyncContent(
            unwrapping: data,
            placeholder: .value(10)
        ) { value, _ in
            Text("\(value)")
        }

        let presentation = try #require(content.rendering.content)
        #expect(presentation.value == 10)
        #expect(presentation.context.isPlaceholder)
    }

    @Test("Unwrapping treats a retained nil as unavailable after failure")
    func unwrappingRetainedNilAfterFailure() throws {
        let data = ViewData<Int?>(.available(nil))
        data.fail(TestError.expected)

        let content = AsyncContent(
            unwrapping: data,
            retaining: .always
        ) { value, _ in
            Text("\(value)")
        } failure: { failure in
            Text(failure.error.localizedDescription)
        }

        let error = try #require(content.rendering.failure?.error as? TestError)
        #expect(error == .expected)
    }

    @Test("Retry keeps the failure visible only where an available nil could not render")
    func optionalRetryProjection() throws {
        let data = ViewData<Int?>()
        data.replace(value: .available(nil), error: TestError.expected)
        let standard = AsyncContent(data, placeholder: .value(10)) { _, _ in
            Text("Value")
        } failure: { _ in Text("Failure") }
        let unwrapped = AsyncContent(unwrapping: data, placeholder: .value(10)) { _, _ in
            Text("Value")
        } failure: { _ in Text("Failure") }

        let token = data.beginLoading()
        let retained = try #require(standard.rendering.content)
        #expect(retained.value == nil)
        #expect(retained.context.latestFailure?.error as? TestError == .expected)
        #expect(unwrapped.rendering.failure?.error as? TestError == .expected)

        data.set(42)
        data.finishLoading(token)
        #expect(standard.rendering.content?.context.isPlaceholder == false)
        #expect(unwrapped.rendering.content?.value == 42)
    }

    @Test("A visible failure stays in place during retry without a placeholder")
    func retryWithoutPlaceholder() throws {
        let data = ViewData<Int>()
        data.fail(TestError.expected)

        let failedContent = contentWithoutPlaceholder(data)

        let failureError = try #require(failedContent.rendering.failure?.error as? TestError)
        #expect(failureError == .expected)

        data.beginLoading()

        let retryingContent = contentWithoutPlaceholder(data)
        let retryError = try #require(retryingContent.rendering.failure?.error as? TestError)
        #expect(retryError == .expected)

        data.set(42)

        let successfulContent = contentWithoutPlaceholder(data)
        let success = try #require(successfulContent.rendering.content)
        #expect(success.value == 42)
        #expect(!success.context.isPlaceholder && !success.context.isLoading && success.context.latestFailure == nil)

        data.fail(TestError.expected)
        data.beginLoading()
        data.fail(TestError.subsequent)

        let subsequentContent = contentWithoutPlaceholder(data)
        let subsequentError = try #require(
            subsequentContent.rendering.failure?.error as? TestError
        )
        #expect(subsequentError == .subsequent)
    }

    @Test("The inline failure retries a bound source without replacing its retained value")
    func retryRetainedFailure() async throws {
        var continuations: [AsyncStream<Result<Int, TestError>>.Continuation] = []
        let fixture = SourceFixture<Int, _>(.available(7), make: {
            let (stream, continuation) = AsyncStream<Result<Int, TestError>>.makeStream()
            continuations.append(continuation)
            return stream
        })
        defer { withExtendedLifetime(fixture) {} }
        let data = fixture.data
        let view = AsyncContent(data) { _, _ in Text("Value") }
        data.connect()
        try #require(await eventually { continuations.count == 1 })
        continuations[0].yield(.failure(.expected))
        try #require(await eventually { data.phase.kind == .failure })
        let retry = try #require(view.rendering.content?.context.latestFailure?.retry)
        retry()
        try #require(await eventually { continuations.count == 2 && data.phase.kind == .loading })
        let retrying = try #require(view.rendering.content)
        #expect(retrying.value == 7)
        #expect(retrying.context.isLoading)
        #expect(retrying.context.latestFailure?.error as? TestError == .expected)
        continuations[1].yield(.success(42))
        try #require(await eventually { data.phase.kind == .success })
        let result = try #require(view.rendering.content)
        #expect(result.value == 42)
        #expect(!result.context.isLoading)
        #expect(result.context.latestFailure == nil)
        continuations[1].finish()
    }

    @Test("Retry keeps failure content ahead of a placeholder until the next result")
    func retryKeepsFailureAheadOfPlaceholder() async throws {
        var continuations: [AsyncStream<Result<Int, TestError>>.Continuation] = []
        let dataFixture = SourceFixture<Int, _>(make: {
            let (stream, continuation) = AsyncStream<Result<Int, TestError>>.makeStream()
            continuations.append(continuation)
            return stream
        })
        defer { withExtendedLifetime(dataFixture) {} }
        let data = dataFixture.data
        data.connect()
        try #require(await eventually { continuations.count == 1 })

        continuations[0].yield(.failure(.expected))
        #expect(await eventually { data.phase.kind == .failure })

        let initialFailure = try #require(placeholderLoadingContent(data).rendering.failure)
        #expect(initialFailure.error as? TestError == .expected)

        let firstRetry = try #require(initialFailure.retry)
        firstRetry()
        try #require(await eventually { continuations.count == 2 && data.phase.kind == .loading })

        let firstRetryingFailure = try #require(
            placeholderLoadingContent(data).rendering.failure
        )
        #expect(firstRetryingFailure.error as? TestError == .expected)

        continuations[1].yield(.failure(.subsequent))
        #expect(await eventually { data.phase.kind == .failure })

        let subsequentFailure = try #require(placeholderLoadingContent(data).rendering.failure)
        #expect(subsequentFailure.error as? TestError == .subsequent)

        let secondRetry = try #require(subsequentFailure.retry)
        secondRetry()
        try #require(await eventually { continuations.count == 3 && data.phase.kind == .loading })

        let secondRetryingFailure = try #require(
            placeholderLoadingContent(data).rendering.failure
        )
        #expect(secondRetryingFailure.error as? TestError == .subsequent)

        continuations[2].yield(.success(42))
        #expect(await eventually { data.phase.kind == .success })

        let success = try #require(placeholderLoadingContent(data).rendering.content)
        #expect(success.value == 42)
        #expect(!success.context.isPlaceholder && !success.context.isLoading && success.context.latestFailure == nil)

        continuations[2].finish()
    }

    private func contentWithoutPlaceholder(
        _ data: ViewData<Int>
    ) -> AsyncContent<Int, Text, Text> {
        AsyncContent(
            data,
            retaining: .unlessFailure
        ) { value, _ in
            Text("\(value)")
        } failure: { failure in
            Text(failure.error.localizedDescription)
        }
    }

    private func placeholderLoadingContent(
        _ data: ViewData<Int>
    ) -> AsyncContent<Int, Text, Text> {
        AsyncContent(
            data,
            placeholder: .value(10),
            retaining: .unlessFailure
        ) { value, _ in
            Text("\(value)")
        } failure: { failure in
            Text(failure.error.localizedDescription)
        }
    }

}

private func eventually(_ predicate: () -> Bool) async -> Bool {
    for _ in 0..<100 {
        if predicate() { return true }
        await Task.yield()
    }
    return false
}

@MainActor
private final class ObservationCounter {
    private(set) var cycles = 0

    func track(_ apply: () -> Void) {
        withObservationTracking {
            apply()
        } onChange: { [weak self] in
            MainActor.assumeIsolated {
                self?.cycles += 1
            }
        }
    }
}

private extension AsyncContentRendering {
    var isHidden: Bool {
        if case .hidden = self {
            true
        } else {
            false
        }
    }

    var content: (value: Value, context: AsyncContentContext)? {
        if case .content(let value, let context) = self {
            (value, context)
        } else {
            nil
        }
    }

    var failure: AsyncContentFailure? {
        if case .failure(let failure) = self {
            failure
        } else {
            nil
        }
    }
}
