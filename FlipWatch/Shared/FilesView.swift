import SwiftUI

/// Zawartość folderu na karcie SD albo ulubione (path == nil).
struct FilesView: View {
    @EnvironmentObject private var link: FlipperLink
    let title: String
    let path: String?

    @State private var entries: [Entry]?
    @State private var failed = false

    var body: some View {
        List {
            if let entries {
                if entries.isEmpty {
                    Text(path == nil ? "Brak ulubionych na Flipperze" : "Folder jest pusty")
                        .foregroundStyle(.secondary)
                }
                ForEach(entries) { entry in
                    NavigationLink {
                        if entry.isFolder {
                            FilesView(title: entry.name, path: entry.path)
                        } else {
                            KeyView(entry: entry)
                        }
                    } label: {
                        Label(entry.name, systemImage: entry.isFolder ? "folder" : entry.kind?.symbol ?? "doc")
                    }
                }
            } else if failed {
                Button("Spróbuj ponownie") { Task { await load() } }
            } else {
                ProgressView()
            }
        }
        .navigationTitle(title)
        .task { if entries == nil { await load() } }
    }

    private func load() async {
        failed = false
        let command = path.map { Command(action: .list, path: $0) } ?? Command(action: .favorites)
        entries = await link.send(command)?.entries
        failed = entries == nil
    }
}

/// Jeden zapisany klucz: wysyłanie, emulacja albo przyciski pilota IR.
struct KeyView: View {
    @EnvironmentObject private var link: FlipperLink
    let entry: Entry

    @State private var signals: [String]?
    @State private var failed = false
    @State private var busy = false

    private var isPlaying: Bool { link.status.playing == entry.path }

    var body: some View {
        List {
            switch entry.kind {
            case .infrared: infrared
            case .subghz: subghz
            default: emulation
            }
        }
        .navigationTitle(entry.name)
        .task {
            if entry.kind == .infrared, signals == nil { await loadSignals() }
        }
        .onDisappear {
            if isPlaying || busy { Task { await link.send(Command(action: .stop)) } }
        }
    }

    @ViewBuilder private var infrared: some View {
        if let signals {
            if signals.isEmpty { Text("Brak przycisków w tym pilocie").foregroundStyle(.secondary) }
            ForEach(Array(signals.enumerated()), id: \.offset) { index, name in
                Button(name) { run(.sendOnce, index: index) }
                    .disabled(busy)
            }
        } else if failed {
            Button("Spróbuj ponownie") { Task { await loadSignals() } }
        } else {
            ProgressView()
        }
    }

    @ViewBuilder private var subghz: some View {
        if isPlaying && !busy {
            stopButton
            Text("Nadaję. Wyłączy się samo po 20 sekundach.").font(.footnote)
        } else {
            Button { run(.sendOnce) } label: {
                Label(busy ? "Wysyłam" : "Wyślij", systemImage: "paperplane")
            }
            .disabled(busy)
            Button { run(.hold) } label: {
                Label("Nadawaj ciągle", systemImage: "dot.radiowaves.left.and.right")
            }
            .disabled(busy)
        }
    }

    @ViewBuilder private var emulation: some View {
        if isPlaying && !busy {
            stopButton
            Text("Przyłóż Flippera do czytnika.").font(.footnote)
        } else {
            Button { run(.hold) } label: {
                Label(busy ? "Uruchamiam" : "Emuluj", systemImage: "play")
            }
            .disabled(busy)
        }
    }

    private var stopButton: some View {
        Button(role: .destructive) {
            Task { await link.send(Command(action: .stop)) }
        } label: {
            Label("Stop", systemImage: "stop.fill")
        }
    }

    private func run(_ action: Command.Action, index: Int = 0) {
        busy = true
        Task {
            let reply = await link.send(Command(action: action, path: entry.path, index: index))
            (reply == nil ? Haptic.failure : .success).play()
            busy = false
        }
    }

    private func loadSignals() async {
        failed = false
        signals = await link.send(Command(action: .signals, path: entry.path))?.names
        failed = signals == nil
    }
}
