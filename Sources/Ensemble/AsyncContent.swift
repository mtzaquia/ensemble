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

/// Controls empty and loading states for the legacy `loading:` initializers of ``AsyncContent``.
///
/// New calls use `placeholder:` for first-load content and retain usable values during refresh.
/// There is no direct equivalent of ``hidden`` during refresh.
///
/// When retry begins from visible failure content, that failure remains visible until the
/// destination receives another result. The loading presentation does not replace it in between.
public enum AsyncContentLoadingPolicy<Value> {
    /// Renders no successful or placeholder content while the data is empty or loading.
    case hidden

    /// Renders the retained successful value when one exists, and otherwise renders no content.
    case retained

    /// Renders the retained successful value when one exists, falling back to a caller-supplied
    /// value.
    ///
    /// The retained value is marked with ``AsyncContentSource/retained``. The fallback value is
    /// marked with ``AsyncContentSource/placeholder``; it is presentation input and is never stored
    /// in the `ViewData` value.
    case placeholder(Value)
}

extension AsyncContentLoadingPolicy {
    func presentation(retained: Value?) -> (value: Value, source: AsyncContentSource)? {
        switch self {
        case .hidden:
            nil
        case .retained:
            retained.map { ($0, .retained) }
        case .placeholder(let placeholder):
            retained.map { ($0, .retained) } ?? (placeholder, .placeholder)
        }
    }
}

/// Controls the failure builder in the legacy policy initializers of ``AsyncContent``.
///
/// New calls use ``AsyncContentRetention``. Pass `retaining: .unlessFailure` to replace
/// successful content with the failure view.
public enum AsyncContentFailurePolicy {
    /// Renders the retained successful value when one exists, falling back to the failure builder
    /// otherwise.
    case retained

    /// Renders the failure builder instead of successful or retained content.
    case failureContent
}

/// Controls failure without a failure builder in the legacy policy initializers of ``AsyncContent``.
///
/// New calls use ``AsyncContentRetention``. Pass `retaining: .unlessFailure` to hide
/// successful content after failure.
public enum AsyncContentFailureFallbackPolicy {
    /// Renders no content for the failure.
    case hidden

    /// Renders the retained successful value when one exists, and otherwise renders no content.
    case retained
}

enum AsyncContentFailureRendering {
    case hidden
    case retainedOrHidden
    case retainedOrFailure
    case failureContent

    init(_ policy: AsyncContentFailurePolicy) {
        self = switch policy {
        case .retained: .retainedOrFailure
        case .failureContent: .failureContent
        }
    }

    init(_ policy: AsyncContentFailureFallbackPolicy) {
        self = switch policy {
        case .hidden: .hidden
        case .retained: .retainedOrHidden
        }
    }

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

// Lifecycle identity is independent of the category selected by the rendering policies.
// In particular, a placeholder and a successful value share content identity but not phase.
enum AsyncContentPhase: Equatable {
    case empty
    case loading
    case content
    case failure

    init<Value>(_ phase: ViewData<Value>.Phase) {
        switch phase {
        case .empty: self = .empty
        case .loading: self = .loading
        case .success: self = .content
        case .failure: self = .failure
        }
    }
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
        loadingPolicy: AsyncContentLoadingPolicy<Value>,
        failureRendering: AsyncContentFailureRendering
    ) -> AsyncContentPresentation<Value> {
        switch self {
        case .value(let data):
            data.untrackedPresentation.asyncContentPresentation(
                loadingPolicy: loadingPolicy, failureRendering: failureRendering,
                project: { .some($0) }
            )
        case .optionalValue(let data):
            data.untrackedPresentation.asyncContentPresentation(
                loadingPolicy: loadingPolicy, failureRendering: failureRendering,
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
                    loadingPolicy: selection.loading, failureRendering: selection.failure,
                    project: { _ in () }
                ).rendering.kind
            }
        case .optionalValue(let data):
            return { [weak data] selection in
                guard let data else { return .hidden }
                return data.untrackedPresentation.asyncContentPresentation(
                    loadingPolicy: selection.loading, failureRendering: selection.failure,
                    project: { $0.map { _ in () } }
                ).rendering.kind
            }
        }
    }
}

