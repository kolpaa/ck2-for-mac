import AppKit
import Darwin

// CK2 3.3.5.1 caches the display options before its launcher opens. On Play
// it writes that cache back along with the final mod and DLC selection.
// Use the launcher's own teardown as the boundary, before the game creates
// its SDL window. No delay, file watcher or display mode switch is involved.
struct PlayRequest {
    let settings: URL
    let requested: DisplaySettings
    private let stamp: timespec

    // launcher/interface/main.gui and big_button_300.dds, in the fixed
    // 1000×600 launcher's coordinates. AppKit's origin is at bottom left.
    static func insideButton(_ point: CGPoint) -> Bool {
        CGRect(x: 651, y: 600 - 531 - 52, width: 300, height: 52).contains(point)
    }

    private static func modified(_ url: URL) -> timespec? {
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        return info.st_mtimespec
    }

    init?(file: SettingsFile, requested: DisplaySettings) {
        guard let stamp = Self.modified(file.url),
              (try? SettingsFile(url: file.url).value) == file.value else { return nil }
        self.settings = file.url
        self.requested = requested
        self.stamp = stamp
    }

    func prepare(arguments: [String]) throws -> [String]? {
        guard let latest = Self.modified(settings),
              latest.tv_sec != stamp.tv_sec || latest.tv_nsec != stamp.tv_nsec else { return nil }
        let profile = try SettingsFile(url: settings)
        guard let selection = Activation.playArguments(from: profile.original) else { return nil }
        // Keep -userdir, Steam parameters and other game options. The launcher
        // has already resolved any initial mod/DLC flags into its final lists.
        var flags: [String] = []
        var args = arguments.dropFirst().makeIterator()
        while let argument = args.next() {
            let key = argument.prefix(while: { $0 != "=" }).lowercased()
            switch key {
            case "-skiplauncher": return nil
            case "-mod", "-exclude_dlc":
                if !argument.contains("="), args.next() == nil { return nil }
            case "-userdir":
                flags.append(argument)
                if !argument.contains("=") {
                    guard let path = args.next() else { return nil }
                    flags.append(path)
                }
            default: flags.append(argument)
            }
        }
        guard try QueuedSettings.apply(to: settings, onPlay: (requested, profile)) else { return nil }
        return flags + ["-skiplauncher"] + selection
    }
}

// This zero-sized view stays with SDL even when the preview loses focus.
// Only the launcher removing its content view can complete an armed click.
final class PlayObserver: NSView {
    var request: PlayRequest?
    var onDetach: (() -> Void)?

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        guard newWindow == nil, window?.title == "Crusader Kings II" else { return }
        onDetach?()
        onDetach = nil
        guard let request else { return }
        self.request = nil
        let binary = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/ck2").path
        guard FileManager.default.isExecutableFile(atPath: binary) else { return }
        do {
            guard let flags = try request.prepare(arguments: CommandLine.arguments) else { return }
            try Self.startGame(binary, flags: flags)
        } catch {
            // The original Play action is still in progress. Do not block it.
            fputs("CK2 Preview — \(error.localizedDescription)\n", stderr)
        }
    }

    // Replace the launcher in its own PID. Inherit Steam's environment and
    // standard streams, but no open game archives, sockets or profile locks.
    private static func startGame(_ binary: String, flags: [String]) throws {
        func check(_ result: Int32) throws {
            if result != 0 { throw POSIXError(POSIXErrorCode(rawValue: result) ?? .EIO) }
        }
        var attrs: posix_spawnattr_t?
        try check(posix_spawnattr_init(&attrs))
        defer { posix_spawnattr_destroy(&attrs) }
        try check(posix_spawnattr_setflags(&attrs, Int16(POSIX_SPAWN_SETEXEC | POSIX_SPAWN_CLOEXEC_DEFAULT)))
        var actions: posix_spawn_file_actions_t?
        try check(posix_spawn_file_actions_init(&actions))
        defer { posix_spawn_file_actions_destroy(&actions) }
        for fd in STDIN_FILENO...STDERR_FILENO where fcntl(fd, F_GETFD) != -1 {
            try check(posix_spawn_file_actions_addinherit_np(&actions, fd))
        }
        var argv = ([binary] + flags).map { strdup($0) }
        defer { argv.forEach { free($0) } }
        guard !argv.contains(nil) else { throw POSIXError(.ENOMEM) }
        argv.append(nil)
        try check(posix_spawn(nil, binary, &actions, &attrs, &argv, environ))
    }
}
