import Foundation

struct RPCMessage {
    var id = 0
    var status = 0
    var hasNext = false
    /// Numer pola z oficjalnego pliku flipper.proto (rodzaj wiadomości).
    var kind = 0
    var body: [UInt8] = []

    init?(_ bytes: [UInt8]) {
        guard let fields = ProtoFields(bytes) else { return nil }
        id = fields.int(1)
        status = fields.int(2)
        hasNext = fields.int(3) != 0
        for item in fields.items where item.field > 3 {
            if case .data(let d) = item.value {
                kind = item.field
                body = d
            }
        }
    }
}

enum FlipperError: Error, Equatable {
    case notConnected
    case timeout
    case status(Int)
    case explained(String)

    var text: String {
        switch self {
        case .notConnected: return "Brak połączenia z Flipperem"
        case .timeout: return "Flipper nie odpowiada"
        case .status(3): return "Firmware Flippera nie obsługuje tej funkcji. Zaktualizuj go."
        case .status(4), .status(17): return "Flipper jest zajęty. Zamknij na nim otwartą aplikację."
        case .status(5): return "Brak karty SD we Flipperze"
        case .status(7): return "Nie ma takiego pliku"
        case .status(21): return "Aplikacja na Flipperze nie działa"
        case .status(22): return "Flipper odrzucił polecenie. Ten sygnał może być zablokowany w Twoim regionie."
        case .explained(let text): return text
        case .status(let code): return "Błąd Flippera nr \(code)"
        }
    }
}

struct FlipperFile {
    var name: String
    var isFolder: Bool
}

/// Rozmowa z Flipperem oficjalnym protokołem RPC. Nie wie nic o Bluetooth.
@MainActor
final class FlipperRPC {
    var write: ((Data) -> Void)?
    var onScreen: (([UInt8], Int) -> Void)?
    var onAppState: ((Bool) -> Void)?
    var maxChunk = 20
    var inactivityLimit: TimeInterval = 12

    private struct Pending {
        var parts: [RPCMessage] = []
        var lastActivity = Date()
        let continuation: CheckedContinuation<[RPCMessage], Error>
    }

    private var pending: [Int: Pending] = [:]
    private var nextId = 1
    private var outgoing: [UInt8] = []
    private var incoming: [UInt8] = []
    private var freeSpace = 0

    // MARK: Transport

    func setFreeSpace(_ value: Int) {
        freeSpace = value
        flush()
    }

    private func flush() {
        while !outgoing.isEmpty, freeSpace > 0 {
            let count = min(outgoing.count, freeSpace, max(maxChunk, 1))
            write?(Data(outgoing.prefix(count)))
            outgoing.removeFirst(count)
            freeSpace -= count
        }
    }

    func receive(_ data: Data) {
        incoming += Array(data)
        while let frame = nextFrame() {
            if let message = RPCMessage(frame) { handle(message) }
        }
    }

    private func nextFrame() -> [UInt8]? {
        var length = 0
        var pos = 0
        while true {
            guard pos < incoming.count else { return nil }
            guard pos < 5 else {
                incoming.removeAll()
                return nil
            }
            let b = incoming[pos]
            length |= Int(b & 0x7F) << (7 * pos)
            pos += 1
            if b & 0x80 == 0 { break }
        }
        guard incoming.count - pos >= length else { return nil }
        let frame = Array(incoming[pos..<pos + length])
        incoming.removeFirst(pos + length)
        return frame
    }

    private func handle(_ message: RPCMessage) {
        if message.id == 0 {
            let fields = ProtoFields(message.body)
            switch message.kind {
            case 22: onScreen?(fields?.data(1) ?? [], fields?.int(2) ?? 0)
            case 58: onAppState?(fields?.int(1) == 1)
            default: break
            }
            return
        }
        guard var entry = pending[message.id] else { return }
        entry.parts.append(message)
        entry.lastActivity = Date()
        if message.status != 0 {
            pending[message.id] = nil
            entry.continuation.resume(throwing: FlipperError.status(message.status))
        } else if message.hasNext {
            pending[message.id] = entry
        } else {
            pending[message.id] = nil
            entry.continuation.resume(returning: entry.parts)
        }
    }

    func reset() {
        let waiting = pending.values
        pending.removeAll()
        outgoing.removeAll()
        incoming.removeAll()
        freeSpace = 0
        waiting.forEach { $0.continuation.resume(throwing: FlipperError.notConnected) }
    }

