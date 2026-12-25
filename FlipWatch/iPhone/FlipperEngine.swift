import Combine
import CoreBluetooth
import Foundation
import UIKit

/// Trzyma połączenie Bluetooth z Flipperem i wykonuje polecenia.
@MainActor
final class FlipperEngine: NSObject, ObservableObject {
    struct Found: Identifiable {
        let id: UUID
        let name: String
    }

    @Published private(set) var status = FlipperStatus() {
        didSet { if status != oldValue { onStatus?(status) } }
    }
    @Published private(set) var found: [Found] = []

    var onStatus: ((FlipperStatus) -> Void)?
    /// Odbiorcy obrazu: ekran iPhone’a i zegarek.
    var onScreen: [Viewer: ([UInt8], Int) -> Void] = [:]

    enum Viewer { case phone, watch }

    private static let savedKey = "flipperIdentifier"
    private static let advertised = ["3080", "3081", "3082", "3083"].map { CBUUID(string: $0) }
    private static let serial = CBUUID(string: "8FE5B3D5-2E7F-4A98-2A48-7ACC60FE0000")
    private static let serialRead = CBUUID(string: "19ED82AE-ED21-4C9D-4145-228E61FE0000")
    private static let serialWrite = CBUUID(string: "19ED82AE-ED21-4C9D-4145-228E62FE0000")
    private static let flowControl = CBUUID(string: "19ED82AE-ED21-4C9D-4145-228E63FE0000")
    private static let battery = CBUUID(string: "180F")
    private static let batteryLevel = CBUUID(string: "2A19")

