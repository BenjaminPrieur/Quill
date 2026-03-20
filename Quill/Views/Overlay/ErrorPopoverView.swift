import SwiftUI

struct ErrorPopoverView: View {
    let correction: CorrectionResult
    let onApplyFix: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header — what kind of error
            Text(headerText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 6)

            // Suggestion (big, tappable)
            Button(action: onApplyFix) {
                Text(correction.corrected)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.tint)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 14)
            .padding(.bottom, 8)

            Divider()

            // Explanation
            if !correction.explanation.isEmpty {
                Text(correction.explanation)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .fixedSize(horizontal: false, vertical: true)

                Divider()
            }

            // Dismiss
            Button(action: onDismiss) {
                HStack(spacing: 8) {
                    Image(systemName: "xmark.circle")
                        .font(.body)
                    Text("Dismiss")
                        .font(.body)
                }
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
            .buttonStyle(.plain)

            Spacer().frame(height: 4)
        }
        .frame(width: 260)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .shadow(color: .black.opacity(0.2), radius: 12, x: 0, y: 4)
    }

    private var headerText: String {
        switch correction.category {
        case .grammar: "Correct your grammar"
        case .spelling: "Correct your spelling"
        case .style: "Improve your style"
        case .wordChoice: "Better word choice"
        case .rephrase: "Suggested rephrase"
        }
    }
}
