import SwiftUI

/// Przyciski telewizora. Nazwy są takie same jak w aplikacji TV Pilot na Flipperze.
enum TVKey: String, CaseIterable, Identifiable {
    case power = "Power", source = "Source", home = "Home", mute = "Mute"
    case volumeUp = "Vol_up", volumeDown = "Vol_dn", channelUp = "Ch_next", channelDown = "Ch_prev"
    case menu = "Menu", back = "Back", exit = "Exit", info = "Info"
    case guide = "Guide", netflix = "Netflix", youTube = "YouTube"
    case play = "Play", pause = "Pause", stop = "Stop", rewind = "Rewind", forward = "Forward"
    case red = "Red", green = "Green", yellow = "Yellow", blue = "Blue"
    case up = "Up", down = "Down", left = "Left", right = "Right", ok = "Ok"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .power: return "Zasilanie"
        case .source: return "Źródło"
        case .home: return "Ekran główny"
        case .mute: return "Wycisz"
        case .volumeUp: return "Głośniej"
        case .volumeDown: return "Ciszej"
        case .channelUp: return "Następny kanał"
        case .channelDown: return "Poprzedni kanał"
        case .menu: return "Ustawienia"
        case .back: return "Wróć"
        case .exit: return "Wyjdź"
        case .info: return "Informacje"
        case .guide: return "Program TV"
        case .netflix: return "Netflix"
        case .youTube: return "YouTube"
        case .play: return "Odtwarzaj"
        case .pause: return "Pauza"
        case .stop: return "Stop"
        case .rewind: return "Przewiń w tył"
        case .forward: return "Przewiń w przód"
        case .red: return "Czerwony"
        case .green: return "Zielony"
        case .yellow: return "Żółty"
        case .blue: return "Niebieski"
        case .up: return "W górę"
        case .down: return "W dół"
        case .left: return "W lewo"
        case .right: return "W prawo"
        case .ok: return "OK"
        }
    }

    var symbol: String {
        switch self {
        case .power: return "power"
        case .source: return "rectangle.connected.to.line.below"
        case .home: return "house"
        case .mute: return "speaker.slash"
        case .volumeUp: return "speaker.plus"
        case .volumeDown: return "speaker.minus"
        case .channelUp: return "plus"
        case .channelDown: return "minus"
        case .menu: return "gearshape"
        case .back: return "arrow.uturn.backward"
        case .exit: return "xmark"
        case .info: return "info.circle"
        case .guide: return "list.bullet.rectangle"
        case .netflix, .youTube: return "play.rectangle"
        case .play: return "play"
        case .pause: return "pause"
        case .stop: return "stop"
        case .rewind: return "backward"
        case .forward: return "forward"
        case .red, .green, .yellow, .blue: return "circle.fill"
        case .up: return "chevron.up"
        case .down: return "chevron.down"
        case .left: return "chevron.left"
        case .right: return "chevron.right"
        case .ok: return "circle"
        }
    }

    /// Przyciski na liście „Więcej”.
    static let extra: [TVKey] = [
        .source, .netflix, .youTube, .guide, .menu, .info, .exit,
        .play, .pause, .stop, .rewind, .forward, .red, .green, .yellow, .blue,
    ]
}

struct TVBrand: Identifiable, Hashable {
    let id: String
    let name: String

    static let all = [
        TVBrand(id: "samsung", name: "Samsung"), TVBrand(id: "lg", name: "LG"),
        TVBrand(id: "sony", name: "Sony"), TVBrand(id: "philips", name: "Philips"),
        TVBrand(id: "panasonic", name: "Panasonic"), TVBrand(id: "hisense", name: "Hisense"),
        TVBrand(id: "tcl", name: "TCL"), TVBrand(id: "toshiba", name: "Toshiba"),
        TVBrand(id: "rc5", name: "Starsze RC5"), TVBrand(id: "wlasny", name: "Własny"),
    ]

    static func name(_ id: String) -> String { all.first { $0.id == id }?.name ?? id }
}

/// Co Flipper wie o telewizorze.
struct TVInfo: Codable, Equatable {
    var brand = ""
    /// Przyciski, dla których Flipper ma kod.
    var keys: [String] = []
    /// Numery nagranych makr (1-4).
    var macros: [Int] = []

    func has(_ key: String) -> Bool { keys.contains(key) }

    init() {}

    /// Składa opis z plików zapisanych przez TV Pilot na karcie Flippera.
    init(settings: String, remote: String) {
        for line in settings.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2 else { continue }
            if parts[0] == "Marka" { brand = parts[1] }
            if parts[0].hasPrefix("Makro"), let number = Int(parts[0].dropFirst(5)),
               let steps = Int(parts[1].prefix { $0 != " " }), steps > 0 {
                macros.append(number + 1)
            }
        }
        keys = FileParsing.signals(remote)
    }
}

/// Równe klawisze pilota. Na zegarku wypełniają wolne miejsce pod zegarem.
struct TVKeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title3.weight(.semibold))
            .foregroundStyle(.tint)
            #if os(watchOS)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            #else
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            #endif
            .background(Color.primary.opacity(configuration.isPressed ? 0.3 : 0.12),
                        in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
    }
}

/// Jeden przycisk pilota. Wyszarzony, gdy Flipper nie zna jego kodu.
struct TVButton: View {
    let key: TVKey
    let info: TVInfo
    let press: (String) -> Void

    var body: some View {
        Button { press(key.rawValue) } label: {
            Image(systemName: key.symbol)
        }
        .buttonStyle(TVKeyStyle())
        .disabled(!info.has(key.rawValue))
        .opacity(info.has(key.rawValue) ? 1 : 0.35)
        .accessibilityLabel(key.title)
    }
}

/// Strzałki, OK, Wróć i Ekran główny.
struct TVNavigation: View {
    let info: TVInfo
    let press: (String) -> Void

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                button(.back)
                button(.up)
                button(.home)
            }
            HStack(spacing: 6) {
                button(.left)
                button(.ok)
                button(.right)
            }
            HStack(spacing: 6) {
                button(.menu)
                button(.down)
                button(.exit)
            }
        }
    }

    private func button(_ key: TVKey) -> some View {
        TVButton(key: key, info: info, press: press)
    }
}

/// Klawiatura numeryczna.
struct TVDigits: View {
    let info: TVInfo
    let press: (String) -> Void

    private let rows = [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["0"]]

    var body: some View {
        VStack(spacing: 4) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 4) {
                    ForEach(row, id: \.self) { digit in
                        Button { press(digit) } label: {
                            Text(digit)
                        }
                        .buttonStyle(TVKeyStyle())
                        .disabled(!info.has(digit))
                        .opacity(info.has(digit) ? 1 : 0.35)
                    }
                }
            }
        }
    }
}
