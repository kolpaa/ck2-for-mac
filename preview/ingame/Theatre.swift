import SwiftUI

// Presentation is a passive surface of this process. SDL's normal window
// stays key, at its original size, on its original display, with its own loop.
private final class ProjectionWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class ProjectionView: NSHostingView<DisplayPreview> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct DisplayPreview: View {
    @ObservedObject var model: PreviewModel
    let close: () -> Void

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black
            GameScreen(model: model).frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { model.controlsVisible.toggle() }
            if model.controlsVisible {
                HStack(spacing: 14) {
                    if model.example == .map {
                        CharacterButton(model: model)
                    }
                    HStack(spacing: 5) {
                        CourtArrow(next: false, label: "Decrease scale") { model.step(-1) }
                            .disabled(model.value.scale <= model.bounds.lowerBound)
                        Text(scaleLabel(model.value.scale)).font(CourtArt.heading(15)).foregroundStyle(CourtArt.gold)
                            .frame(width: 62)
                        CourtArrow(next: true, label: "Increase scale") { model.step(1) }
                            .disabled(model.value.scale >= model.bounds.upperBound)
                    }
                    CourtButton("Back", gold: true, action: close).frame(width: 85)
                }
                .foregroundStyle(CourtArt.ivory)
                .padding(.horizontal, 24).padding(.vertical, 8)
                .background(CourtArt.sprite("menu_settings_bg", inset: 25))
                .shadow(color: .black.opacity(0.8), radius: 3, y: 1)
                .padding(.bottom, 16)
            }
        }.ignoresSafeArea()
    }
}

@MainActor
final class Theatre {
    private var screenWindow: NSWindow?
    private weak var preview: PreviewModel?
    private let autoHide: NSApplication.PresentationOptions = [.autoHideDock, .autoHideMenuBar]
    private var changedOptions = false

    var active: Bool { screenWindow != nil }
    func present(on owner: NSWindow, model: PreviewModel, close: @escaping () -> Void) {
        guard !active, owner.isKeyWindow, NSApp.isActive, let screen = owner.screen else { return }
        let frame = screen.frame
        let window = ProjectionWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isExcludedFromWindowsMenu = true
        window.hidesOnDeactivate = true
        window.hasShadow = false
        window.backgroundColor = .black
        window.animationBehavior = .none
        window.level = .normal
        window.collectionBehavior = [.transient, .ignoresCycle]
        window.title = "UI Preview"
        model.controlsVisible = false
        let host = ProjectionView(rootView: DisplayPreview(model: model, close: close))
        host.sizingOptions = []
        host.frame = CGRect(origin: .zero, size: frame.size)
        window.contentView = host
        screenWindow = window
        preview = model
        // Auto-hide allows both edges, Cmd+Tab, Mission Control and Force Quit.
        // Never replace existing SDL presentation flags or change display mode.
        if NSApp.presentationOptions.isEmpty {
            changedOptions = true
            NSApp.presentationOptions = autoHide
        }
        guard active, owner.isKeyWindow, NSApp.isActive else { dismiss(); return }
        window.setFrame(frame, display: false)
        window.order(.above, relativeTo: owner.windowNumber)
        guard owner.isKeyWindow, window.isVisible, window.frame == frame else {
            dismiss()
            model.issue = "Fullscreen unavailable."
            return
        }
        model.enlarged = true
    }

    func dismiss() {
        guard let window = screenWindow else { return }
        screenWindow = nil
        preview?.enlarged = false
        preview = nil
        window.orderOut(nil)
        window.contentView = nil
        window.close()
        if changedOptions && NSApp.presentationOptions == autoHide { NSApp.presentationOptions = [] }
        changedOptions = false
    }
}
