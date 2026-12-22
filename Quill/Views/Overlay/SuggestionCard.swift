import QuillCore
import SwiftUI

/// The card shown when hovering an underline.
struct SuggestionCard: View {
    let suggestion: Suggestion
    let onAccept: (String) -> Void
    let onDismiss: () -> Void
    let onLearn: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Circle().fill(suggestion.category.swiftUIColor).frame(width: 8, height: 8)
                Text(suggestion.title).font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 16)
                if suggestion.category == .spelling {
                    iconButton("book.closed", "Add to dictionary", action: onLearn)
                }
                iconButton("trash", "Dismiss", action: onDismiss)
            }

            if suggestion.category == .rephrase {
                Text(suggestion.replacements[0]).font(.body).fixedSize(horizontal: false, vertical: true)
                Button("Rephrase sentence") { onAccept(suggestion.replacements[0]) }
                    .buttonStyle(.borderedProminent)
                    .tint(suggestion.category.swiftUIColor)
            } else {
                FlowRow {
                    ForEach(Array(suggestion.replacements.enumerated()), id: \.offset) { index, replacement in
                        ReplacementButton(
                            original: suggestion.original, replacement: replacement, isPrimary: index == 0,
                            color: suggestion.category.swiftUIColor
                        ) { onAccept(replacement) }
                    }
                }
            }
        }
        .padding(12)
        .frame(width: suggestion.category == .rephrase ? 340 : 280, alignment: .leading)
        .cardBackground()
    }

    private func iconButton(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12)).frame(width: 22, height: 20).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct ReplacementButton: View {
    let original: String
    let replacement: String
    let isPrimary: Bool
    let color: Color
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Group {
                if replacement.isEmpty {
                    Text(original).strikethrough()
                } else {
                    Text(replacement)
                }
            }
            .font(.system(size: 14, weight: isPrimary ? .semibold : .regular))
            .multilineTextAlignment(.leading)
            .foregroundStyle(isPrimary ? .white : .primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                isPrimary ? AnyShapeStyle(color.opacity(isHovered ? 1 : 0.88)) : AnyShapeStyle(.primary.opacity(isHovered ? 0.14 : 0.07)),
                in: .rect(cornerRadius: 7)
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel(replacement.isEmpty ? "Remove \(original)" : "Replace with \(replacement)")
    }
}

/// Lays children out left to right and wraps them.
struct FlowRow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, arrange(width: bounds.width, subviews).frames) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: .init(frame.size))
        }
    }

    private func arrange(width: CGFloat, _ subviews: Subviews) -> (size: CGSize, frames: [CGRect]) {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.init(width: width, height: nil))
            if x > 0, x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return (CGSize(width: maxX, height: y + rowHeight), frames)
    }
}

extension View {
    /// Shared look of Quill's floating cards. The padding leaves room for the shadow.
    func cardBackground() -> some View {
        background(.regularMaterial, in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.1)))
            .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
            .padding(OverlayMetrics.shadow)
    }
}

enum OverlayMetrics {
    static let shadow: CGFloat = 16
    static let widget: CGFloat = 26
}
