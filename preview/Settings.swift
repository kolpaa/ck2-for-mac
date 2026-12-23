import Foundation
import Darwin

struct DisplaySettings: Equatable, Codable {
    var width: Int
    var height: Int
    var scale: Double
}

// Only these messages can be shown directly, regardless of the system language.
protocol PreviewIssue: LocalizedError {}

private enum ProfileError: String, PreviewIssue {
    case missing = "Missing settings.txt. Run CK2 once and quit."
    case unreadable = "Cannot read CK2 settings. Check access to Documents."
    case unsafe = "The settings file must be a regular file without links."
    case malformed = "Cannot read display settings in settings.txt."
    case invalid = "Resolution or UI scale is out of range."
    case busy = "Quit CK2 and its launcher before saving."
    case conflict = "Settings changed. Reload before saving."
    case backup = "Backup failed. Settings unchanged."
    case write = "Cannot save CK2 settings. Check permissions and disk space."
    var errorDescription: String? { rawValue }
}

// CK2 can store non-UTF-8 player names and mod paths. Track byte offsets of
// the numeric values so we never have to re-encode or reformat the file.
private struct ProfileParser {
    let bytes: Data
    private var cursor: Int

    init(_ bytes: Data) {
        self.bytes = bytes
        cursor = bytes.starts(with: [0xef, 0xbb, 0xbf]) ? 3 : 0
    }

    private mutating func token() throws -> Range<Int>? {
        while cursor < bytes.count {
            let start = cursor
            let byte = bytes[cursor]
            cursor += 1
            switch byte {
            case 9, 10, 13, 32: continue
            case 35:  // # comment
                while cursor < bytes.count && bytes[cursor] != 10 && bytes[cursor] != 13 { cursor += 1 }
                continue
            case 34:  // quoted string, possibly containing braces or a comment sign
                while cursor < bytes.count {
                    let ch = bytes[cursor]
                    cursor += 1
                    if ch == 34 { return start..<cursor }
                    if ch == 92 { cursor += 1 }
                }
                throw ProfileError.malformed
            case 61, 123, 125: break  // = { }
            default:
                while cursor < bytes.count && ![9, 10, 13, 32, 34, 35, 61, 123, 125].contains(bytes[cursor]) {
                    cursor += 1
                }
            }
            return start..<cursor
        }
        return nil
    }

    mutating func parse() throws -> [String: Range<Int>] {
        var fields: [String: Range<Int>] = [:]
        var scope: [String] = []
        var current = try token()
        while let keyRange = current {
            let key = String(decoding: bytes[keyRange], as: UTF8.self).lowercased()
            current = try token()
            if key == "}" {
                guard scope.popLast() != nil else { throw ProfileError.malformed }
                continue
            }
            let block = (scope.isEmpty && key == "graphics") || (scope == ["graphics"] && key == "size")
            let scalar = (scope == ["graphics", "size"] && ["x", "y"].contains(key)) ||
                (scope == ["graphics"] && ["gui_scale", "gui_scale_min", "gui_scale_max", "fullscreen", "borderless"].contains(key))

            // Unnamed list entries are legal, e.g. outliner={1 2 3} and last_mods={"..."}.
            guard let separator = current, bytes[separator.lowerBound] == 61 else {
                guard !block && !scalar && key != "=" else { throw ProfileError.malformed }
                if key == "{" { scope.append("") }
                continue
            }
            guard key != "=", key != "{", let value = try token(),
                  ![61, 125].contains(bytes[value.lowerBound]) else { throw ProfileError.malformed }
            let opensBlock = bytes[value.lowerBound] == 123
            if block || scalar {
                guard block == opensBlock, fields[key] == nil else { throw ProfileError.malformed }
                fields[key] = value
            }
            if opensBlock { scope.append(key) }
            current = try token()
        }
        guard scope.isEmpty else { throw ProfileError.malformed }
        return fields
    }
}

