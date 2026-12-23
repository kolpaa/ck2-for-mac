// swiftc -whole-module-optimization preview/Glyphs.swift tests/glyphs.swift -o /tmp/glyphs && /tmp/glyphs
import AppKit

@main
struct GlyphTests {
    static func main() throws {
        let path = URL(fileURLWithPath: "mod/ck2_cleartext_2x/gfx/fonts", isDirectory: true)
        let glyphs = try Glyphs(directory: path)
        // Sum of alpha and vertical moment of G measured directly from each TGA.
        // This verifies the layer, texture orientation and offsets independently.
        for (size, width, lo, hi) in [
            (18, 89, (10887, 73135), (38118, 580221)),
            (22, 94, (12944, 119053), (46523, 950053)),
            (36, 169, (27657, 432248), (107437, 3529041))
        ] {
            let font = "vic_\(size)"
            precondition(glyphs.width("Duke William II", font: font) == CGFloat(width))
            for scale in [1.0, 1.05, 1.25, 1.5, 1.75, 2, 2.5, 3] {
                let image = glyphs.image(" G ", font: font, scale: scale, color: .white)
                precondition(image.height == Int((Double(size) * scale).rounded()))
                let bytes = image.dataProvider!.data!
                let p = CFDataGetBytePtr(bytes)!
                var total = 0, moment = 0
                for y in 0..<image.height {
                    for x in 0..<image.width {
                        let i = y * image.bytesPerRow + x * 4
                        let alpha = Int(p[i + 3])
                        precondition(p[i] == p[i + 1] && p[i] == p[i + 2] && p[i] == p[i + 3])
                        if x == 0 || x == image.width - 1 { precondition(alpha == 0) }
                        total += alpha
                        moment += alpha * y
                    }
                }
                if scale == 1 { precondition((total, moment) == lo) }
                if scale == 2 { precondition((total, moment) == hi) }
                if scale > 1 {
                    let ratio = Double(total) * 4 / (Double(hi.0) * scale * scale)
                    precondition(abs(ratio - 1) < 0.02, "\(font) at \(scale)×, coverage \(ratio)")
                }
            }
        }
        let red = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 0.5)
        let line = glyphs.image("Játék León", font: "vic_36", scale: 2, color: red)
        let rgba = glyphBytes(line)
        precondition(rgba.max() == 128 && rgba[0] == 0)
        for i in stride(from: 0, to: rgba.count, by: 4) {
            precondition(rgba[i] == rgba[i + 3] && rgba[i + 1] == 0 && rgba[i + 2] == 0)
        }
        let empty = glyphs.image("", font: "vic_18", scale: 1, color: .black)
        precondition(glyphBytes(empty).allSatisfy { $0 == 0 })
        print("OK — ClearText bitmap metrics, layers, scaled coverage and colour")
    }

    static func glyphBytes(_ image: CGImage) -> Data {
        image.dataProvider!.data! as Data
    }
}
