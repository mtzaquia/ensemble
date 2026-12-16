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

import SwiftUI

/// The origin of a value rendered by ``AsyncContent``.
public nonisolated enum AsyncContentSource: Hashable, Sendable {
    /// The latest successful value, whether supplied directly or by a bound source.
    case latest

    /// A previous successful value retained while the current phase is loading or failed.
    case retained

    /// A caller-supplied placeholder shown while empty or loading without a renderable value.
    case placeholder
}

enum AsyncContentFailureRendering {
    case hidden
    case retainedOrHidden
    case retainedOrFailure
    case failureContent

    func showsFailure(hasValue: Bool) -> Bool {
        switch self {
        case .hidden, .retainedOrHidden: false
        case .retainedOrFailure: !hasValue
        case .failureContent: true
        }
    }
}

// Keep every value-backed phase in one case so SwiftUI preserves the content subtree when the
// source changes between latest, retained, and placeholder presentations.
enum AsyncContentRendering<Value> {
    case hidden
    case content(Value, AsyncContentSource)
    case failure(any Error, ViewDataRetryAction?)
}

enum AsyncContentRenderingKind: Equatable {
    case hidden
    case placeholder
    case content
    case failure
}

extension AsyncContentRendering {
    var kind: AsyncContentRenderingKind {
        switch self {
        case .hidden: .hidden
        case .content(_, .placeholder): .placeholder
        case .content: .content
        case .failure: .failure
        }
    }
}

enum AsyncContentData<Value> {
    case value(ViewData<Value>)
    case optionalValue(ViewData<Value?>)

    var presentationSource: any ViewDataPresentationSource {
        switch self {
        case .value(let data): data
        case .optionalValue(let data): data
        }
    }

    func connect() {
        switch self {
        case .value(let data): data.binding?.connect(reason: .render)
        case .optionalValue(let data): data.binding?.connect(reason: .render)
        }
    }

    func presentation(
        placeholder: Value?,
        failureRendering: AsyncContentFailureRendering
    ) -> AsyncContentPresentation<Value> {
        switch self {
        case .value(let data):
            data.untrackedPresentation.asyncContentPresentation(
                placeholder: placeholder, failureRendering: failureRendering,
                project: { .some($0) }
            )
        case .optionalValue(let data):
            data.untrackedPresentation.asyncContentPresentation(
                placeholder: placeholder, failureRendering: failureRendering,
                project: { $0 }
            )
        }
    }

    // One reader per binding. Capture the source weakly and keep the value and the
    // placeholder out of the animation path, including when Value is itself optional.
    func makeAnimationReader() -> AsyncContentObservation.AnimationReader {
        switch self {
        case .value(let data):
            return { [weak data] selection in
                guard let data else { return .hidden }
                return data.untrackedPresentation.asyncContentPresentation(
                    placeholder: selection.placeholder, failureRendering: selection.failure,
                    project: { _ in () }
                ).rendering.kind
            }
        case .optionalValue(let data):
            return { [weak data] selection in
                guard let data else { return .hidden }
                return data.untrackedPresentation.asyncContentPresentation(
                    placeholder: selection.placeholder, failureRendering: selection.failure,
                    project: { $0.map { _ in () } }
                ).rendering.kind
            }
        }
    }
}

struct AsyncContentPresentation<Value> {
    let rendering: AsyncContentRendering<Value>
    let revision: ViewDataPresentationRevision
}

/// Renders a ``ViewData`` value according to view-local loading and failure policies.
///
/// By default, successful content stays visible through refresh and failure, even with a
/// failure builder. Use `retaining: .unlessFailure` to replace it on failure. Pass `placeholder: .value(rows)`
/// to show fallback content while empty or loading without a renderable value. The default
/// ``AsyncContentPlaceholder/none`` leaves that region empty.
///
/// `AsyncContent` does not impose a list, section, stack, or other layout container. Its policies
/// apply only to the content produced by this instance, whether that content is a row, section, or
/// larger region composed by the app.
///
/// Use `asyncContentAnimations(phase:content:)` on the enclosing list or this view to animate
/// presentation changes and updates within visible content independently. Both default to the
/// caller's transaction. An ancestor controls insertion or removal of the entire instance.
///
/// Latest, retained and placeholder values share content identity by default. Apply
/// `phaseTransition(_:)` to transition between placeholder, real content and failure views.
///
/// Rendering source-backed data requests its connection, even when the initial presentation is
/// hidden. Source startup is scheduled outside view rendering and remains owned by the model;
/// hiding or removing `AsyncContent` does not disconnect it. Ordinary data needs an explicit load.
public struct AsyncContent<Value, Content: View, FailureContent: View>: View {
    private let data: AsyncContentData<Value>
    private let placeholder: Value?
    private let failureRendering: AsyncContentFailureRendering
    @Environment(\.ensembleAnimations) private var animations
    @Environment(\.ensemblePhaseTransition) private var phaseTransition
    @State private var observation = AsyncContentObservation()
    private let content: (Value, AsyncContentSource) -> Content
    private let failureContent: (any Error, ViewDataRetryAction?) -> FailureContent

    @ViewBuilder
    public var body: some View {
        let _ = data.connect()
        let observation = observation
        let _ = observation.revision
        let snapshot = presentation
        let _ = observation.bind(
            to: data,
            selection: animations.flatMap {
                AsyncContentAnimationSelection(
                    $0, shown: snapshot.rendering.kind, placeholder: placeholder, failure: failureRendering
                )
            }
        )

        AsyncContentRenderer(
            rendering: snapshot.rendering,
            presentationRevision: snapshot.revision,
            transition: phaseTransition,
            content: content,
            failureContent: failureContent
        )
    }

