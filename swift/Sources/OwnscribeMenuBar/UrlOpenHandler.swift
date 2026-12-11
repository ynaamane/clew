import AppKit
import Foundation

@MainActor
public final class UrlOpenHandler: NSObject {
    public static let shared = UrlOpenHandler()

    public var openScene: ((String) -> Void)?
    public var openMeeting: ((String) -> Void)?

    private var installed = false
    private var pendingRoute: (scene: String, meetingID: String?)?

    public func register(openScene: @escaping (String) -> Void, openMeeting: @escaping (String) -> Void) {
        self.openScene = openScene
        self.openMeeting = openMeeting
        guard let route = pendingRoute else { return }
        pendingRoute = nil
        dispatch(scene: route.scene, meetingID: route.meetingID)
    }

    public func install() {
        guard !installed else { return }
        installed = true
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleGetURLEvent(_:withReply:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL))
    }

    @objc
    private func handleGetURLEvent(_ event: NSAppleEventDescriptor, withReply reply: NSAppleEventDescriptor) {
        guard let string = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: string)
        else { return }
        handle(url)
    }

    func handle(_ url: URL) {
        guard let scene = WindowOpenRoute.scene(for: url) else { return }
        let meetingID = WindowOpenRoute.meetingID(for: url)

        guard openScene != nil else {
            AppLogger.recording.info("URL route reached before any scene opener was registered, kept for the registration")
            pendingRoute = (scene, meetingID)
            return
        }
        AppLogger.recording.info("Opening scene from URL: \(scene, privacy: .public)")
        dispatch(scene: scene, meetingID: meetingID)
    }

    private func dispatch(scene: String, meetingID: String?) {
        if let meetingID {
            openMeeting?(meetingID)
        }
        openScene?(scene)
    }
}
