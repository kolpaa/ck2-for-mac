import SwiftUI

// Read the skin from the player's installation. No extra textures are shipped.
// Keep controls functional if an optional texture is missing or modded.
enum CourtArt {
    static let gold = Color(red: 1, green: 0.86, blue: 0.54)
    static let ivory = Color(red: 1, green: 0.965, blue: 0.86)
    static let ink = Color(red: 0.155, green: 0.093, blue: 0.058)
    static let red = Color(red: 0.48, green: 0.09, blue: 0.055)
    static let green = Color(red: 0.12, green: 0.27, blue: 0.095)

    static func load(from folder: URL) -> [String: CGImage] {
        var sprites = [String: CGImage]()
        for name in ["welcome_screen_bg", "law_entry_scroll_bg", "rule_divider",
                     "standard_button_164", "button_type_1", "main_close_button", "menu_settings_bg",
                     "slider_slider", "slider_left", "slider_right", "slider_bg_182_centermark",
                     "charview_tab", "checkbox_default"] {
            guard let image = try? Scenes.texture(folder.appendingPathComponent(name + ".dds")) else { continue }
            sprites[name] = image
            if name == "charview_tab" || name == "checkbox_default" {
                for index in 0...1 {
                    let w = image.width / 2
                    sprites[name + String(index)] = image.cropping(to: CGRect(x: index*w, y: 0, width: w, height: image.height))
                }
            } else if name == "welcome_screen_bg" {
                // The upper centre of the welcome screen contains an illustration.
                // Use only its outer ironwork and the uninterrupted lower background.
                sprites["iron"] = image.cropping(to: CGRect(x: 0, y: 1, width: 724, height: 116))
                sprites["stone"] = image.cropping(to: CGRect(x: 0, y: 310, width: 724, height: 251))
                sprites["trim"] = image.cropping(to: CGRect(x: 0, y: 561, width: 724, height: 50))
            }
        }
        return sprites
    }

    static let sprites: [String: CGImage] = {
        let local = Bundle.main.bundleURL.deletingLastPathComponent()
        let game = FileManager.default.fileExists(atPath: local.appendingPathComponent("gfx/interface").path)
            ? local : (Scenes.locateGame() ?? local)
        return load(from: game.appendingPathComponent("gfx/interface"))
    }()
    static func heading(_ size: CGFloat) -> Font { .custom("Georgia-Bold", size: size) }
    static func text(_ size: CGFloat) -> Font { .custom("Georgia", size: size) }

    @ViewBuilder static func sprite(_ name: String, inset: CGFloat = 0, vertical: CGFloat = 0) -> some View {
        if let image = sprites[name] {
            Image(decorative: image, scale: 1).resizable(capInsets: EdgeInsets(top: vertical, leading: inset, bottom: vertical, trailing: inset))
                .interpolation(.high)
        } else if name == "law_entry_scroll_bg" {
            Color(red: 0.83, green: 0.75, blue: 0.61)
        } else {
            Color(red: 0.16, green: 0.15, blue: 0.19).border(gold.opacity(0.7))
        }
    }
}

private typealias Art = CourtArt

struct CourtPress: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .brightness(!enabled ? 0 : configuration.isPressed ? -0.1 : hover ? 0.13 : 0)
            .offset(y: configuration.isPressed ? 1 : 0)
            .saturation(enabled ? 1 : 0.35)
            .opacity(enabled ? 1 : 0.60)
            .onHover { hover = $0 }
    }
}

struct CourtButton: View {
    let title: String
    var gold = false
    var height: CGFloat = 32
    let action: () -> Void
    init(_ title: String, gold: Bool = false, height: CGFloat = 32, action: @escaping () -> Void) {
        self.title = title
        self.gold = gold
        self.height = height
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Text(title).font(Art.heading(13)).foregroundStyle(Art.ivory).lineLimit(1).minimumScaleFactor(0.8)
                .shadow(color: .black, radius: 1.5, y: 1)
                .padding(.horizontal, 13).frame(maxWidth: .infinity).frame(height: height)
                .background(Art.sprite(gold ? "button_type_1" : "standard_button_164", inset: 15))
        }.buttonStyle(CourtPress())
    }
}

struct CharacterButton: View {
    @ObservedObject var model: PreviewModel
    var body: some View {
        Button { model.showCharacter.toggle() } label: {
            HStack(spacing: 4) {
                Art.sprite(model.showCharacter ? "checkbox_default1" : "checkbox_default0").frame(width: 23, height: 23)
                Text("Character").font(Art.text(15)).foregroundStyle(Art.ivory)
            }.frame(height: 30)
        }.buttonStyle(CourtPress()).accessibilityValue(model.showCharacter ? "Shown" : "Hidden")
    }
}

