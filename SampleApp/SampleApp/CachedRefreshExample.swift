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
import Observation
import SwiftUI

struct CachedRefreshExample: View {
    @State private var viewModel = CachedRefreshViewModel()

    var body: some View {
        // The List, controls, and task stay mounted even when content is invalidated or fails.
        List {
            AsyncContent(
                viewModel.entries,
                placeholder: .value(SampleEntry.placeholders)
            ) { entries, context in
                CachedRefreshEntries(
                    entries: entries,
                    context: context,
                    rowTaps: viewModel.rowTaps,
                    onSelect: { viewModel.rowTaps += 1 }
                )
            } failure: { failure in
                Section {
                    SampleInlineFailure(
                        title: "No retained entries",
                        failure: failure,
                        identifier: "cached-refresh"
                    )
                }
            }

            CachedRefreshControls(viewModel: viewModel)

            Section("What this shows") {
                Text("Refresh keeps real rows readable and interactive until the next result, however long it takes.")
                Text("A failed refresh offers Try again alongside the previous rows, even for an empty result.")
                Text("Timing controls the local stream producer. Ensemble never delays presentation or results.")
                Text("One binding observes a long-lived stream; a one-shot load can update the same ViewData in tandem.")
            }
        }
        .onDisappear(perform: viewModel.cancelRefresh)
        .accessibilityIdentifier(SampleAppAccessibility.cachedRefreshScreen)
        .navigationTitle("Cached refresh")
    }
}

private struct CachedRefreshEntries: View {
    let entries: [SampleEntry]
    let context: AsyncContentContext
    let rowTaps: Int
    let onSelect: () -> Void

    private var phaseDescription: String {
        if context.isPlaceholder {
            return context.isLoading ? "Loading the first result." : "Waiting for a request."
        }
        if context.isLoading {
            return "Refreshing. The previous result stays visible."
        }
        if context.latestFailure != nil {
            return "The refresh failed. The previous result is still available."
        }
        return "The current value is the latest successful update."
    }

    var body: some View {
        Section {
            if entries.isEmpty {
                Text("No entries. This is a successful empty result.")
                    .accessibilityIdentifier(SampleAppAccessibility.cachedRefreshEmptyState)
            }

            ForEach(entries) { entry in
                Button(action: onSelect) {
                    SampleEntryRow(entry: entry)
                }
                .buttonStyle(.plain)
                // Retained content is real data, not a loading skeleton.
                .redacted(reason: context.isPlaceholder ? .placeholder : [])
                .disabled(context.isPlaceholder)
                .accessibilityHidden(context.isPlaceholder)
                .accessibilityIdentifier(SampleAppAccessibility.cachedRefreshSelect(entry.id))
            }
            if let failure = context.latestFailure {
                SampleInlineFailure(
                    title: "Refresh failed",
                    failure: failure,
                    identifier: "refresh",
                    isRetrying: context.isLoading
                )
            }
        } header: {
            HStack {
                Text("Entries")
                Spacer()
                SampleSourceBadge(context: context)
            }
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text(phaseDescription)
                    .accessibilityIdentifier(SampleAppAccessibility.cachedRefreshPhase)
                Text("Row taps: \(rowTaps)")
                    .accessibilityIdentifier(SampleAppAccessibility.cachedRefreshRowTaps)
            }
        }
    }
}

private struct CachedRefreshControls: View {
    let viewModel: CachedRefreshViewModel

