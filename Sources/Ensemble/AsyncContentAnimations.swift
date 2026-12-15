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

struct AsyncContentAnimations: Equatable {
    let phase: Animation?
    let content: Animation?
}

extension EnvironmentValues {
    @Entry var ensembleAnimations: AsyncContentAnimations? = nil
    @Entry var ensemblePhaseTransition: AnyTransition? = nil
}

// Carry the choice made by each observer to the enclosing layout transaction. Setting
// transaction.animation directly at the write would bypass a caller's disabled transaction.
private enum AsyncContentAnimationKey: TransactionKey {
    static let defaultValue: Animation? = nil
}

extension Transaction {
    var asyncContentAnimation: Animation? {
        get { self[AsyncContentAnimationKey.self] }
        set { self[AsyncContentAnimationKey.self] = newValue }
    }
}

extension View {
    /// Configures separate animations for changes of presentation and updates to visible content.
    ///
    /// Apply this modifier to the enclosing `List` for native row insertions, removals and moves.
    /// For other layouts, apply it to an ``AsyncContent`` or an ancestor. The nearest configuration
    /// replaces both inherited choices. A `nil` choice preserves the caller's animation.
    ///
    /// The initial presentation receives no animation from Ensemble. Retained and latest values
    /// share content identity. A refresh that reorders retained rows uses `content`, even when
    /// loading and success arrive together. A change of presentation takes priority over a value
    /// update in the same snapshot. No whole-value comparison is required.
    ///
    /// - Parameters:
    ///   - phase: The animation for switching between hidden, placeholder, real content and failure.
    ///   - content: The animation for changes while real content remains visible.
    /// - Returns: A view that applies the selected animation to descendant presentation updates.
    public func asyncContentAnimations(
        phase: Animation? = nil,
        content: Animation? = nil
    ) -> some View {
        environment(\.ensembleAnimations, AsyncContentAnimations(phase: phase, content: content))
            .transaction { transaction in
                applyAsyncContentAnimation(transaction.asyncContentAnimation, to: &transaction)
            }
    }

    /// Sets the insertion and removal transition for descendant ``AsyncContent`` presentations.
    ///
    /// An explicit transition gives the placeholder its own identity, so its local state is
    /// discarded when real content arrives. Latest and retained content keep the same identity.
    /// A transition with its own animation uses that timing for the effect. Otherwise it uses
    /// the phase transaction supplied by ``asyncContentAnimations(phase:content:)`` or the caller.
    ///
    /// - Parameter transition: The effect for placeholder, content and failure views, or `nil`
    ///   to clear an inherited effect and restore the default shared content identity.
    /// - Returns: A view with the transition configured for its async content.
    public func phaseTransition(_ transition: AnyTransition?) -> some View {
        environment(\.ensemblePhaseTransition, transition)
    }
}