struct Badge: View {
    static let width: CGFloat = 118
    static let height: CGFloat = 24
    let open: () -> Void

    // The launcher texture has a recessed band between rows 8 and 27.
    // The button sprite has extra transparent space below its visible face.
    // Align the left edge with Quit (x=49 in launcher/interface/main.gui).
    static func frame(in bounds: CGRect) -> CGRect {
        CGRect(x: bounds.minX + 49, y: bounds.maxY - 7 - height, width: width, height: height)
    }

    var body: some View {
        CourtButton("UI Preview", height: Self.height, action: open)
            .accessibilityHint("Option-P")
    }
}

private struct Toolbar: View {
    @ObservedObject var model: PreviewModel
    let expand: () -> Void
    let close: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Example.allCases, id: \.self) { example in
                let active = example == model.example
                Button {
                    model.example = example
                    model.render()
                } label: {
                    Text(example.rawValue).font(Art.heading(14))
                        .foregroundStyle(active ? Art.gold : Art.ivory)
                        .frame(width: 105, height: 32)
                        .background(Art.sprite(active ? "charview_tab1" : "charview_tab0", inset: 14))
                }
                .accessibilityAddTraits(active ? .isSelected : [])
            }
            if model.example == .map {
                CharacterButton(model: model).padding(.leading, 24)
            }
            Spacer()
            CourtButton("Fullscreen", height: 34, action: expand)
                .frame(width: 135).disabled(!model.hasPreview)
                .accessibilityValue(model.enlarged ? (model.controlsVisible ? "Controls visible" : "Controls hidden") : "Windowed")
            Button(action: close) {
                Art.sprite("main_close_button").frame(width: 23, height: 23).padding(5)
            }.accessibilityLabel("Close preview").padding(.leading, 16)
        }.padding(.horizontal, 51)
    }
}

private struct ExampleView: View {
    @ObservedObject var model: PreviewModel
    let expand: () -> Void

    var body: some View {
        ZStack {
            if let issue = model.graphicsIssue {
                Text(issue).multilineTextAlignment(.center).frame(maxWidth: 420)
            } else if model.hasPreview {
                GameScreen(model: model)
                    .overlay(Rectangle().strokeBorder(Art.gold.opacity(0.55), lineWidth: 1))
                    .contentShape(Rectangle()).onTapGesture(count: 2, perform: expand)
            } else {
                Text(model.scenes == nil ? "Loading…" : "Preview unavailable at this scale.")
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ScaleTrack: View {
    @ObservedObject var model: PreviewModel
    var body: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width - 22)
            let minimum = model.bounds.lowerBound
            let span = model.bounds.upperBound - minimum
            let t = span > 0 ? min(1, max(0, (model.value.scale - minimum)/span)) : 0
            ZStack(alignment: .leading) {
                Art.sprite("slider_bg_182_centermark", inset: 6).frame(height: 16)
                Art.sprite("slider_slider").frame(width: 22, height: 19).offset(x: width*t)
            }
            .frame(height: proxy.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { point in
                model.setScale(minimum + span * (point.location.x - 11) / width)
            })
        }
        .frame(height: 28)
        .accessibilityElement()
        .accessibilityLabel("UI Scale")
        .accessibilityValue(scaleLabel(model.value.scale))
        .accessibilityAdjustableAction { direction in model.step(direction == .increment ? 1 : -1) }
    }
}

struct CourtArrow: View {
    let next: Bool
    let label: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Art.sprite(next ? "slider_right" : "slider_left").frame(width: 23, height: 23).padding(2)
        }.buttonStyle(CourtPress()).accessibilityLabel(label)
    }
}

private struct Manuscript: View {
    @ObservedObject var model: PreviewModel

    private var resolution: some View {
        let size = model.value.resolution
        return VStack(spacing: 7) {
            Text("Resolution").font(Art.heading(16))
            CourtButton("\(size.width) × \(size.height)  ▾", height: 34) {
                model.choosingResolution = true
            }
            .accessibilityLabel("Resolution")
            .accessibilityValue("\(size.width) by \(size.height)")
        }
    }

    private var choices: some View {
        VStack(spacing: 5) {
            ForEach(0..<((model.modes.count + 1) / 2), id: \.self) { row in
                HStack(spacing: 1) {
                    ForEach(0..<2, id: \.self) { column in
                        let index = row * 2 + column
                        if model.modes.indices.contains(index) {
                            let size = model.modes[index]
                            CourtButton("\(size.width)×\(size.height)", gold: size == model.value.resolution, height: 30) {
                                model.changeResolution(size)
                                model.choosingResolution = false
                            }
                        } else {
                            Color.clear.frame(height: 30)
                        }
                    }
                }
            }
        }
    }

