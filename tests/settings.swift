// swiftc -whole-module-optimization preview/Settings.swift tests/settings.swift -o /tmp/test-settings && /tmp/test-settings
import Foundation
import Darwin

@main
struct SettingsTests {
    static func rejects<T>(_ action: @autoclosure () throws -> T, line: UInt = #line) {
        do {
            _ = try action()
            fatalError("Expected failure at line \(line)")
        } catch { precondition(error is LocalizedError, "Unexpected error at line \(line): \(error)") }
    }

    static func main() throws {
        if CommandLine.arguments.last == "--simulate-game" {
            sleep(10)
            return
        }
        let manager = FileManager.default
        let dir = manager.temporaryDirectory.appendingPathComponent("CK2 Тест " + UUID().uuidString)
        try manager.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: dir) }
        let url = dir.appendingPathComponent("settings.txt")
        let foreign = dir.appendingPathComponent("other.txt")
        let initial = DisplaySettings(width: 1280, height: 800, scale: 1.25)
        let updated = DisplaySettings(width: 3024, height: 1964, scale: 2)
        func write(_ data: Data) throws {
            try data.write(to: url)
            try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }

        rejects(try SettingsFile(url: url))
        let lines = [
            "# graphics = { size = { x=400 y=300 } }",
            "other={size={x=200 y=399} gui_scale=1.2}",
            "graphics = {",
            "  gui_scale = 1.25  # gui_scale = 7",
            "  fullScreen=no borderless=yes",
            "  gui_scale_min=1.10 gui_scale_max=2.50000 gui_scale_font_replacement=1.010000",
            "  extra={ nested={ x=12 y=34 } }",
            "  size = { y = 800 x=1280 }",
            "}",
            "outliner={ 1 4 5 6 }",
            #"last_mods={"mod/Foo # } graphics={ \"size\" =.mod"}"#,
            "player=\""
        ]
        let suffix = Data([0xcf, 0xf0, 0xe8, 0xe2, 0xe5, 0xf2, 34, 13, 10]) // CP1251
        let text = lines.joined(separator: "\r\n")
        let original = Data(text.utf8) + suffix
        let desired = Data(text.replacingOccurrences(of: "1.25 ", with: "2.000000 ")
                                .replacingOccurrences(of: "800 x=1280", with: "1964 x=3024").utf8) + suffix
        try write(original)
        let start = try SettingsFile(url: url)
        precondition(start.value == initial && !start.fullscreen && start.borderless)
        precondition(start.minScale == 1.1 && start.maxScale == 2.5)
        let backup = start.backupURL
        _ = try start.save(initial)
        precondition(!manager.fileExists(atPath: backup.path))
        // A temporary process named ck2 exercises the real running-game check.
        let stub = dir.appendingPathComponent("ck2")
        try manager.copyItem(at: URL(fileURLWithPath: CommandLine.arguments[0]), to: stub)
        let child = Process()
        child.executableURL = stub
        child.arguments = ["--simulate-game"]
        try child.run()
        precondition(SettingsFile.gameRunning())
        rejects(try start.save(updated))
        child.terminate()
        child.waitUntilExit()
        precondition(tryEqual(url, original) && !manager.fileExists(atPath: backup.path))
        for bad in [0.0, .nan, .infinity, 1, 2.51] {
            var setting = updated
            setting.scale = bad
            rejects(try start.save(setting))
        }
        rejects(try start.save(DisplaySettings(width: 0, height: 720, scale: 2)))
        rejects(try start.save(DisplaySettings(width: 1280, height: -1, scale: 2)))
        let next = try start.save(updated)
        precondition(tryEqual(url, desired) && tryEqual(backup, original))
        precondition(next.value == updated)
        for file in [url, backup] {
            let mode = try manager.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
            precondition(mode == 0o600)
        }

        // Stale readers may not replace either file, even for an unrelated edit.
        rejects(try start.save(updated))
        let external = desired + Data("music_volume=0\n".utf8)
        try write(external)
        rejects(try next.save(initial))
        precondition(tryEqual(url, external) && tryEqual(backup, original))
        try write(desired)
        let previous = try SettingsFile(url: backup)
        _ = try next.save(previous.value)
        let reverted = try SettingsFile(url: url)
        precondition(reverted.value == initial && tryEqual(backup, desired))
        let fd = open(url.path, O_RDONLY | O_EXLOCK)
        precondition(fd >= 0)
        rejects(try reverted.save(updated))
        close(fd)

        // Do not follow symbolic or hard links, including dangling backup links.
        try manager.removeItem(at: backup)
        try manager.createSymbolicLink(at: backup, withDestinationURL: foreign)
        rejects(try reverted.save(updated))
        precondition(!manager.fileExists(atPath: foreign.path))
        try manager.removeItem(at: backup)
        try manager.moveItem(at: url, to: foreign)
        try manager.createSymbolicLink(at: url, withDestinationURL: foreign)
        rejects(try SettingsFile(url: url))
        rejects(try reverted.save(updated))
        try manager.removeItem(at: url)
        try manager.linkItem(at: foreign, to: url)
        rejects(try SettingsFile(url: url))
        try manager.removeItem(at: url)
        try write(original)
        try manager.linkItem(at: foreign, to: backup)
        rejects(try start.save(updated))
        let linkedBackup = try Data(contentsOf: backup)
        precondition(tryEqual(url, original) && tryEqual(foreign, linkedBackup))

        for broken in [
            "graphics={size={x=1280 y=800} gui_scale=1 gui_scale=2}",
            "graphics={size={x=1280 y=800 y=900} gui_scale=1}",
            "graphics={size={x=1280 y=800} gui_scale=1} graphics={}",
            "graphics={size={x=1280 y=800} size={} gui_scale=1}",
            "graphics={size={x=1280 y=800} gui_scale=nan}",
            "graphics={size={x=1280 y=800} gui_scale=inf}",
            "graphics={size={x=1280 y=800} gui_scale=1e-300}",
            "graphics={size={x=0 y=800} gui_scale=1}",
            "graphics={size={x=1280 y=800} gui_scale=1 gui_scale_min=2 gui_scale_max=1}",
            "graphics={size={x=1280 y=800} gui_scale=2",
            "graphics={x=1280 y=800 gui_scale=1}",
            "graphics={size={x=1280 y=800} gui_scale=1} mods={\"bad}"
        ] {
            try write(Data(broken.utf8))
            rejects(try SettingsFile(url: url))
        }

        try manager.removeItem(at: backup)
        let bom = Data([0xef, 0xbb, 0xbf])
        let basic = "graphics = { size={x=1280 y=800} gui_scale=1.250 }\n"
        try write(bom + Data(basic.utf8))
        let basicFile = try SettingsFile(url: url)
        precondition(basicFile.value == initial && basicFile.minScale == 1 && basicFile.maxScale == 3)
        _ = try basicFile.save(DisplaySettings(width: 1280, height: 960, scale: 1.25))
        precondition(tryEqual(url, bom + Data(basic.replacingOccurrences(of: "800", with: "960").utf8)))
        print("OK — чтение, сохранение, копии, защита от конфликтов, ссылок и повреждений.")
    }

    private static func tryEqual(_ url: URL, _ bytes: Data) -> Bool {
        (try? Data(contentsOf: url)) == bytes
    }
}
