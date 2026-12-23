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
import Testing
@testable import Ensemble

#if canImport(AppKit)
import AppKit

@Suite("Hosted async content animation", .serialized)
struct AsyncContentAnimationTests {
    @Test("Phase animation is local, leaves initial rendering alone, and does not animate visible content updates")
    func phaseAnimationIsScoped() async throws {
        let fixture = AnimationFixture(phaseAnimation: .snappy, ancestorAnimation: nil)
        let host = makeHost(fixture)
        try await render(host) { fixture.primary.contains(0) }
        #expect(fixture.primary.animation(for: 0) == nil)

        fixture.data.set(42)
        fixture.sibling.set(7)
        try await render(host) {
            fixture.primary.contains(42) && fixture.secondary.contains(42)
                && fixture.siblingProbe.contains(7)
        }
        #expect(fixture.primary.animation(for: 42) == .snappy)
        #expect(fixture.secondary.animation(for: 42) == nil)
        #expect(fixture.siblingProbe.animation(for: 7) == nil)

        fixture.data.set(43)
        try await render(host) { fixture.primary.contains(43) }
        #expect(fixture.primary.animation(for: 43) == nil)

        withAnimation(.linear) {
            fixture.data.set(44)
        }
        try await render(host) { fixture.primary.contains(44) && fixture.secondary.contains(44) }
        #expect(fixture.primary.animation(for: 44) == .linear)
        #expect(fixture.secondary.animation(for: 44) == .linear)

        fixture.data.beginLoading()
        try await render(host) {
            fixture.primary.contains(44, tag: "loading")
                && fixture.secondary.contains(44, tag: "loading")
        }
        #expect(fixture.primary.animation(for: 44, tag: "loading") == nil)
        #expect(fixture.secondary.animation(for: 44, tag: "loading") == nil)
    }

    @Test("A shared container resolves simultaneous changes in either order", arguments: [false, true], [false, true])
    func sharedContainer(phaseFirst: Bool, animatePhase: Bool) async throws {
        let first = ViewData<Int>()
        let second = ViewData(.available(10))
        let firstProbe = AnimationProbe()
        let secondProbe = AnimationProbe()
        let host = makeHost(
            VStack {
                AsyncContent(first, placeholder: .value(0)) { value, _ in
                    ProbeView(value: value, probe: firstProbe)
                }
                AsyncContent(second) { value, _ in
                    ProbeView(value: value, probe: secondProbe)
                }
            }
            .asyncContentAnimations(phase: animatePhase ? .linear : nil, content: .snappy)
        )
        try await render(host) { firstProbe.contains(0) && secondProbe.contains(10) }
        if phaseFirst { first.set(1) }
        second.set(11)
        if !phaseFirst { first.set(1) }
        try await render(host) { firstProbe.contains(1) && secondProbe.contains(11) }
        let expected: Animation = animatePhase ? .linear : .snappy
        #expect(firstProbe.animation(for: 1) == expected)
        #expect(secondProbe.animation(for: 11) == expected)

        second.set(12)
        try await render(host) { secondProbe.contains(12) }
        #expect(secondProbe.animation(for: 12) == .snappy)
    }

    @Test("A phase request animates a simultaneous sibling update in the same container")
    func simultaneousSibling() async throws {
        let fixture = AnimationFixture(phaseAnimation: .snappy, ancestorAnimation: .linear)
        let host = makeHost(fixture)
        try await render(host) { fixture.inherited.contains(0) && fixture.siblingProbe.contains(0) }
        fixture.data.set(42)
        fixture.sibling.set(7)
        try await render(host) { fixture.inherited.contains(42) && fixture.siblingProbe.contains(7) }
        #expect(fixture.inherited.animation(for: 42) == .linear)
        #expect(fixture.siblingProbe.animation(for: 7) == .linear)
        #expect(fixture.primary.animation(for: 42) == .snappy)
        #expect(fixture.secondary.animation(for: 42) == nil)
    }