    private var modes: some View {
        VStack(spacing: 10) {
            Text("Resolution").font(Art.heading(16))
            if model.modes.count <= 20 {
                choices
            } else {
                ScrollView { choices }
            }
            CourtButton("Back") { model.choosingResolution = false }
        }
    }

    private var scale: some View {
        VStack(spacing: 8) {
            HStack {
                Text("UI Scale").font(Art.heading(16))
                Spacer()
                Text(scaleLabel(model.value.scale)).font(Art.heading(17)).foregroundStyle(Art.red)
            }
            HStack(spacing: 3) {
                CourtArrow(next: false, label: "Decrease scale") { model.step(-1) }
                    .disabled(model.value.scale <= model.bounds.lowerBound)
                ScaleTrack(model: model)
                CourtArrow(next: true, label: "Increase scale") { model.step(1) }
                    .disabled(model.value.scale >= model.bounds.upperBound)
            }
            if !model.value.fits && !model.askToSave {
                Text(model.value.cutsCharacter && model.example == .map && model.showCharacter
                     ? "Character window clipped." : "Some windows may not fit.")
                    .foregroundStyle(Art.red).fixedSize(horizontal: false, vertical: true)
            }
            if !model.value.fits && model.value.scale > model.recommended && !model.askToSave {
                Button("Use \(scaleLabel(model.recommended))") { model.setScale(model.recommended) }
                    .foregroundStyle(Art.red).underline()
                    .accessibilityHint("Use recommended scale")
            }
        }
    }

    @ViewBuilder private var actions: some View {
        if let issue = model.issue ?? model.fileIssue {
            Text(issue).foregroundStyle(Art.red).fixedSize(horizontal: false, vertical: true)
            CourtButton("Reload") {
                model.issue = nil
                Task { await model.loadSettings() }
            }
        } else if model.askToSave {
            Text("Some windows will be clipped.").foregroundStyle(Art.red)
            CourtButton("Apply Anyway", gold: true) {
                model.askToSave = false
                model.save(confirmed: true)
            }.disabled(!model.canSave)
            CourtButton("Cancel") { model.askToSave = false }
        } else if model.readingSettings {
            Text("Loading…")
        } else if model.file != nil {
            if model.queued != nil && !model.changed {
                Text("Ready for Play").foregroundStyle(Art.green)
                CourtButton("Undo") { model.cancelQueue() }
            } else {
                CourtButton("Apply on Play", gold: true, height: 36) { model.save() }
                    .disabled(!model.canSave)
                if model.changed {
                    CourtButton("Reset") { model.reset() }
                } else if model.hasBackup {
                    Button("Restore Backup") { model.restore() }
                        .foregroundStyle(Art.red).underline().font(Art.text(13))
                }
            }
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            if model.choosingResolution {
                modes
            } else {
                resolution
                Art.sprite("rule_divider").frame(height: 8)
                scale
                Spacer(minLength: 8)
                actions
            }
        }
        .multilineTextAlignment(.center).font(Art.text(14)).foregroundStyle(Art.ink)
        .padding(.horizontal, 18).padding(.vertical, 28)
        .frame(width: 216, height: model.choosingResolution ? 490 : 360)
        .background(Art.sprite("law_entry_scroll_bg", inset: 36, vertical: 34))
        .onChange(of: model.value) { _ in model.askToSave = false }
    }
}

struct EmbeddedPreview: View {
    @ObservedObject var model: PreviewModel
    let expand: () -> Void
    let close: () -> Void

    var body: some View {
        GeometryReader { proxy in
            let scale = min(1.8, min(proxy.size.width/1000, proxy.size.height/600))
            let size = CGSize(width: proxy.size.width/scale, height: proxy.size.height/scale)
            VStack(spacing: 0) {
                Toolbar(model: model, expand: expand, close: close)
                    .padding(.top, 25).padding(.bottom, 6)
                HStack(spacing: 12) {
                    ExampleView(model: model, expand: expand)
                    Manuscript(model: model).frame(maxHeight: 490)
                }
                .padding(.top, 8).padding(.bottom, 26).padding(.horizontal, 24)
            }
            .frame(width: size.width, height: size.height)
            .background {
                VStack(spacing: 0) {
                    Art.sprite("iron", inset: 82).frame(height: 65)
                    Art.sprite("stone", inset: 40)
                    Art.sprite("trim", inset: 40).frame(height: 22)
                }
            }
            .foregroundStyle(Art.ivory).font(Art.text(14)).buttonStyle(CourtPress())
            .scaleEffect(scale)
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
            .background(Color.black)
        }
        .preferredColorScheme(.dark)
    }
}
