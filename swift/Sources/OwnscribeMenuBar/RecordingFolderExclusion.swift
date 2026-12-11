import Foundation

enum RecordingFolderExclusion {
    static func meetings(_ all: [MeetingSummary], excludingRecordingAt directory: URL?) -> [MeetingSummary] {
        guard let directory else { return all }
        let live = directory.standardizedFileURL.path
        return all.filter { $0.directory.standardizedFileURL.path != live }
    }
}