    @Test("Nil phase animation leaves placeholder replacement unanimated")
    func defaultPhaseAnimation() async throws {
        let fixture = AnimationFixture(phaseAnimation: nil)
        let host = makeHost(fixture)
        try await render(host) { fixture.primary.contains(0) }

        fixture.data.set(42)
        try await render(host) { fixture.primary.contains(42) }
        #expect(fixture.primary.animation(for: 42) == nil)
    }

    // A newly inserted leaf can receive a nil transaction after the container consumes the
    // structural animation. Check native row movement, not only the transaction at the leaf.
    @Test("List phase changes animate row movement with a container modifier",
          arguments: [(false, false, false), (false, false, true),
                      (false, true, false), (false, true, true),
                      (true, false, false), (true, false, true),
                      (true, true, false), (true, true, true)])
    func listPhaseChanges(usePlaceholder: Bool, fail: Bool, animated: Bool) async throws {
        let data = ViewData<[Int]>()
        data.beginLoading()
        let marker = ListMovementProbe()
        let host = makeHost(ListAnimationFixture(
            data: data, marker: marker, usePlaceholder: usePlaceholder,
            animation: animated ? .snappy : nil
        ))
        let window = show(host)
        defer { window.orderOut(nil) }
        try await render(host) { marker.view != nil }
        try await Task.sleep(for: .milliseconds(100))
        let before = try #require(marker.position)

        if fail { data.fail(AnimationError.expected) } else { data.set([4]) }
        let didAnimate = try await observeMovement(host, marker: marker, from: before)
        #expect(didAnimate == animated)
    }

    @Test("A List directly inside NavigationStack animates a same-turn load and a reset")
    func navigationList() async throws {
        let data = ViewData<[Int]>()
        let marker = ListMovementProbe()
        let host = makeHost(NavigationStack {
            ListAnimationFixture(data: data, marker: marker, animation: .default)
        })
        let window = show(host)
        defer { window.orderOut(nil) }
        try await render(host) { marker.view != nil }
        try await Task.sleep(for: .milliseconds(100))
        let empty = try #require(marker.position)
        await data.load { [1, 2] }
        #expect(try await observeMovement(host, marker: marker, from: empty))
        let full = try #require(marker.position)
        data.reset()
        #expect(try await observeMovement(host, marker: marker, from: full))
    }

    @Test("Same-phase List updates inherit the caller animation instead of the phase animation")
    func listSamePhaseChanges() async throws {
        let data = ViewData(.available([1]))
        let marker = ListMovementProbe()
        let host = makeHost(ListAnimationFixture(data: data, marker: marker, animation: .snappy))
        let window = show(host)
        defer { window.orderOut(nil) }
        try await render(host) { marker.view != nil }
        try await Task.sleep(for: .milliseconds(100))
        var before = try #require(marker.position)

        data.set([1, 2, 3])
        #expect(try await !observeMovement(host, marker: marker, from: before))
        before = try #require(marker.position)
        withAnimation(.linear) { data.set([1]) }
        #expect(try await observeMovement(host, marker: marker, from: before))
    }

    @Test("Phase animation reaches List removals when content becomes hidden")
    func listContentRemoval() async throws {
        let data = ViewData(.available([1, 2, 3]))
        let marker = ListMovementProbe()
        let host = makeHost(ListAnimationFixture(data: data, marker: marker, animation: .snappy))
        let window = show(host)
        defer { window.orderOut(nil) }
        try await render(host) { marker.view != nil }
        try await Task.sleep(for: .milliseconds(100))
        let before = try #require(marker.position)
        data.reset()
        #expect(try await observeMovement(host, marker: marker, from: before))
    }

