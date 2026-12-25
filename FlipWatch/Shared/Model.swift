import Foundation

enum KeyKind: String, Codable, CaseIterable, Identifiable {
    case subghz, rfid, nfc, infrared, ibutton

    var id: String { rawValue }

    init?(path: String) {
        guard let ext = path.split(separator: ".").last?.lowercased(),
              let kind = Self.allCases.first(where: { $0.fileExtension == ext })
        else { return nil }
        self = kind
    }

    var fileExtension: String {
        switch self {
        case .subghz: return "sub"
        case .rfid: return "rfid"
        case .nfc: return "nfc"
        case .infrared: return "ir"
        case .ibutton: return "ibtn"
        }
    }

    var folder: String {
        switch self {
        case .subghz: return "/ext/subghz"
        case .rfid: return "/ext/lfrfid"
        case .nfc: return "/ext/nfc"
        case .infrared: return "/ext/infrared"
        case .ibutton: return "/ext/ibutton"
        }
    }

    /// Nazwa aplikacji w systemie Flippera.
    var flipperApp: String {
        switch self {
        case .subghz: return "Sub-GHz"
        case .rfid: return "125 kHz RFID"
        case .nfc: return "NFC"
        case .infrared: return "Infrared"
        case .ibutton: return "iButton"
        }
    }

    var title: String {
        switch self {
        case .subghz: return "Sub-GHz"
        case .rfid: return "RFID 125 kHz"
        case .nfc: return "NFC"
        case .infrared: return "Podczerwień"
        case .ibutton: return "iButton"
        }
    }

    var symbol: String {
        switch self {
        case .subghz: return "antenna.radiowaves.left.and.right"
        case .rfid: return "creditcard"
        case .nfc: return "wave.3.right"
        case .infrared: return "tv"
        case .ibutton: return "key"
        }
    }
}

enum LinkState: String, Codable {
    case off, searching, connecting, ready
}

struct FlipperStatus: Codable, Equatable {
    var link: LinkState = .off
    var name = ""
    var battery = 0
    var firmware = ""
    var freeMB = 0
    var totalMB = 0
    /// Ścieżka klucza, który Flipper właśnie nadaje lub emuluje.
    var playing: String?
    var problem: String?
    /// Kiedy TV Pilot wyłączy telewizor.
    var tvOffAt: Date?
}

struct Entry: Codable, Hashable, Identifiable {
    var name: String
    var path: String
    var isFolder = false

    var id: String { path }
    var kind: KeyKind? { KeyKind(path: path) }
}

struct Command: Codable {
    enum Action: String, Codable {
        case status, list, favorites, signals
        case sendOnce, hold, stop
        case key, streamOn, streamOff
        case alert, unlock
        case tvOpen, tv, tvClose
    }

    var action: Action
    var path = ""
    var index = 0
    var long = false
    /// Polecenie dla TV Pilot, np. „Vol_up” albo „marka:lg”.
    var text = ""
}

struct Reply: Codable {
    var error: String?
    var entries: [Entry] = []
    var names: [String] = []
    var status: FlipperStatus?
    var tv: TVInfo?
}

enum Wire {
    static let command = "command"
    static let reply = "reply"
    static let status = "status"
    static let frame = "frame"
    static let orientation = "orientation"

    static func pack<T: Encodable>(_ value: T) -> Data {
        (try? JSONEncoder().encode(value)) ?? Data()
    }

    static func unpack<T: Decodable>(_ type: T.Type, _ value: Any?) -> T? {
        guard let data = value as? Data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}

/// Przyciski Flippera (numery z gui.proto).
enum FlipperKey: Int {
    case up = 0, down, right, left, ok, back
}

/// Obraz z ekranu Flippera, już obrócony do czytania.
struct ScreenBitmap: Equatable {
    var width: Int
    var height: Int
    /// true = zapalony (czarny) piksel
    var pixels: [Bool]

    init?(bytes: [UInt8], orientation: Int) {
        guard bytes.count == 1024 else { return nil }
        let vertical = orientation >= 2
        let flipped = orientation == 1 || orientation == 3
        width = vertical ? 64 : 128
        height = vertical ? 128 : 64
        pixels = [Bool](repeating: false, count: 128 * 64)
        for row in 0..<64 {
            for column in 0..<128 where bytes[(row / 8) * 128 + column] & (1 << UInt8(row % 8)) != 0 {
                let y = flipped ? 63 - row : row
                let x = flipped ? 127 - column : column
                if vertical {
                    pixels[x * 64 + (63 - y)] = true
                } else {
                    pixels[y * 128 + x] = true
                }
            }
        }
    }
}

enum FileParsing {
    static func signals(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            line.hasPrefix("name:") ? line.dropFirst(5).trimmingCharacters(in: .whitespaces) : nil
        }
    }

    static func favorites(_ text: String) -> [Entry] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            var path = line.trimmingCharacters(in: .whitespaces)
            if path.hasPrefix("/any/") { path = "/ext/" + path.dropFirst(5) }
            guard path.hasPrefix("/ext/"), KeyKind(path: path) != nil else { return nil }
            return Entry(name: displayName(path), path: path)
        }
    }

    static func displayName(_ path: String) -> String {
        let file = path.split(separator: "/").last.map(String.init) ?? path
        guard let dot = file.lastIndex(of: "."), dot != file.startIndex else { return file }
        return String(file[..<dot])
    }
}

/// Przejście na główny wątek z zachowaniem kolejności wiadomości.
func onMain(_ body: @escaping @MainActor () -> Void) {
    DispatchQueue.main.async { MainActor.assumeIsolated { body() } }
}