struct AsyncContentPresentation<Value> {
    let rendering: AsyncContentRendering<Value>
    let revision: ViewDataPresentationRevision
    let phase: AsyncContentPhase
}

/// Renders a ``ViewData`` value according to view-local loading and failure policies.
///
/// By default, successful content stays visible through refresh and failure, even with a
/// failure builder. Use `retaining: .unlessFailure` to replace it on failure. Pass `placeholder:`
/// to show fallback content while empty or loading without a renderable value.
/// Deprecated loading-policy initializers keep their original failure defaults.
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
    private let loadingPolicy: AsyncContentLoadingPolicy<Value>
    private let failureRendering: AsyncContentFailureRendering
    @Environment(\.ensembleAnimations) private var animations
    @Environment(\.ensemblePhaseTransition) private var phaseTransition
    @Environment(\.ensemblePhaseAnimation) private var legacyAnimation
    @State private var observation = AsyncContentObservation()
    private let content: (Value, AsyncContentSource) -> Content
    private let failureContent: (any Error, ViewDataRetryAction?) -> FailureContent

    @ViewBuilder
    public var body: some View {
        let _ = data.connect()
        let observation = observation
        let _ = observation.revision
        let snapshot = presentation
        let lifecycleAnimation = animations == nil ? legacyAnimation : nil
        let _ = observation.bind(
            to: data, animation: lifecycleAnimation,
            selection: animations.flatMap {
                AsyncContentAnimationSelection(
                    $0, shown: snapshot.rendering.kind, loading: loadingPolicy, failure: failureRendering
                )
            }
        )

        AsyncContentRenderer(
            rendering: snapshot.rendering,
            presentationRevision: snapshot.revision,
            phase: snapshot.phase,
            phaseAnimation: lifecycleAnimation,
            transition: phaseTransition,
            content: content,
            failureContent: failureContent
        )
    }

    /// Creates content with a dedicated failure view.
    ///
    /// This legacy initializer keeps content while loading and replaces it on failure by default.
    ///
    /// The failure builder runs for ``AsyncContentFailurePolicy/failureContent`` and for
    /// ``AsyncContentFailurePolicy/retained`` when no retained successful value exists. It does not
    /// run when the retained policy can render that value. Invoking its retry action keeps the
    /// presented failure visible until the destination receives another success or failure.
    ///
    /// - Parameters:
    ///   - data: The presentation state to render.
    ///   - loading: The presentation used while `data` is empty or loading.
    ///   - failure: The presentation used after `data` receives a failure.
    ///   - content: A builder receiving the rendered value and whether its source is latest,
    ///     retained, or a placeholder.
    ///   - failureContent: A builder receiving the error and the binding's configured retry action,
    ///     when available.
    @available(*, deprecated, message: "Use retaining: .unlessFailure for failure replacement or .always to retain content. Use placeholder: for first-load content.")
    public init(
        _ data: ViewData<Value>,
        loading: AsyncContentLoadingPolicy<Value> = .retained,
        failure: AsyncContentFailurePolicy = .failureContent,
        @ViewBuilder content: @escaping (Value, AsyncContentSource) -> Content,
        @ViewBuilder failure failureContent: @escaping (any Error, ViewDataRetryAction?) -> FailureContent
    ) {
        self.init(
            data: .value(data),
            loading: loading,
            failureRendering: AsyncContentFailureRendering(failure),
            content: content,
            failureContent: failureContent
        )
    }

    /// Creates content without a dedicated failure view.
    ///
    /// By default, loading and failure render the retained successful value when one exists, and
    /// otherwise render nothing.
    ///
    /// Use ``AsyncContentFailureFallbackPolicy/retained`` to render retained successful content
    /// after a failure, or ``AsyncContentFailureFallbackPolicy/hidden`` to render nothing.
    /// ``AsyncContentFailurePolicy/failureContent`` is intentionally unavailable because this
    /// overload has no failure content to render.
    ///
    /// - Parameters:
    ///   - data: The presentation state to render.
    ///   - loading: The presentation used while `data` is empty or loading.
    ///   - failure: The presentation used after `data` receives a failure.
    ///   - content: A builder receiving the rendered value and whether its source is latest,
    ///     retained, or a placeholder.
    @available(*, deprecated, message: "Use placeholder: for first-load content. Pass retaining: .unlessFailure to hide content on failure.")
    public init(
        _ data: ViewData<Value>,
        loading: AsyncContentLoadingPolicy<Value> = .retained,
        failure: AsyncContentFailureFallbackPolicy = .retained,
        @ViewBuilder content: @escaping (Value, AsyncContentSource) -> Content
    ) where FailureContent == EmptyView {
        self.init(
            data: .value(data),
            loading: loading,
            failureRendering: AsyncContentFailureRendering(failure),
            content: content,
            failureContent: { _, _ in EmptyView() }
        )
    }

    init(
        data: AsyncContentData<Value>,
        loading: AsyncContentLoadingPolicy<Value>,
        failureRendering: AsyncContentFailureRendering,
        content: @escaping (Value, AsyncContentSource) -> Content,
        failureContent: @escaping (any Error, ViewDataRetryAction?) -> FailureContent
    ) {
        self.data = data
        self.loadingPolicy = loading
        self.failureRendering = failureRendering
        self.content = content
        self.failureContent = failureContent
    }
}

