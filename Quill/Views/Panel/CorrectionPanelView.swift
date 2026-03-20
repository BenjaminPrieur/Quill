import SwiftUI

struct CorrectionPanelView: View {
    let viewModel: CorrectionPanelViewModel

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
        }
        .frame(minWidth: 300, maxWidth: 400, minHeight: 200, maxHeight: 600)
        .background(.regularMaterial)
    }

    // MARK: - Header

    private var header: some View {
        HStack {
            statusDot
            Text("Corrections")
                .font(.headline)

            Spacer()

            if viewModel.isChecking {
                ProgressView()
                    .controlSize(.small)
            } else if !viewModel.corrections.isEmpty {
                Text("\(viewModel.corrections.count)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.red)
                    .clipShape(Capsule())
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var statusDot: some View {
        Circle()
            .fill(statusColor)
            .frame(width: 8, height: 8)
    }

    private var statusColor: Color {
        switch viewModel.ollamaStatus {
        case .available: .green
        case .unavailable: .red
        case .checking: .yellow
        case .unknown: .gray
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if let error = viewModel.lastError {
            errorBanner(error)
        } else if viewModel.isChecking && viewModel.corrections.isEmpty {
            loadingState
        } else if viewModel.corrections.isEmpty {
            emptyState
        } else {
            correctionList
        }
    }

    private var loadingState: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text("Checking grammar...")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle")
                .font(.largeTitle)
                .foregroundStyle(.green)
            Text("No issues found")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text("Keep typing — Quill is watching")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var correctionList: some View {
        let grouped = Dictionary(grouping: viewModel.corrections, by: \.category)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                ForEach(ErrorCategory.allCases) { category in
                    if let items = grouped[category], !items.isEmpty {
                        Section {
                            ForEach(items) { correction in
                                CorrectionCardView(correction: correction) {
                                    viewModel.copyCorrection(correction)
                                }
                            }
                        } header: {
                            HStack(spacing: 4) {
                                Image(systemName: category.systemImage)
                                Text(category.displayName)
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(category.swiftUIColor)
                            .padding(.top, 4)
                        }
                    }
                }
            }
            .padding(12)
        }
    }
}
