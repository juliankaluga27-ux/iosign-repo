import Combine
import CoreGraphics
import Foundation
import WatchConnectivity

typealias FlipperLink = PhoneLink

/// Łączność zegarka z aplikacją na iPhonie.
@MainActor
final class PhoneLink: NSObject, ObservableObject {
    @Published private(set) var status = FlipperStatus()
    @Published private(set) var reachable = false
    @Published private(set) var screen: CGImage?
    @Published var error: String?

    init(session: WCSession = .default) {
        super.init()
        #if DEBUG
        if Demo.isOn {
            status = Demo.status
            reachable = true
            screen = Demo.screen
            return
        }
        #endif
        session.delegate = self
        session.activate()
    }

    @discardableResult
    func send(_ command: Command) async -> Reply? {
        #if DEBUG
        if Demo.isOn { return Demo.reply(command) }
        #endif
        let message: [String: Any] = [Wire.command: Wire.pack(command)]
        let data: Data? = await withCheckedContinuation { continuation in
            guard WCSession.default.activationState == .activated else {
                continuation.resume(returning: nil)
                return
            }
            WCSession.default.sendMessage(message, replyHandler: { answer in
                continuation.resume(returning: answer[Wire.reply] as? Data)
            }, errorHandler: { _ in
                continuation.resume(returning: nil)
            })
        }
        guard let reply = Wire.unpack(Reply.self, data) else {
            if command.action != .status && command.action != .streamOff {
                error = "Brak odpowiedzi z iPhone’a. Otwórz na nim FlipWatch."
            }
            return nil
        }
        if let status = reply.status { self.status = status }
        if let problem = reply.error, command.action != .streamOff { error = problem }
        return reply.error == nil ? reply : nil
    }

    func press(_ key: FlipperKey, long: Bool = false) {
        Haptic.click.play()
        Task { await send(Command(action: .key, index: key.rawValue, long: long)) }
    }

    func clearScreen() { screen = nil }

    private func refresh() {
        reachable = WCSession.default.isReachable
        if reachable { Task { await send(Command(action: .status)) } }
    }

    private func receive(_ message: [String: Any]) {
        if let status = Wire.unpack(FlipperStatus.self, message[Wire.status]) {
            self.status = status
            if status.link != .ready { screen = nil }
        }
        if let data = message[Wire.frame] as? Data {
            let orientation = message[Wire.orientation] as? Int ?? 0
            screen = ScreenBitmap(bytes: Array(data), orientation: orientation)?.image
        }
    }
}

extension PhoneLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        let context = session.receivedApplicationContext
        onMain {
            self.receive(context)
            self.refresh()
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        onMain { self.refresh() }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        onMain { self.receive(context) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        onMain { self.receive(message) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        onMain {
            self.receive(message)
            replyHandler([:])
        }
    }
}
