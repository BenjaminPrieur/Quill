import SwiftUI

struct CorrectionCardView: View {
    let correction: CorrectionResult
    let onCopy: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                categoryBadge
                Spacer()
                Button(action: onCopy) {
                    Image(systemName: "doc.on.doc")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .help("Copy corrected text")
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(correction.original)
                    .strikethrough()
                    .foregroundStyle(.red.opacity(0.8))
                    .font(.body)

                HStack(spacing: 4) {
                    Image(systemName: "arrow.right")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(correction.corrected)
                        .foregroundStyle(.green)
                        .font(.body.weight(.medium))
                }
            }

            Text(correction.explanation)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(3)
        }
        .padding(10)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private var categoryBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: correction.category.systemImage)
                .font(.caption2)
            Text(correction.category.displayName)
                .font(.caption2.weight(.medium))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(correction.category.swiftUIColor.opacity(0.15))
        .foregroundStyle(correction.category.swiftUIColor)
        .clipShape(Capsule())
    }
}
