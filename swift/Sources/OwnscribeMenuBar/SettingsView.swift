import SwiftUI

struct SettingsAudioForm {
    enum ValidationError: Error, CustomStringConvertible {
        case timeoutNotANonNegativeWholeNumberOfSeconds

        var description: String {
            switch self {
            case .timeoutNotANonNegativeWholeNumberOfSeconds:
                return "Saisir le délai de silence en secondes, sous forme de nombre entier (0 désactive l’arrêt automatique)."
            }
        }
    }

    var micEnabled: Bool
    var silenceTimeoutText: String

    init(loadedFrom url: URL) {
        let settings = OwnscribeConfigWriter.readAudioSettings(from: url)
        micEnabled = settings.mic
        silenceTimeoutText = String(Int(settings.silenceTimeout))
    }

    var validatedSettings: AudioSettings? {
        let trimmed = silenceTimeoutText.trimmingCharacters(in: .whitespaces)
        guard let seconds = Int(trimmed), seconds >= 0 else { return nil }
        return AudioSettings(mic: micEnabled, silenceTimeout: TimeInterval(seconds))
    }

    func save(to url: URL) throws {
        guard let settings = validatedSettings else {
            throw ValidationError.timeoutNotANonNegativeWholeNumberOfSeconds
        }
        try OwnscribeConfigWriter.writeAudioSettings(settings, to: url)
    }
}

struct SettingsView: View {
    private let configURL: URL
    @State private var audioForm: SettingsAudioForm
    @State private var huggingFaceToken: String = ""
    @State private var saveMessage: String?
    @State private var audioMessage: String?
    @State private var transcriptionModelID: String = TranscriptionModelChoice.recommended.id
    @State private var transcriptionMessage: String?
    @State private var voicesEnabled = false
    @State private var voiceModelInstalled = false
    @State private var hasStoredToken = false
    @State private var voiceMessage: String?
    private let tokenStore = KeychainTokenStore()

    init(configURL: URL = OwnscribeConfigWriter.defaultConfigURL()) {
        self.configURL = configURL
        _audioForm = State(initialValue: SettingsAudioForm(loadedFrom: configURL))
    }

    var body: some View {
        Form {
            Section("Enregistrement") {
                Toggle("Capturer mon micro", isOn: $audioForm.micEnabled)
                Text("Désactivé : seules les voix des autres participants sont enregistrées.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                LabeledContent("Arrêt automatique après un silence") {
                    HStack(spacing: 6) {
                        TextField("300", text: $audioForm.silenceTimeoutText)
                            .frame(width: 70)
                            .multilineTextAlignment(.trailing)
                        Text("secondes")
                            .foregroundStyle(.secondary)
                    }
                }
                Text("0 désactive l’arrêt automatique.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Button("Appliquer") {
                    do {
                        try audioForm.save(to: configURL)
                        audioMessage = "Enregistré. Redémarrer Clew pour l’appliquer au prochain enregistrement."
                    } catch {
                        audioMessage = FailureWording.message(for: error, context: .settingsSave)
                    }
                }
                .disabled(audioForm.validatedSettings == nil)

                if let audioMessage {
                    Text(audioMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Transcription") {
                Picker("Modèle", selection: $transcriptionModelID) {
                    ForEach(TranscriptionModelChoice.options(including: transcriptionModelID)) { choice in
                        Text(choice.label).tag(choice.id)
                    }
                }
                .onChange(of: transcriptionModelID) { oldValue, newValue in
                    guard oldValue != newValue,
                          newValue != OwnscribeConfigWriter.readTranscriptionModel(from: configURL) else { return }
                    do {
                        try OwnscribeConfigWriter.writeTranscriptionModel(newValue, to: configURL)
                        transcriptionMessage = "Enregistré. Utilisé dès la prochaine transcription."
                    } catch {
                        transcriptionMessage = FailureWording.message(for: error, context: .settingsSave)
                    }
                }
                Text("Pour une réunion existante : menu Retranscrire.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let transcriptionMessage {
                    Text(transcriptionMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section(VoiceRecognitionSettings.sectionTitle) {
                Toggle(VoiceRecognitionSettings.toggleTitle, isOn: $voicesEnabled)
                    .onChange(of: voicesEnabled) { oldValue, newValue in
                        guard oldValue != newValue,
                              newValue != OwnscribeConfigWriter.readDiarizationEnabled(from: configURL) else { return }
                        do {
                            try OwnscribeConfigWriter.writeDiarizationEnabled(newValue, to: configURL)
                            voiceMessage = "Enregistré. Utilisé dès la prochaine transcription."
                        } catch {
                            voiceMessage = FailureWording.message(for: error, context: .settingsSave)
                        }
                    }
                Text(VoiceRecognitionSettings.statusText(
                    enabled: voicesEnabled, hasToken: hasStoredToken, modelInstalled: voiceModelInstalled))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                SecureField("hf_...", text: $huggingFaceToken)
                HStack {
                    Button("Enregistrer le jeton") {
                        let saved = tokenStore.save(huggingFaceToken, for: .huggingFace)
                        hasStoredToken = saved && !huggingFaceToken.isEmpty
                        saveMessage = saved ? "Jeton enregistré dans le trousseau." : "Échec de l’enregistrement."
                    }
                    Button("Retirer", role: .destructive) {
                        tokenStore.delete(.huggingFace)
                        huggingFaceToken = ""
                        hasStoredToken = false
                        saveMessage = "Jeton retiré."
                    }
                }
                if let saveMessage {
                    Text(saveMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let voiceMessage {
                    Text(voiceMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(20)
        .frame(width: 380)
        .onAppear {
            huggingFaceToken = tokenStore.load(.huggingFace) ?? ""
            hasStoredToken = !huggingFaceToken.isEmpty
            voicesEnabled = OwnscribeConfigWriter.readDiarizationEnabled(from: configURL)
            voiceModelInstalled = VoiceModelLocator.isInstalled()
            audioForm = SettingsAudioForm(loadedFrom: configURL)
            transcriptionModelID = OwnscribeConfigWriter.readTranscriptionModel(from: configURL)
                ?? TranscriptionModelChoice.recommended.id
        }
    }
}
