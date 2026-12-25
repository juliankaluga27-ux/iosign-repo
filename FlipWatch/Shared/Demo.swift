#if DEBUG
import CoreGraphics
import SwiftUI

/// Przykładowe dane do zrzutów ekranu w symulatorze (uruchomienie z argumentem -demo nazwa).
@MainActor
enum Demo {
    static let name = UserDefaults.standard.string(forKey: "demo")
    static var isOn: Bool { name != nil }

    static let status = FlipperStatus(link: .ready, name: "Demo", battery: 87, firmware: "1.0.0",
                                      freeMB: 28_410, totalMB: 30_436)

    static func reply(_ command: Command) -> Reply {
        var reply = Reply()
        reply.status = status
        switch command.action {
        case .list, .favorites:
            reply.entries = [Entry(name: "Dom", path: "/ext/subghz/Dom", isFolder: true),
                             Entry(name: "Brama", path: "/ext/subghz/Brama.sub"),
                             Entry(name: "Telewizor", path: "/ext/infrared/Telewizor.ir"),
                             Entry(name: "Karta", path: "/ext/nfc/Karta.nfc")]
        case .tvOpen:
            var tv = TVInfo()
            tv.brand = "lg"
            tv.keys = TVKey.allCases.filter { $0 != .youTube }.map(\.rawValue) + (0...9).map(String.init)
            tv.macros = [1]
            reply.tv = tv
        case .signals: reply.names = ["Power", "Vol_up", "Vol_dn", "Mute"]
        default: break
        }
        return reply
    }

    static var screen: CGImage? {
        var bytes = [UInt8](repeating: 0, count: 1024)
        for x in 0..<128 {
            bytes[x] |= 1
            bytes[7 * 128 + x] |= 0x80
            bytes[(x / 16) * 128 + x] |= 1 << UInt8(x / 2 % 8)
        }
        for page in 0..<8 {
            bytes[page * 128] = 0xFF
            bytes[page * 128 + 127] = 0xFF
        }
        return ScreenBitmap(bytes: bytes, orientation: 0)?.image
    }

    /// Strona pilota TV na zegarku: tv, tv1, tv2, tv3.
    static var tvPage: Int { Int(name?.dropFirst(2) ?? "") ?? 0 }

    static var page: AnyView? {
        switch name {
        case "pilot": return AnyView(NavigationStack { RemoteView() })
        case "tv", "tv1", "tv2", "tv3": return AnyView(NavigationStack { TVView() })
        case "pliki": return AnyView(NavigationStack { FilesView(title: "Ulubione", path: nil) })
        case "ir": return AnyView(NavigationStack { KeyView(entry: Entry(name: "Telewizor", path: "/ext/infrared/Telewizor.ir")) })
        case "subghz": return AnyView(NavigationStack { KeyView(entry: Entry(name: "Brama", path: "/ext/subghz/Brama.sub")) })
        default: return nil
        }
    }
}
#endif
