import CoreGraphics
import Foundation
#if os(watchOS)
import WatchKit
#else
import UIKit
#endif

@MainActor
enum Haptic {
    case click, success, failure

    func play() {
        #if os(watchOS)
        switch self {
        case .click: WKInterfaceDevice.current().play(.click)
        case .success: WKInterfaceDevice.current().play(.success)
        case .failure: WKInterfaceDevice.current().play(.failure)
        }
        #else
        switch self {
        case .click: UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .success: UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .failure: UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
        #endif
    }
}

extension ScreenBitmap {
    var image: CGImage? {
        var rgba = [UInt8]()
        rgba.reserveCapacity(pixels.count * 4)
        for dark in pixels {
            rgba += dark ? [0, 0, 0, 255] : [255, 140, 40, 255]
        }
        guard let provider = CGDataProvider(data: Data(rgba) as CFData) else { return nil }
        return CGImage(
            width: width, height: height,
            bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
