import Combine
import CoreGraphics
import Foundation

typealias FlipperLink = LocalLink

/// To samo co PhoneLink na zegarku, tylko bez pośrednika: iPhone rozmawia z Flipperem sam.
@MainActor
final class LocalLink: ObservableObject {
    @Published private(set) var status = FlipperStatus()
    @Published private(set) var screen: CGImage?
    @Published var error: String?

    private let engine: FlipperEngine

    init(engine: FlipperEngine) {
        self.engine = engine
        #if DEBUG
        if Demo.isOn {
            status = Demo.status
            screen = Demo.screen
            return
        }
        #endif
        engine.$status.assign(to: &$status)
        engine.onScreen[.phone] = { [weak self] bytes, orientation in
            self?.screen = ScreenBitmap(bytes: bytes, orientation: orientation)?.image
        }
    }

    @discardableResult
    func send(_ command: Command) async -> Reply? {
        #if DEBUG
        if Demo.isOn { return Demo.reply(command) }
        #endif
        let reply = await engine.run(command, from: .phone)
        if let problem = reply.error, command.action != .streamOff { error = problem }
        return reply.error == nil ? reply : nil
    }

    func press(_ key: FlipperKey, long: Bool = false) {
        Haptic.click.play()
        Task { await send(Command(action: .key, index: key.rawValue, long: long)) }
    }

    func clearScreen() { screen = nil }
}
