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

    var untrackedRevision: ViewDataPresentationRevision {
        switch self {
        case .value(let data): data.untrackedPresentation.revision
        case .optionalValue(let data): data.untrackedPresentation.revision
        }
    }

    func connect() {
        switch self {
        case .value(let data): data.binding?.connect(reason: .render)
        case .optionalValue(let data): data.binding?.connect(reason: .render)
        }
    }

    func rendering(
        placeholder: Value?,
        failureRendering: AsyncContentFailureRendering
    ) -> AsyncContentRendering<Value> {
        switch self {
        case .value(let data):
            data.untrackedPresentation.asyncContentRendering(
                placeholder: placeholder, failureRendering: failureRendering,
                project: { .some($0) }
            )
        case .optionalValue(let data):
            data.untrackedPresentation.asyncContentRendering(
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
                return data.untrackedPresentation.asyncContentRendering(
                    placeholder: selection.placeholder, failureRendering: selection.failure,
                    project: { _ in () }
                ).kind
            }
        case .optionalValue(let data):
            return { [weak data] selection in
                guard let data else { return .hidden }
                return data.untrackedPresentation.asyncContentRendering(
                    placeholder: selection.placeholder, failureRendering: selection.failure,
                    project: { $0.map { _ in () } }
                ).kind
            }
        }
    }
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
/// Use `asyncContentAnimations(phase:content:)` on the enclosing list to animate section
/// visibility and visible row updates. Simultaneous changes share the list's animation.
/// Outside a list, apply it to this view for independent timing. An ancestor controls
/// insertion or removal of the entire instance.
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
    @State private var observation = AsyncContentObservation()
    private let content: (Value, AsyncContentSource) -> Content
    private let failureContent: (any Error, ViewDataRetryAction?) -> FailureContent

    public var body: some View {
        // The environment changes for every section. Only pass this source's revision
        // into the renderer so unchanged sections can skip projection and binding.
        let observation = observation
        let _ = observation.revision
        AsyncContentRenderer(
            data: data,
            presentationRevision: data.untrackedRevision,
            observation: observation,
            coordinator: animations?.coordinator,
            placeholder: placeholder,
            failureRendering: failureRendering,
            content: content,
            failureContent: failureContent
        )
        .modifier(PresentationFallback(
            source: animations == nil ? nil : data.presentationSource,
            observation: observation
        ))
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

// Keep direct observation outside the renderer. A live environment delivers the change
// during layout, before onChange runs. A host with a copied environment misses that pass.
private struct PresentationFallback: ViewModifier {
    let source: (any ViewDataPresentationSource)?
    let observation: AsyncContentObservation

    func body(content: Content) -> some View {
        content.onChange(of: source?.presentationRevision) {
            observation.deliverPendingUpdate()
        }
    }
}

extension AsyncContent {
    var rendering: AsyncContentRendering<Value> {
        data.rendering(placeholder: placeholder, failureRendering: failureRendering)
    }
}

// Notify either the configured container or this view before List performs its structural diff.
// Rendering always reads the current snapshot directly.
@Observable
final class AsyncContentObservation: ViewDataPresentationObserver {
    typealias AnimationReader = (AsyncContentAnimationSelection) -> AsyncContentRenderingKind

    @ObservationIgnored private var localRevision: UInt = 0
    var revision: UInt {
        access(keyPath: \.revision)
        return localRevision
    }

    @ObservationIgnored private weak var source: (any ViewDataPresentationSource)?
    @ObservationIgnored private var selection: AsyncContentAnimationSelection?
    @ObservationIgnored private var reader: AnimationReader?
    @ObservationIgnored private var pendingUpdate = false

    func bind<Value>(
        to data: AsyncContentData<Value>,
        selection: AsyncContentAnimationSelection? = nil
    ) {
        pendingUpdate = false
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
        if let selection, let reader {
            let change = phaseChanged || valueWritten
                ? selection.change(for: reader(selection), valueWritten: valueWritten)
                : .immediate
            pendingUpdate = true
            selection.coordinator.request(change)
        } else {
            invalidate()
        }
    }

    func deliverPendingUpdate() {
        guard pendingUpdate else { return }
        pendingUpdate = false
        invalidate()
    }

    private func invalidate() {
        withMutation(keyPath: \.revision) { localRevision &+= 1 }
    }
}

struct AsyncContentAnimationSelection {
    let coordinator: AsyncContentAnimationCoordinator
    let shown: AsyncContentRenderingKind
    let placeholder: Void?
    let failure: AsyncContentFailureRendering

    init<Value>(
        _ coordinator: AsyncContentAnimationCoordinator,
        shown: AsyncContentRenderingKind,
        placeholder: Value?,
        failure: AsyncContentFailureRendering
    ) {
        self.coordinator = coordinator
        self.shown = shown
        // Only the presence of a placeholder affects which branch renders.
        self.placeholder = placeholder.map { _ in () }
        self.failure = failure
    }

    func change(
        for next: AsyncContentRenderingKind, valueWritten: Bool
    ) -> AsyncContentAnimationCoordinator.Change {
        if shown != next { return .phase }
        return next == .content && valueWritten ? .content : .immediate
    }
}

private struct AsyncContentRenderer<Value, Content: View, FailureContent: View>: View {
    let data: AsyncContentData<Value>
    // SwiftUI compares this input even when the source reference stays the same.
    let presentationRevision: ViewDataPresentationRevision
    let observation: AsyncContentObservation
    let coordinator: AsyncContentAnimationCoordinator?
    let placeholder: Value?
    let failureRendering: AsyncContentFailureRendering
    let content: (Value, AsyncContentSource) -> Content
    let failureContent: (any Error, ViewDataRetryAction?) -> FailureContent
    @Environment(\.ensemblePhaseTransition) private var transition

    var body: some View {
        let _ = data.connect()
        let rendering = data.rendering(placeholder: placeholder, failureRendering: failureRendering)
        let _ = observation.bind(
            to: data,
            selection: coordinator.map {
                AsyncContentAnimationSelection(
                    $0,
                    shown: rendering.kind,
                    placeholder: placeholder,
                    failure: failureRendering
                )
            }
        )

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
    // the rendering kind, so the optimizer can discard the projected payload.
    @inline(__always)
    func asyncContentRendering<Output>(
        placeholder: Output?,
        failureRendering: AsyncContentFailureRendering,
        project: (Value) -> Output?
    ) -> AsyncContentRendering<Output> {
        let projected: Output? = switch latestValue {
        case .unavailable: nil
        case .available(let value): project(value)
        }
        if let error, failureRendering.showsFailure(hasValue: projected != nil) {
            // Keep a visible failure builder in place while retrying.
            return .failure(error, retryAction)
        }
        return switch phase {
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
}
