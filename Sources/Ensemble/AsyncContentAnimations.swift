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

// A single invalidation drives both layout and the affected presentations. Advancing a
// second, child-local observation can make List consume an earlier, unanimated transaction.
@Observable
final class AsyncContentAnimationCoordinator {
    struct Revisions {
        var phase: UInt = 0
        var content: UInt = 0
        var immediate: UInt = 0
    }

    enum Change { case phase, content, immediate }

    // Reading a counter to increment it must not subscribe the writer to future changes.
    @ObservationIgnored private var counters = Revisions()

    var revisions: Revisions {
        access(keyPath: \.revisions)
        return counters
    }

    func request(_ change: Change) {
        withMutation(keyPath: \.revisions) {
            switch change {
            case .phase: counters.phase &+= 1
            case .content: counters.content &+= 1
            case .immediate: counters.immediate &+= 1
            }
        }
    }
}

// The captured revisions invalidate readers through the environment in the same pass as
// the modifier's transaction. The coordinator itself never retains a view or its data.
struct AsyncContentAnimations {
    let coordinator: AsyncContentAnimationCoordinator
    let revisions: AsyncContentAnimationCoordinator.Revisions
}

extension EnvironmentValues {
    @Entry var ensembleAnimations: AsyncContentAnimations? = nil
    @Entry var ensemblePhaseTransition: AnyTransition? = nil
}

// Nested configurations start with the caller's animation, including an explicit nil.
// Only undo our own change if another SwiftUI modifier has not already replaced it.
private struct AnimationOverride: TransactionKey {
    static let defaultValue: AnimationOverride? = nil
    let original: Animation?
    let applied: Animation
}

func applyAsyncContentAnimation(_ animation: Animation?, to transaction: inout Transaction) {
    guard let animation, !transaction.disablesAnimations else { return }
    let original = transaction[AnimationOverride.self].map(\.original) ?? transaction.animation
    transaction[AnimationOverride.self] = AnimationOverride(original: original, applied: animation)
    transaction.animation = animation
}

private struct AsyncContentAnimationsModifier: ViewModifier {
    let phase: Animation?
    let update: Animation?
    @State private var coordinator = AsyncContentAnimationCoordinator()

    func body(content: Content) -> some View {
        let revisions = coordinator.revisions
        let enabled = phase != nil || update != nil
        // Transactions flow from the outside in. If both revisions change before this
        // render, the phase choice takes precedence regardless of the order of writes.
        content
            .environment(\.ensembleAnimations, enabled
                ? AsyncContentAnimations(coordinator: coordinator, revisions: revisions)
                : nil)
            .transaction(value: revisions.phase) { transaction in
                applyAsyncContentAnimation(phase, to: &transaction)
            }
            .transaction(value: revisions.content) { transaction in
                applyAsyncContentAnimation(update, to: &transaction)
            }
            .transaction { transaction in
                if let parent = transaction[AnimationOverride.self] {
                    if transaction.animation == parent.applied { transaction.animation = parent.original }
                    transaction[AnimationOverride.self] = nil
                }
            }
    }
}

extension View {
    /// Configures separate animations for changes of presentation and updates to visible content.
    ///
    /// Apply this modifier to the enclosing `List` for native row insertions, removals and moves.
    /// Changes rendered together share the container's animation, including sibling updates.
    /// If both choices request motion, `phase` takes precedence. A `nil` choice makes no request,
    /// so the caller or another section can still animate the update.
    ///
    /// For independent animations outside a list, apply the modifier to each ``AsyncContent``.
    /// The nearest configuration replaces both inherited choices.
    ///
    /// Ensemble supplies no animation on first render. Retained and latest values share identity.
    /// Starting a refresh with retained rows makes no request. A new value that reorders those
    /// rows uses `content`, even when loading and success arrive together.
    ///
    /// - Parameters:
    ///   - phase: The animation for switching between hidden, placeholder, real content and failure.
    ///   - content: The animation for changes while real content remains visible.
    /// - Returns: A view that applies the selected animation to descendant presentation updates.
    public func asyncContentAnimations(
        phase: Animation? = nil,
        content: Animation? = nil
    ) -> some View {
        modifier(AsyncContentAnimationsModifier(phase: phase, update: content))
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