extension AsyncContent {
    /// Creates content by unwrapping each non-`nil` value, with a dedicated failure view.
    ///
    /// This legacy initializer replaces content on failure by default.
    /// A successful `nil` value omits the content without changing the underlying ``ViewData``
    /// phase. Loading and failure policies cannot present a retained `nil` as content. While the
    /// phase is empty or loading, an explicit placeholder is still rendered because it is
    /// non-optional presentation input.
    ///
    /// - Parameters:
    ///   - data: The optional presentation state to render.
    ///   - loading: The presentation used while `data` is empty or loading.
    ///   - failure: The presentation used after `data` receives a failure.
    ///   - content: A builder receiving the unwrapped value and whether its source is latest,
    ///     retained, or a placeholder.
    ///   - failureContent: A builder receiving the error and the binding's configured retry action,
    ///     when available.
    @available(*, deprecated, message: "Use retaining: .unlessFailure for failure replacement or .always to retain content. Use placeholder: for first-load content.")
    public init(
        unwrapping data: ViewData<Value?>,
        loading: AsyncContentLoadingPolicy<Value> = .retained,
        failure: AsyncContentFailurePolicy = .failureContent,
        @ViewBuilder content: @escaping (Value, AsyncContentSource) -> Content,
        @ViewBuilder failure failureContent: @escaping (any Error, ViewDataRetryAction?) -> FailureContent
    ) {
        self.init(
            data: .optionalValue(data),
            loading: loading,
            failureRendering: AsyncContentFailureRendering(failure),
            content: content,
            failureContent: failureContent
        )
    }

    /// Creates content by unwrapping each non-`nil` value, without a dedicated failure view.
    ///
    /// A successful `nil` value omits the content without changing the underlying ``ViewData``
    /// phase. Loading and failure policies cannot present a retained `nil` as content. While the
    /// phase is empty or loading, an explicit placeholder is still rendered because it is
    /// non-optional presentation input.
    ///
    /// - Parameters:
    ///   - data: The optional presentation state to render.
    ///   - loading: The presentation used while `data` is empty or loading.
    ///   - failure: The presentation used after `data` receives a failure.
    ///   - content: A builder receiving the unwrapped value and whether its source is latest,
    ///     retained, or a placeholder.
    @available(*, deprecated, message: "Use placeholder: for first-load content. Pass retaining: .unlessFailure to hide content on failure.")
    public init(
        unwrapping data: ViewData<Value?>,
        loading: AsyncContentLoadingPolicy<Value> = .retained,
        failure: AsyncContentFailureFallbackPolicy = .retained,
        @ViewBuilder content: @escaping (Value, AsyncContentSource) -> Content
    ) where FailureContent == EmptyView {
        self.init(
            data: .optionalValue(data),
            loading: loading,
            failureRendering: AsyncContentFailureRendering(failure),
            content: content,
            failureContent: { _, _ in EmptyView() }
        )
    }
}