    private let defaults: UserDefaults
    private let rpc = FlipperRPC()
    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var seen: [UUID: CBPeripheral] = [:]
    private var viewers: Set<Viewer> = []
    private var lastKey: Task<Reply, Never>?
    private var appRunning = false
    private var playingKind: KeyKind?
    private var autoStop: Task<Void, Never>?
    private var tvRunning = false
    private var tvLast: Task<Void, Never>?
    private var tvClosing: Task<Void, Never>?
    private var backgroundTask = UIBackgroundTaskIdentifier.invalid

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        super.init()
        rpc.onScreen = { [weak self] bytes, orientation in
            guard let self else { return }
            for viewer in self.viewers { self.onScreen[viewer]?(bytes, orientation) }
        }
        rpc.onAppState = { [weak self] running in
            guard let self else { return }
            self.appRunning = running
            if !running {
                self.tvRunning = false
                self.clearPlaying()
            }
        }
        central = CBCentralManager(delegate: self, queue: nil)
    }

    private var savedId: UUID? {
        get { defaults.string(forKey: Self.savedKey).flatMap { UUID(uuidString: $0) } }
        set { defaults.set(newValue?.uuidString, forKey: Self.savedKey) }
    }

    // MARK: Połączenie

    func start() {
        guard central.state == .poweredOn, status.link != .ready, status.link != .connecting else { return }
        if let id = savedId, let known = central.retrievePeripherals(withIdentifiers: [id]).first {
            connect(known)
        } else {
            found = []
            status.link = .searching
            central.scanForPeripherals(withServices: Self.advertised)
        }
    }

    func choose(_ id: UUID) {
        guard let device = seen[id] else { return }
        status.problem = nil
        connect(device)
    }

    func forget() {
        savedId = nil
        if let peripheral { central.cancelPeripheralConnection(peripheral) }
        peripheral = nil
        dropped()
        status = FlipperStatus()
        start()
    }

    private func connect(_ device: CBPeripheral) {
        central.stopScan()
        peripheral = device
        device.delegate = self
        status.link = .connecting
        status.name = Self.shortName(device.name)
        // Bez limitu czasu: iOS połączy się sam, gdy Flipper znajdzie się w zasięgu.
        central.connect(device)
    }

    private static func shortName(_ name: String?) -> String {
        guard let name else { return "Flipper" }
        return name.hasPrefix("Flipper ") ? String(name.dropFirst(8)) : name
    }

    private func dropped() {
        rpc.write = nil
        rpc.reset()
        appRunning = false
        viewers = []
        tvRunning = false
        clearPlaying()
        status.link = .off
    }

    private func becameReady() {
        guard status.link != .ready, let peripheral else { return }
        savedId = peripheral.identifier
        found = []
        status.problem = nil
        status.link = .ready
        Task {
            try? await rpc.setClock()
            if let version = try? await rpc.firmwareVersion() { status.firmware = version }
            if let space = try? await rpc.storage() {
                status.totalMB = space.total / 1_048_576
                status.freeMB = space.free / 1_048_576
            }
        }
    }

    private func pairingFailed(_ text: String) {
        status.problem = text
        if let peripheral { central.cancelPeripheralConnection(peripheral) }
        peripheral = nil
        savedId = nil
        dropped()
    }

    // MARK: Polecenia

    func run(_ command: Command, from viewer: Viewer) async -> Reply {
        guard command.action == .key || command.action == .tv else { return await perform(command, viewer) }
        // Przyciski muszą trafić do Flippera w kolejności naciśnięć.
        let previous = lastKey
        let task = Task { () -> Reply in
            _ = await previous?.value
            return await perform(command, viewer)
        }
        lastKey = task
        return await task.value
    }

    private func perform(_ command: Command, _ viewer: Viewer) async -> Reply {
        var reply = Reply()
        do {
            switch command.action {
            case .status: start()
            case .list: reply.entries = try await list(command.path)
            case .favorites: reply.entries = try await favorites()
            case .signals: reply.names = try await signals(command.path)
            case .sendOnce: try await sendOnce(command.path, index: command.index)
            case .hold: try await hold(command.path)
            case .stop: await stop()
            case .key: try await key(command.index, long: command.long)
            case .streamOn: try await stream(true, for: viewer)
            case .streamOff: try await stream(false, for: viewer)
            case .alert: try await alert()
            case .unlock: try await unlock()
            case .tvOpen: reply.tv = try await tvOpen()
            case .tv: reply.tv = try await tv(command.text)
            case .tvClose: tvClose()
            }
        } catch {
            reply.error = (error as? FlipperError)?.text ?? error.localizedDescription
        }
        reply.status = status
        return reply
    }

    private func requireReady() throws {
        guard status.link == .ready else { throw FlipperError.notConnected }
    }

    func list(_ path: String) async throws -> [Entry] {
        try requireReady()
        let files: [FlipperFile]
        do {
            files = try await rpc.list(path)
        } catch FlipperError.status(7) {
            return [] // folder jeszcze nie istnieje
        }
        return files
            .filter { !$0.name.hasPrefix(".") }
            .filter { $0.isFolder ? $0.name != "assets" : KeyKind(path: $0.name) != nil }
            .map {
                Entry(name: $0.isFolder ? $0.name : FileParsing.displayName($0.name),
                      path: path + "/" + $0.name,
                      isFolder: $0.isFolder)
            }
            .sorted {
                $0.isFolder != $1.isFolder
                    ? $0.isFolder
                    : $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
    }

    func favorites() async throws -> [Entry] {
        try requireReady()
        do {
            return FileParsing.favorites(try await rpc.read("/ext/favorites.txt"))
        } catch FlipperError.status(7) {
            return []
        }
    }

    func signals(_ path: String) async throws -> [String] {
        try requireReady()
        return FileParsing.signals(try await rpc.read(path))
    }

    /// Jedno wysłanie: sygnał z pilota IR albo około sekundy Sub-GHz.
    func sendOnce(_ path: String, index: Int) async throws {
        let kind = try await open(path)
        do {
            if kind == .infrared {
                do {
                    try await rpc.appPressRelease(index)
                } catch FlipperError.status(let code) where code == 2 || code == 3 {
                    // Starszy firmware nie zna tego polecenia.
                    try await rpc.appPress(index)
                    try await pause(0.3)
                    try await rpc.appRelease()
                }
                try await pause(0.5)
            } else {
                try await rpc.appPress()
                try await pause(1)
            }
        } catch {
            await stop()
            throw error
        }
        await stop()
    }

    /// Nadawanie lub emulacja aż do „Stop”. Sub-GHz kończy się samo po 20 sekundach.
    func hold(_ path: String) async throws {
        let kind = try await open(path)
        guard kind == .subghz else { return }
        do {
            try await rpc.appPress()
        } catch {
            await stop()
            throw error
        }
        autoStop = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            guard !Task.isCancelled else { return }
            self?.autoStop = nil
            await self?.stop()
        }
    }

    func stop() async {
        autoStop?.cancel()
        autoStop = nil
        guard status.link == .ready, let kind = playingKind else { return }
        if kind == .subghz { try? await rpc.appRelease() }
        try? await rpc.appExit()
        for _ in 0..<20 where appRunning { try? await pause(0.1) }
        clearPlaying()
    }

    private func open(_ path: String) async throws -> KeyKind {
        try requireReady()
        guard let kind = KeyKind(path: path) else { throw FlipperError.status(8) }
        if playingKind != nil { await stop() }
        await quitTV()
        beginBackground()
        playingKind = kind
        status.playing = path
        do {
            try await rpc.appStart(kind.flipperApp)
        } catch {
            clearPlaying()
            throw error
        }
        do {
            for _ in 0..<50 where !appRunning { try await pause(0.1) }
            guard appRunning else { throw FlipperError.timeout }
            try await rpc.appLoad(path)
        } catch {
            await stop()
            throw error
        }
        return kind
    }

    private func clearPlaying() {
        autoStop?.cancel()
        autoStop = nil
        playingKind = nil
        status.playing = nil
        endBackground()
    }

    private func pause(_ seconds: Double) async throws {
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    func key(_ key: Int, long: Bool) async throws {
        try requireReady()
        try await rpc.key(key, long: long)
    }

    /// Flipper wysyła obraz, dopóki ogląda go iPhone lub zegarek.
    func stream(_ on: Bool, for viewer: Viewer) async throws {
        try requireReady()
        if on {
            let first = viewers.isEmpty
            viewers.insert(viewer)
            // Ponowny start wymusza nową klatkę dla drugiego odbiorcy.
            if !first { try? await rpc.stream(false) }
            do {
                try await rpc.stream(true)
            } catch {
                viewers.remove(viewer)
                throw error
            }
        } else if viewers.remove(viewer) != nil, viewers.isEmpty {
            try await rpc.stream(false)
        }
    }

    func alert() async throws {
        try requireReady()
        try await rpc.alert()
    }

    func unlock() async throws {
        try requireReady()
        try await rpc.unlock()
    }

    // MARK: Telewizor (aplikacja TV Pilot na Flipperze)

    private static let tvApp = "/ext/apps/Infrared/tv_pilot.fap"
    private static let tvSettings = "/ext/apps_data/tv_pilot/ustawienia.txt"
    private static let tvRemote = "/ext/infrared/TV_Pilot.ir"

    func tvOpen() async throws -> TVInfo {
        try await inTurn {
            try await self.startTV()
            return try await self.readTV()
        }
    }

    /// Wysyła polecenie. Po zmianie marki zwraca nowy opis pilota.
    func tv(_ text: String) async throws -> TVInfo? {
        try await inTurn {
            try await self.startTV()
            do {
                try await self.pressTV(text)
            } catch FlipperError.status(21) {
                // Ktoś zamknął TV Pilot na Flipperze. Otwieramy go jeszcze raz.
                self.tvRunning = false
                try await self.startTV()
                try await self.pressTV(text)
            }
            if text.hasPrefix("czas:"), let minutes = Double(text.dropFirst(5)) {
                self.status.tvOffAt = minutes > 0 ? Date().addingTimeInterval(minutes * 60) : nil
            }
            return text.hasPrefix("marka:") ? try await self.readTV() : nil
        }
    }

    /// Zamyka TV Pilot chwilę po wyjściu z ekranu, żeby szybki powrót nie czekał na start.
    func tvClose() {
        tvClosing?.cancel()
        tvClosing = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            guard !Task.isCancelled, let self else { return }
            // Wyłącznik czasowy odlicza na Flipperze, więc aplikacja musi zostać otwarta.
            if let end = self.status.tvOffAt, end > Date() { return }
            await self.quitTV()
        }
    }

    /// Polecenia idą po kolei, w kolejności naciśnięć.
    private func inTurn<T>(_ work: @escaping @MainActor () async throws -> T) async throws -> T {
        tvClosing?.cancel()
        let previous = tvLast
        let task = Task { @MainActor () async throws -> T in
            await previous?.value
            return try await work()
        }
        tvLast = Task { _ = try? await task.value }
        return try await task.value
    }

    private func startTV() async throws {
        try requireReady()
        if tvRunning && appRunning { return }
        if playingKind != nil { await stop() }
        do {
            try await rpc.appStart(Self.tvApp)
        } catch FlipperError.status(let code) where code == 15 || code == 16 {
            throw FlipperError.explained("Nie mogę uruchomić TV Pilot. Sprawdź, czy plik tv_pilot.fap leży na karcie Flippera w apps/Infrared.")
        }
        for _ in 0..<50 where !appRunning { try await pause(0.1) }
        guard appRunning else { throw FlipperError.timeout }
        tvRunning = true
    }

    private func readTV() async throws -> TVInfo {
        TVInfo(settings: try await rpc.read(Self.tvSettings), remote: try await rpc.read(Self.tvRemote))
    }

    private func pressTV(_ text: String) async throws {
        do {
            do {
                try await rpc.appPressRelease(text)
            } catch FlipperError.status(let code) where code == 2 || code == 3 {
                // Starszy firmware nie zna tego polecenia.
                try await rpc.appPress(text)
                try await rpc.appRelease()
            }
        } catch FlipperError.status(22) {
            throw FlipperError.explained("Flipper nie ma kodu tego przycisku. Naucz go w TV Pilot.")
        }
    }

    private func quitTV() async {
        tvClosing?.cancel()
        guard tvRunning else { return }
        tvRunning = false
        status.tvOffAt = nil
        guard status.link == .ready else { return }
        try? await rpc.appExit()
        for _ in 0..<20 where appRunning { try? await pause(0.1) }
    }

    // MARK: Praca w tle (żeby „Stop” zadziałał przy zablokowanym iPhonie)

    private func beginBackground() {
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask { [weak self] in
            MainActor.assumeIsolated { self?.endBackground() }
        }
    }

    private func endBackground() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}

