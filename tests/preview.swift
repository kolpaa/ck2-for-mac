// From the project root, on a Mac with CK2 installed:
// d=$(mktemp -d) && ln -s "$PWD/mod/ck2_cleartext_2x/gfx/fonts" "$d/fonts"
// ln -s "$PWD/preview/Samples" "$d/Samples"
// swiftc -whole-module-optimization preview/{Modes,Settings,QueuedSettings,Scenes,Glyphs,Gameplay,GameScreen,Window,Model}.swift preview/ingame/{Court,Theatre}.swift tests/preview.swift -o "$d/check" && "$d/check"
import SwiftUI

@main
struct PreviewTests {
    // At 2× each sample is 1:1. Compare opaque regions in the rendered SwiftUI
    // window too, since an overlay can offset the images even with correct frames.
    @MainActor static func checkRenderedMap(_ model: PreviewModel) {
        model.enlarged = true
        defer { model.enlarged = false }
        let view = PreviewWindow(model: model, expand: {}).frame(width: 3024, height: 1964)
        let image = ImageRenderer(content: view).cgImage!
        checkLayerPixels(image, model)
    }

    @MainActor static func checkProjection(_ model: PreviewModel) throws {
        for name in ["iron", "stone", "trim", "law_entry_scroll_bg", "charview_tab1",
                     "button_type_1", "slider_slider", "menu_settings_bg", "checkbox_default0"] {
            precondition(CourtArt.sprites[name] != nil, "Missing local CK2 artwork: " + name)
        }
        let export = ProcessInfo.processInfo.environment["CK2_TEST_RENDER"]
        func render<V: View>(_ view: V, _ width: Int, _ height: Int, _ filename: String) throws -> CGImage {
            let renderer = ImageRenderer(content: view.frame(width: CGFloat(width)/2, height: CGFloat(height)/2))
            renderer.scale = 2
            let image = renderer.cgImage!
            precondition(image.width == width && image.height == height)
            if let export {
                let jpg = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.94])!
                try jpg.write(to: URL(fileURLWithPath: export).appendingPathComponent(filename + ".jpg"))
            }
            return image
        }
        // The entire launcher badge must be a single open button.
        // A second control at its right edge previously hid it for the session.
        let badge = try render(Badge {}, Int(Badge.width * 2), Int(Badge.height * 2), "Badge")
        let launcher = CGRect(x: 0, y: 0, width: 1000, height: 600)
        let frame = Badge.frame(in: launcher)
        precondition(frame.minX == 49 && frame.width == Badge.width && frame.height == Badge.height)
        // Account for the sprite's transparent padding. Its face must sit
        // in the recessed band without covering either horizontal trim.
        let face = frame.insetBy(dx: 0, dy: 3).offsetBy(dx: 0, dy: 1)
        precondition(launcher.maxY - face.maxY >= 8 && launcher.maxY - face.minY <= 27)
        let single = try render(CourtButton("UI Preview", height: Badge.height) {},
                                badge.width, badge.height, "SingleButton")
        precondition(badge.dataProvider!.data! as Data == single.dataProvider!.data! as Data,
                     "UI Preview must have no adjacent dismiss control")
        let compact = EmbeddedPreview(model: model, expand: {}, close: {})
        _ = try render(compact, 2000, 1200, "Settings")
        precondition(!model.choosingResolution && !model.controlsVisible)
        let view = DisplayPreview(model: model, close: {})
        let clean = try render(view, 3024, 1964, "Map")
        model.controlsVisible = true
        let withBar = try render(view, 3024, 1964, "Screen")
        model.controlsVisible = false
        for image in [withBar, clean] { checkLayerPixels(image, model) }
        let bar = CGRect(x: 1000, y: 1850, width: 1000, height: 66)
        func pixels(_ img: CGImage) -> Data {
            let part = img.cropping(to: bar)!
            let context = CGContext(data: nil, width: 1000, height: 66, bitsPerComponent: 8,
                                    bytesPerRow: 4000, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(part, in: CGRect(origin: .zero, size: bar.size))
            return Data(bytes: context.data!, count: 66 * 4000)
        }
        precondition(pixels(withBar) != pixels(clean), "Toolbar must toggle on request")
        if export != nil {
            model.changeResolution(Resolution(width: 1920, height: 1200))
            model.setScale(1.45)
            _ = try render(compact, 2000, 1200, "Scale")
            model.choosingResolution = true
            _ = try render(compact, 2000, 1200, "Modes")
            model.choosingResolution = false
            model.setScale(2)
            _ = try render(compact, 2000, 1200, "Warning")
            model.reset()
        }
    }

    @MainActor static func checkLayerPixels(_ image: CGImage, _ model: PreviewModel) {
        let layers = model.scenes!.gameplay.layers(in: model.value.space, showCharacter: true)
        func rgb(_ image: CGImage, _ rect: CGRect) -> [UInt8] {
            let context = CGContext(data: nil, width: 48, height: 32, bitsPerComponent: 8, bytesPerRow: 192,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image.cropping(to: rect)!, in: CGRect(x: 0, y: 0, width: 48, height: 32))
            return Array(UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self), count: 32*192))
        }
        for (index, rect, x, y) in [
            (0, CGRect(x: 40, y: 100, width: 990, height: 1300), 0, 0),
            (1, CGRect(x: 80, y: 10, width: 560, height: 110), 2344, 0),
            (2, CGRect(x: 250, y: 95, width: 440, height: 520), 2274, 1301),
            (3, CGRect(x: 22, y: 22, width: 64, height: 64), 1104, 0)
        ] {
            let expected = rgb(layers[index].image, rect)
            let actual = rgb(image, rect.offsetBy(dx: CGFloat(x), dy: CGFloat(y)))
            let total = zip(expected, actual).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
            precondition(total < 6 * expected.count, "Incorrect placement of map layer \(index)")
        }
    }

    @MainActor static func checkMap(_ model: PreviewModel, width: CGFloat, height: CGFloat) {
        precondition(model.example == .map && model.hasPreview && model.panel == nil)
        let game = model.scenes!.gameplay
        precondition(game.map.width == 2280 && game.map.height == 1664)
        let space = model.value.space
        precondition(space == CGSize(width: width, height: height))
        let layers = game.layers(in: space, showCharacter: model.showCharacter)
        let left = model.showCharacter ? CGRect(x: 0, y: 0, width: 550, height: 768)
                                       : CGRect(x: 0, y: 0, width: 485, height: 142)
        precondition(layers.first?.frame == left)
        let status = CGRect(x: width - 340, y: 0, width: 340, height: 350)
        let minimap = CGRect(x: width - 375, y: height - 331.5, width: 375, height: 331.5)
        for frame in [left, status, minimap] {
            guard let layer = layers.first(where: { $0.frame == frame }) else {
                preconditionFailure("Missing gameplay layer at \(frame) in \(space)")
            }
            precondition(layer.image.width == Int(frame.width * 2))
            precondition(layer.image.height == Int(frame.height * 2))
        }
        let alerts = layers.filter { $0.frame.size == CGSize(width: 54, height: 54) }
        precondition(!alerts.isEmpty)
        for alert in alerts {
            precondition(alert.frame.minX >= left.maxX && alert.frame.maxX <= status.minX)
            precondition(alert.frame.minY >= 0 && alert.frame.maxY <= height)
        }
    }

    @MainActor static func checkEmbedded(_ standalone: PreviewModel, original: Data) async throws {
        let url = standalone.settingsURL
        let start = standalone.value
        let selected = DisplaySettings(width: 1920, height: 1200, scale: 1.5)
        func checkDisk(_ expected: DisplaySettings?) throws {
            let contents = try Data(contentsOf: url)
            let file = try SettingsFile(url: url)
            let pending = try QueuedSettings.read(for: file)
            precondition(contents == original && pending == expected)
            precondition(!FileManager.default.fileExists(atPath: file.backupURL.path))
        }
        let model = PreviewModel(settingsURL: url, embeddedResources: Bundle.main.resourceURL!,
                                 game: Scenes.locateGame())
        model.loadArtwork()
        await model.loadSettings()
        precondition(model.inLauncher && model.hasPreview && model.value == start && model.queued == nil)
        try checkProjection(model)
        model.changeResolution(selected.resolution)
        model.save()
        precondition(model.askToSave && model.queued == nil)
        try checkDisk(nil)
        model.askToSave = false
        model.setScale(model.recommended)
        model.save()
        precondition(model.issue == nil && model.file?.value == start && model.queued == selected)
        precondition(!model.canSave && !model.changed && !model.saved)
        try checkDisk(selected)

        // The standalone app still describes the current game, not its next launch.
        await standalone.loadSettings()
        precondition(!standalone.inLauncher && standalone.queued == nil && standalone.value == start)
        standalone.cancelQueue()
        try checkDisk(selected)

        model.step(-1)
        precondition(model.canSave)
        model.reset()
        precondition(model.value == selected && !model.changed)
        model.step(-1)
        model.save()
        let revised = DisplaySettings(width: 1920, height: 1200, scale: 1.45)
        try checkDisk(revised)
        model.step(1)
        await model.loadSettings()
        precondition(model.value == revised && model.queued == revised && !model.changed)
        model.cancelQueue()
        precondition(model.issue == nil && model.queued == nil && model.value == start && !model.canSave)
        try checkDisk(nil)
    }

    @MainActor static func main() async throws {
        precondition(Example.allCases.map(\.rawValue) == ["Map", "Welcome", "Tutorial"])
        precondition([1, 1.45, 1.5, 2, 1.237].map(scaleLabel) == ["1×", "1.45×", "1.5×", "2×", "1.24×"])
        _ = NSApplication.shared
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: dir) }
        let url = dir.appendingPathComponent("settings.txt")
        let original = Data("graphics={ size={x=3024 y=1964} gui_scale=2.000000 fullScreen=yes }".utf8)
        let missing = PreviewModel(settingsURL: url, embeddedResources: dir, game: dir)
        await missing.loadSettings()
        precondition(missing.fileIssue == "Missing settings.txt. Run CK2 once and quit.")
        missing.loadArtwork()
        precondition(missing.graphicsIssue == "Cannot load normandy.jpg. Reinstall the preview.", missing.graphicsIssue ?? "missing error")
        try original.write(to: url)
        let model = PreviewModel(settingsURL: url)
        model.loadArtwork() // Uses Scenes.locateGame() and the bundle's ClearText fonts.
        precondition(model.hasPreview && !model.canSave && model.file == nil && !model.modes.isEmpty)
        await model.loadSettings()
        precondition(!model.readingSettings && model.file != nil)
        precondition(model.scenes != nil, model.graphicsIssue ?? "No CK2 graphics")
        let start = DisplaySettings(width: 3024, height: 1964, scale: 2)
        precondition(model.value == start && !model.canSave)
        precondition(model.showCharacter)
        checkMap(model, width: 1512, height: 982)
        checkRenderedMap(model)
        model.setScale(1.5)
        model.changeResolution(Resolution(width: 1920, height: 1200))
        checkMap(model, width: 1280, height: 800)
        precondition(model.canSave)
        model.showCharacter = false
        checkMap(model, width: 1280, height: 800)
        model.setScale(1.25)
        checkMap(model, width: 1536, height: 960)
        model.changeResolution(Resolution(width: 1800, height: 1125))
        checkMap(model, width: 1440, height: 900)
        model.showCharacter = true
        model.reset()

        model.changeResolution(Resolution(width: 1920, height: 1080))
        model.setScale(1.5)
        precondition(model.value.cutsCharacter && model.value.clipped)
        checkMap(model, width: 1280, height: 720)
        model.changeResolution(Resolution(width: 1024, height: 768))
        model.setScale(1)
        precondition(!model.value.cutsCharacter)
        checkMap(model, width: 1024, height: 768)
        model.reset()

        for scale in [1.0, 1.25, 1.75, 2, 3] {
            model.setScale(scale)
            for scene in [Example.welcome, .tutorial] {
                model.example = scene
                model.render()
                let panel = model.panel!
                let (w, h) = scene == .welcome ? (728.0, 612.0) : (1046.0, 796.0)
                precondition(panel.width == Int((w * scale).rounded()))
                precondition(panel.height == Int((h * scale).rounded()))
                precondition(panel.bitsPerPixel == 32 && panel.alphaInfo == .premultipliedLast)
                let bytes = panel.dataProvider!.data!
                let p = CFDataGetBytePtr(bytes)!
                let centre = panel.height / 2 * panel.bytesPerRow + panel.width / 2 * 4
                precondition(p[centre + 3] > 245, "Transparent centre at \(scale)× in \(scene)")
                // The title should have white lettering against a dark background.
                let y = scene == .welcome ? 62.0 : 83.0
                var white = 0, dark = 0
                for row in Int(y * scale)..<Int((y + 36) * scale) {
                    for x in panel.width / 3..<(panel.width * 2 / 3) {
                        let i = row * panel.bytesPerRow + x * 4
                        if p[i] > 210 && p[i+1] > 210 && p[i+2] > 210 { white += 1 }
                        if p[i] < 100 && p[i+3] > 240 { dark += 1 }
                    }
                }
                precondition(white > 100 && dark > 100, "Missing title at \(scale)× in \(scene)")
            }
        }
        precondition(model.example == .tutorial && model.panel != nil)
        model.example = .map
        model.render()
        precondition(model.panel == nil && model.hasPreview && model.canSave)
        model.reset()
        checkMap(model, width: 1512, height: 982)
        model.changeResolution(Resolution(width: 1920, height: 1200))
        precondition(model.value.clipped && model.canSave && model.recommended == 1.5)
        model.save()
        precondition(model.askToSave && !model.saved && !model.hasBackup)
        model.askToSave = false
        model.setScale(model.recommended)
        precondition(model.value.fits && !model.value.clipped && model.canSave)
        model.reset()
        precondition(model.value == start && !model.changed && !model.canSave)
        let final = try Data(contentsOf: url)
        precondition(final == original)
        try await checkEmbedded(model, original: original)
        print("OK — CK2 controls, Retina fullscreen and hidden toolbar, map layers, character toggle, two dialogs at five scales, clipping, reset and launcher queue")
    }
}
