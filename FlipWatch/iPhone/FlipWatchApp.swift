import SwiftUI

@MainActor
final class AppModel {
    static let shared = AppModel()
    let engine = FlipperEngine()
    let relay: WatchRelay
    let link: LocalLink

    private init() {
        relay = WatchRelay(engine: engine)
        link = LocalLink(engine: engine)
    }
}

/// Dzięki temu połączenie rusza także wtedy, gdy aplikację budzi zegarek.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        _ = AppModel.shared
        return true
    }
}

@main
@MainActor
struct FlipWatchApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup {
            RootView(engine: AppModel.shared.engine)
                .environmentObject(AppModel.shared.link)
                .tint(.orange)
        }
    }
}

struct RootView: View {
    let engine: FlipperEngine
    @EnvironmentObject private var link: FlipperLink

    private var showsError: Binding<Bool> {
        Binding(get: { link.error != nil }, set: { if !$0 { link.error = nil } })
    }

    var body: some View {
        content
            .alert("Nie udało się", isPresented: showsError) {
                Button("OK") { link.error = nil }
            } message: {
                Text(link.error ?? "")
            }
    }

    @ViewBuilder private var content: some View {
        #if DEBUG
        if let page = Demo.page { page } else { tabs }
        #else
        tabs
        #endif
    }

    private var tabs: some View {
        TabView {
            DeviceView(engine: engine)
                .tabItem { Label("Flipper", systemImage: "dot.radiowaves.left.and.right") }
            NavigationStack {
                if link.status.link == .ready { TVView() } else { NotConnectedView().navigationTitle("Telewizor") }
            }
            .tabItem { Label("Telewizor", systemImage: "tv") }
            NavigationStack { ArchiveView() }
                .tabItem { Label("Archiwum", systemImage: "folder") }
            NavigationStack {
                if link.status.link == .ready { RemoteView() } else { NotConnectedView().navigationTitle("Pilot") }
            }
            .tabItem { Label("Pilot", systemImage: "gamecontroller") }
        }
    }
}

struct NotConnectedView: View {
    var body: some View {
        VStack(spacing: 8) {
            Text("Flipper nie jest połączony").font(.headline)
            Text("Połącz go w zakładce Flipper.").foregroundStyle(.secondary)
        }
    }
}

struct ArchiveView: View {
    @EnvironmentObject private var link: FlipperLink

    var body: some View {
        Group {
            if link.status.link == .ready {
                List {
                    NavigationLink { FilesView(title: "Ulubione", path: nil) } label: {
                        Label("Ulubione", systemImage: "star")
                    }
                    ForEach(KeyKind.allCases) { kind in
                        NavigationLink { FilesView(title: kind.title, path: kind.folder) } label: {
                            Label(kind.title, systemImage: kind.symbol)
                        }
                    }
                }
            } else {
                NotConnectedView()
            }
        }
        .navigationTitle("Archiwum")
    }
}

/// Parowanie i stan Flippera.
struct DeviceView: View {
    @ObservedObject var engine: FlipperEngine
    @EnvironmentObject private var link: FlipperLink

    var body: some View {
        NavigationStack {
            List {
                if let problem = link.status.problem {
                    Section {
                        Label(problem, systemImage: "exclamationmark.triangle")
                    }
                }
                switch link.status.link {
                case .ready: connected
                case .connecting: connecting
                case .searching, .off: searching
                }
            }
            .navigationTitle("FlipWatch")
        }
    }

    @ViewBuilder private var connected: some View {
        Section {
            LabeledContent("Flipper", value: link.status.name)
            LabeledContent("Bateria", value: "\(link.status.battery)%")
            if !link.status.firmware.isEmpty {
                LabeledContent("Firmware", value: link.status.firmware)
            }
            if link.status.totalMB > 0 {
                LabeledContent("Wolne na karcie", value: "\(link.status.freeMB) z \(link.status.totalMB) MB")
            }
        } footer: {
            Text("Zegarek łączy się przez tego iPhone’a. Może leżeć w kieszeni, ale nie zamykaj aplikacji przez przesunięcie w górę.")
        }
        Section {
            Button("Znajdź Flippera (dźwięk)") { Task { await link.send(Command(action: .alert)) } }
            Button("Odblokuj ekran") { Task { await link.send(Command(action: .unlock)) } }
            Button("Odłącz tego Flippera", role: .destructive) { engine.forget() }
        }
    }

    @ViewBuilder private var connecting: some View {
        Section {
            HStack(spacing: 12) {
                ProgressView()
                Text("Łączę z \(link.status.name)")
            }
            Button("Wybierz innego Flippera") { engine.forget() }
        } footer: {
            Text("Włącz Bluetooth na Flipperze i zamknij oficjalną aplikację Flippera. Przy pierwszym połączeniu wpisz kod z ekranu Flippera.")
        }
    }

    @ViewBuilder private var searching: some View {
        Section {
            ForEach(engine.found) { device in
                Button(device.name) { engine.choose(device.id) }
            }
            if link.status.link == .searching {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Szukam Flippera")
                }
            } else {
                Button("Szukaj Flippera") { engine.start() }
            }
        } footer: {
            Text("Na Flipperze: Settings > Bluetooth > ON. Zamknij też oficjalną aplikację Flippera, bo obie naraz będą sobie przeszkadzać.")
        }
    }
}
