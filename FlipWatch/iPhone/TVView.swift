import SwiftUI

/// Pilot telewizora na iPhonie. Podczerwień nadaje Flipper.
struct TVView: View {
    @EnvironmentObject private var link: FlipperLink
    @State private var info: TVInfo?
    @State private var failed = false

    private var brand: Binding<String> {
        Binding(get: { info?.brand ?? "" }, set: { id in
            Task { await load(Command(action: .tv, text: "marka:\(id)")) }
        })
    }

    var body: some View {
        List {
            if let info {
                remote(info)
            } else if failed {
                Section {
                    Button("Spróbuj ponownie") { Task { await load(Command(action: .tvOpen)) } }
                } footer: {
                    Text("Potrzebna jest aplikacja TV Pilot na Flipperze. Inne aplikacje na nim muszą być zamknięte.")
                }
            } else {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Uruchamiam TV Pilot")
                }
            }
        }
        .navigationTitle(info.map { TVBrand.name($0.brand) } ?? "Telewizor")
        .task { if info == nil { await load(Command(action: .tvOpen)) } }
        .onDisappear { Task { await link.send(Command(action: .tvClose)) } }
    }

    @ViewBuilder private func remote(_ info: TVInfo) -> some View {
        Section {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    TVButton(key: .power, info: info, press: press).tint(.red)
                    TVButton(key: .mute, info: info, press: press)
                    TVButton(key: .source, info: info, press: press)
                }
                HStack(spacing: 10) {
                    TVButton(key: .volumeDown, info: info, press: press)
                    Text("Głośność").font(.footnote)
                    TVButton(key: .volumeUp, info: info, press: press)
                }
                HStack(spacing: 10) {
                    TVButton(key: .channelDown, info: info, press: press)
                    Text("Kanał").font(.footnote)
                    TVButton(key: .channelUp, info: info, press: press)
                }
            }
            .buttonStyle(.bordered)
        }
        Section {
            TVNavigation(info: info, press: press).buttonStyle(.bordered)
        }
        Section {
            TVDigits(info: info, press: press).buttonStyle(.bordered)
        }
        Section {
            ForEach(TVKey.extra.filter { info.has($0.rawValue) && $0 != .source }) { key in
                Button { press(key.rawValue) } label: { Label(key.title, systemImage: key.symbol) }
            }
            ForEach(info.macros, id: \.self) { number in
                Button { press("makro:\(number)") } label: {
                    Label("Makro \(number)", systemImage: "wand.and.stars")
                }
            }
        }
        Section {
            Picker("Marka", selection: brand) {
                ForEach(TVBrand.all) { Text($0.name).tag($0.id) }
            }
            ForEach([30, 60, 90], id: \.self) { minutes in
                Button("Wyłącz TV za \(minutes) minut") { press("czas:\(minutes)") }
            }
            if let end = link.status.tvOffAt, end > Date() {
                Button("Anuluj wyłączenie o \(end.formatted(date: .omitted, time: .shortened))") { press("czas:0") }
            }
        } footer: {
            Text("Skieruj górę Flippera na telewizor. Szare przyciski nie mają kodu. Możesz ich nauczyć na Flipperze w TV Pilot > Nauka przycisków.")
        }
    }

    private func load(_ command: Command) async {
        failed = false
        if let reply = await link.send(command) {
            info = reply.tv ?? info
        } else {
            failed = info == nil
        }
    }

    private func press(_ text: String) {
        Haptic.click.play()
        Task { await link.send(Command(action: .tv, text: text)) }
    }
}
