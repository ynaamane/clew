import SwiftUI

struct PopoverRecordZone: View {
    @Environment(AppState.self) private var appState

    private var status: PopoverStatus? {
        PopoverStatus.make(phase: appState.phase, activeDirectory: appState.activeMeetingDirectory, calendar: .current)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                Task { await appState.toggleRecording() }
            } label: {
                Label(
                    appState.isRecording ? "Arrêter" : "Enregistrer",
                    systemImage: RecordButtonPresentation.symbolName(isRecording: appState.isRecording))
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: PopoverLayout.recordButtonHeight)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle(radius: 12))
            .controlSize(.large)
            .tint(RecordButtonPresentation.tint(isRecording: appState.isRecording).color)
            .help(appState.isRecording ? "Arrêter l’enregistrement" : "Démarrer l’enregistrement")
            .accessibilityIdentifier("popover.recordButton")

            statusLine
        }
    }

    @ViewBuilder
    private var statusLine: some View {
        switch status {
        case .recording(let text):
            HStack(spacing: 8) {
                Circle()
                    .fill(AppSurface.recordingDot.color)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text(text)
                    .font(.body)
                    .foregroundStyle(AppSurface.secondaryText.color)
            }
            .padding(.horizontal, 4)
            .frame(minHeight: 20)
        case .processing(let title, let fraction, let percent):
            HStack(spacing: 8) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(AppSurface.secondaryText.color)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let fraction {
                    ProgressView(value: fraction)
                        .progressViewStyle(.linear)
                        .frame(width: 56)
                } else {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .frame(width: 56)
                }
                if let percent {
                    Text(percent)
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(AppSurface.secondaryText.color)
                }
            }
            .padding(.horizontal, 4)
            .frame(minHeight: 20)
            .accessibilityElement(children: .combine)
        case .failure(let message):
            PopoverNotice(headline: nil, detail: message)
        case nil:
            EmptyView()
        }
    }
}
