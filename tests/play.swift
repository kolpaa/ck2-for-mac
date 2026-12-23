// Build as "ck2" in an isolated directory to exercise both process guards.
import Foundation

@main
struct PlayTests {
    static func main() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("CK2 Play " + UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: dir) }
        let url = dir.appendingPathComponent("settings.txt")
        let pending = url.appendingPathExtension("cleartext-pending")
        let graphics = "graphics={ size={x=1920 y=1200} gui_scale=1.450000 fullScreen=yes borderless=no }"
        let selected = DisplaySettings(width: 3024, height: 1964, scale: 2)
        let old = Data((graphics + "\nlast_mods={mod/old.mod}").utf8)
        let final = Data((graphics + "\nvolume=42\nlast_mods={\"mod/A B.mod\" mod/ck2_cleartext_2x.mod}\nlast_dlcs={dlc/dlc074.dlc}").utf8)
        let argv = ["ck2", "-userdir", dir.path, "-debug", "-mod=mod/old.mod", "-exclude_dlc", "dlc/dlc001.dlc"]

        // Make the pre-Play stamp deterministic, even on a coarse filesystem.
        func reset() throws -> SettingsFile {
            try old.write(to: url)
            try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 100)], ofItemAtPath: url.path)
            return try SettingsFile(url: url)
        }
        let file = try reset()
        precondition(PlayRequest.insideButton(CGPoint(x: 800, y: 46)))
        for p in [CGPoint(x: 210, y: 46), CGPoint(x: 640, y: 46), CGPoint(x: 751, y: 70),
                  CGPoint(x: 956, y: 40), CGPoint(x: 755, y: 10)] {
            precondition(!PlayRequest.insideButton(p))
        }
        if ProcessInfo.processInfo.processName == "ck2" {
            precondition(SettingsFile.gameRunning() && !SettingsFile.gameRunning(excludingLauncher: true))
            precondition((try? file.save(selected)) == nil)
        }
        do {
            let other = Process()
            let path = dir.appendingPathComponent("ck2-launch")
            try fm.copyItem(at: URL(fileURLWithPath: "/bin/sleep"), to: path)
            other.executableURL = path
            other.arguments = ["10"]
            try other.run()
            defer { other.terminate(); other.waitUntilExit() }
            precondition(SettingsFile.gameRunning(excludingLauncher: true))
            precondition((try? file.save(selected, fromLauncher: true)) == nil)
        }
        func request() throws -> PlayRequest {
            try QueuedSettings.enqueue(selected, for: file)
            return PlayRequest(file: file, requested: selected)!
        }
        func skipped(_ click: PlayRequest, _ args: [String], _ expected: Data, queued: Bool) throws {
            let launch = try click.prepare(arguments: args)
            precondition(launch == nil && (try? Data(contentsOf: url)) == expected)
            precondition(fm.fileExists(atPath: pending.path) == queued && !fm.fileExists(atPath: file.backupURL.path))
        }
        // No launcher write, no actual click promotion, no late application after Undo.
        let cancelled = try request()
        try skipped(cancelled, argv, old, queued: true)
        try QueuedSettings.cancel(for: file)
        try final.write(to: url)
        try skipped(cancelled, argv, final, queued: false)
        _ = try reset()
        let stale = try request()
        try final.write(to: url)
        try skipped(stale, argv + ["-skiplauncher"], final, queued: true)
        let invalid = Data((graphics + "\nlast_mods={mod/ok.mod invalid}").utf8)
        try invalid.write(to: url)
        try skipped(stale, argv, invalid, queued: true)
        let changed = Data(graphics.replacingOccurrences(of: "1920", with: "1800").utf8)
        try changed.write(to: url)
        precondition(PlayRequest(file: file, requested: selected) == nil)
        try skipped(stale, argv, changed, queued: false)
        _ = try reset()
        let replaced = try request()
        try QueuedSettings.enqueue(DisplaySettings(width: 1920, height: 1200, scale: 1.6), for: file)
        try final.write(to: url)
        try skipped(replaced, argv, final, queued: true)

        _ = try reset()
        let click = try request()
        try final.write(to: url)
        let flags = try click.prepare(arguments: argv)
        precondition(flags == ["-userdir", dir.path, "-debug", "-skiplauncher", "-mod=mod/A B.mod",
                               "-mod=mod/ck2_cleartext_2x.mod", "-exclude_dlc=dlc/dlc074.dlc"])
        let profile = try SettingsFile(url: url)
        precondition(profile.value == selected && profile.fullscreen && !profile.borderless)
        precondition((try? Data(contentsOf: file.backupURL)) == final)
        precondition(!fm.fileExists(atPath: pending.path))
        let second = try click.prepare(arguments: argv)
        precondition(second == nil)
        print("OK — Play bounds, process guards, Undo, conflicts, launch options, DLC, backup and one-shot handoff")
    }
}
