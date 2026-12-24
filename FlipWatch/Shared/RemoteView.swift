import SwiftUI

/// Podgląd ekranu Flippera i jego przyciski. Przytrzymanie = długie naciśnięcie.
struct RemoteView: View {
    @EnvironmentObject private var link: FlipperLink
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        layout
            .navigationTitle("Pilot")
            .navigationBarTitleDisplayMode(.inline)
            .task(id: scenePhase) {
                if scenePhase == .active {
                    await link.send(Command(action: .streamOn))
                } else if scenePhase == .background {
                    await link.send(Command(action: .streamOff))
                }
            }
            .onDisappear {
                link.clearScreen()
                Task { await link.send(Command(action: .streamOff)) }
            }
    }

    #if os(watchOS)
    private let keyHeight: CGFloat = 38
    private let symbolSize: CGFloat = 17

    private var layout: some View {
        VStack(spacing: 4) {
            screen
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 4) {
                key(.back, "arrow.uturn.backward", "Wstecz")
                key(.up, "chevron.up", "W górę")
                key(.ok, "circle.fill", "OK")
            }
            HStack(spacing: 4) {
                key(.left, "chevron.left", "W lewo")
                key(.down, "chevron.down", "W dół")
                key(.right, "chevron.right", "W prawo")
            }
        }
        .padding(.horizontal, 4)
    }
    #else
    private let keyHeight: CGFloat = 76
    private let symbolSize: CGFloat = 26

    private var layout: some View {
        VStack(spacing: 10) {
            screen
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 10) {
                Color.clear.frame(height: keyHeight)
                key(.up, "chevron.up", "W górę")
                Color.clear.frame(height: keyHeight)
            }
            HStack(spacing: 10) {
                key(.left, "chevron.left", "W lewo")
                key(.ok, "circle.fill", "OK")
                key(.right, "chevron.right", "W prawo")
            }
            HStack(spacing: 10) {
                Color.clear.frame(height: keyHeight)
                key(.down, "chevron.down", "W dół")
                key(.back, "arrow.uturn.backward", "Wstecz")
            }
        }
        .padding(16)
        .toolbar {
            Button {
                Task { await link.send(Command(action: .unlock)) }
            } label: {
                Label("Odblokuj ekran", systemImage: "lock.open")
            }
        }
    }
    #endif

    @ViewBuilder private var screen: some View {
        if let image = link.screen {
            Image(decorative: image, scale: 1)
                .resizable()
                .interpolation(.none)
                .aspectRatio(contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 4))
        } else {
            ProgressView()
        }
    }

    private func key(_ key: FlipperKey, _ symbol: String, _ label: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: symbolSize, weight: .semibold))
            .foregroundStyle(key == .ok ? Color.black : Color.primary)
            .frame(maxWidth: .infinity)
            .frame(height: keyHeight)
            .background(key == .ok ? Color.orange : Color.primary.opacity(0.14),
                        in: RoundedRectangle(cornerRadius: keyHeight / 4))
            .contentShape(Rectangle())
            .onTapGesture { link.press(key) }
            .onLongPressGesture(minimumDuration: 0.4) { link.press(key, long: true) }
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { link.press(key) }
    }
}