struct SettingsFile {
    static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Documents/Paradox Interactive/Crusader Kings II/settings.txt")
    }

    let url: URL
    var backupURL: URL { url.appendingPathExtension("cleartext-backup") }
    let value: DisplaySettings
    let minScale: Double
    let maxScale: Double
    let fullscreen: Bool
    let borderless: Bool
    let original: Data
    private let fields: [String: Range<Int>]

    init(url: URL) throws {
        let handle = try Self.openFile(url)
        defer { try? handle.close() }
        try self.init(url: url, data: Self.read(handle))
    }

    private init(url: URL, data: Data) throws {
        var parser = ProfileParser(data)
        let ranges = try parser.parse()
        func text(_ key: String, fallback: String = "") -> String {
            guard let range = ranges[key] else { return fallback }
            return String(decoding: data[range], as: UTF8.self).lowercased()
        }
        func flag(_ key: String, fallback: String) throws -> Bool {
            switch text(key, fallback: fallback) {
            case "yes": return true
            case "no": return false
            default: throw ProfileError.malformed
            }
        }
        func decimal(_ key: String, fallback: String = "") -> Double? {
            let token = text(key, fallback: fallback)
            guard token.utf8.allSatisfy({ (48...57).contains($0) || $0 == 46 }) else { return nil }
            return Double(token)
        }
        guard let x = UInt16(text("x")), x > 0, let y = UInt16(text("y")), y > 0,
              let scale = decimal("gui_scale"), (0.5...4.0).contains(scale),
              let minimum = decimal("gui_scale_min", fallback: "1"),
              let maximum = decimal("gui_scale_max", fallback: "3"),
              minimum > 0, maximum.isFinite, minimum <= maximum else { throw ProfileError.malformed }
        self.url = url
        original = data
        fields = ranges
        value = DisplaySettings(width: Int(x), height: Int(y), scale: scale)
        minScale = minimum
        maxScale = maximum
        fullscreen = try flag("fullscreen", fallback: "yes")
        borderless = try flag("borderless", fallback: "no")
    }

    static func gameRunning(excludingLauncher: Bool = false) -> Bool {
        // macOS pgrep excludes its ancestors, including this process. Keep
        // normal writes blocked inside CK2, even if it is the only instance.
        if !excludingLauncher && ProcessInfo.processInfo.processName == "ck2" { return true }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        process.arguments = ["-x", "ck2|ck2-launch"]
        process.standardOutput = FileHandle.nullDevice
        do { try process.run() } catch { return true }
        process.waitUntilExit()
        return process.terminationStatus != 1
    }

    private static func openFile(_ url: URL, lock: Bool = false) throws -> FileHandle {
        guard url.isFileURL else { throw ProfileError.unsafe }
        let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK | (lock ? O_EXLOCK : 0))
        guard fd >= 0 else {
            if errno == ENOENT { throw ProfileError.missing }
            if errno == ELOOP { throw ProfileError.unsafe }
            if errno == EWOULDBLOCK { throw ProfileError.conflict }
            throw ProfileError.unreadable
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_nlink == 1, info.st_size < 1_048_576 else { throw ProfileError.unsafe }
        return handle
    }

    private static func read(_ handle: FileHandle) throws -> Data {
        do { return try handle.readToEnd() ?? Data() }
        catch { throw ProfileError.unreadable }
    }

    private func backup() throws {
        var info = stat()
        if lstat(backupURL.path, &info) == 0 {
            guard info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1 else { throw ProfileError.unsafe }
        } else if errno != ENOENT { throw ProfileError.backup }

        // Stage a private copy alongside the destination. A failed write must
        // leave both the old backup and settings intact.
        let temp = url.deletingLastPathComponent().appendingPathComponent(".cleartext-" + UUID().uuidString)
        let fd = open(temp.path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw ProfileError.backup }
        defer { unlink(temp.path) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        do {
            try file.write(contentsOf: original)
            try file.synchronize()
            try file.close()
        } catch { throw ProfileError.backup }
        guard rename(temp.path, backupURL.path) == 0 else { throw ProfileError.backup }
    }

    func validate(_ newValue: DisplaySettings) throws {
        guard (1...65535).contains(newValue.width), (1...65535).contains(newValue.height),
              (minScale...maxScale).contains(newValue.scale), (1.0...3.0).contains(newValue.scale)
        else { throw ProfileError.invalid }
    }

    func save(_ newValue: DisplaySettings, fromLauncher: Bool = false) throws -> SettingsFile {
        try validate(newValue)
        guard !Self.gameRunning(excludingLauncher: fromLauncher) else { throw ProfileError.busy }
        let handle = try Self.openFile(url, lock: true)
        defer { try? handle.close() }
        guard try Self.read(handle) == original else { throw ProfileError.conflict }
        if newValue == value { return self }

        guard let x = fields["x"], let y = fields["y"], let scale = fields["gui_scale"] else {
            throw ProfileError.malformed
        }
        var changes: [(Range<Int>, String)] = []
        if newValue.width != value.width { changes.append((x, String(newValue.width))) }
        if newValue.height != value.height { changes.append((y, String(newValue.height))) }
        if newValue.scale != value.scale {
            changes.append((scale, String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), newValue.scale)))
        }
        var result = original
        for (range, string) in changes.sorted(by: { $0.0.lowerBound > $1.0.lowerBound }) {
            result.replaceSubrange(range, with: string.utf8)
        }
        let updated = try SettingsFile(url: url, data: result)
        try backup()
        guard !Self.gameRunning(excludingLauncher: fromLauncher) else { throw ProfileError.busy }
        guard try SettingsFile(url: url).original == original else { throw ProfileError.conflict }
        do { try result.write(to: url, options: .atomic) } catch { throw ProfileError.write }
        return updated
    }
}
