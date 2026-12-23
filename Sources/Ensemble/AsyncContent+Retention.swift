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

/// Controls whether a successful value stays visible after a failure.
///
/// The default is ``always``. Both choices keep usable content during refresh.
/// A visible failure view stays in place during retry until the next result.
/// Retention applies to this view only.
public nonisolated enum AsyncContentRetention: Hashable, Sendable {
    /// Keep successful content after failure when available. Otherwise show the failure
    /// builder if supplied, or render nothing.
    case always

    /// Replace successful content on failure with the failure builder, or render nothing
    /// when the view has no failure builder.
    case unlessFailure

    fileprivate var withFailureView: AsyncContentFailureRendering {
        self == .always ? .retainedOrFailure : .failureContent
    }

    fileprivate var withoutFailureView: AsyncContentFailureRendering {
        self == .always ? .retainedOrHidden : .hidden
    }
}

/// The fallback shown while empty or loading without a renderable value.
///
/// Choose a fallback independently of ``AsyncContentRetention``. For example, pass
/// `placeholder: isEnabled ? .value(rows) : .none` to show a skeleton conditionally.
public nonisolated enum AsyncContentPlaceholder<Value> {
    /// Show nothing when no value can be rendered. This is the default.
    case none

    /// Pass the supplied value to the content builder with ``AsyncContentContext/isPlaceholder`` set to `true`.
    /// For optional values, `.value(nil)` supplies a placeholder even though the value is `nil`.
    case value(Value)

    fileprivate var fallback: Value? {
        switch self {
        case .none: nil
        case .value(let value): .some(value)
        }
    }
}

nonisolated extension AsyncContentPlaceholder: Equatable where Value: Equatable {}
nonisolated extension AsyncContentPlaceholder: Hashable where Value: Hashable {}
extension AsyncContentPlaceholder: Sendable where Value: Sendable {}

extension AsyncContent {
    /// Creates content with an optional placeholder and a failure view.
    ///
    /// - Parameters:
    ///   - data: The presentation state to render.
    ///   - placeholder: The fallback when empty or loading without usable content. Defaults to `.none`.
    ///   - retaining: Whether to keep content after failure. Defaults to `.always`.
    ///   - content: The value and its ``AsyncContentContext``, including any unresolved failure.
    ///   - failure: A builder receiving the ``AsyncContentFailure`` when it replaces content.
    public init(
        _ data: ViewData<Value>,
        placeholder: AsyncContentPlaceholder<Value> = .none,
        retaining: AsyncContentRetention = .always,
        @ViewBuilder content: @escaping (Value, AsyncContentContext) -> Content,
        @ViewBuilder failure: @escaping (AsyncContentFailure) -> FailureContent
    ) {
        self.init(
            data: .value(data),
            placeholder: placeholder.fallback,
            failureRendering: retaining.withFailureView,
            content: content,
            failureContent: failure
        )
    }

    /// Creates content with an optional placeholder.
    ///
    /// - Parameters:
    ///   - data: The presentation state to render.
    ///   - placeholder: The fallback when empty or loading without usable content. Defaults to `.none`.
    ///   - retaining: Whether to keep content after failure. Defaults to `.always`.
    ///   - content: The value and its ``AsyncContentContext``, including any unresolved failure.
    public init(
        _ data: ViewData<Value>,
        placeholder: AsyncContentPlaceholder<Value> = .none,
        retaining: AsyncContentRetention = .always,
        @ViewBuilder content: @escaping (Value, AsyncContentContext) -> Content
    ) where FailureContent == EmptyView {
        self.init(
            data: .value(data),
            placeholder: placeholder.fallback,
            failureRendering: retaining.withoutFailureView,
            content: content,
            failureContent: { _ in EmptyView() }
        )
    }

    /// Creates content for non-`nil` values with an optional placeholder and a failure view.
    ///
    /// - Parameters:
    ///   - data: The optional data to unwrap. A successful `nil` renders nothing.
    ///   - placeholder: The fallback when empty or loading without usable content. Defaults to `.none`.
    ///   - retaining: Whether to keep content after failure. Defaults to `.always`.
    ///   - content: The unwrapped value and its ``AsyncContentContext``, including any unresolved failure.
    ///   - failure: A builder receiving the ``AsyncContentFailure`` when it replaces content.
    public init(
        unwrapping data: ViewData<Value?>,
        placeholder: AsyncContentPlaceholder<Value> = .none,
        retaining: AsyncContentRetention = .always,
        @ViewBuilder content: @escaping (Value, AsyncContentContext) -> Content,
        @ViewBuilder failure: @escaping (AsyncContentFailure) -> FailureContent
    ) {
        self.init(
            data: .optionalValue(data),
            placeholder: placeholder.fallback,
            failureRendering: retaining.withFailureView,
            content: content,
            failureContent: failure
        )
    }

    /// Creates content for non-`nil` values with an optional placeholder.
    ///
    /// - Parameters:
    ///   - data: The optional data to unwrap. A successful `nil` renders nothing.
    ///   - placeholder: The fallback when empty or loading without usable content. Defaults to `.none`.
    ///   - retaining: Whether to keep content after failure. Defaults to `.always`.
    ///   - content: The unwrapped value and its ``AsyncContentContext``, including any unresolved failure.
    public init(
        unwrapping data: ViewData<Value?>,
        placeholder: AsyncContentPlaceholder<Value> = .none,
        retaining: AsyncContentRetention = .always,
        @ViewBuilder content: @escaping (Value, AsyncContentContext) -> Content
    ) where FailureContent == EmptyView {
        self.init(
            data: .optionalValue(data),
            placeholder: placeholder.fallback,
            failureRendering: retaining.withoutFailureView,
            content: content,
            failureContent: { _ in EmptyView() }
        )
    }
}
