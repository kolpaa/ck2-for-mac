import Foundation
import Darwin

/// Only the three display fields are queued. CK2 can rewrite the rest of the
/// profile on exit, so the launcher always edits a fresh copy using SettingsFile.
struct QueuedSettings: Codable {
    private let original: DisplaySettings
    private let requested: DisplaySettings

    private enum QueueError: String, PreviewIssue {
        case changed = "Settings changed. Reload before saving."
        case unsafe = "Cannot read settings for the next launch."
        case write = "Cannot update settings for the next launch."
        var errorDescription: String? { rawValue }
    }

    private static func pendingURL(_ settings: URL) -> URL {
        settings.appendingPathExtension("cleartext-pending")
    }

    // Lock an existing request until the caller has finished applying or
    // replacing it. The exclusive rename below also covers two first writers.
    private struct Pending {
        let handle: FileHandle
        let url: URL
        let request: QueuedSettings

        init?(_ settings: URL) throws {
            let path = pendingURL(settings)
            let fd = open(path.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK | O_EXLOCK)
            if fd < 0 && errno == ENOENT { return nil }
            guard fd >= 0 else { throw QueueError.unsafe }
            let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            var info = stat()
            guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                  info.st_uid == geteuid(), info.st_nlink == 1, (1...4096).contains(info.st_size),
                  let data = try? file.read(upToCount: 4097), data.count == info.st_size,
                  let decoded = try? JSONDecoder().decode(QueuedSettings.self, from: data)
            else { throw QueueError.unsafe }
            url = path
            handle = file
            request = decoded
        }

        func checkIdentity() throws {
            var held = stat(), named = stat()
            guard fstat(handle.fileDescriptor, &held) == 0, held.st_nlink == 1,
                  lstat(url.path, &named) == 0, held.st_dev == named.st_dev, held.st_ino == named.st_ino
            else { throw QueueError.changed }
        }

        func remove() throws {
            try checkIdentity()
            guard unlink(url.path) == 0 else { throw QueueError.write }
        }
    }

    static func read(for file: SettingsFile) throws -> DisplaySettings? {
        guard let item = try Pending(file.url) else { return nil }
        defer { try? item.handle.close() }
        let current = try SettingsFile(url: file.url)
        guard item.request.original == current.value else {
            try item.remove()
            return nil
        }
        guard current.value == file.value else { return nil }
        try current.validate(item.request.requested)
        return item.request.requested
    }

    static func enqueue(_ value: DisplaySettings, for file: SettingsFile) throws {
        let old = try Pending(file.url)
        defer { try? old?.handle.close() }
        let current = try SettingsFile(url: file.url)
        guard current.value == file.value else { throw QueueError.changed }
        if current.value == value {
            try old?.remove()
            return
        }
        try current.validate(value)
        let request = QueuedSettings(original: current.value, requested: value)
        let data = try JSONEncoder().encode(request)
        let url = pendingURL(file.url)
        let temp = url.deletingLastPathComponent().appendingPathComponent(".cleartext-" + UUID().uuidString)
        let fd = open(temp.path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw QueueError.write }
        defer { unlink(temp.path) }
        let stream = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        do {
            try stream.write(contentsOf: data)
            try stream.synchronize()
            try stream.close()
        } catch { throw QueueError.write }
        try old?.checkIdentity()
        guard renamex_np(temp.path, url.path, old == nil ? UInt32(RENAME_EXCL) : 0) == 0
        else { throw QueueError.write }
    }

    static func cancel(for file: SettingsFile) throws {
        guard let item = try Pending(file.url) else { return }
        defer { try? item.handle.close() }
        guard item.request.original == file.value else { throw QueueError.changed }
        try item.remove()
    }

    @discardableResult
    static func apply(to settings: URL, onPlay play: (requested: DisplaySettings, snapshot: SettingsFile)? = nil) throws -> Bool {
        guard let item = try Pending(settings) else { return false }
        defer { try? item.handle.close() }
        if let play {
            guard play.requested == item.request.requested, play.snapshot.url == settings else { return false }
        }
        let current = try play?.snapshot ?? SettingsFile(url: settings)
        // Conflict is terminal: reverting to these values months later must not
        // reactivate an old selection. A transient write failure can be retried.
        let matches = current.value == item.request.original
        if matches {
            try item.checkIdentity()
            _ = try current.save(item.request.requested, fromLauncher: play != nil)
        }
        try item.remove()
        return matches
    }
}
