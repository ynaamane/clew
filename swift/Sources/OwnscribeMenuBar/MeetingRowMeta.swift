import Foundation

public enum MeetingRowMeta {
    public static func text(time: String?, duration: TimeInterval?, speakerCount: Int?) -> String {
        MeetingHeaderDetail.text(date: time ?? "", duration: duration, speakerCount: speakerCount)
    }
}
