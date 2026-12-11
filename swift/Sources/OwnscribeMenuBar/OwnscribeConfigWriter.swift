import Foundation

public struct OwnscribeConfigWriter {
    private static let audioSectionHeader = "[audio]"
    private static let micKey = "mic"
    private static let silenceTimeoutKey = "silence_timeout"
    private static let transcriptionSectionHeader = "[transcription]"
    private static let diarizationSectionHeader = "[diarization]"
    private static let enabledKey = "enabled"
    private static let engineKey = "engine"
    private static let modelKey = "model"
    private static let localIDPrefix = "local:"
    private static let defaultSilenceTimeoutSeconds: TimeInterval = 300
    private static let maxSilenceTimeoutSeconds: TimeInterval = 86_400
    private static let ownerOnlyFileMode = NSNumber(value: UInt16(0o600))
    private static let ownerOnlyDirectoryMode = NSNumber(value: UInt16(0o700))

    public static func defaultConfigURL(
        homeDir: URL = HomeDirectory.resolve()
    ) -> URL {
        homeDir.appendingPathComponent(".config/clew/config.toml")
    }

    public static func applyingAudioSettings(_ settings: AudioSettings, to configText: String) -> String {
        applyingAssignments(
            [
                (micKey, settings.mic ? "true" : "false"),
                (silenceTimeoutKey, silenceTimeoutLiteral(settings.silenceTimeout)),
            ],
            inSection: audioSectionHeader,
            to: configText)
    }

    public static func applyingDiarizationEnabled(_ enabled: Bool, to configText: String) -> String {
        applyingAssignments([(enabledKey, enabled ? "true" : "false")], inSection: diarizationSectionHeader, to: configText)
    }

    public static func writeDiarizationEnabled(
        _ enabled: Bool,
        to url: URL,
        fileManager: FileManager = .default
    ) throws {
        try rewriteConfig(at: url, fileManager: fileManager) { applyingDiarizationEnabled(enabled, to: $0) }
    }

    public static func readDiarizationEnabled(from url: URL) -> Bool {
        OwnscribeConfigReader.parseDiarizationEnabled(fromTOML: try? String(contentsOf: url, encoding: .utf8))
    }

    static func localModelName(from modelID: String) -> String {
        modelID.hasPrefix(localIDPrefix) ? String(modelID.dropFirst(localIDPrefix.count)) : modelID
    }

    public static func applyingTranscriptionModel(_ modelID: String, to configText: String) -> String {
        let model = localModelName(from: modelID)
        return applyingAssignments(
            [(engineKey, quoted(model.hasPrefix("qwen3-asr-") ? "qwen_mlx" : "whisperx")),
             (modelKey, quoted(model))],
            inSection: transcriptionSectionHeader, to: configText)
    }

    public static func writeTranscriptionModel(
        _ modelID: String,
        to url: URL,
        fileManager: FileManager = .default
    ) throws {
        try rewriteConfig(at: url, fileManager: fileManager) { applyingTranscriptionModel(modelID, to: $0) }
    }

    public static func readTranscriptionModel(from url: URL) -> String? {
        let text = try? String(contentsOf: url, encoding: .utf8)
        if OwnscribeConfigReader.parseTranscriptionValue("engine", fromTOML: text) == "qwen_mlx" {
            return "local:" + (OwnscribeConfigReader.parseTranscriptionValue("model", fromTOML: text) ?? "qwen3-asr-0.6b")
        }
        if OwnscribeConfigReader.parseTranscriptionValue("engine", fromTOML: text) == "whisperx" {
            return "local:" + (OwnscribeConfigReader.parseTranscriptionValue("model", fromTOML: text) ?? "medium")
        }
        return nil
    }

    private static func applyingAssignments(
        _ assignments: [(String, String)],
        inSection header: String,
        to configText: String
    ) -> String {
        var lines = configText.components(separatedBy: "\n")

        guard let sectionRange = sectionRange(header: header, in: lines) else {
            return appendingSection(header, assignments, to: lines)
        }

        var missingAssignments: [(String, String)] = []
        for (key, value) in assignments {
            if let existingIndex = indexOfAssignment(key: key, in: lines, sectionRange: sectionRange) {
                lines[existingIndex] = rewriting(line: lines[existingIndex], toValue: value)
            } else {
                missingAssignments.append((key, value))
            }
        }

        guard !missingAssignments.isEmpty else { return lines.joined(separator: "\n") }

        let insertionIndex = insertionIndexInSection(sectionRange, of: lines)
        lines.insert(contentsOf: missingAssignments.map { "\($0.0) = \($0.1)" }, at: insertionIndex)
        return lines.joined(separator: "\n")
    }

