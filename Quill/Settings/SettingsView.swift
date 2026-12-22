import KeyboardShortcuts
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Bindable var settings: SettingsStore

    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") { GeneralSettings(settings: settings) }
            Tab("Apps", systemImage: "app.badge.checkmark") { AppSettings(settings: settings) }
            Tab("Dictionary", systemImage: "book.closed") { DictionarySettings(settings: settings) }
        }
        .padding(12)
        .frame(minWidth: 480, minHeight: 420)
    }
}

private struct GeneralSettings: View {
    @Bindable var settings: SettingsStore

    private static let languages: [(code: String, name: String)] = [
        "en", "fr", "de", "es", "it", "pt", "nl", "sv", "da"
    ].map { ($0, Locale.current.localizedString(forLanguageCode: $0)?.capitalized ?? $0) }

    var body: some View {
        Form {
            Section {
                Toggle("Open Quill at login", isOn: $settings.launchesAtLogin)
                Toggle("Show the button when there are no issues", isOn: $settings.showsWidgetWhenClean)
                KeyboardShortcuts.Recorder("Open the assistant", name: .togglePanel)
            }
            Section("Suggestions") {
                Toggle("Suggest clearer sentences", isOn: $settings.showsClarity)
                Toggle("Flag commas and end punctuation", isOn: $settings.flagsPunctuation)
                LabeledContent("Dismissed suggestions") {
                    Button("Restore \(settings.dismissed.count)") { settings.dismissed = [] }
                        .disabled(settings.dismissed.isEmpty)
                }
            }
            Section {
                ForEach(Self.languages, id: \.code) { language in
                    Toggle(language.name, isOn: Binding(
                        get: { settings.languages.contains(language.code) },
                        set: { isOn in
                            settings.languages.removeAll { $0 == language.code }
                            if isOn { settings.languages.append(language.code) }
                        }
                    ))
                }
            } header: {
                Text("Languages I write in")
            } footer: {
                Text("Leave all off to detect the language automatically.").foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct AppSettings: View {
    @Bindable var settings: SettingsStore
    @State private var isPicking = false

    var body: some View {
        VStack(alignment: .leading) {
            Text("Quill never reads text in these apps.").foregroundStyle(.secondary)
            List(settings.disabledApps.sorted { name($0) < name($1) }, id: \.self) { id in
                HStack {
                    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 20, height: 20)
                    }
                    Text(name(id))
                    Spacer()
                    Button("Remove") { settings.disabledApps.remove(id) }.controlSize(.small)
                }
            }
            Button("Add App…") { isPicking = true }
        }
        .padding(8)
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.application]) { result in
            if case .success(let url) = result, let id = Bundle(url: url)?.bundleIdentifier { settings.disabledApps.insert(id) }
        }
        .fileDialogDefaultDirectory(URL(filePath: "/Applications"))
    }

    private func name(_ id: String) -> String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?.deletingPathExtension().lastPathComponent ?? id
    }
}

private struct DictionarySettings: View {
    @Bindable var settings: SettingsStore
    @State private var word = ""

    var body: some View {
        VStack(alignment: .leading) {
            Text("Quill never flags these words.").foregroundStyle(.secondary)
            List(settings.dictionary.sorted(), id: \.self) { entry in
                HStack {
                    Text(entry)
                    Spacer()
                    Button("Remove") { settings.dictionary.remove(entry) }.controlSize(.small)
                }
            }
            HStack {
                TextField("New word", text: $word).onSubmit(add)
                Button("Add", action: add).disabled(word.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(8)
    }

    private func add() {
        let trimmed = word.trimmingCharacters(in: .whitespaces).lowercased()
        guard !trimmed.isEmpty else { return }
        settings.dictionary.insert(trimmed)
        word = ""
    }
}
