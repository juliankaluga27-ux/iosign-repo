import SwiftUI

@main
@MainActor
struct FlipWatchWatchApp: App {
    @StateObject private var link = FlipperLink()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(link)
                .tint(.orange)
        }
    }
}

struct RootView: View {
    var body: some View {
        #if DEBUG
        if let page = Demo.page { page } else { HomeView() }
        #else
        HomeView()
        #endif
    }
}

struct HomeView: View {
    @EnvironmentObject private var link: FlipperLink

    private var showsError: Binding<Bool> {
        Binding(get: { link.error != nil }, set: { if !$0 { link.error = nil } })
    }

    var body: some View {
        NavigationStack {
            List {
                NavigationLink { DeviceView() } label: { StatusRow() }
                if link.status.link == .ready {
                    NavigationLink { TVView() } label: {
                        Label("Telewizor", systemImage: "tv")
                    }
                    NavigationLink { RemoteView() } label: {
                        Label("Pilot", systemImage: "gamecontroller")
                    }
                    NavigationLink { FilesView(title: "Ulubione", path: nil) } label: {
                        Label("Ulubione", systemImage: "star")
                    }
                    ForEach(KeyKind.allCases) { kind in
                        NavigationLink { FilesView(title: kind.title, path: kind.folder) } label: {
                            Label(kind.title, systemImage: kind.symbol)
                        }
                    }
                }
            }
            .navigationTitle("FlipWatch")
        }
        .alert("Nie udało się", isPresented: showsError) {
            Button("OK") { link.error = nil }
        } message: {
            Text(link.error ?? "")
        }
    }
}

struct StatusRow: View {
    @EnvironmentObject private var link: FlipperLink

    private var detail: String {
        if let problem = link.status.problem { return problem }
        if !link.reachable { return "Otwórz FlipWatch na iPhonie" }
        switch link.status.link {
        case .ready: return "Połączony, bateria \(link.status.battery)%"
        case .connecting: return "Łączę"
        case .searching: return "Wybierz Flippera na iPhonie"
        case .off: return "Niepołączony"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(link.status.name.isEmpty ? "Flipper" : link.status.name).font(.headline)
            Text(detail)
                .font(.footnote)
                .foregroundStyle(link.status.link == .ready ? Color.green : Color.secondary)
        }
    }
}

struct DeviceView: View {
    @EnvironmentObject private var link: FlipperLink

    var body: some View {
        List {
            StatusRow()
            if link.status.link == .ready {
                Button {
                    Task { await link.send(Command(action: .alert)) }
                } label: {
                    Label("Znajdź Flippera", systemImage: "bell")
                }
                Button {
                    Task { await link.send(Command(action: .unlock)) }
                } label: {
                    Label("Odblokuj ekran", systemImage: "lock.open")
                }
                if !link.status.firmware.isEmpty {
                    LabeledContent("Firmware", value: link.status.firmware)
                }
                if link.status.totalMB > 0 {
                    LabeledContent("Wolne", value: "\(link.status.freeMB) MB")
                }
            } else {
                Button {
                    Task { await link.send(Command(action: .status)) }
                } label: {
                    Label("Połącz ponownie", systemImage: "arrow.clockwise")
                }
            }
        }
        .navigationTitle("Flipper")
    }
}