    @Test("Two Lists presenting the same data keep independent phase-animation configuration")
    func listAnimationIsViewLocal() async throws {
        let data = ViewData<[Int]>()
        let animated = ListMovementProbe()
        let unanimated = ListMovementProbe()
        let host = makeHost(HStack {
            ListAnimationFixture(data: data, marker: animated, animation: .snappy)
            ListAnimationFixture(data: data, marker: unanimated, animation: nil)
        })
        host.frame.size.width = 640
        let window = show(host)
        defer { window.orderOut(nil) }
        try await render(host) { animated.view != nil && unanimated.view != nil }
        try await Task.sleep(for: .milliseconds(100))
        let before = try #require(animated.position)
        data.set([1])
        var animatedMoved = false
        var unanimatedMoved = false
        var animatedPositions: Set<CGFloat> = []
        var unanimatedPositions: Set<CGFloat> = []
        for _ in 0..<50 {
            host.layoutSubtreeIfNeeded()
            animatedMoved = animatedMoved || animated.hasPositionAnimation
            unanimatedMoved = unanimatedMoved || unanimated.hasPositionAnimation
            if let position = animated.renderedPosition { animatedPositions.insert(position.rounded()) }
            if let position = unanimated.renderedPosition { unanimatedPositions.insert(position.rounded()) }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(animated.position != before)
        #expect(animatedMoved || animatedPositions.count > 2,
                "Rendered row positions: \(animatedPositions.sorted())")
        #expect(!unanimatedMoved && unanimatedPositions.count <= 2,
                "Rendered row positions: \(unanimatedPositions.sorted())")
    }

    @Test("List phase updates preserve a caller transaction that disables animations")
    func listDisabledAnimation() async throws {
        let data = ViewData<[Int]>()
        let marker = ListMovementProbe()
        let host = makeHost(ListAnimationFixture(data: data, marker: marker, animation: .snappy))
        let window = show(host)
        defer { window.orderOut(nil) }
        try await render(host) { marker.view != nil }
        try await Task.sleep(for: .milliseconds(100))
        let before = try #require(marker.position)
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { data.set([1]) }
        #expect(try await !observeMovement(host, marker: marker, from: before))
    }

    @Test("Unwrapping animates insertion and removal even across two successes")
    func listOptionalPresentation() async throws {
        let data = ViewData<[Int]?>()
        let marker = ListMovementProbe()
        let host = makeHost(List {
            AsyncContent(unwrapping: data) { rows, _ in
                Section("Async") {
                    ForEach(rows, id: \.self) { id in Text("Row \(id)") }
                }
            }
            Section("Unrelated") { ListMovementMarker(probe: marker) }
        }.asyncContentAnimations(phase: .snappy))
        let window = show(host)
        defer { window.orderOut(nil) }
        try await render(host) { marker.view != nil }
        try await Task.sleep(for: .milliseconds(100))
        var before = try #require(marker.position)
        data.set([1])
        #expect(try await observeMovement(host, marker: marker, from: before))
        before = try #require(marker.position)
        data.set(nil)
        #expect(try await observeMovement(host, marker: marker, from: before))
    }

    @Test("The local phase transaction preserves custom caller transaction values")
    func callerTransactionValues() async throws {
        let fixture = AnimationFixture(phaseAnimation: .snappy)
        let host = makeHost(fixture)
        try await render(host) { fixture.primary.contains(0) }
        var transaction = Transaction(animation: .linear)
        transaction[CallerTransactionKey.self] = 17
        withTransaction(transaction) { fixture.data.set(42) }
        try await render(host) { fixture.primary.contains(42) && fixture.secondary.contains(42) }
        #expect(fixture.primary.callerValue(for: 42) == 17)
        #expect(fixture.secondary.callerValue(for: 42) == 17)
        #expect(fixture.primary.animation(for: 42) == .snappy)
        #expect(fixture.secondary.animation(for: 42) == .linear)
    }

    @Test("Enclosing view configuration cascades, with nearer animation and nil overrides")
    func environmentCascades() async throws {
        var fixture = AnimationFixture(phaseAnimation: .snappy)
        let host = makeHost(fixture)
        try await render(host) { fixture.inherited.contains(0) }
        #expect(fixture.inherited.animation(for: 0) == nil)

        fixture.data.set(42)
        try await render(host) {
            fixture.primary.contains(42) && fixture.secondary.contains(42)
                && fixture.inherited.contains(42)
        }
        #expect(fixture.primary.animation(for: 42) == .snappy)
        #expect(fixture.secondary.animation(for: 42) == nil)
        #expect(fixture.inherited.animation(for: 42) == .linear)

        fixture.ancestorAnimation = .easeInOut
        host.rootView = fixture
        fixture.data.set(43)
        try await render(host) { fixture.inherited.contains(43) }
        #expect(fixture.inherited.animation(for: 43) == nil)

        fixture.data.reset()
        try await render(host) { fixture.inherited.lastValue == 0 }
        fixture.data.set(44)
        try await render(host) { fixture.inherited.contains(44) }
        #expect(fixture.inherited.animation(for: 44) == .easeInOut)
    }

    @Test("The environment default supplies no phase animation")
    func environmentDefault() {
        #expect(EnvironmentValues().ensembleAnimations == nil)
        // The public modifier is available after arbitrary SwiftUI modifiers, not just on AsyncContent.
        _ = Text("Region").padding().asyncContentAnimations(phase: .snappy)
    }

    @Test("A separate host with a copied animation environment keeps receiving updates", arguments: [false, true])
    func frozenEnvironment(initiallyHidden: Bool) async throws {
        let capture = EnvironmentCapture()
        let original = makeHost(capture.asyncContentAnimations(phase: .linear, content: .snappy))
        try await render(original) { capture.values != nil }
        let frozen = try #require(capture.values)
        #expect(frozen.ensembleAnimations != nil)

        let data = ViewData<Int>()
        let probe = AnimationProbe()
        let host = makeHost(
            AsyncContent(data, placeholder: initiallyHidden ? .none : .value(0)) { value, _ in
                ProbeView(value: value, probe: probe)
            }
            .environment(\.self, frozen)
        )
        host.layoutSubtreeIfNeeded()
        if !initiallyHidden { try await render(host) { probe.lastValue == 0 } }
        data.set(1)
        try await render(host) { probe.lastValue == 1 }
        data.set(2)
        try await render(host) { probe.lastValue == 2 }
        data.reset()
        host.layoutSubtreeIfNeeded()
        if !initiallyHidden { try await render(host) { probe.lastValue == 0 } }
        data.set(3)
        try await render(host) { probe.lastValue == 3 }
    }

    @Test("Nested async content inherits configuration and animates its own phase independently")
    func nestedAsyncContent() async throws {
        let outer = ViewData(.available(1))
        let inner = ViewData<Int>()
        let probe = AnimationProbe()
        let host = makeHost(
            AsyncContent(outer) { _, _ in
                AsyncContent(inner, placeholder: .value(0)) { value, _ in
                    ProbeView(value: value, probe: probe)
                }
            }
            .asyncContentAnimations(phase: .snappy)
        )
        try await render(host) { probe.contains(0) }
        #expect(probe.animation(for: 0) == nil)

        inner.set(42)
        try await render(host) { probe.contains(42) }
        #expect(probe.animation(for: 42) == .snappy)

        inner.set(43)
        try await render(host) { probe.contains(43) }
        #expect(probe.animation(for: 43) == nil)
    }

    @Test("Presentation and retained updates use independent transactions")
    func presentationAnimations() async throws {
        let data = ViewData<Int>()
        let probe = AnimationProbe()
        let host = makeHost(
            AsyncContent(data, placeholder: .value(0)) { value, context in
                let tag = context.isLoading ? "loading" : "ready"
                ProbeView(value: value, tag: context.latestFailure == nil ? tag : "failed", probe: probe)
            }
            .asyncContentAnimations(phase: .easeInOut, content: .snappy)
        )
        try await render(host) { probe.contains(0) }
        #expect(probe.animation(for: 0) == nil)
        data.set(1)
        try await render(host) { probe.contains(1) }
        #expect(probe.animation(for: 1) == .easeInOut)
        data.set(2)
        try await render(host) { probe.contains(2) }
        #expect(probe.animation(for: 2) == .snappy)
        data.beginLoading()
        try await render(host) { probe.contains(2, tag: "loading") }
        data.set(3)
        try await render(host) { probe.contains(3) }
        #expect(probe.animation(for: 3) == .snappy)
        data.replace(value: .available(4), error: AnimationError.expected)
        try await render(host) { probe.contains(4, tag: "failed") }
        #expect(probe.animation(for: 4, tag: "failed") == .snappy)
    }

    @Test("Nearer nil choices preserve caller values and disabled updates stay unanimated")
    func presentationOverrides() async throws {
        let data = ViewData<Int>()
        let primary = AnimationProbe()
        let secondary = AnimationProbe()
        let host = makeHost(
            VStack {
                AsyncContent(data, placeholder: .value(0)) { value, _ in
                    ProbeView(value: value, probe: primary)
                }
                .asyncContentAnimations(phase: nil, content: .snappy)
                AsyncContent(data, placeholder: .value(0)) { value, _ in
                    ProbeView(value: value, probe: secondary)
                }
            }
            .asyncContentAnimations(phase: .easeInOut, content: nil)
        )
        try await render(host) { primary.contains(0) && secondary.contains(0) }
        var caller = Transaction(animation: .linear)
        caller[CallerTransactionKey.self] = 23
        withTransaction(caller) { data.set(1) }
        try await render(host) { primary.contains(1) && secondary.contains(1) }
        #expect(primary.animation(for: 1) == .linear)
        #expect(secondary.animation(for: 1) == .easeInOut)
        #expect(secondary.callerValue(for: 1) == 23)
        withTransaction(caller) { data.set(2) }
        try await render(host) { primary.contains(2) && secondary.contains(2) }
        #expect(primary.animation(for: 2) == .snappy)
        #expect(secondary.animation(for: 2) == .linear)
        #expect(primary.callerValue(for: 2) == 23)
        var disabled = Transaction()
        disabled.disablesAnimations = true
        withTransaction(disabled) { data.set(3) }
        try await render(host) { primary.contains(3) }
        #expect(primary.animation(for: 3) == nil)
    }

    @Test("List selects phase for optional visibility and content for retained updates",
          arguments: [(false, false), (false, true), (true, false), (true, true)])
    func listPresentationAnimations(phase: Bool, content: Bool) async throws {
        let data = ViewData<[Int]?>(.available(nil))
        let marker = ListMovementProbe()
        let host = makeHost(List {
            AsyncContent(unwrapping: data, placeholder: .none) { rows, _ in
                ForEach(rows, id: \.self) { row in Text("Row \(row)") }
            }
            ListMovementMarker(probe: marker)
        }.asyncContentAnimations(phase: phase ? .default : nil, content: content ? .default : nil))
        let window = show(host)
        defer { window.orderOut(nil) }
        try await render(host) { marker.view != nil }
        try await Task.sleep(for: .milliseconds(100))
        var before = try #require(marker.position)
        data.set([1])
        #expect(try await observeMovement(host, marker: marker, from: before) == phase)
        before = try #require(marker.position)
        data.beginLoading()
        data.set([2, 1, 3])
        #expect(try await observeMovement(host, marker: marker, from: before) == content)
        before = try #require(marker.position)
        data.set(nil)
        #expect(try await observeMovement(host, marker: marker, from: before) == phase)
    }

    @Test("Republishing the same reference refreshes visible content")
    func republishReference() async throws {
        final class Item {
            var count = 1
        }

        let item = Item()
        let data = ViewData(.available(item))
        let probe = AnimationProbe()
        let host = makeHost(
            AsyncContent(data) { item, _ in
                ProbeView(value: item.count, probe: probe)
            }
            .asyncContentAnimations(content: .snappy)
        )
        try await render(host) { probe.contains(1) }
        item.count = 2
        data.set(item)
        try await render(host) { probe.contains(2) }
        #expect(probe.animation(for: 2) == .snappy)
    }

    @Test("Animated observation follows a new source and live animation choices")
    func rebindAnimatedContent() async throws {
        let first = ViewData<Int?>()
        let second = ViewData<Int?>(.available(1))
        let probe = AnimationProbe()
        func view(_ data: ViewData<Int?>, _ animation: Animation?) -> some View {
            AsyncContent(unwrapping: data, placeholder: .value(0)) { value, _ in
                ProbeView(value: value, probe: probe)
            }
            .asyncContentAnimations(phase: animation == nil ? nil : .linear, content: animation)
        }

        let host = makeHost(view(first, .snappy))
        try await render(host) { probe.contains(0) }
        host.rootView = view(second, .snappy)
        try await render(host) { probe.contains(1) }
        second.set(2)
        try await render(host) { probe.contains(2) }
        #expect(probe.animation(for: 2) == .snappy)

        host.rootView = view(second, nil)
        host.layoutSubtreeIfNeeded()
        second.set(3)
        try await render(host) { probe.contains(3) }
        #expect(probe.animation(for: 3) == nil)
        host.rootView = view(second, .easeInOut)
        host.layoutSubtreeIfNeeded()
        second.set(4)
        try await render(host) { probe.contains(4) }
        #expect(probe.animation(for: 4) == .easeInOut)
    }

    @Test("A list can animate stable row moves and leave another region immediate")
    func listReorder() async throws {
        let first = ViewData(.available([1, 2, 3]))
        let second = ViewData(.available([4, 5, 6]))
        let animated = ListMovementProbe()
        let immediate = ListMovementProbe()
        let host = makeHost(List {
            AsyncContent(first) { rows, _ in
                ForEach(rows, id: \.self) { row in
                    if row == 1 { ListMovementMarker(probe: animated) }
                    else { Text("Row \(row)") }
                }
            }
            AsyncContent(second) { rows, _ in
                ForEach(rows, id: \.self) { row in
                    if row == 4 { ListMovementMarker(probe: immediate) }
                    else { Text("Row \(row)") }
                }
            }
            .asyncContentAnimations(phase: .default)
        }.asyncContentAnimations(content: .default))
        let window = show(host)
        defer { window.orderOut(nil) }
        try await render(host) { animated.view != nil && immediate.view != nil }
        try await Task.sleep(for: .milliseconds(100))

        // Give each change its own layout pass. AppKit can merge simultaneous section diffs.
        let firstPosition = try #require(animated.position)
        first.set([3, 2, 1])
        #expect(try await observeMovement(host, marker: animated, from: firstPosition))
        let secondPosition = try #require(immediate.position)
        second.set([6, 5, 4])
        #expect(try await !observeMovement(host, marker: immediate, from: secondPosition))
    }

    @Test("Only an explicit transition separates placeholder state from real content",
          arguments: [false, true])
    func placeholderIdentity(separate: Bool) async throws {
        let data = ViewData<Int>()
        let probe = AnimationProbe()
        let host = makeHost(
            AsyncContent(data, placeholder: .value(0)) { value, context in
                IdentityProbe(value: context.isLoading ? -1 : value, probe: probe)
            }
            .phaseTransition(separate ? .opacity : nil)
        )
        try await render(host) { probe.contains(0) }
        let placeholder = try #require(probe.tag(for: 0))
        data.set(1)
        try await render(host) { probe.contains(1) }
        let content = try #require(probe.tag(for: 1))
        #expect((placeholder != content) == separate)
        data.beginLoading()
        try await render(host) { probe.contains(-1) }
        #expect(probe.tag(for: -1) == content)
        data.set(2)
        try await render(host) { probe.contains(2) }
        #expect(probe.tag(for: 2) == content)
    }

    @Test("An attached transition animation can opt into or out of failure presentation motion",
          arguments: [false, true])
    func transitionTiming(attached: Bool) async throws {
        let data = ViewData<Int>()
        let probe = AnimationProbe()
        let fade = FadeProbe()
        let transition = AnyTransition.modifier(
            active: ProbeFade(opacity: 0, probe: fade),
            identity: ProbeFade(opacity: 1, probe: fade)
        )
        let host = makeHost(
            AsyncContent(data, retaining: .unlessFailure) { value, _ in
                ProbeView(value: value, probe: probe)
            } failure: { _ in
                ProbeView(value: -1, probe: probe)
            }
            .phaseTransition(transition.animation(attached ? .linear(duration: 0.3) : nil))
            .asyncContentAnimations(phase: attached ? nil : .easeInOut(duration: 0.3))
        )
        let window = show(host)
        defer { window.orderOut(nil) }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        data.fail(AnimationError.expected)
        try await render(host) { probe.contains(-1) }
        try await Task.sleep(for: .milliseconds(400))
        #expect(fade.interpolated == attached)
    }

    private func makeHost<Content: View>(_ fixture: Content) -> NSHostingView<Content> {
        let host = NSHostingView(rootView: fixture)
        host.frame = NSRect(x: 0, y: 0, width: 320, height: 400)
        return host
    }

    private func show<Content: View>(_ host: NSHostingView<Content>) -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: host.frame, styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.contentView = host
        window.orderFront(nil)
        return window
    }

    private func observeMovement<Content: View>(
        _ host: NSHostingView<Content>, marker: ListMovementProbe, from position: CGFloat
    ) async throws -> Bool {
        var moved = false
        var animated = false
        var positions: Set<CGFloat> = []
        for _ in 0..<50 {
            host.layoutSubtreeIfNeeded()
            moved = moved || marker.position != position
            animated = animated || marker.hasPositionAnimation
            if let position = marker.renderedPosition { positions.insert(position.rounded()) }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(moved, "The update must change native List row layout")
        return animated || positions.count > 2
    }

    private func render<Content: View>(
        _ host: NSHostingView<Content>,
        until rendered: () -> Bool
    ) async throws {
        for _ in 0..<100 {
            host.layoutSubtreeIfNeeded()
            if rendered() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("The hosted SwiftUI update did not render within one second")
    }
}

private final class ListMovementProbe {
    weak var view: NSView?
    var position: CGFloat? { view.map { $0.convert($0.bounds, to: nil).minY } }

    // AppKit can interpolate row frames without installing a layer animation named "position".
    // Sample the rendered geometry as well so the probe works across List implementations.
    var renderedPosition: CGFloat? {
        var ancestor = view
        while let current = ancestor {
            if let presentation = current.layer?.presentation() {
                return presentation.convert(presentation.bounds, to: nil).minY
            }
            ancestor = current.superview
        }
        return position
    }

    var hasPositionAnimation: Bool {
        var ancestor = view
        while let current = ancestor {
            if current.layer?.animationKeys()?.contains("position") == true { return true }
            ancestor = current.superview
        }
        return false
    }
}

private struct ListAnimationFixture: View {
    let data: ViewData<[Int]>
    let marker: ListMovementProbe
    var usePlaceholder = false
    let animation: Animation?

    var body: some View {
        List {
            AsyncContent(
                data,
                placeholder: usePlaceholder ? .value([1, 2, 3]) : .none,
                content: rows,
                failure: failure
            )
            Section("Unrelated") { ListMovementMarker(probe: marker) }
        }
        .asyncContentAnimations(phase: animation)
    }

    private func rows(_ values: [Int], _: AsyncContentContext) -> some View {
        Section("Async") {
            ForEach(values, id: \.self) { id in Text("Row \(id)") }
        }
    }

    private func failure(_: AsyncContentFailure) -> some View {
        Section("Failure") { Text("Failed") }
    }
}

private struct ListMovementMarker: NSViewRepresentable {
    let probe: ListMovementProbe
    func makeNSView(context: Context) -> NSTextField {
        let view = NSTextField(labelWithString: "Unrelated row")
        probe.view = view
        return view
    }
    func updateNSView(_ view: NSTextField, context: Context) {}
}

private enum AnimationError: Error {
    case expected
}

private struct CallerTransactionKey: TransactionKey {
    static let defaultValue = 0
}

private struct IdentityProbe: View {
    let value: Int
    let probe: AnimationProbe
    @State private var identity = UUID()

    var body: some View {
        ProbeView(value: value, tag: identity.uuidString, probe: probe)
    }
}

private final class FadeProbe {
    var interpolated = false
}

@Animatable
private struct ProbeFade: ViewModifier {
    var opacity: Double
    @AnimatableIgnored var probe: FadeProbe

    func body(content: Content) -> some View {
        let _ = recordInterpolation()
        content.opacity(opacity)
    }

    private func recordInterpolation() {
        if opacity > 0 && opacity < 1 { probe.interpolated = true }
    }
}

private final class AnimationProbe {
    private var samples: [(value: Int, tag: String, animation: Animation?, callerValue: Int)] = []

    func record(_ value: Int, tag: String, transaction: Transaction) {
        samples.append((value, tag, transaction.animation, transaction[CallerTransactionKey.self]))
    }

    var lastValue: Int? { samples.last?.value }

    func contains(_ value: Int, tag: String? = nil) -> Bool {
        samples.contains { $0.value == value && (tag == nil || $0.tag == tag) }
    }

    func animation(for value: Int, tag: String? = nil) -> Animation? {
        samples.first { $0.value == value && (tag == nil || $0.tag == tag) }?.animation
    }

    func tag(for value: Int) -> String? {
        samples.first { $0.value == value }?.tag
    }

    func callerValue(for value: Int) -> Int? {
        samples.first { $0.value == value }?.callerValue
    }
}

private struct AnimationFixture: View {
    let data = ViewData<Int>()
    let sibling = ViewData(.available(0))
    let primary = AnimationProbe()
    let secondary = AnimationProbe()
    let inherited = AnimationProbe()
    let siblingProbe = AnimationProbe()
    let phaseAnimation: Animation?
    var ancestorAnimation: Animation? = .linear

    var body: some View {
        VStack {
            AsyncContent(data, placeholder: .value(0)) { value, context in
                ProbeView(value: value, tag: context.isLoading ? "loading" : "ready", probe: primary)
            } failure: { _ in
                ProbeView(value: -1, probe: primary)
            }
            .asyncContentAnimations(phase: phaseAnimation)

            AsyncContent(data, placeholder: .value(0)) { value, context in
                ProbeView(value: value, tag: context.isLoading ? "loading" : "ready", probe: secondary)
            } failure: { _ in
                ProbeView(value: -1, probe: secondary)
            }
            .asyncContentAnimations(phase: nil)

            VStack {
                AsyncContent(data, placeholder: .value(0)) { value, context in
                    ProbeView(value: value, tag: context.isLoading ? "loading" : "ready", probe: inherited)
                }
            }

            AsyncContent(sibling) { value, _ in
                ProbeView(value: value, probe: siblingProbe)
            }
        }
        .asyncContentAnimations(phase: ancestorAnimation)
    }
}

private struct EnvironmentCapture: NSViewRepresentable {
    final class Storage {
        var values: EnvironmentValues?
    }

    private let storage = Storage()
    var values: EnvironmentValues? { storage.values }

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        storage.values = context.environment
    }
}

private struct ProbeView: NSViewRepresentable {
    let value: Int
    var tag: String = ""
    let probe: AnimationProbe

    func makeNSView(context: Context) -> NSTextField {
        NSTextField(labelWithString: "\(value)")
    }

    func updateNSView(_ view: NSTextField, context: Context) {
        view.stringValue = "\(value)"
        probe.record(value, tag: tag, transaction: context.transaction)
    }
}
#endif
