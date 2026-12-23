import AppKit
import ImageIO

enum Example: String, CaseIterable {
    case map = "Map"
    case welcome = "Welcome"
    case tutorial = "Tutorial"

    // Offsets relative to the centre, as in frontend.gui and hints.gui.
    var dialogFrame: CGRect? {
        switch self {
        case .map: return nil
        case .welcome: return CGRect(x: -364, y: -250, width: 728, height: 612)
        case .tutorial: return CGRect(x: -524, y: -415, width: 1046, height: 796)
        }
    }
}

struct PreviewError: PreviewIssue {
    let message: String
    var errorDescription: String? { message }
}

// The two dialogs use artwork and English strings from the local game.
// The map uses captures from a separate demonstration game.
final class Scenes {
    let gameplay: Gameplay
    let backdrop: CGImage
    private let glyphs: Glyphs
    private let art: [String: CGImage]
    private let labels: [String: String]

    static func locateGame() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let support = home.appendingPathComponent("Library/Application Support")
        var candidates: [URL] = []
        for version in ["4.6.2", "4.6.1", "4.6", "4.5", "4.4", "4.3", "4.2", "4.1", "4.0"] {
            let record = support.appendingPathComponent("CK2 Launch Fix/CK2 for Mac \(version)/app")
            if let app = try? String(contentsOf: record, encoding: .utf8) {
                candidates.append(URL(fileURLWithPath: app.trimmingCharacters(in: .newlines)).deletingLastPathComponent())
            }
        }
        candidates.append(support.appendingPathComponent("Steam/steamapps/common/Crusader Kings II"))
        return candidates.first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("gfx/interface/welcome_screen_bg.dds").path) }
    }

    init(game: URL, fonts: URL) throws {
        gameplay = try Gameplay(folder: fonts.deletingLastPathComponent().appendingPathComponent("Samples"))
        glyphs = try Glyphs(directory: fonts)
        let background = game.appendingPathComponent("gfx/loadingscreens/load_14.dds")
        guard let source = CGImageSourceCreateWithURL(background as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw PreviewError(message: "Missing background. Check the CK2 folder.") }
        backdrop = image
        var pictures = [String: CGImage]()
        for name in ["welcome_screen_bg", "rule_bg", "big_button_220", "checkbox_default",
                     "welcome_screen_picture", "welcome_screen_demesne_vassal",
                     "welcome_screen_heir_crown", "welcome_screen_time_controls", "rule_divider_long"] {
            pictures[name] = try Self.texture(game.appendingPathComponent("gfx/interface/\(name).dds"))
        }
        art = pictures

        var strings = [String: String]()
        for file in ["text1", "text3", "v2_20", "v2_20b", "v2_40d", "JadeDragon"] {
            let url = game.appendingPathComponent("localisation/\(file).csv")
            let csv = try String(contentsOf: url, encoding: .isoLatin1)
            csv.enumerateLines { line, _ in
                guard line.hasPrefix("WELCOME_") || line.hasPrefix("HINT_SPLASH_") ||
                      line.hasPrefix("DONT_SHOW_AGAIN;") || line.hasPrefix("DIP_NEXT;") else { return }
                let fields = line.split(separator: ";", maxSplits: 2, omittingEmptySubsequences: false)
                if fields.count > 1 {
                    strings[String(fields[0])] = fields[1].replacingOccurrences(of: "\\n", with: "\n")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }
        let required = ["WELCOME_HEADER", "WELCOME_TEXT", "WELCOME_FIRST_PLAY_RECOMMEND",
                        "WELCOME_PLAY_LEARNING_SCENARIO", "WELCOME_PLAY_NORMAL_GAME", "DONT_SHOW_AGAIN",
                        "HINT_SPLASH_TITLE", "HINT_SPLASH_TEXT", "HINT_SPLASH_START", "HINT_SPLASH_VICTORY",
                        "HINT_SPLASH_TIME", "HINT_SPLASH_MAP", "DIP_NEXT"]
        guard required.allSatisfy({ strings[$0]?.isEmpty == false }) else {
            throw PreviewError(message: "Missing English text. Verify CK2 files in Steam.")
        }
        labels = strings
    }

    // ImageIO decodes CK2's non-aligned rule_bg (1046 px) as transparent on macOS.
    // These UI textures all use the same uncompressed BGRA8 DDS layout.
    static func texture(_ url: URL) throws -> CGImage {
        let data = try Data(contentsOf: url)
        func word(_ i: Int) -> Int {
            Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: i, as: UInt32.self) }.littleEndian)
        }
        let error = PreviewError(message: "Unsupported texture \(url.lastPathComponent). Verify CK2 files in Steam.")
        guard data.count >= 128, word(0) == 0x20534444, word(4) == 124,
              word(84) == 0, word(88) == 32, word(92) == 0xff0000,
              word(96) == 0xff00, word(100) == 0xff, word(104) == 0xff000000 else { throw error }
        let w = word(16), h = word(12)
        guard (1...4096).contains(w), (1...4096).contains(h), data.count >= 128 + w*h*4,
              let source = CGDataProvider(data: data[128..<(128+w*h*4)] as CFData),
              let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w*4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: [.byteOrder32Little, CGBitmapInfo(rawValue: CGImageAlphaInfo.first.rawValue)],
                                  provider: source, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { throw error }
        return image
    }

    // Render the panel at the selected game's pixel density before fitting it into the preview.
    func panel(_ example: Example, scale: Double) -> CGImage? {
        guard let frame = example.dialogFrame else { return nil }
        let w = Int((frame.width * scale).rounded()), h = Int((frame.height * scale).rounded())
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        func draw(_ image: CGImage, _ x: CGFloat, _ y: CGFloat, _ factor: CGFloat) {
            let width = (CGFloat(image.width)*factor).rounded(), height = (CGFloat(image.height)*factor).rounded()
            ctx.draw(image, in: CGRect(x: (x*scale).rounded(), y: CGFloat(h)-(y*scale).rounded()-height,
                                       width: width, height: height))
        }
        func picture(_ key: String, _ x: CGFloat, _ y: CGFloat) {
            if let image = art[key] { draw(image, x, y, scale) }
        }
        func line(_ value: String, _ font: String, _ x: CGFloat, _ y: CGFloat, _ color: NSColor = .white) {
            let image = glyphs.image(value, font: font, scale: scale, color: color)
            draw(image, x, y, 1)
        }
        func centered(_ key: String, _ font: String, _ x: CGFloat, _ y: CGFloat) {
            let value = labels[key] ?? ""
            line(value, font, x-glyphs.width(value, font: font)/2, y)
        }
        func button(_ key: String, _ x: CGFloat, _ y: CGFloat, _ font: String) {
            picture("big_button_220", x, y)
            centered(key, font, x+110, y+(font == "vic_22" ? 15 : 17))
        }
        func paragraph(_ key: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ dark: Bool = false) {
            let font = dark ? "vic_18" : "vic_22"
            let normal = dark ? NSColor.black : .white
            let gold = NSColor(srgbRed: 0.86, green: 0.80, blue: 0.28, alpha: 1)
            var color = normal, top = y
            let space = glyphs.width(" ", font: font)
            for paragraph in (labels[key] ?? "").components(separatedBy: "\n") {
                var left = x, run = ""
                func flush() {
                    guard !run.isEmpty else { return }
                    line(run, font, left, top, color)
                    left += glyphs.width(run, font: font)
                    run = ""
                }
                for word in paragraph.split(separator: " ") {
                    let clean = word.replacingOccurrences(of: "§Y", with: "").replacingOccurrences(of: "§!", with: "")
                    let gap = !run.isEmpty || left > x
                    if gap && left + glyphs.width(run, font: font) + space + glyphs.width(clean, font: font) > x+width {
                        flush()
                        top += dark ? 18 : 22
                        left = x
                    } else if gap { run += " " }
                    if word.contains("§Y") { flush(); color = gold }
                    run += clean
                    if word.contains("§!") { flush(); color = normal }
                }
                flush()
                top += dark ? 18 : 22
            }
        }

        switch example {
        case .map: return nil
        case .welcome:
            picture("welcome_screen_bg", 0, 0)
            centered("WELCOME_HEADER", "vic_36", 360, 62)
            paragraph("WELCOME_TEXT", 105, 300, 528)
            paragraph("WELCOME_FIRST_PLAY_RECOMMEND", 105, 432, 528)
            if let box = art["checkbox_default"]?.cropping(to: CGRect(x: 0, y: 0, width: 24, height: 24)) {
                draw(box, 50, 519, scale)
            }
            line(labels["DONT_SHOW_AGAIN"] ?? "", "vic_18", 78, 524)
            button("WELCOME_PLAY_LEARNING_SCENARIO", 245, 500, "vic_22")
            button("WELCOME_PLAY_NORMAL_GAME", 470, 500, "vic_22")
        case .tutorial:
            picture("rule_bg", 0, 0)
            centered("HINT_SPLASH_TITLE", "vic_36", 524, 83)
            picture("welcome_screen_picture", 291, 160)
            picture("welcome_screen_demesne_vassal", 100, 394)
            picture("welcome_screen_heir_crown", 884, 467)
            picture("welcome_screen_time_controls", 100, 571)
            for y: CGFloat in [381, 457, 538, 617] { picture("rule_divider_long", 100, y) }
            paragraph("HINT_SPLASH_TEXT", 100, 337, 850, true)
            paragraph("HINT_SPLASH_VICTORY", 230, 406, 700, true)
            paragraph("HINT_SPLASH_START", 100, 486, 780, true)
            paragraph("HINT_SPLASH_TIME", 191, 556, 750, true)
            paragraph("HINT_SPLASH_MAP", 100, 637, 585, true)
            button("DIP_NEXT", 724, 645, "vic_18")
        }
        return ctx.makeImage()
    }
}
