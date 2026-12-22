import QuillCore
import SwiftUI

extension ErrorCategory {
    var swiftUIColor: Color {
        switch self {
        case .grammar, .spelling: .red
        case .punctuation: .orange
        case .style, .rephrase: .blue
        case .wordChoice: .purple
        }
    }

    var nsColor: NSColor { NSColor(swiftUIColor) }
}
