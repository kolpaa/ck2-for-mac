import SwiftUI

private let brass = Color(red: 0.94, green: 0.77, blue: 0.48)
private let charcoal = Color(red: 0.095, green: 0.10, blue: 0.112)
private let panelColor = Color(red: 0.133, green: 0.14, blue: 0.153)

private struct IconControl: View {
    let symbol: String
    let help: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 20, height: 20)
        }
        .help(help).accessibilityLabel(help)
    }
}

private struct MainPreview: View {
    @ObservedObject var model: PreviewModel
    let expand: () -> Void
    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                Picker("View", selection: $model.example) {
                    ForEach(Example.allCases, id: \.self) { example in
                        Text(example.rawValue).tag(example)
                    }
                }
                .onChange(of: model.example) { _ in model.render() }
                .pickerStyle(.segmented).labelsHidden().frame(width: 312)
                if model.example == .map {
                    Toggle("Character", isOn: $model.showCharacter).toggleStyle(.checkbox)
                        .help("Toggle character window (F2)")
                }
                Spacer()
                Button(action: expand) {
                    Label("Fullscreen", systemImage: "arrow.up.left.and.arrow.down.right")
                }.disabled(!model.hasPreview)
                .help("Use the arrow keys to adjust scale and Esc to exit.")
            }
            ZStack {
                if let issue = model.graphicsIssue {
                    VStack(spacing: 14) {
                        Image(systemName: "folder.badge.questionmark").font(.largeTitle).foregroundStyle(brass)
                        Text("CK2 graphics unavailable").font(.title3.bold())
                        Text(issue).multilineTextAlignment(.center).foregroundStyle(.secondary)
                        Button("Choose Game Folder…") { model.chooseGame() }
                    }.frame(maxWidth: 350)
                } else if model.hasPreview {
                    GameScreen(model: model)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(.white.opacity(0.14), lineWidth: 1))
                        .shadow(color: .black.opacity(0.25), radius: 10, y: 5)
                        .onTapGesture(count: 2, perform: expand)
                } else if model.scenes != nil {
                    Text("Choose a scale between 1× and 3×.")
                } else {
                    ProgressView("Loading…")
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(22)
    }
}

private struct SettingsPane: View {
    @ObservedObject var model: PreviewModel

