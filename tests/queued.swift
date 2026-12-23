// d=$(mktemp -d)
// swiftc -whole-module-optimization preview/{Settings,QueuedSettings}.swift preview/ingame/{Activation,Apply}.swift -o "$d/Apply"
// swiftc -whole-module-optimization preview/{Settings,QueuedSettings}.swift tests/queued.swift -o "$d/check" && "$d/check" "$d/Apply"
import Foundation
import Darwin

@main
struct QueuedTests {
    static func rejects<T>(_ action: @autoclosure () throws -> T, line: UInt = #line) {
        do {
            _ = try action()
            fatalError("Expected failure at line \(line)")
        } catch { precondition(error is LocalizedError) }
    }

    static func main() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("CK2 Очередь " + UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: dir) }
        let url = dir.appendingPathComponent("settings.txt")
        let queue = url.appendingPathExtension("cleartext-pending")
        let backup = url.appendingPathExtension("cleartext-backup")
        let foreign = dir.appendingPathComponent("other.txt")
        func exists(_ path: URL) -> Bool { fm.fileExists(atPath: path.path) }
        func same(_ path: URL, _ bytes: Data) -> Bool { (try? Data(contentsOf: path)) == bytes }
        func settings(_ x: Int = 3024, _ y: Int = 1964, _ scale: String = "2.0", volume: Int = 80) -> Data {
            var data = Data("graphics={ size={x=\(x) y=\(y)} gui_scale=\(scale) gui_scale_max=2.5 }\r\nvolume=\(volume)\r\nplayer=\"".utf8)
            data.append(contentsOf: [0xff, 34, 13, 10])
            return data
        }
        let selected = DisplaySettings(width: 1920, height: 1200, scale: 1.5)
        let alternative = DisplaySettings(width: 1800, height: 1125, scale: 1.25)
        let original = settings()
        let wrapper = dir.appendingPathComponent("ck2-launch")
        try Data("#!/bin/sh\n\"$@\"\nexit $?\n".utf8).write(to: wrapper)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: wrapper.path)
        func launch(_ path: String, status: Int32 = 0, asLauncher: Bool = false) throws {
            if CommandLine.arguments.count == 1 {
                if status != 64 { try QueuedSettings.apply(to: url) }
                return
            }
            let helper = Process()
            helper.executableURL = wrapper
            helper.arguments = [CommandLine.arguments[1]] + (asLauncher
                ? ["--launch", "-userdir=\(dir.path)", "-mod=mod/ck2_cleartext_2x.mod"] : [path])
            helper.standardError = FileHandle.nullDevice
            try helper.run()
            helper.waitUntilExit()
            precondition(helper.terminationStatus == status)
        }
        // An absent request must not open even an invalid settings.txt.
        try launch("settings.txt", status: 64)
        try launch(url.path)
        precondition(!exists(url))
        try fm.createSymbolicLink(at: url, withDestinationURL: foreign)
        try launch(url.path)
        try fm.removeItem(at: url)
        try original.write(to: url)
        let start = try SettingsFile(url: url)
        let missing = try QueuedSettings.read(for: start)
        precondition(missing == nil)
        try QueuedSettings.cancel(for: start)
        try QueuedSettings.enqueue(selected, for: start)
        let mode = try fm.attributesOfItem(atPath: queue.path)[.posixPermissions] as? Int
        precondition(mode == 0o600 && same(url, original) && !exists(backup))
        let first = try QueuedSettings.read(for: start)
        precondition(first == selected)
        try QueuedSettings.enqueue(alternative, for: start)
        let second = try QueuedSettings.read(for: start)
        precondition(second == alternative)
        let valid = try Data(contentsOf: queue)
        for scale in [Double.nan, 0, 0.5, 2.51, 4] {
            rejects(try QueuedSettings.enqueue(DisplaySettings(width: 1280, height: 800, scale: scale), for: start))
        }
        rejects(try QueuedSettings.enqueue(DisplaySettings(width: -1, height: 800, scale: 1), for: start))
        precondition(same(queue, valid))
        try QueuedSettings.cancel(for: start)
        precondition(!exists(queue))
        try QueuedSettings.enqueue(selected, for: start)
        try QueuedSettings.enqueue(start.value, for: start)
        precondition(!exists(queue) && same(url, original))

        // Each of the three changed fields invalidates the request permanently.
        for modified in [settings(3072), settings(3024, 1920), settings(3024, 1964, "1.5")] {
            try QueuedSettings.enqueue(selected, for: start)
            try modified.write(to: url)
            rejects(try QueuedSettings.enqueue(alternative, for: start))
            try launch(url.path)
            precondition(!exists(queue) && same(url, modified) && !exists(backup))
            try original.write(to: url)
            try launch(url.path)
            precondition(same(url, original))
        }
        try QueuedSettings.enqueue(selected, for: start)
        try settings(1440, 900).write(to: url)
        let stale = try QueuedSettings.read(for: start)
        precondition(stale == nil && !exists(queue))
        try original.write(to: url)

        // Do not touch unfamiliar data or follow links while enqueuing, cancelling, or applying.
        func rejectUnsafeRequest() {
            rejects(try QueuedSettings.read(for: start))
            rejects(try QueuedSettings.enqueue(alternative, for: start))
            rejects(try QueuedSettings.cancel(for: start))
            rejects(try QueuedSettings.apply(to: url))
            precondition(same(url, original) && !exists(backup))
        }
        try valid.write(to: foreign)
        try fm.createSymbolicLink(at: queue, withDestinationURL: foreign)
        rejectUnsafeRequest()
        try fm.removeItem(at: queue)
        try fm.linkItem(at: foreign, to: queue)
        rejectUnsafeRequest()
        try fm.removeItem(at: queue)
        precondition(same(foreign, valid))
        for broken in [Data(), Data("{broken".utf8), Data(repeating: 65, count: 4097)] {
            try broken.write(to: queue)
            rejectUnsafeRequest()
            precondition(same(queue, broken))
        }
        try fm.removeItem(at: queue)
        try QueuedSettings.enqueue(selected, for: start)
        let locked = open(queue.path, O_RDONLY | O_EXLOCK)
        precondition(locked >= 0)
        rejectUnsafeRequest()
        close(locked)
        let edited = settings(3024, 1964, "2.000000", volume: 20)
        try edited.write(to: url)
        let pending = try QueuedSettings.read(for: start)
        precondition(pending == selected)
        if SettingsFile.gameRunning() {
            rejects(try QueuedSettings.apply(to: url))
            precondition(same(url, edited) && exists(queue) && !exists(backup))
            print("PARTIAL — busy game protected. Close CK2 and rerun for the apply test.")
            try fm.removeItem(at: dir)
            exit(75)
        }
        try fm.createSymbolicLink(at: backup, withDestinationURL: foreign)
        rejects(try QueuedSettings.apply(to: url))
        precondition(exists(queue) && same(url, edited) && same(foreign, valid))
        try fm.removeItem(at: backup)
        try launch(url.path, asLauncher: true)
        let expected = settings(1920, 1200, "1.500000", volume: 20)
        precondition(!exists(queue) && same(url, expected) && same(backup, edited))
        try launch(url.path)
        precondition(same(url, expected) && same(backup, edited))
        print("OK — queue, replace, cancel, links, validation, conflicts, backup, preservation and one-shot launch")
    }
}