// CoreBluetooth działa tu na głównej kolejce (queue: nil), stąd assumeIsolated.
extension FlipperEngine: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            switch central.state {
            case .poweredOn:
                status.problem = nil
                start()
            case .poweredOff:
                dropped()
                status.problem = "Włącz Bluetooth na iPhonie"
            case .unauthorized:
                dropped()
                status.problem = "Zezwól na Bluetooth: Ustawienia > Aplikacje > FlipWatch"
            default:
                break
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any], rssi RSSI: NSNumber) {
        MainActor.assumeIsolated {
            guard seen[peripheral.identifier] == nil || !found.contains(where: { $0.id == peripheral.identifier })
            else { return }
            seen[peripheral.identifier] = peripheral
            found.append(Found(id: peripheral.identifier, name: Self.shortName(peripheral.name)))
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            peripheral.discoverServices([Self.serial, Self.battery])
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral,
                                    error: Error?) {
        MainActor.assumeIsolated { lost(peripheral, error) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                                    error: Error?) {
        MainActor.assumeIsolated { lost(peripheral, error) }
    }

    private func lost(_ device: CBPeripheral, _ error: Error?) {
        guard device.identifier == peripheral?.identifier else { return }
        if (error as? CBError)?.code == .peerRemovedPairingInformation {
            pairingFailed("Flipper zapomniał tego iPhone’a. W Ustawieniach > Bluetooth usuń Flippera i połącz ponownie.")
            return
        }
        let wasPaired = savedId == device.identifier
        dropped()
        if wasPaired {
            connect(device)
        } else {
            peripheral = nil
            status.problem = "Parowanie nie powiodło się. Wybierz Flippera jeszcze raz i wpisz kod z jego ekranu."
        }
    }
}

extension FlipperEngine: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            peripheral.services?.forEach { peripheral.discoverCharacteristics(nil, for: $0) }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService,
                                error: Error?) {
        MainActor.assumeIsolated {
            let all = service.characteristics ?? []
            func find(_ id: CBUUID) -> CBCharacteristic? { all.first { $0.uuid == id } }

            if service.uuid == Self.battery, let level = find(Self.batteryLevel) {
                peripheral.setNotifyValue(true, for: level)
                peripheral.readValue(for: level)
            }
            if service.uuid == Self.serial, let input = find(Self.serialRead),
               let output = find(Self.serialWrite), let flow = find(Self.flowControl) {
                rpc.maxChunk = peripheral.maximumWriteValueLength(for: .withoutResponse)
                rpc.write = { [weak peripheral] data in
                    peripheral?.writeValue(data, for: output, type: .withResponse)
                }
                // Pierwszy dostęp do tych pól wywołuje okno parowania.
                peripheral.setNotifyValue(true, for: input)
                peripheral.setNotifyValue(true, for: flow)
                peripheral.readValue(for: flow)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic,
                                error: Error?) {
        MainActor.assumeIsolated {
            if let code = (error as? CBATTError)?.code,
               code == .insufficientEncryption || code == .insufficientAuthentication {
                pairingFailed("Parowanie nie powiodło się. Wybierz Flippera jeszcze raz i wpisz kod z jego ekranu.")
                return
            }
            guard error == nil, let data = characteristic.value else { return }
            switch characteristic.uuid {
            case Self.serialRead:
                rpc.receive(data)
            case Self.flowControl:
                guard data.count >= 4 else { return }
                rpc.setFreeSpace(data.prefix(4).reduce(0) { $0 << 8 | Int($1) })
                becameReady()
            case Self.batteryLevel:
                status.battery = Int(data.first ?? 0)
            default:
                break
            }
        }
    }
}