    private var mode: Binding<Resolution> {
        Binding(get: { model.value.resolution }, set: model.changeResolution)
    }
    private var scale: Binding<Double> {
        Binding(get: { model.value.scale }, set: model.setScale)
    }
    private var resolutionPicker: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Resolution").fontWeight(.medium)
            Picker("Resolution", selection: mode) {
                ForEach(model.modes, id: \.self) { size in
                    let suffix = size == model.native ? " (native)" : ""
                    Text(verbatim: "\(size.width) × \(size.height)\(suffix)").tag(size)
                }
            }.labelsHidden().controlSize(.large).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var scaleControl: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("UI Scale").fontWeight(.medium)
                Spacer()
                Text(scaleLabel(model.value.scale)).monospacedDigit().font(.title3.weight(.semibold))
                    .foregroundStyle(brass)
            }
            HStack(spacing: 9) {
                IconControl(symbol: "minus", help: "Decrease scale by 0.05") { model.step(-1) }
                    .disabled(model.value.scale <= model.bounds.lowerBound)
                if model.bounds.lowerBound < model.bounds.upperBound {
                    Slider(value: scale, in: model.bounds).accessibilityLabel("UI Scale")
                } else {
                    Text("Fixed scale").font(.callout).frame(maxWidth: .infinity)
                }
                IconControl(symbol: "plus", help: "Increase scale by 0.05") { model.step(1) }
                    .disabled(model.value.scale >= model.bounds.upperBound)
            }
            if model.value.scale != model.recommended {
                Button("Use recommended scale (\(scaleLabel(model.recommended)))") {
                    model.setScale(model.recommended)
                }.buttonStyle(.link).foregroundStyle(brass)
            }
        }
    }

    private var clippingWarning: some View {
        let character = model.example == .map && model.showCharacter && model.value.cutsCharacter
        return Label(character ? "The character window is cut off." : "Some windows may be cut off.",
                     systemImage: "exclamationmark.triangle")
            .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
    }

    private var saveButton: some View {
        Button { model.save() } label: {
            Text("Save to CK2")
                .frame(maxWidth: .infinity).fontWeight(.semibold)
        }.controlSize(.large).buttonStyle(.borderedProminent).tint(brass)
            .disabled(!model.canSave)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                Text("Display").font(.title2.weight(.semibold))
                Spacer()
                Menu {
                    Button("Reload Settings") { Task { await model.loadSettings() } }
                        .disabled(model.readingSettings)
                    Button("Load Backup") { model.restore() }
                        .disabled(!model.hasBackup)
                    Button("Show Settings in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([model.settingsURL])
                    }.disabled(model.file == nil)
                    Divider()
                    Button("Choose Game Folder…") { model.chooseGame() }
                } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 24)
                    .help("Settings and backup").accessibilityLabel("More options")
            }
            resolutionPicker
            scaleControl
            if !model.value.fits { clippingWarning }
            Spacer(minLength: 0)
            savePanel
        }
        .padding(23)
        .frame(width: 308)
        .frame(maxHeight: .infinity)
        .background(panelColor)
    }

    private var savePanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.readingSettings {
                Text("Loading settings…")
            } else if let issue = model.fileIssue {
                Text(issue).font(.callout).foregroundStyle(.orange).lineLimit(5)
                    .help(issue)
                Button("Reload") { Task { await model.loadSettings() } }
            } else if let file = model.file, model.changed {
                HStack {
                    Text("Current").foregroundStyle(.secondary)
                    Text(file.value.summary).monospacedDigit()
                    Spacer()
                    Button("Reset") { model.reset() }.buttonStyle(.link)
                }.font(.callout)
            } else if model.saved {
                Text("Saved for next launch.").font(.callout).foregroundStyle(.secondary)
            }
            saveButton.keyboardShortcut("s", modifiers: .command)
        }
    }
}

struct PreviewWindow: View {
    @ObservedObject var model: PreviewModel
    let expand: () -> Void

    private var content: some View {
        Group {
            if model.enlarged {
                ZStack(alignment: model.example == .map ? .bottom : .topTrailing) {
                    Color.black.ignoresSafeArea()
                    GameScreen(model: model).frame(maxWidth: .infinity, maxHeight: .infinity)
                    HStack(spacing: 12) {
                        if model.example == .map {
                            Toggle("Character", isOn: $model.showCharacter).toggleStyle(.checkbox)
                            Divider().frame(height: 18)
                        }
                        IconControl(symbol: "minus", help: "Decrease scale") { model.step(-1) }
                        Text(scaleLabel(model.value.scale)).monospacedDigit()
                        IconControl(symbol: "plus", help: "Increase scale") { model.step(1) }
                        Divider().frame(height: 18)
                        Button("Back", action: expand)
                    }.padding(10).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14)).padding(18)
                }
            } else {
                HStack(spacing: 0) {
                    MainPreview(model: model, expand: expand)
                    Divider()
                    SettingsPane(model: model)
                }.frame(minWidth: 960, minHeight: 574).background(charcoal)
            }
        }
        .preferredColorScheme(.dark)
        .tint(brass)
    }

    var body: some View {
        content
            .onExitCommand { if model.enlarged { expand() } }
            .alert("Couldn’t save changes", isPresented: Binding(
                get: { model.issue != nil }, set: { if !$0 { model.issue = nil } })) {
                    Button("Close", role: .cancel) {}
                } message: { Text(model.issue ?? "") }
            .alert("Some windows may be cut off", isPresented: $model.askToSave) {
                Button("Cancel", role: .cancel) {}
                Button("Save Anyway") { model.save(confirmed: true) }
            } message: { Text("Try a scale of \(scaleLabel(model.recommended)) or lower.") }
    }
}
