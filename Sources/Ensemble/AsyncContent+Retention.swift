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

// Keep omission distinct from an explicit nil placeholder when Value is optional.
extension AsyncContent {
    /// Creates content with a placeholder and a failure view.
    ///
    /// - Parameters:
    ///   - data: The presentation state to render.
    ///   - placeholder: The fallback while empty or loading without a renderable value.
    ///   - retaining: Whether to keep content after failure. Defaults to `.always`.
    ///   - content: The value and its source.
    ///   - failure: A builder receiving the error and an optional retry action.
    public init(
        _ data: ViewData<Value>,
        placeholder: Value,
        retaining: AsyncContentRetention = .always,
        @ViewBuilder content: @escaping (Value, AsyncContentSource) -> Content,
        @ViewBuilder failure: @escaping (any Error, ViewDataRetryAction?) -> FailureContent
    ) {
        self.init(
            data: .value(data),
            loading: .placeholder(placeholder),
            failureRendering: retaining.withFailureView,
            content: content,
            failureContent: failure
        )
    }

    /// Creates content with a placeholder.
    ///
    /// - Parameters:
    ///   - data: The presentation state to render.
    ///   - placeholder: The fallback while empty or loading without a renderable value.
    ///   - retaining: Whether to keep content after failure. Defaults to `.always`.
    ///   - content: The value and its source.
    public init(
        _ data: ViewData<Value>,
        placeholder: Value,
        retaining: AsyncContentRetention = .always,
        @ViewBuilder content: @escaping (Value, AsyncContentSource) -> Content
    ) where FailureContent == EmptyView {
        self.init(
            data: .value(data),
            loading: .placeholder(placeholder),
            failureRendering: retaining.withoutFailureView,
            content: content,
            failureContent: { _, _ in EmptyView() }
        )
    }

    /// Creates content with a failure view.
    ///
    /// - Parameters:
    ///   - data: The presentation state to render.
    ///   - retaining: Whether to keep content after failure. Defaults to `.always`.
    ///   - content: The value and its source.
    ///   - failure: A builder receiving the error and an optional retry action.
    public init(
        _ data: ViewData<Value>,
        retaining: AsyncContentRetention = .always,
        @ViewBuilder content: @escaping (Value, AsyncContentSource) -> Content,
        @ViewBuilder failure: @escaping (any Error, ViewDataRetryAction?) -> FailureContent
    ) {
        self.init(
            data: .value(data),
            loading: .retained,
            failureRendering: retaining.withFailureView,
            content: content,
            failureContent: failure
        )
    }

    /// Creates content without a placeholder or failure view.
    ///
    /// - Parameters:
    ///   - data: The presentation state to render.
    ///   - retaining: Whether to keep content after failure. Defaults to `.always`.
    ///   - content: The value and its source.
    public init(
        _ data: ViewData<Value>,
        retaining: AsyncContentRetention = .always,
        @ViewBuilder content: @escaping (Value, AsyncContentSource) -> Content
    ) where FailureContent == EmptyView {
        self.init(
            data: .value(data),
            loading: .retained,
            failureRendering: retaining.withoutFailureView,
            content: content,
            failureContent: { _, _ in EmptyView() }
        )
    }

    /// Creates content for non-`nil` values with a placeholder and a failure view.
    ///
    /// - Parameters:
    ///   - data: The optional data to unwrap. A successful `nil` renders nothing.
    ///   - placeholder: The fallback while empty or loading without a renderable value.
    ///   - retaining: Whether to keep content after failure. Defaults to `.always`.
    ///   - content: The unwrapped value and its source.
    ///   - failure: A builder receiving the error and an optional retry action.
    public init(
        unwrapping data: ViewData<Value?>,
        placeholder: Value,
        retaining: AsyncContentRetention = .always,
        @ViewBuilder content: @escaping (Value, AsyncContentSource) -> Content,
        @ViewBuilder failure: @escaping (any Error, ViewDataRetryAction?) -> FailureContent
    ) {
        self.init(
            data: .optionalValue(data),
            loading: .placeholder(placeholder),
            failureRendering: retaining.withFailureView,
            content: content,
            failureContent: failure
        )
    }

    /// Creates content for non-`nil` values with a placeholder.
    ///
    /// - Parameters:
    ///   - data: The optional data to unwrap. A successful `nil` renders nothing.
    ///   - placeholder: The fallback while empty or loading without a renderable value.
    ///   - retaining: Whether to keep content after failure. Defaults to `.always`.
    ///   - content: The unwrapped value and its source.
    public init(
        unwrapping data: ViewData<Value?>,
        placeholder: Value,
        retaining: AsyncContentRetention = .always,
        @ViewBuilder content: @escaping (Value, AsyncContentSource) -> Content
    ) where FailureContent == EmptyView {
        self.init(
            data: .optionalValue(data),
            loading: .placeholder(placeholder),
            failureRendering: retaining.withoutFailureView,
            content: content,
            failureContent: { _, _ in EmptyView() }
        )
    }

    /// Creates content for non-`nil` values with a failure view.
    ///
    /// - Parameters:
    ///   - data: The optional data to unwrap. A successful `nil` renders nothing.
    ///   - retaining: Whether to keep content after failure. Defaults to `.always`.
    ///   - content: The unwrapped value and its source.
    ///   - failure: A builder receiving the error and an optional retry action.
    public init(
        unwrapping data: ViewData<Value?>,
        retaining: AsyncContentRetention = .always,
        @ViewBuilder content: @escaping (Value, AsyncContentSource) -> Content,
        @ViewBuilder failure: @escaping (any Error, ViewDataRetryAction?) -> FailureContent
    ) {
        self.init(
            data: .optionalValue(data),
            loading: .retained,
            failureRendering: retaining.withFailureView,
            content: content,
            failureContent: failure
        )
    }

    /// Creates content for non-`nil` values without a placeholder or failure view.
    ///
    /// - Parameters:
    ///   - data: The optional data to unwrap. A successful `nil` renders nothing.
    ///   - retaining: Whether to keep content after failure. Defaults to `.always`.
    ///   - content: The unwrapped value and its source.
    public init(
        unwrapping data: ViewData<Value?>,
        retaining: AsyncContentRetention = .always,
        @ViewBuilder content: @escaping (Value, AsyncContentSource) -> Content
    ) where FailureContent == EmptyView {
        self.init(
            data: .optionalValue(data),
            loading: .retained,
            failureRendering: retaining.withoutFailureView,
            content: content,
            failureContent: { _, _ in EmptyView() }
        )
    }
}
