import SwiftUI

struct VoiceNamingRequest: Identifiable {
    let row: VoiceRow
    var id: String { row.speaker }
}

struct VoiceNamingSheet: View {
    let request: VoiceNamingRequest
    let suggestions: [String]
    let onConfirm: (String) -> Void
    let onCancel: () -> Void

    @State private var name = ""

    private var validation: VoiceNameValidation { VoiceNaming.validate(name) }

    private var validName: String? {
        if case .valid(let cleaned) = validation { return cleaned }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(VoiceCopy.sheetTitle) · \(request.row.title)")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text(VoiceCopy.sheetExplanation)
                .font(.callout)
                .foregroundStyle(AppSurface.secondaryText.color)
                .fixedSize(horizontal: false, vertical: true)
            TextField(VoiceCopy.sheetPrompt, text: $name)
                .onSubmit(confirm)
                .accessibilityIdentifier("voice.nameField")
            if !suggestions.isEmpty {
                HStack(spacing: 6) {
                    ForEach(suggestions, id: \.self) { suggestion in
                        Button(suggestion) { name = suggestion }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }
            }
            if validation == .reserved {
                Text(VoiceCopy.reserved)
                    .font(.callout)
                    .foregroundStyle(AppSurface.attention.color)
            }
            HStack {
                Spacer()
                Button(VoiceCopy.cancel, role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button(VoiceCopy.confirm, action: confirm)
                    .keyboardShortcut(.defaultAction)
                    .disabled(validName == nil)
                    .accessibilityIdentifier("voice.nameConfirm")
            }
        }
        .padding(20)
        .frame(width: 380)
        .accessibilityIdentifier("voice.nameSheet")
    }

    private func confirm() {
        guard let validName else { return }
        onConfirm(validName)
    }
}
