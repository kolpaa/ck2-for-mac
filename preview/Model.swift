import SwiftUI

extension DisplaySettings {
    var resolution: Resolution { Resolution(width: width, height: height) }
    var space: CGSize { CGSize(width: Double(width)/scale, height: Double(height)/scale) }
    var fits: Bool { space.width >= 1280 && space.height >= 800 }
    var cutsCharacter: Bool { space.width < Gameplay.characterSize.width || space.height < Gameplay.characterSize.height }
    var clipped: Bool { space.width < 1048 || cutsCharacter }
    var summary: String { "\(width) × \(height)  ·  \(scaleLabel(scale))" }
}

func scaleLabel(_ value: Double) -> String {
    value.formatted(.number.locale(Locale(identifier: "en_US_POSIX"))
        .grouping(.never).precision(.fractionLength(0...2))) + "×"
}

@MainActor
final class PreviewModel: ObservableObject {
    @Published var value = DisplaySettings(width: Resolution.native.width, height: Resolution.native.height,
                                           scale: Resolution.native.suggestedScale)
    @Published var example = Example.map
    @Published var showCharacter = true
    @Published private(set) var file: SettingsFile?
    @Published private(set) var scenes: Scenes?
    @Published private(set) var panel: CGImage?
    @Published private(set) var modes: [Resolution] = []
    @Published var issue: String?
    @Published var graphicsIssue: String?
    @Published var fileIssue: String?
    @Published private(set) var readingSettings = false
    @Published var saved = false
    @Published private(set) var queued: DisplaySettings?
    @Published var askToSave = false
    @Published var enlarged = false
    @Published var controlsVisible = false
    @Published var choosingResolution = false

    let native = Resolution.native
    let settingsURL: URL
    private let embeddedResources: URL?
    var inLauncher: Bool { embeddedResources != nil }
    private var renderedScale = 0.0
    private var renderedExample: Example?
    private var chosenGame: URL?

    init(settingsURL: URL = SettingsFile.defaultURL, embeddedResources: URL? = nil, game: URL? = nil) {
        self.settingsURL = settingsURL
        self.embeddedResources = embeddedResources
        self.chosenGame = game
        modes = Resolution.available()
        rememberResolution(value.resolution)
    }

    var changed: Bool { file != nil && value != (queued ?? file?.value) }
    var bounds: ClosedRange<Double> {
        let lower = max(1.0, file?.minScale ?? 1)
        let upper = min(3.0, file?.maxScale ?? 3)
        return lower <= upper ? lower...upper : 1...3
    }
    var recommended: Double {
        min(bounds.upperBound, max(bounds.lowerBound, value.resolution.suggestedScale))
    }
    var hasBackup: Bool {
        guard let file else { return false }
        return FileManager.default.fileExists(atPath: file.backupURL.path)
    }
    var hasPreview: Bool { example == .map ? scenes != nil : panel != nil }
    var canSave: Bool {
        guard let file else { return false }
        return !readingSettings && changed && bounds.contains(value.scale) && (file.minScale...file.maxScale).contains(value.scale)
            && hasPreview && graphicsIssue == nil
    }

    func loadSettings() async {
        guard !readingSettings else { return }
        readingSettings = true
        defer { readingSettings = false }
        let before = value
        let url = settingsURL
        do {
            // Opening Documents can wait for a macOS permission prompt.
            let profile = try await Task.detached(priority: .userInitiated) {
                try SettingsFile(url: url)
            }.value
            queued = inLauncher ? try QueuedSettings.read(for: profile) : nil
            file = profile
            if value == before { value = queued ?? profile.value }
            fileIssue = nil
        } catch {
            file = nil
            queued = nil
            fileIssue = (error as? PreviewIssue)?.errorDescription ?? "Cannot read CK2 settings."
        }
        modes = Resolution.available()
        if let file { rememberResolution(file.value.resolution) }
        rememberResolution(value.resolution)
        saved = false
        render()
    }

    private func rememberResolution(_ size: Resolution) {
        if !modes.contains(size) { modes.insert(size, at: 0) }
    }

    func loadArtwork() {
        guard let game = chosenGame ?? Scenes.locateGame(),
              let fonts = (embeddedResources ?? Bundle.main.resourceURL)?.appendingPathComponent("fonts") else {
            graphicsIssue = "Select the Crusader Kings II folder in your Steam library."
            return
        }
        do {
            scenes = try Scenes(game: game, fonts: fonts)
            graphicsIssue = nil
            renderedExample = nil
            render()
        } catch {
            scenes = nil
            panel = nil
            graphicsIssue = (error as? PreviewIssue)?.errorDescription ?? "Cannot load CK2 graphics."
        }
    }

    func chooseGame() {
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.prompt = "Select"
        picker.message = "Select the folder containing ck2.app and gfx."
        if picker.runModal() == .OK {
            chosenGame = picker.url
            loadArtwork()
        }
    }

    func render() {
        guard let scenes else { return }
        guard renderedScale != value.scale || renderedExample != example else { return }
        if example == .map {
            if panel != nil { panel = nil }
            renderedExample = example
            renderedScale = value.scale
            return
        }
        guard (0.5...4).contains(value.scale),
              let image = scenes.panel(example, scale: value.scale) else {
            panel = nil
            renderedExample = nil
            return
        }
        panel = image
        renderedScale = value.scale
        renderedExample = example
    }

    func setScale(_ value: Double) {
        self.value.scale = min(bounds.upperBound, max(bounds.lowerBound, (value*20).rounded()/20))
        saved = false
        render()
    }

    func step(_ delta: Int) { setScale(value.scale + Double(delta)*0.05) }

    func changeResolution(_ size: Resolution) {
        value.width = size.width
        value.height = size.height
        saved = false
    }

    func restore() {
        guard let file else { return }
        do {
            let previous = try SettingsFile(url: file.backupURL)
            rememberResolution(previous.value.resolution)
            value = previous.value
            saved = false
            render()
        } catch { issue = "Cannot read the settings backup." }
    }

    func reset() {
        if let file { value = queued ?? file.value }
        saved = false
        render()
    }

    func cancelQueue() {
        guard inLauncher, let file, queued != nil else { return }
        do {
            try QueuedSettings.cancel(for: file)
            queued = nil
            reset()
        } catch { issue = (error as? PreviewIssue)?.errorDescription ?? "Cannot cancel pending changes." }
    }

    func save(confirmed: Bool = false) {
        guard let file, canSave else { return }
        if value.clipped && !confirmed {
            askToSave = true
            return
        }
        do {
            if inLauncher {
                try QueuedSettings.enqueue(value, for: file)
                queued = value == file.value ? nil : value
            } else {
                self.file = try file.save(value)
                saved = true
            }
        } catch { issue = (error as? PreviewIssue)?.errorDescription ?? "Cannot save CK2 settings." }
    }
}
