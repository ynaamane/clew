import SwiftUI

struct PopoverMicZone: View {
    @Environment(AppState.self) private var appState
    @State private var isHovering = false

    private var row: PopoverMicRow {
        PopoverMicRow.make(indicator: appState.muteIndicator, micCaptureEnabled: appState.isMicCaptureEnabled, shortcut: HotKeyCombo.defaultMuteToggle.displayText)
    }

    var body: some View {
        let row = self.row
        VStack(alignment: .leading, spacing: 8) {
            Button {
                appState.toggleMasterMute()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: row.symbolName)
                        .font(.title3)
                        .frame(width: 24)
                        .foregroundStyle(.primary)
                    Text(row.words)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    if let keycap = HotKeyCombo.defaultMuteToggle.displayText {
                        Text(keycap)
                            .font(.callout)
                            .foregroundStyle(AppSurface.secondaryText.color)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .overlay {
                                RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(AppSurface.hairline.color)
                            }
                    }
                }
                .padding(.horizontal, PopoverLayout.rowInset)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .background(isHovering ? AppSurface.quaternaryFill.color : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { isHovering = $0 }
            .accessibilityLabel(row.words)
            .accessibilityHint(row.accessibilityHint)
            .accessibilityIdentifier("popover.micRow")

            if let warning = appState.muteWarningContent {
                PopoverNotice(headline: warning.headline, detail: warning.detail)
                    .accessibilityIdentifier("popover.muteWarning")
            }
        }
    }
}
