import Foundation
import XCTest
@testable import OwnscribeMenuBar

final class DetailFrenchCopyGuardTests: XCTestCase {
    private let sources = [
        "MeetingDetailView.swift", "MeetingHeaderView.swift", "ReferenceChip.swift", "EnvelopeStrip.swift", "AnchoringBand.swift",
        "BackchannelFoldRow.swift", "TranscriptTurnView.swift", "TranscriptLineRow.swift", "RecordingBand.swift",
        "AnchoringSummary.swift", "FoldPresentation.swift", "MuteDisplay.swift", "RecordingBandContent.swift",
        "MeetingFactsLine.swift", "EnvelopeAccessibility.swift", "AccessibilityAnnouncement.swift",
        "MeetingTrash.swift", "BannerState.swift", "SettingsView.swift",
    ]

    private func userVisibleLiterals(in text: String) -> [String] {
        let withoutIdentifiers = text.replacingOccurrences(
            of: #"\.accessibilityIdentifier\("[^"]*"\)"#, with: "", options: .regularExpression)
        let pattern = try! NSRegularExpression(pattern: #""((?:[^"\\]|\\.)*)""#)
        let range = NSRange(withoutIdentifiers.startIndex..., in: withoutIdentifiers)
        return pattern.matches(in: withoutIdentifiers, range: range).compactMap { match in
            Range(match.range(at: 1), in: withoutIdentifiers).map { String(withoutIdentifiers[$0]) }
        }
    }

    func testNoVisibleStringTutoiesTheUserOrSpeaksEnglish() throws {
        let forbidden = [
            #"\bClique\b"#, #"\bChoisis\b"#, #"\bLance\b"#, #"\bRestaure\b"#, #"\btranscript\b"#,
            #"\bError\b"#, #"\bSettings\b"#, #"\bQuit\b"#, #"\bRecording\b"#, #"\bCopied\b"#, #"\bCopy\b"#,
            #"\bAttends\b"#, #"\bRelance\b"#, #"\btu\b"#, #"\btes\b"#,
            #"\bEnter\b"#, #"\bSaved\b"#, #"\bFailed\b"#, #"\bApply\b"#, #"\bRestart\b"#, #"\bseconds\b"#,
            #"\bdisables\b"#, #"\bKeychain\b"#, #"\bonly\b"#,
        ]
        for file in sources {
            for literal in userVisibleLiterals(in: try SourceGuard.text(file)) {
                for pattern in forbidden {
                    XCTAssertNil(
                        literal.range(of: pattern, options: .regularExpression),
                        "\(file): \"\(literal)\" matches \(pattern); the interface is French, one address form (infinitive), and says transcription")
                }
            }
        }
    }

    func testNoVisibleStringUsesAStraightApostrophe() throws {
        for file in sources {
            for literal in userVisibleLiterals(in: try SourceGuard.text(file)) where literal.contains("'") {
                XCTFail("\(file): \"\(literal)\" uses a straight apostrophe; the interface uses ’")
            }
        }
    }

    func testTheGuardActuallyReadsTheLiteralsOfTheDetailSources() throws {
        let literals = try sources.flatMap { userVisibleLiterals(in: try SourceGuard.text($0)) }

        XCTAssertTrue(literals.contains("Enregistrement en cours"))
        XCTAssertTrue(literals.contains("Copié"))
        XCTAssertTrue(literals.contains("Micro actif"))
        XCTAssertGreaterThan(literals.count, 30, "a guard that reads nothing guards nothing")
    }
}