    init(
        data: AsyncContentData<Value>,
        placeholder: Value?,
        failureRendering: AsyncContentFailureRendering,
        content: @escaping (Value, AsyncContentSource) -> Content,
        failureContent: @escaping (any Error, ViewDataRetryAction?) -> FailureContent
    ) {
        self.data = data
        self.placeholder = placeholder
        self.failureRendering = failureRendering
        self.content = content
        self.failureContent = failureContent
    }
}

extension AsyncContent {
    var presentation: AsyncContentPresentation<Value> {
        data.presentation(
            placeholder: placeholder,
            failureRendering: failureRendering
        )
    }

    var rendering: AsyncContentRendering<Value> {
        presentation.rendering
    }
}

func applyAsyncContentAnimation(
    _ animation: Animation?,
    to transaction: inout Transaction
) {
    guard let animation, !transaction.disablesAnimations else { return }
    transaction.animation = animation
}

// The observable revision is forwarded at mutation time, before List performs its structural diff.
// Rendering remains a direct snapshot read: no onChange feedback loop or mirrored rendering state.
@Observable
final class AsyncContentObservation: ViewDataPresentationObserver {
    typealias AnimationReader = (AsyncContentAnimationSelection) -> AsyncContentRenderingKind

    var revision: UInt = 0
    @ObservationIgnored private weak var source: (any ViewDataPresentationSource)?
    @ObservationIgnored private var selection: AsyncContentAnimationSelection?
    @ObservationIgnored private var reader: AnimationReader?

    func bind<Value>(
        to data: AsyncContentData<Value>,
        selection: AsyncContentAnimationSelection? = nil
    ) {
        let source = data.presentationSource
        if self.source !== source {
            self.source?.removePresentationObserver(self)
            self.source = source
            source.addPresentationObserver(self)
            reader = nil
        }
        // Reuse only the source projection. Policies, animation choices and the last
        // rendered branch can change independently of the source on any render.
        if let selection {
            if reader == nil { reader = data.makeAnimationReader() }
            self.selection = selection
        } else if self.selection != nil {
            self.selection = nil
            reader = nil
        }
    }

    func viewDataDidUpdate(phaseChanged: Bool, valueWritten: Bool) {
        if phaseChanged || valueWritten, let selection, let reader,
           let requested = selection.animation(for: reader(selection), phaseChanged: phaseChanged) {
            withTransaction(\.asyncContentAnimation, requested) {
                revision &+= 1
            }
        } else {
            revision &+= 1
        }
    }
}

struct AsyncContentAnimationSelection {
    let animations: AsyncContentAnimations
    let shown: AsyncContentRenderingKind
    let placeholder: Void?
    let failure: AsyncContentFailureRendering

    init?<Value>(
        _ animations: AsyncContentAnimations,
        shown: AsyncContentRenderingKind,
        placeholder: Value?,
        failure: AsyncContentFailureRendering
    ) {
        guard animations.phase != nil || animations.content != nil else { return nil }
        self.animations = animations
        self.shown = shown
        // Only the presence of a placeholder affects which branch renders.
        self.placeholder = placeholder.map { _ in () }
        self.failure = failure
    }

    func animation(for next: AsyncContentRenderingKind, phaseChanged: Bool) -> Animation? {
        if shown != next { return animations.phase }
        // List can use the first transaction when loading and success arrive in one turn.
        // Prepare retained rows for changes and an empty or placeholder region for insertion.
        if next == .content { return animations.content }
        return phaseChanged ? animations.phase : nil
    }
}

private struct AsyncContentRenderer<Value, Content: View, FailureContent: View>: View {
    let rendering: AsyncContentRendering<Value>
    // This concrete input distinguishes accepted presentation changes whose opaque rendering values
    // cannot be compared structurally by SwiftUI.
    let presentationRevision: ViewDataPresentationRevision
    let transition: AnyTransition?
    let content: (Value, AsyncContentSource) -> Content
    let failureContent: (any Error, ViewDataRetryAction?) -> FailureContent

    var body: some View {
        switch rendering {
        case .hidden:
            EmptyView()
        case .content(let value, let source):
            if let transition {
                // Separate structural branches allow a real placeholder transition while
                // keeping the latest and retained subtree stable across refreshes.
                if source == .placeholder {
                    content(value, source).transition(transition)
                } else {
                    content(value, source).transition(transition)
                }
            } else {
                content(value, source)
            }
        case .failure(let error, let retryAction):
            if let transition {
                failureContent(error, retryAction).transition(transition)
            } else {
                failureContent(error, retryAction)
            }
        }
    }
}

private extension ViewData.Presentation {
    // Specialize the presence-only projection at the call site. Animation readers need just
    // the rendering kind, so the optimizer can discard the revision and projected payload.
    @inline(__always)
    func asyncContentPresentation<Output>(
        placeholder: Output?,
        failureRendering: AsyncContentFailureRendering,
        project: (Value) -> Output?
    ) -> AsyncContentPresentation<Output> {
        let projected: Output? = switch latestValue {
        case .unavailable: nil
        case .available(let value): project(value)
        }
        let rendering: AsyncContentRendering<Output>
        if let error, failureRendering.showsFailure(hasValue: projected != nil) {
            // Keep a visible failure builder in place while retrying.
            rendering = .failure(error, retryAction)
        } else {
            rendering = switch phase {
            case .empty, .loading:
                projected.map { .content($0, .retained) }
                    ?? placeholder.map { .content($0, .placeholder) } ?? .hidden
            case .success:
                projected.map { .content($0, .latest) } ?? .hidden
            case .failure:
                failureRendering == .hidden
                    ? .hidden
                    : projected.map { .content($0, .retained) } ?? .hidden
            }
        }
        return AsyncContentPresentation(rendering: rendering, revision: revision)
    }
}
