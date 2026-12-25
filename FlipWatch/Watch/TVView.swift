import SwiftUI

/// Pilot telewizora: Flipper nadaje podczerwień, zegarek steruje.
/// Na pierwszej stronie koronka zmienia głośność.
struct TVView: View {
    @EnvironmentObject private var link: FlipperLink
    @State private var info: TVInfo?
    @State private var failed = false
    @State private var page = TVView.firstPage
    @State private var crown = 0.0
    @State private var lastStep = 0
    @State private var pendingVolume = 0
    @State private var sendingVolume = false

    var body: some View {
        content
            .navigationTitle(info.map { TVBrand.name($0.brand) } ?? "Telewizor")
            .task { if info == nil { await load(Command(action: .tvOpen)) } }
            .onDisappear { Task { await link.send(Command(action: .tvClose)) } }
    }

    private static var firstPage: Int {
        #if DEBUG
        return Demo.tvPage
        #else
        return 0
        #endif
    }

    @ViewBuilder private var content: some View {
        if let info {
            TabView(selection: $page) {
                main(info).tag(0)
                TVNavigation(info: info, press: press).tag(1)
                TVDigits(info: info, press: press).tag(2)
                more(info).tag(3)
            }
            .tabViewStyle(.page)
        } else if failed {
            Button("Spróbuj ponownie") { Task { await load(Command(action: .tvOpen)) } }
        } else {
            ProgressView()
        }
    }

    private func main(_ info: TVInfo) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                TVButton(key: .power, info: info, press: press).tint(.red)
                TVButton(key: .mute, info: info, press: press)
            }
            HStack(spacing: 6) {
                TVButton(key: .volumeDown, info: info, press: press)
                TVButton(key: .volumeUp, info: info, press: press)
            }
            HStack(spacing: 6) {
                TVButton(key: .channelDown, info: info, press: press)
                Text("Kanał").font(.footnote)
                TVButton(key: .channelUp, info: info, press: press)
            }
        }
        .focusable()
        .digitalCrownRotation($crown, from: -10_000, through: 10_000, by: 1,
                              sensitivity: .low, isContinuous: true, isHapticFeedbackEnabled: true)
        .onChange(of: crown) { value in turned(value) }
    }

    private func more(_ info: TVInfo) -> some View {
        List {
            ForEach(TVKey.extra.filter { info.has($0.rawValue) }) { key in
                Button { press(key.rawValue) } label: { Label(key.title, systemImage: key.symbol) }
            }
            ForEach(info.macros, id: \.self) { number in
                Button { press("makro:\(number)") } label: {
                    Label("Makro \(number)", systemImage: "wand.and.stars")
                }
            }
            NavigationLink { TVTimerView() } label: {
                Label("Wyłącznik czasowy", systemImage: "timer")
            }
            NavigationLink { brands(info) } label: {
                Label("Marka: \(TVBrand.name(info.brand))", systemImage: "tv")
            }
        }
    }

    private func brands(_ info: TVInfo) -> some View {
        List {
            ForEach(TVBrand.all) { brand in
                Button {
                    Task { await load(Command(action: .tv, text: "marka:\(brand.id)")) }
                } label: {
                    Label(brand.name, systemImage: brand.id == info.brand ? "checkmark" : "tv")
                }
            }
        }
        .navigationTitle("Marka")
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

    /// Koronka kręci się szybciej, niż Flipper nadaje, więc kroki się sumują.
    private func turned(_ value: Double) {
        let step = Int(value.rounded())
        let change = step - lastStep
        lastStep = step
        // Skok przez koniec zakresu koronki to nie jest obrót.
        guard change != 0, abs(change) < 1000 else { return }
        pendingVolume = max(-6, min(6, pendingVolume + change))
        guard !sendingVolume else { return }
        sendingVolume = true
        Task {
            while pendingVolume != 0 {
                let louder = pendingVolume > 0
                pendingVolume += louder ? -1 : 1
                let key: TVKey = louder ? .volumeUp : .volumeDown
                if await link.send(Command(action: .tv, text: key.rawValue)) == nil { pendingVolume = 0 }
            }
            sendingVolume = false
        }
    }
}

struct TVTimerView: View {
    @EnvironmentObject private var link: FlipperLink

    var body: some View {
        List {
            if let end = link.status.tvOffAt, end > Date() {
                Text("TV wyłączy się o \(end.formatted(date: .omitted, time: .shortened)). Zostaw Flippera skierowanego na telewizor.")
                    .font(.footnote)
                Button("Anuluj") { set(0) }
            }
            ForEach([15, 30, 45, 60, 90, 120], id: \.self) { minutes in
                Button("za \(minutes) minut") { set(minutes) }
            }
        }
        .navigationTitle("Wyłącz TV")
    }

    private func set(_ minutes: Int) {
        Task { await link.send(Command(action: .tv, text: "czas:\(minutes)")) }
    }
}