    var body: some View {
        @Bindable var viewModel = viewModel

        Section {
            Picker("Response timing", selection: $viewModel.timing) {
                ForEach(CachedRefreshTiming.allCases) { timing in
                    Text(timing.rawValue).tag(timing)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier(SampleAppAccessibility.cachedRefreshTiming)
            .disabled(viewModel.isLoading)

            Group {
                Button("Refresh successfully", action: viewModel.refreshSuccessfully)
                    .accessibilityIdentifier(SampleAppAccessibility.cachedRefreshSuccess)
                Button("Refresh with failure", action: viewModel.refreshWithFailure)
                    .accessibilityIdentifier(SampleAppAccessibility.cachedRefreshFailure)
                Button("Load empty result", action: viewModel.refreshToEmpty)
                    .accessibilityIdentifier(SampleAppAccessibility.cachedRefreshEmpty)
                Button("Invalidate and reload", action: viewModel.invalidateAndReload)
                    .accessibilityIdentifier(SampleAppAccessibility.cachedRefreshInvalidate)
                Button("Load one value", action: viewModel.loadOneValue)
                    .accessibilityIdentifier(SampleAppAccessibility.cachedRefreshDirect)
            }
            .disabled(viewModel.isLoading)

            if viewModel.timing == .manual {
                Button("Deliver pending response", action: viewModel.deliverPendingResponse)
                    .disabled(!viewModel.hasPendingResponse)
                    .accessibilityIdentifier(SampleAppAccessibility.cachedRefreshDeliver)
            }
        } header: {
            Text("Refresh controls")
        } footer: {
            Text("Fast responds immediately; Slow waits two seconds. Manual holds the response until you deliver it.")
        }
    }
}

private enum CachedRefreshTiming: String, CaseIterable, Identifiable {
    case fast = "Fast"
    case slow = "Slow"
    case manual = "Manual"

    var id: Self { self }
}

@Observable
private final class CachedRefreshViewModel {
    @ViewDataSource(
        initial: { _ in .available(SampleEntry.cached) },
        stream: { (model: Self) in model.useCase.values() },
        refresh: .perform { model, reason in
            // The retry button simulates recovery using the selected response timing.
            if reason == .userInitiated {
                model.useCase.prepare(.success(SampleEntry.refreshed), timing: model.timing)
            }
            await model.useCase.reload()
        }
    )
    @ObservationIgnored
    var entries: ViewData<[SampleEntry]>
    var timing = CachedRefreshTiming.slow
    var rowTaps = 0

    @ObservationIgnored private let useCase = CachedRefreshUseCase()
    @ObservationIgnored private var refreshTask: Task<Void, Never>?

    var isLoading: Bool { entries.phase.kind == .loading }
    var hasPendingResponse: Bool { useCase.hasPendingResponse }

    func refreshSuccessfully() {
        refresh(with: .success(SampleEntry.refreshed))
    }

    func refreshWithFailure() {
        refresh(with: .failure(.offline))
    }

    func refreshToEmpty() {
        refresh(with: .success([]))
    }

    func invalidateAndReload() {
        // Unlike refresh, invalidation deliberately discards the last successful value.
        // Controls exclude overlapping work in this fixture; real apps must cancel stale producers.
        entries.reset()
        refreshSuccessfully()
    }

    func deliverPendingResponse() {
        useCase.deliverPendingResponse()
    }

    private func refresh(with update: CachedRefreshUseCase.Update) {
        cancelRefresh()
        useCase.prepare(update, timing: timing)
        let data = entries
        refreshTask = Task { await data.reload() }
    }

    func cancelRefresh() {
        refreshTask?.cancel()
        refreshTask = nil
        useCase.cancelPendingResponse()
    }

    func loadOneValue() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            await entries.load({
                [
                    SampleEntry(
                        id: 200,
                        title: "One-shot value",
                        detail: "A load and binding can update the same presentation state"
                    ),
                ]
            })
        }
    }
}

@Observable
private final class CachedRefreshUseCase {
    typealias Update = Result<[SampleEntry], SampleFailure>

    private struct Response {
        let update: Update
        let gate = SampleGate()
    }

    var hasPendingResponse: Bool { pendingResponse != nil }
    private var pendingResponse: Response?
    @ObservationIgnored private var continuations: [UUID: AsyncStream<Update>.Continuation] = [:]
    @ObservationIgnored private var latestUpdate: Update = .success(SampleEntry.cached)
    @ObservationIgnored private var nextUpdate: Update = .success(SampleEntry.cached)
    @ObservationIgnored private var timing = CachedRefreshTiming.slow

    func values() -> AsyncStream<Update> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<Update>.makeStream()
        continuations[id] = continuation
        continuation.yield(latestUpdate)
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor [weak self] in self?.continuations[id] = nil }
        }
        return stream
    }

    func prepare(_ update: Update, timing: CachedRefreshTiming) {
        nextUpdate = update
        self.timing = timing
    }

    func reload() async {
        cancelPendingResponse()
        let response = Response(update: nextUpdate)
        pendingResponse = response
        defer {
            if pendingResponse?.gate === response.gate { cancelPendingResponse() }
        }

        switch timing {
        case .fast:
            deliverPendingResponse()
        case .slow:
            do {
                try await Task.sleep(for: .seconds(2))
            } catch {
                return
            }
            if pendingResponse?.gate === response.gate { deliverPendingResponse() }
        case .manual:
            await response.gate.wait()
        }
    }

    func deliverPendingResponse() {
        guard let update = pendingResponse?.update else { return }
        latestUpdate = update
        for continuation in continuations.values { continuation.yield(update) }
        cancelPendingResponse()
    }

    func cancelPendingResponse() {
        pendingResponse?.gate.open()
        pendingResponse = nil
    }
}
