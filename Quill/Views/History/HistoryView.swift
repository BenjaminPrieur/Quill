import QuillCore
import SwiftUI
import SwiftData

struct HistoryContainerView: View {
    @Environment(\.modelContext) private var modelContext
    @State private var viewModel: HistoryViewModel?

    var body: some View {
        Group {
            if let viewModel {
                HistoryTabsView(viewModel: viewModel)
            } else {
                ProgressView()
            }
        }
        .onAppear {
            if viewModel == nil {
                viewModel = HistoryViewModel(modelContext: modelContext)
            }
        }
    }
}

struct HistoryTabsView: View {
    @Bindable var viewModel: HistoryViewModel

    var body: some View {
        TabView {
            HistoryListView(viewModel: viewModel)
                .tabItem {
                    Label("History", systemImage: "clock.arrow.circlepath")
                }

            StatsView(viewModel: viewModel)
                .tabItem {
                    Label("Statistics", systemImage: "chart.bar.fill")
                }

            MonitoringContainerView()
                .tabItem {
                    Label("Monitoring", systemImage: "gauge.with.dots.needle.33percent")
                }
        }
    }
}

struct HistoryListView: View {
    @Bindable var viewModel: HistoryViewModel

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 180, ideal: 200)
        } detail: {
            errorList
        }
        .searchable(text: $viewModel.searchText, prompt: "Search errors...")
        .onChange(of: viewModel.searchText) { _, _ in viewModel.fetchErrors() }
        .onChange(of: viewModel.selectedCategory) { _, _ in viewModel.fetchErrors() }
        .onChange(of: viewModel.selectedRange) { _, _ in viewModel.fetchErrors() }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        List {
            Section("Time Range") {
                ForEach(HistoryViewModel.DateRange.allCases) { range in
                    Button {
                        viewModel.selectedRange = range
                    } label: {
                        HStack {
                            Text(range.rawValue)
                            Spacer()
                            if viewModel.selectedRange == range {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.tint)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

            Section("Category") {
                Button {
                    viewModel.selectedCategory = nil
                } label: {
                    HStack {
                        Text("All")
                        Spacer()
                        if viewModel.selectedCategory == nil {
                            Image(systemName: "checkmark")
                                .foregroundStyle(.tint)
                        }
                    }
                }
                .buttonStyle(.plain)

                ForEach(ErrorCategory.allCases) { category in
                    Button {
                        viewModel.selectedCategory = category
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: category.systemImage)
                                .foregroundStyle(category.swiftUIColor)
                                .frame(width: 16)
                            Text(category.displayName)
                            Spacer()
                            if viewModel.selectedCategory == category {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.tint)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Error List

    private var errorList: some View {
        Group {
            if viewModel.errors.isEmpty {
                ContentUnavailableView(
                    "No Errors Found",
                    systemImage: "checkmark.circle",
                    description: Text("No grammar errors match your filters.")
                )
            } else {
                List {
                    ForEach(viewModel.errors, id: \.id) { error in
                        ErrorRowView(error: error)
                    }
                    .onDelete { offsets in
                        for offset in offsets {
                            viewModel.deleteError(viewModel.errors[offset])
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Error Row

struct ErrorRowView: View {
    let error: GrammarError

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                categoryBadge
                Spacer()
                Text(error.timestamp, style: .relative)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Text("·")
                    .foregroundStyle(.tertiary)
                Text(error.sourceApp)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            HStack(spacing: 6) {
                Text(error.originalText)
                    .strikethrough()
                    .foregroundStyle(.red.opacity(0.7))
                Image(systemName: "arrow.right")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(error.correctedText)
                    .foregroundStyle(.green)
                    .fontWeight(.medium)
            }
            .font(.callout)

            Text(error.explanation)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(.vertical, 4)
    }

    private var categoryBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: error.category.systemImage)
                .font(.caption2)
            Text(error.category.displayName)
                .font(.caption2.weight(.medium))
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(error.category.swiftUIColor.opacity(0.15))
        .foregroundStyle(error.category.swiftUIColor)
        .clipShape(Capsule())
    }
}
