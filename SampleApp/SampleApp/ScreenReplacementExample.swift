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

struct ScreenReplacementExample: View {
    @State private var viewModel = ScreenReplacementViewModel()

    var body: some View {
        ZStack {
            AsyncContent(
                viewModel.entries,
                placeholder: .value(SampleEntry.placeholders),
                retaining: .unlessFailure
            ) { entries, context in
                List {
                    SampleEntryRows(entries: entries, context: context)
                }
                .accessibilityIdentifier(SampleAppAccessibility.screenReplacementContent)
                .refreshable {
                    await viewModel.entries.reload()
                }
            } failure: { failure in
                ContentUnavailableView {
                    Label("Entries unavailable", systemImage: "exclamationmark.triangle")
                        .accessibilityIdentifier(SampleAppAccessibility.screenReplacementFailure)
                } description: {
                    Text(failure.error.localizedDescription)
                } actions: {
                    if let retry = failure.retry {
                        Button("Try again") {
                            retry()
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier(SampleAppAccessibility.screenReplacementRetry)
                    }
                }
            }
        }
        .navigationTitle("Screen replacement")
        .toolbar {
            Menu("Actions", systemImage: "ellipsis.circle") {
                Button("Reload stream") {
                    viewModel.reload()
                }
                Button("Load one value") {
                    viewModel.loadOneValue()
                }
            }
        }
    }
}

@Observable
private final class ScreenReplacementViewModel {
    @ViewDataSource(stream: { (model: Self) in model.useCase.values() }, refresh: .resubscribe)
    @ObservationIgnored
    var entries: ViewData<[SampleEntry]>

    @ObservationIgnored private let useCase = ScreenReplacementUseCase()

    func reload() {
        Task { await entries.reload() }
    }

    func loadOneValue() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            await entries.load({
                [
                    SampleEntry(
                        id: 100,
                        title: "One-shot value",
                        detail: "Loaded without replacing the bound stream"
                    ),
                ]
            })
        }
    }
}

private final class ScreenReplacementUseCase {
    private var attempt = 0

    func values() -> AsyncStream<Result<[SampleEntry], SampleFailure>> {
        attempt += 1
        let result: Result<[SampleEntry], SampleFailure> = attempt == 1
            ? .failure(.unavailable)
            : .success(SampleEntry.recovered)
        return DelayedSource(result: result).values()
    }
}
