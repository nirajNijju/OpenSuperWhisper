import SwiftUI

struct GeminiRewriteSettingsView: View {
    let triggerKey: ModifierKey

    @State private var isEnabled = AppPreferences.shared.geminiRewriteEnabled
    @State private var shortTextModel = AppPreferences.shared.geminiShortTextModel
    @State private var longTextModel = AppPreferences.shared.geminiLongTextModel
    @State private var keyInput = ""
    @State private var hasStoredKey = GeminiAPIKeyStore.hasStoredKey()
    @State private var errorMessage: String?

    private var keyStatus: String {
        if hasStoredKey { return "API key saved in Keychain" }
        if GeminiAPIKeyStore.environmentKey() != nil {
            return "Using \(GeminiAPIKeyStore.environmentVariable) from the environment"
        }
        return "No API key"
    }

    private var usage: String {
        guard triggerKey != .none else {
            return "Works with the Single Modifier Key trigger only"
        }
        return "Hold \(triggerKey.rewriteCompanionName) together with \(triggerKey.displayName) to rewrite the dictation politely and professionally before it is pasted"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Gemini Rewrite")
                .font(.headline)
                .foregroundColor(.primary)

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Rewrite with Gemini")
                            .font(.subheadline)
                        Text(usage)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Toggle("", isOn: $isEnabled)
                        .toggleStyle(SwitchToggleStyle(tint: Color.accentColor))
                        .labelsHidden()
                }

                if isEnabled {
                    HStack {
                        SecureField("Gemini API key", text: $keyInput)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit(saveKey)
                        Button("Save", action: saveKey)
                            .disabled(keyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if hasStoredKey {
                            Button("Remove", role: .destructive, action: removeKey)
                        }
                    }

                    Text(errorMessage ?? keyStatus)
                        .font(.caption)
                        .foregroundColor(errorMessage == nil ? .secondary : .red)

                    modelField("Model under \(GeminiRewriter.longTextWordCount) words", text: $shortTextModel,
                               defaultModel: GeminiRewriter.defaultShortTextModel)
                    modelField("Model for longer text", text: $longTextModel,
                               defaultModel: GeminiRewriter.defaultLongTextModel)

                    Text("The text of these dictations is sent to Google. Audio and all other dictations stay on this Mac.")
                        .font(.caption)
                        .foregroundColor(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .onChange(of: isEnabled) { _, enabled in
            AppPreferences.shared.geminiRewriteEnabled = enabled
        }
        .onChange(of: shortTextModel) { _, model in
            AppPreferences.shared.geminiShortTextModel = model
        }
        .onChange(of: longTextModel) { _, model in
            AppPreferences.shared.geminiLongTextModel = model
        }
    }

    private func modelField(_ title: String, text: Binding<String>, defaultModel: String) -> some View {
        HStack {
            Text(title)
                .font(.subheadline)
            Spacer()
            TextField(defaultModel, text: text)
                .textFieldStyle(.roundedBorder)
                .frame(width: 220)
                .help("Leave empty to use \(defaultModel)")
        }
    }

    private func saveKey() {
        perform {
            try GeminiAPIKeyStore.save(keyInput)
            keyInput = ""
        }
    }

    private func removeKey() {
        perform { try GeminiAPIKeyStore.delete() }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        hasStoredKey = GeminiAPIKeyStore.hasStoredKey()
    }
}