    private static func quoted(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    public static func writeAudioSettings(
        _ settings: AudioSettings,
        to url: URL,
        fileManager: FileManager = .default
    ) throws {
        try rewriteConfig(at: url, fileManager: fileManager) { applyingAudioSettings(settings, to: $0) }
    }

    private static func rewriteConfig(
        at url: URL,
        fileManager: FileManager,
        transform: (String) -> String
    ) throws {
        let existingText = try? String(contentsOf: url, encoding: .utf8)
        let existingMode = (try? fileManager.attributesOfItem(atPath: url.path))
            .flatMap { $0[.posixPermissions] as? NSNumber }

        let updatedText = transform(existingText ?? "")

        let directory = url.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: directory.path) {
            try fileManager.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: ownerOnlyDirectoryMode])
        }

        try Data(updatedText.utf8).write(to: url, options: .atomic)
        try fileManager.setAttributes(
            [.posixPermissions: existingMode ?? ownerOnlyFileMode],
            ofItemAtPath: url.path)
    }

    public static func readAudioSettings(from url: URL) -> AudioSettings {
        let configText = try? String(contentsOf: url, encoding: .utf8)
        return OwnscribeConfigReader.parseAudioSettings(fromTOML: configText)
    }

    private static func silenceTimeoutLiteral(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite else { return String(Int(defaultSilenceTimeoutSeconds)) }
        let bounded = min(max(seconds.rounded(), 0), maxSilenceTimeoutSeconds)
        return String(Int(bounded))
    }

    private static func sectionRange(header: String, in lines: [String]) -> Range<Int>? {
        guard let headerIndex = lines.firstIndex(where: {
            $0.trimmingCharacters(in: .whitespaces) == header
        }) else {
            return nil
        }

        var endIndex = lines.count
        for index in (headerIndex + 1)..<lines.count
        where lines[index].trimmingCharacters(in: .whitespaces).hasPrefix("[") {
            endIndex = index
            break
        }
        return headerIndex..<endIndex
    }

    private static func indexOfAssignment(key: String, in lines: [String], sectionRange: Range<Int>) -> Int? {
        sectionRange.dropFirst().first { assignedKey(in: lines[$0]) == key }
    }

    private static func insertionIndexInSection(_ sectionRange: Range<Int>, of lines: [String]) -> Int {
        var index = sectionRange.upperBound
        while index > sectionRange.lowerBound + 1,
              lines[index - 1].trimmingCharacters(in: .whitespaces).isEmpty {
            index -= 1
        }
        return index
    }

    private static func assignedKey(in line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.hasPrefix("#"), let equalsIndex = trimmed.firstIndex(of: "=") else { return nil }
        return String(trimmed[..<equalsIndex]).trimmingCharacters(in: .whitespaces)
    }

    private static func rewriting(line: String, toValue value: String) -> String {
        guard let equalsIndex = line.firstIndex(of: "=") else { return line }

        let head = String(line[...equalsIndex])
        let tail = line[line.index(after: equalsIndex)...]
        let commentIndex = tail.firstIndex(of: "#")
        let valueRegion = commentIndex.map { tail[..<$0] } ?? tail[...]
        let comment = commentIndex.map { String(tail[$0...]) } ?? ""

        let leadingGap = leadingHorizontalWhitespace(of: valueRegion)
        let trailingGap = comment.isEmpty ? "" : trailingHorizontalWhitespace(of: valueRegion)

        return head + (leadingGap.isEmpty ? " " : leadingGap) + value + trailingGap + comment
    }

    private static func leadingHorizontalWhitespace(of text: Substring) -> String {
        String(text.prefix(while: isHorizontalWhitespace))
    }

    private static func trailingHorizontalWhitespace(of text: Substring) -> String {
        String(text.reversed().prefix(while: isHorizontalWhitespace))
    }

    private static func isHorizontalWhitespace(_ character: Character) -> Bool {
        character == " " || character == "\t"
    }

    private static func appendingSection(
        _ header: String, _ assignments: [(String, String)], to lines: [String]
    ) -> String {
        var result = lines
        while let last = result.last, last.trimmingCharacters(in: .whitespaces).isEmpty {
            result.removeLast()
        }
        if !result.isEmpty {
            result.append("")
        }
        result.append(header)
        result.append(contentsOf: assignments.map { "\($0.0) = \($0.1)" })
        result.append("")
        return result.joined(separator: "\n")
    }
}
