import CoreGraphics
import Foundation
import IOKit.graphics

struct Resolution: Hashable {
    let width: Int
    let height: Int

    private static func modes(on screen: CGDirectDisplayID) -> [CGDisplayMode] {
        let options = [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
        let modes = CGDisplayCopyAllDisplayModes(screen, options) as? [CGDisplayMode] ?? []
        return modes.filter { $0.isUsableForDesktopGUI() }
    }

    static func available() -> [Resolution] {
        // CK2 lists mode dimensions, not the backing surfaces of scaled desktops.
        // A 1800 × 1125 Retina desktop, for example, renders into 3600 × 2250.
        let sizes = modes(on: CGMainDisplayID()).map { Resolution(width: $0.width, height: $0.height) }
        return Set(sizes).filter { $0.width >= 1024 && $0.height >= 720 }
            .sorted { ($0.width, $0.height) > ($1.width, $1.height) }
    }

    static var native: Resolution {
        let screen = CGMainDisplayID()
        let modes = modes(on: screen)
        // Here we do need the actual pixel count, even for the HiDPI mode.
        let mode = modes.first { $0.ioFlags & UInt32(kDisplayModeNativeFlag) != 0 }
            ?? modes.first { $0.ioFlags & UInt32(kDisplayModeDefaultFlag) != 0 }
            ?? CGDisplayCopyDisplayMode(screen)
        return Resolution(width: mode?.pixelWidth ?? CGDisplayPixelsWide(screen),
                          height: mode?.pixelHeight ?? CGDisplayPixelsHigh(screen))
    }

    var suggestedScale: Double {
        // Keep the guide's presets. For other screens aim for about 900 logical
        // rows, leaving at least 1280 × 800 for large windows whenever possible.
        switch (width, height) {
        case (1800, 1125), (1920, 1080): return 1.25
        case (1920, 1200): return 1.5
        case (2560, 1440), (2560, 1600): return 1.75
        case (3024, 1964): return 2
        case (3840, 2160): return 2.5
        default:
            let target = (Double(height) / 900 * 20).rounded()
            let fit = min(width / 64, height / 40) // 0.05 steps
            return max(1, min(3, Double(fit) / 20, target / 20))
        }
    }
}
