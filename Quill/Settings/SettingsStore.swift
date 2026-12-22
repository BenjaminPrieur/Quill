import Foundation
import QuillCore
import ServiceManagement

/// User preferences, saved as they change.
@MainActor
@Observable
final class SettingsStore {
    static let defaultDisabledApps: Set<String> = [
        "com.apple.Terminal", "com.apple.dt.Xcode", "com.microsoft.VSCode", "com.googlecode.iterm2",
        "dev.warp.Warp-Stable", "com.mitchellh.ghostty", "com.todesktop.230313mzl4w4u92", "com.apple.keychainaccess",
        "com.apple.Passwords", "com.1password.1password"
    ]

    @ObservationIgnored private let defaults: UserDefaults
    /// Called with true when existing results must be recomputed.
    @ObservationIgnored var onChange: ((_ needsRecheck: Bool) -> Void)?

    var isEnabled: Bool { didSet { save(isEnabled, "isEnabled") } }
    var pausedUntil: Date? { didSet { save(pausedUntil, "pausedUntil") } }
    var showsClarity: Bool { didSet { save(showsClarity, "showsClarity") } }
    var flagsPunctuation: Bool { didSet { save(flagsPunctuation, "flagsPunctuation") } }
    var showsWidgetWhenClean: Bool { didSet { save(showsWidgetWhenClean, "showsWidgetWhenClean") } }
    /// Empty means every language.
    var languages: [String] { didSet { save(languages, "languages") } }
    var dictionary: Set<String> { didSet { save(dictionary.sorted(), "dictionary") } }
    var disabledApps: Set<String> { didSet { save(disabledApps.sorted(), "disabledApps") } }
    var dismissed: Set<String> { didSet { save(Array(dismissed.prefix(2_000)), "dismissed") } }
    /// Widget position per app, relative to the field's bottom-right corner.
    var widgetOffsets: [String: [Double]] { didSet { defaults.set(widgetOffsets, forKey: "widgetOffsets") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: ["isEnabled": true, "showsClarity": true, "showsWidgetWhenClean": true])
        isEnabled = defaults.bool(forKey: "isEnabled")
        pausedUntil = defaults.object(forKey: "pausedUntil") as? Date
        showsClarity = defaults.bool(forKey: "showsClarity")
        flagsPunctuation = defaults.bool(forKey: "flagsPunctuation")
        showsWidgetWhenClean = defaults.bool(forKey: "showsWidgetWhenClean")
        languages = defaults.stringArray(forKey: "languages") ?? []
        dictionary = Set(defaults.stringArray(forKey: "dictionary") ?? [])
        disabledApps = defaults.stringArray(forKey: "disabledApps").map(Set.init) ?? Self.defaultDisabledApps
        dismissed = Set(defaults.stringArray(forKey: "dismissed") ?? [])
        widgetOffsets = defaults.dictionary(forKey: "widgetOffsets") as? [String: [Double]] ?? [:]
    }

    var checkOptions: CheckOptions { CheckOptions(flagsPunctuation: flagsPunctuation) }

    var isPaused: Bool { pausedUntil.map { $0 > .now } ?? false }

    func isActive(for bundleID: String?) -> Bool {
        isEnabled && !isPaused && !(bundleID.map(disabledApps.contains) ?? true)
    }

    var launchesAtLogin: Bool {
        get { access(keyPath: \.launchesAtLogin); return SMAppService.mainApp.status == .enabled }
        set {
            withMutation(keyPath: \.launchesAtLogin) {
                do {
                    if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                } catch {
                    Diagnostics.log.write(.error, "Settings", "Open at login failed: \(ErrorSummary.describe(error))")
                }
            }
        }
    }

    private func save(_ value: Any?, _ key: String) {
        defaults.set(value, forKey: key)
        onChange?(key == "flagsPunctuation" || key == "languages")
    }
}
