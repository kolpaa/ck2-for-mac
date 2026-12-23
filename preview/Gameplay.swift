import CoreGraphics
import Foundation
import ImageIO

/// Static Normandy view. The camera is independent of the UI scale.
/// All positions below use CK2 logical pixels measured from the top left.
struct Gameplay {
    let map: CGImage
    private let ruler: CGImage
    private let portrait: CGImage
    private let status: CGImage
    private let minimap: CGImage
    private let alerts: [CGImage]
    static let characterSize = CGSize(width: 550, height: 768)

    init(folder: URL) throws {
        func sample(_ name: String) throws -> CGImage {
            let url = folder.appendingPathComponent(name)
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0,
                        [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else {
                throw PreviewError(message: "Cannot load \(name). Reinstall the preview.")
            }
            return image
        }
        map = try sample("normandy.jpg")
        ruler = try sample("ruler.png")
        portrait = try sample("portrait.png")
        status = try sample("status.png")
        minimap = try sample("minimap.png")
        let strip = try sample("alerts.png")
        alerts = (0..<7).compactMap { strip.cropping(to: CGRect(x: 108*$0, y: 0, width: 108, height: 108)) }
    }

    struct Layer {
        let image: CGImage
        let frame: CGRect

        // Screenshots were captured at UI Scale 2.0.
        init(_ image: CGImage, x: CGFloat = 0, y: CGFloat = 0) {
            self.image = image
            frame = CGRect(x: x, y: y, width: CGFloat(image.width)/2, height: CGFloat(image.height)/2)
        }
    }

    func layers(in space: CGSize, showCharacter: Bool) -> [Layer] {
        let left = Layer(showCharacter ? ruler : portrait)
        let top = Layer(status, x: space.width - CGFloat(status.width)/2)
        let bottom = Layer(minimap, x: space.width - CGFloat(minimap.width)/2,
                           y: space.height - CGFloat(minimap.height)/2)
        var layers = [left, top, bottom]
        // alerts.gui places notifications at (552, 0), 54 apart in both directions.
        let columns = Int((top.frame.minX - 552) / 54)
        guard columns > 0 else { return layers }
        for (index, alert) in alerts.enumerated() {
            layers.append(Layer(alert, x: 552 + 54 * CGFloat(index % columns),
                                y: 54 * CGFloat(index / columns)))
        }
        return layers
    }
}
