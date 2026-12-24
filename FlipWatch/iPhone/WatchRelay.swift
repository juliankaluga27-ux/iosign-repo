import Foundation
import WatchConnectivity

/// Odbiera polecenia z zegarka i odsyła odpowiedzi, stan oraz obraz z ekranu.
@MainActor
final class WatchRelay: NSObject {
    private let engine: FlipperEngine
    private var newestFrame: ([UInt8], Int)?
    private var frameInFlight = false

    init(engine: FlipperEngine) {
        self.engine = engine
        super.init()
        engine.onStatus = { [weak self] in self?.push($0) }
        engine.onScreen[.watch] = { [weak self] bytes, orientation in
            self?.newestFrame = (bytes, orientation)
            self?.sendFrame()
        }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    private func push(_ status: FlipperStatus) {
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        let message: [String: Any] = [Wire.status: Wire.pack(status)]
        try? session.updateApplicationContext(message)
        if session.isReachable {
            session.sendMessage(message, replyHandler: nil, errorHandler: nil)
        }
    }

    /// Wysyła zawsze tylko najnowszą klatkę, więc obraz się nie opóźnia.
    private func sendFrame() {
        guard !frameInFlight, let (bytes, orientation) = newestFrame,
              WCSession.default.isReachable else { return }
        newestFrame = nil
        frameInFlight = true
        let done: () -> Void = { [weak self] in
            DispatchQueue.main.async {
                self?.frameInFlight = false
                self?.sendFrame()
            }
        }
        WCSession.default.sendMessage(
            [Wire.frame: Data(bytes), Wire.orientation: orientation],
            replyHandler: { _ in done() },
            errorHandler: { _ in done() })
    }

    private func watchReachabilityChanged() {
        if WCSession.default.isReachable {
            push(engine.status)
        } else {
            Task { try? await engine.stream(false, for: .watch) }
        }
    }

    private func accept(_ command: Command, _ answer: @escaping ([String: Any]) -> Void) {
        Task {
            var reply = await engine.run(command, from: .watch)
            // Jedna wiadomość do zegarka mieści 64 KB, stąd limit pozycji.
            reply.entries = Array(reply.entries.prefix(250))
            reply.names = Array(reply.names.prefix(500))
            answer([Wire.reply: Wire.pack(reply)])
        }
    }
}

extension WatchRelay: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        onMain { self.push(self.engine.status) }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        WCSession.default.activate()
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        onMain { self.watchReachabilityChanged() }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        guard let command = Wire.unpack(Command.self, message[Wire.command]) else {
            replyHandler([:])
            return
        }
        onMain { self.accept(command, replyHandler) }
    }
}
