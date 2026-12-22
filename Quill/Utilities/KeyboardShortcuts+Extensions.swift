import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    /// Opens the assistant for the current field.
    static let togglePanel = Self("togglePanel", default: .init(.g, modifiers: [.command, .shift]))
}
