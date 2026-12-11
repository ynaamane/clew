import XCTest

enum SourceGuard {
    static func sourceURL(_ name: String, filePath: String = #filePath) -> URL {
        URL(fileURLWithPath: filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/OwnscribeMenuBar/\(name)")
    }

    static func text(_ name: String, filePath: String = #filePath) throws -> String {
        try String(contentsOf: sourceURL(name, filePath: filePath), encoding: .utf8)
    }

    static func lines(_ name: String, filePath: String = #filePath) throws -> [String] {
        try text(name, filePath: filePath).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }

    static func balancedBlock(startingAt index: String.Index, in text: String) -> (body: String, end: String.Index)? {
        guard let open = text[index...].firstIndex(of: "{") else { return nil }
        var depth = 0
        var cursor = open
        while cursor < text.endIndex {
            if text[cursor] == "{" { depth += 1 }
            if text[cursor] == "}" {
                depth -= 1
                if depth == 0 {
                    return (String(text[text.index(after: open)..<cursor]), text.index(after: cursor))
                }
            }
            cursor = text.index(after: cursor)
        }
        return nil
    }

    static func block(after marker: String, in text: String) throws -> String {
        let range = try XCTUnwrap(text.range(of: marker), "\(marker) was renamed or removed; this guard needs updating")
        return try XCTUnwrap(balancedBlock(startingAt: range.upperBound, in: text), "\(marker) has no body").body
    }

    static func modifierChain(attachedTo marker: String, in lines: [String]) -> [String] {
        guard let openIndex = lines.firstIndex(where: { $0.contains(marker) }) else {
            XCTFail("could not find a construct opening with '\(marker)'")
            return []
        }
        var balance = 0
        var closeIndex: Int?
        for index in openIndex..<lines.count {
            balance += lines[index].filter { $0 == "{" }.count
            balance -= lines[index].filter { $0 == "}" }.count
            if balance == 0 {
                closeIndex = index
                break
            }
        }
        guard let closeIndex else {
            XCTFail("construct opened by '\(marker)' never balances its braces")
            return []
        }
        var chain: [String] = []
        var index = closeIndex + 1
        while index < lines.count {
            let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix(".") else { break }
            chain.append(trimmed)
            index += 1
        }
        return chain
    }

    static func position(of marker: String, in text: String) -> Int? {
        text.range(of: marker).map { text.distance(from: text.startIndex, to: $0.lowerBound) }
    }
}
