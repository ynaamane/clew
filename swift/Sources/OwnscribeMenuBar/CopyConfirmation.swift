enum CopyConfirmation {
    static let duration: Duration = .seconds(1.5)

    static func hold() async -> Bool {
        (try? await Task.sleep(for: duration)) != nil
    }
}

struct CopyConfirmationState<Target: Hashable>: Equatable {
    private(set) var target: Target?
    private var serial = 0

    func isConfirmed(_ candidate: Target) -> Bool {
        target == candidate
    }

    mutating func confirm(_ copied: Target) {
        target = copied
        serial += 1
    }

    mutating func clear() {
        target = nil
    }
}
