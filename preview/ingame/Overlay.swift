import SwiftUI

@_cdecl("ClearTextPreviewStart")
@MainActor public func startPreview() {
    guard ProcessInfo.processInfo.processName == "ck2",
          let path = ProcessInfo.processInfo.environment["SDL_DYNAMIC_API"],
          path.hasSuffix("/Preview.dylib") else { return }
    LauncherOverlay.shared.start(resources: URL(fileURLWithPath: path).deletingLastPathComponent())
}

// Unhandled pointer events must stop at the edge of our view and never
// reach SDLView's next responder (e.g. Play beneath the settings column).
private final class InputBoundary: NSView {
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}
    override func mouseMoved(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) {}
    override func rightMouseUp(with event: NSEvent) {}
    override func rightMouseDragged(with event: NSEvent) {}
    override func otherMouseDown(with event: NSEvent) {}
    override func otherMouseUp(with event: NSEvent) {}
    override func otherMouseDragged(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) {}
}

// The launcher owns the SDL view. Never install controls in the game window.
@MainActor
private final class LauncherOverlay: NSObject {
    static let shared = LauncherOverlay()
    private let activation = Activation()
    private let theatre = Theatre()
    private weak var owner: NSWindow?
    private var view: InputBoundary?
    private var model: PreviewModel?
    private var resources: URL!
    private var showing = false
    private var displayFrame: CGRect?
    private var startTick: UInt32 = 0
    private var monitor: Any?
    private var ticker: Timer?
    private var pressedPlay: PlayRequest?
    private weak var playObserver: PlayObserver?