    @discardableResult
    func request(_ kind: Int, _ body: [UInt8] = []) async throws -> [RPCMessage] {
        guard write != nil else { throw FlipperError.notConnected }
        let id = nextId
        nextId = nextId >= 1_000_000 ? 1 : nextId + 1

        let main = ProtoWriter.build {
            $0.int(1, id)
            $0.data(kind, body)
        }
        let framed = ProtoWriter.build { $0.varint(UInt64(main.count)) } + main

        let watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard let self, let entry = self.pending[id] else { return }
                if Date().timeIntervalSince(entry.lastActivity) > self.inactivityLimit {
                    self.pending[id] = nil
                    entry.continuation.resume(throwing: FlipperError.timeout)
                    return
                }
            }
        }
        defer { watchdog.cancel() }

        return try await withCheckedThrowingContinuation { continuation in
            pending[id] = Pending(continuation: continuation)
            outgoing += framed
            flush()
        }
    }

    // MARK: Polecenia (numery z flipper.proto)

    func list(_ path: String) async throws -> [FlipperFile] {
        try await request(7, ProtoWriter.build { $0.string(1, path) })
            .filter { $0.kind == 8 }
            .flatMap { ProtoFields($0.body)?.all(1) ?? [] }
            .compactMap { ProtoFields($0) }
            .map { FlipperFile(name: $0.string(2), isFolder: $0.int(1) == 1) }
    }

    func read(_ path: String) async throws -> String {
        var bytes: [UInt8] = []
        for part in try await request(9, ProtoWriter.build { $0.string(1, path) }) where part.kind == 10 {
            if let file = ProtoFields(ProtoFields(part.body)?.data(1) ?? []) {
                bytes += file.data(4)
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    func firmwareVersion() async throws -> String {
        var info: [String: String] = [:]
        for part in try await request(32) where part.kind == 33 {
            if let f = ProtoFields(part.body) { info[f.string(1)] = f.string(2) }
        }
        return info["firmware_version"] ?? info["firmware.version"] ?? ""
    }

    func storage() async throws -> (total: Int, free: Int) {
        let parts = try await request(28, ProtoWriter.build { $0.string(1, "/ext") })
        let fields = ProtoFields(parts.first?.body ?? [])
        return (fields?.int(1) ?? 0, fields?.int(2) ?? 0)
    }

    func setClock(_ date: Date = Date()) async throws {
        let c = Calendar(identifier: .gregorian)
            .dateComponents([.year, .month, .day, .hour, .minute, .second, .weekday], from: date)
        let inner = ProtoWriter.build {
            $0.int(1, c.hour ?? 0)
            $0.int(2, c.minute ?? 0)
            $0.int(3, c.second ?? 0)
            $0.int(4, c.day ?? 1)
            $0.int(5, c.month ?? 1)
            $0.int(6, c.year ?? 2025)
            $0.int(7, ((c.weekday ?? 2) + 5) % 7 + 1) // poniedziałek = 1
        }
        try await request(37, ProtoWriter.build { $0.data(1, inner) })
    }

    func alert() async throws { try await request(38) }
    func unlock() async throws { try await request(67) }
    func stream(_ on: Bool) async throws { try await request(on ? 20 : 21) }

    func key(_ key: Int, long: Bool) async throws {
        for type in [0, long ? 3 : 2, 1] { // wciśnięcie, krótkie/długie, puszczenie
            try await request(23, ProtoWriter.build {
                $0.int(1, key)
                $0.int(2, type)
            })
        }
    }

    func appStart(_ name: String) async throws {
        try await request(16, ProtoWriter.build {
            $0.string(1, name)
            $0.string(2, "RPC")
        })
    }

    func appLoad(_ path: String) async throws {
        try await request(48, ProtoWriter.build { $0.string(1, path) })
    }

    func appPress(_ index: Int = 0) async throws {
        try await request(49, ProtoWriter.build { $0.int(2, index) })
    }

    func appRelease() async throws { try await request(50) }

    func appPress(_ text: String) async throws {
        try await request(49, ProtoWriter.build { $0.string(1, text) })
    }

    func appPressRelease(_ text: String) async throws {
        try await request(75, ProtoWriter.build { $0.string(1, text) })
    }

    func appPressRelease(_ index: Int) async throws {
        try await request(75, ProtoWriter.build { $0.int(2, index) })
    }

    func appExit() async throws { try await request(47) }
}
