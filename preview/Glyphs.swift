import AppKit

/// Text samples use the same bitmap metrics and both coverage layers as ClearText.
final class Glyphs {
    private struct Letter {
        let x, y, w, h, dx, dy, advance: Int
    }

    private struct Font {
        let height: Int
        let atlas: [UInt8]
        let rows: Int
        var letters = [UInt32: Letter]()

        init(_ url: URL) throws {
            let metrics = try String(contentsOf: url.appendingPathExtension("fnt"), encoding: .utf8)
            atlas = [UInt8](try Data(contentsOf: url.appendingPathExtension("tga")))
            // Our TGAs have no palette, ID or compression. Rows are bottom-up BGRA.
            let badFile = CocoaError(.fileReadCorruptFile)
            guard atlas.count >= 18, atlas.prefix(3) == [0, 0, 2],
                  atlas[12] == 0, atlas[13] == 4, atlas[16] == 32, atlas[17] == 8 else { throw badFile }
            rows = Int(atlas[14]) + 256 * Int(atlas[15])
            guard (1...1024).contains(rows), atlas.count >= 18 + rows * 1024 * 4 else { throw badFile }

            var lineHeight = 0
            for line in metrics.split(whereSeparator: \.isNewline) {
                var fields = [Substring: Int]()
                for part in line.split(separator: " ") {
                    let pair = part.split(separator: "=")
                    if pair.count == 2 { fields[pair[0]] = Int(pair[1]) }
                }
                if line.hasPrefix("common ") {
                    guard fields["scaleW"] == 1024, fields["scaleH"] == rows else { throw badFile }
                    lineHeight = fields["lineHeight"] ?? 0
                } else if line.hasPrefix("char ") {
                    guard let id = fields["id"].flatMap(UInt32.init(exactly:)),
                          let x = fields["x"], let y = fields["y"],
                          let w = fields["width"], let h = fields["height"],
                          let dx = fields["xoffset"], let dy = fields["yoffset"],
                          let advance = fields["xadvance"],
                          (0...256).contains(x), (0...rows/2).contains(y),
                          (0...256-x).contains(w), (0...rows/2-y).contains(h),
                          (-64...64).contains(dx), (-64...64).contains(dy),
                          (1...64).contains(advance) else { throw badFile }
                    letters[id] = Letter(x: x, y: y, w: w, h: h, dx: dx, dy: dy, advance: advance)
                }
            }
            height = lineHeight
            guard (1...64).contains(height), (32...126).allSatisfy({ letters[$0] != nil }) else { throw badFile }
        }

        func line(_ text: String) -> [Letter] {
            text.unicodeScalars.map { letters[$0.value] ?? letters[63]! }
        }
    }

    private var fonts = [String: Font]()

    init(directory: URL) throws {
        for name in ["vic_18", "vic_22", "vic_36"] {
            fonts[name] = try Font(directory.appendingPathComponent(name))
        }
    }

    func width(_ text: String, font: String) -> CGFloat {
        let face = fonts[font] ?? fonts["vic_18"]!
        return CGFloat(face.line(text).reduce(0) { $0 + $1.advance })
    }

    func image(_ text: String, font: String, scale: Double, color: NSColor) -> CGImage {
        let face = fonts[font] ?? fonts["vic_18"]!
        let glyphs = face.line(text)
        let density = scale > 1 ? 2 : 1
        let left = max(0, -(glyphs.first?.dx ?? 0))
        let right = glyphs.last.map { max(0, $0.dx + $0.w - $0.advance) } ?? 0
        let length = max(1, glyphs.reduce(left + right) { $0 + $1.advance })
        let w = density * length, h = density * face.height
        var mask = [UInt8](repeating: 0, count: w * h)
        var pen = left
        for g in glyphs {
            let x = (pen + g.dx) * density
            let y = min(face.height, max(g.dy, 0)) * density
            let u = (density == 2 ? 512 : 0) + g.x * density
            for row in 0..<min(g.h * density, h - y) {
                let v = face.rows - 1 - g.y * density - row
                let base = 18 + (v * 1024 + u) * 4 + 3
                for col in 0..<(g.w * density) where x + col >= 0 && x + col < w {
                    let i = (row + y) * w + x + col
                    let a = face.atlas[base + col * 4]
                    mask[i] = a + UInt8(Int(mask[i]) * (255 - Int(a)) / 255)
                }
            }
            pen += g.advance
        }

        // Match simple.lua's box coverage between 1x and 2x. A one-texel
        // footprint above 2x gives linear interpolation between texel centres.
        let step = Double(density) / scale
        let span = max(1, step)
        func taps(_ pixel: Int, _ limit: Int) -> [(Int, Double)] {
            let start = (Double(pixel) + 0.5) * step - span / 2
            let end = start + span
            return (max(0, Int(floor(start)))..<min(limit, Int(ceil(end)))).map { i in
                (i, (min(end, Double(i + 1)) - max(start, Double(i))) / span)
            }
        }

        let outW = max(1, Int((Double(length) * scale).rounded()))
        let outH = max(1, Int((Double(face.height) * scale).rounded()))
        let ctx = CGContext(data: nil, width: outW, height: outH, bitsPerComponent: 8,
                            bytesPerRow: outW * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let pixels = ctx.data!.assumingMemoryBound(to: UInt8.self)
        let rgb = color.usingColorSpace(.sRGB) ?? .white
        let r = rgb.redComponent, g = rgb.greenComponent, b = rgb.blueComponent, alpha = rgb.alphaComponent
        let columns = (0..<outW).map { taps($0, w) }
        for y in 0..<outH {
            let rows = taps(y, h)
            for x in 0..<outW {
                var value = 0.0
                for (j, wy) in rows {
                    for (i, wx) in columns[x] { value += Double(mask[j*w+i]) * wx * wy }
                }
                let a = value * alpha
                let p = (y * outW + x) * 4
                pixels[p] = UInt8(clamping: Int((a * r).rounded()))
                pixels[p+1] = UInt8(clamping: Int((a * g).rounded()))
                pixels[p+2] = UInt8(clamping: Int((a * b).rounded()))
                pixels[p+3] = UInt8(clamping: Int(a.rounded()))
            }
        }
        return ctx.makeImage()!
    }
}
