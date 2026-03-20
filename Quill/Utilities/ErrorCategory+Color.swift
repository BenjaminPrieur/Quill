import SwiftUI

extension ErrorCategory {
    var swiftUIColor: Color {
        switch self {
        case .grammar: .red
        case .spelling: .orange
        case .style: .blue
        case .wordChoice: .purple
        case .rephrase: .green
        }
    }
}