    func start(resources: URL) {
        guard !activation.skipLauncher, ticker == nil else { return }
        self.resources = resources
        let center = NotificationCenter.default
        for name in [NSWindow.willCloseNotification, NSWindow.willMiniaturizeNotification,
                     NSWindow.willEnterFullScreenNotification, NSWindow.didChangeScreenNotification,
                     NSWindow.didResignKeyNotification, NSWindow.willStartLiveResizeNotification] {
            center.addObserver(self, selector: #selector(detach), name: name, object: nil)
        }
        center.addObserver(self, selector: #selector(detach), name: NSApplication.willResignActiveNotification, object: NSApp)
        center.addObserver(self, selector: #selector(detach), name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
        center.addObserver(self, selector: #selector(focused), name: NSWindow.didBecomeKeyNotification, object: nil)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .leftMouseDown, .leftMouseUp]) { [weak self] event in
            guard let self else { return event }
            if event.type == .leftMouseDown || event.type == .leftMouseUp {
                self.observeClick(event)
                return event
            }
            if event.type == .keyDown { self.disarmPlay() }
            return self.handle(event)
        }
        ticker = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    // Drop the input monitor, timer and artwork on the ordinary Play and
    // Continue paths as well as when Play applies a new display profile.
    private func stop() {
        ticker?.invalidate()
        ticker = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        NotificationCenter.default.removeObserver(self)
        theatre.dismiss()
        view = nil
        model = nil
        owner = nil
        pressedPlay = nil
    }

    private func disarmPlay() {
        pressedPlay = nil
        playObserver?.request = nil
    }

    private func observeClick(_ event: NSEvent) {
        let pressed = pressedPlay
        disarmPlay()
        guard !showing, let requested = model?.queued, let file = model?.file,
              let owner, event.window === owner, allowed(owner),
              PlayRequest.insideButton(event.locationInWindow) else { return }
        if event.type == .leftMouseDown {
            pressedPlay = PlayRequest(file: file, requested: requested)
        } else if let pressed, pressed.requested == requested {
            playObserver?.request = pressed
        }
    }

    @objc private func focused(_ notification: Notification) {
        refresh()
    }

    @objc private func detach(_ notification: Notification) {
        if notification.name == NSApplication.didChangeScreenParametersNotification ||
           notification.name == NSWindow.didChangeScreenNotification {
            // Auto-hiding the menu bar also changes the visible frame. Only
            // the display's full bounds are relevant to this surface.
            if showing, owner?.screen?.frame != displayFrame { removeView() }
        } else if notification.object as? NSWindow === owner || notification.name == NSApplication.willResignActiveNotification {
            removeView()
        }
    }

    private func allowed(_ window: NSWindow) -> Bool {
        guard window.isVisible, window.isKeyWindow, !window.isMiniaturized, !window.inLiveResize,
              window.styleMask.contains(.titled), !window.styleMask.contains(.fullScreen),
              let content = window.contentView, activation.permitsPreview(title: window.title, size: content.bounds.size),
              NSApp.modalWindow == nil, window.attachedSheet == nil,
              hasWindowedSDLFocus() != 0 else { return false }
        return true
    }

    private func refresh() {
        guard let current = NSApp?.keyWindow, allowed(current), let content = current.contentView else {
            removeView()
            return
        }
        if current !== owner {
            removeView()
            owner = current
            model = nil
            let observer = PlayObserver(frame: .zero)
            observer.onDetach = { [weak self] in self?.stop() }
            content.addSubview(observer)
            playObserver = observer
        }
        if let view, view.superview !== content { removeView() }
        guard view == nil else { return }
        insert(Badge { [weak self] in self?.present() }, into: content,
               frame: Badge.frame(in: content.bounds))
    }

    private func insert<V: View>(_ root: V, into content: NSView, frame: CGRect) {
        let boundary = InputBoundary(frame: frame)
        let host = NSHostingView(rootView: root)
        host.sizingOptions = []
        host.frame = boundary.bounds
        host.autoresizingMask = [.width, .height]
        boundary.addSubview(host)
        content.addSubview(boundary, positioned: .above, relativeTo: nil)
        view = boundary
    }

    private func expand() {
        guard showing, let owner, let model, model.hasPreview, allowed(owner) else { return }
        model.choosingResolution = false
        theatre.present(on: owner, model: model) { [weak self] in self?.theatre.dismiss() }
    }

    private func removeView() {
        let wasShowing = showing
        showing = false
        displayFrame = nil
        theatre.dismiss()
        if wasShowing {
            consumePreviewInput(startTick)
            model?.choosingResolution = false
            model?.askToSave = false
            model?.issue = nil
        }
        let previous = view
        view = nil
        previous?.removeFromSuperview()
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        let mods = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let shortcut = event.keyCode == 35 && mods == .option
        if !showing {
            guard shortcut && event.type == .keyDown else { return event }
            refresh()
        }
        guard let owner, event.window === owner, allowed(owner) else { return event }
        if !showing {
            consumePreviewShortcut()
            if !event.isARepeat { present() }
            return nil
        }
        if mods.contains(.command) { return event }
        consumePreviewInput(startTick)
        guard event.type == .keyDown, let model else { return nil }
        if shortcut || event.keyCode == 53 {
            if !event.isARepeat {
                if !shortcut && theatre.active { theatre.dismiss() }
                else if !shortcut && model.choosingResolution { model.choosingResolution = false }
                else if !shortcut && model.askToSave { model.askToSave = false }
                else { removeView() }
            }
        } else if mods.isEmpty {
            switch event.keyCode {
            case 49 where theatre.active:
                if !event.isARepeat { model.controlsVisible.toggle() }
            case 36 where model.hasPreview && !model.askToSave:
                if !event.isARepeat {
                    if theatre.active { theatre.dismiss() } else { expand() }
                }
            case 120 where model.example == .map:
                if !event.isARepeat { model.showCharacter.toggle() }
            case 123, 125: model.step(-1)
            case 124, 126: model.step(1)
            default: break
            }
        }
        return nil
    }

    private func present() {
        guard !showing, let owner, allowed(owner), let content = owner.contentView else { return }
        removeView()
        startTick = SDL_GetTicks()
        displayFrame = owner.screen?.frame
        showing = true
        let preview = model ?? PreviewModel(settingsURL: activation.settingsURL, embeddedResources: resources,
                                            game: Bundle.main.bundleURL.deletingLastPathComponent())
        model = preview
        if preview.scenes == nil { preview.loadArtwork() }
        if !preview.changed { Task { await preview.loadSettings() } }
        insert(EmbeddedPreview(model: preview, expand: { [weak self] in self?.expand() },
                               close: { [weak self] in self?.removeView() }),
               into: content, frame: content.bounds)
    }
}