extension AsyncContent {
    var presentation: AsyncContentPresentation<Value> {
        data.presentation(
            loadingPolicy: loadingPolicy,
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
    @ObservationIgnored private var animation: Animation?
    @ObservationIgnored private var selection: AsyncContentAnimationSelection?
    @ObservationIgnored private var reader: AnimationReader?

    func bind<Value>(
        to data: AsyncContentData<Value>,
        animation: Animation?,
        selection: AsyncContentAnimationSelection? = nil
    ) {
        let source = data.presentationSource
        if self.source !== source {
            self.source?.removePresentationObserver(self)
            self.source = source
            source.addPresentationObserver(self)
            reader = nil
        }
        self.animation = animation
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
        } else if phaseChanged, let animation {
            // Set only this transaction property; custom caller transaction values remain intact.
            withTransaction(\.animation, animation) {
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
    let loading: AsyncContentLoadingPolicy<Void>
    let failure: AsyncContentFailureRendering

    init?<Value>(
        _ animations: AsyncContentAnimations,
        shown: AsyncContentRenderingKind,
        loading: AsyncContentLoadingPolicy<Value>,
        failure: AsyncContentFailureRendering
    ) {
        guard animations.phase != nil || animations.content != nil else { return nil }
        self.animations = animations
        self.shown = shown
        // Only the presence of a placeholder affects which branch renders.
        self.loading = switch loading {
        case .hidden: .hidden
        case .retained: .retained
        case .placeholder: .placeholder(())
        }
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
    let phase: AsyncContentPhase
    let phaseAnimation: Animation?
    let transition: AnyTransition?
    let content: (Value, AsyncContentSource) -> Content
    let failureContent: (any Error, ViewDataRetryAction?) -> FailureContent

    var body: some View {
        Group {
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
        .transaction(value: phase) { transaction in
            applyAsyncContentAnimation(phaseAnimation, to: &transaction)
        }
    }
}

private extension ViewData.Presentation {
    // Specialize the presence-only projection at the call site. Animation readers need just
    // the rendering kind, so the optimizer can discard the revision and projected payload.
    @inline(__always)
    func asyncContentPresentation<Output>(
        loadingPolicy: AsyncContentLoadingPolicy<Output>,
        failureRendering: AsyncContentFailureRendering,
        project: (Value) -> Output?
    ) -> AsyncContentPresentation<Output> {
        let projected: Output? = switch latestValue {
        case .unavailable: nil
        case .available(let value): project(value)
        }
        let phase = self.phase
        let rendering: AsyncContentRendering<Output>
        if let error, failureRendering.showsFailure(hasValue: projected != nil) {
            // Keep a visible failure builder in place while retrying.
            rendering = .failure(error, retryAction)
        } else {
            rendering = switch phase {
            case .empty, .loading:
                loadingPolicy.presentation(retained: projected)
                    .map { .content($0.value, $0.source) } ?? .hidden
            case .success:
                projected.map { .content($0, .latest) } ?? .hidden
            case .failure:
                failureRendering == .hidden
                    ? .hidden
                    : projected.map { .content($0, .retained) } ?? .hidden
            }
        }
        return AsyncContentPresentation(
            rendering: rendering, revision: revision, phase: AsyncContentPhase(phase)
        )
    }
}
