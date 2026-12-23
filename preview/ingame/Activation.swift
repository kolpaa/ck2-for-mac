import Foundation

struct Activation {
    let settingsURL: URL
    let skipLauncher: Bool

    init(arguments: [String] = CommandLine.arguments) {
        var url = SettingsFile.defaultURL
        var skipLauncher = false
        var args = arguments.makeIterator()
        while let arg = args.next() {
            let pair = arg.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            switch pair.first?.lowercased() {
            case "-skiplauncher":
                skipLauncher = true
            case "-mod", "-exclude_dlc":
                // Values supplied as separate arguments are paths, not flags.
                if pair.count == 1 { _ = args.next() }
            case "-userdir":
                let raw = pair.count == 2 ? String(pair[1]) : (args.next() ?? "")
                let value = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                if !value.isEmpty {
                    url = URL(fileURLWithPath: value, isDirectory: true).appendingPathComponent("settings.txt")
                }
            default: break
            }
        }
        settingsURL = url
        self.skipLauncher = skipLauncher
    }

    func permitsPreview(title: String, size: CGSize) -> Bool {
        !skipLauncher && title == "Crusader Kings II" &&
            abs(size.width - 1000) < 2 && abs(size.height - 600) < 2
    }

    // Keep quotes and comments as whole tokens so a player name, comment,
    // unrelated list or nested block cannot masquerade as the selected mods.
    private static let token = try! NSRegularExpression(
        pattern: #""(?:[^"\\]|\\.)*"|#[^\r\n]*|[{}="]|[^\s#{}="\uFEFF]+"#)

    private static func words(in text: String) -> [String] {
        let source = text as NSString
        return token.matches(in: text, range: NSRange(location: 0, length: source.length)).compactMap {
            let word = source.substring(with: $0.range)
            return word.hasPrefix("#") ? nil : word
        }
    }

    // The launcher stores disabled DLC in last_dlcs. Pass every path as a
    // single argv element, including spaces, in the order the launcher wrote it.
    // A nil result means to continue with the normal launcher, never a partial list.
    static func playArguments(from data: Data) -> [String]? {
        guard data.count < 1_048_576 else { return nil }
        var tokens = words(in: String(decoding: data, as: UTF8.self)).makeIterator()
        var mods: [String]?, excluded: [String]?

        func list(_ directory: String) -> [String]? {
            var result: [String] = []
            var seen = Set<String>()
            while let word = tokens.next() {
                if word == "}" { return result }
                let path = word.hasPrefix("\"") ? String(word.dropFirst().dropLast()) : word
                // Legacy player names need not be UTF-8. Never pass a lossy
                // conversion or an ambiguous escape sequence as a filename.
                let parts = path.split(separator: "/", omittingEmptySubsequences: false)
                guard parts.count >= 2, parts.first?.lowercased() == directory,
                      parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }),
                      path.lowercased().hasSuffix("." + directory),
                      !path.contains("\u{fffd}"), !path.contains("\\"), !path.contains("\""),
                      path.rangeOfCharacter(from: .controlCharacters) == nil,
                      seen.insert(path.lowercased()).inserted else { return nil }
                result.append(path)
            }
            return nil
        }

        while let key = tokens.next() {
            guard !key.hasPrefix("\""), !["{", "}", "="].contains(key), tokens.next() == "=",
                  let value = tokens.next(), !["}", "=", "\""].contains(value) else { return nil }
            switch key.lowercased() {
            case "last_mods":
                guard mods == nil, value == "{", let paths = list("mod") else { return nil }
                mods = paths
            case "last_dlcs":
                guard excluded == nil, value == "{", let paths = list("dlc") else { return nil }
                excluded = paths
            default:
                // Ignore unrelated scalars and entire nested blocks.
                var depth = value == "{" ? 1 : 0
                while depth > 0 {
                    guard let word = tokens.next(), word != "\"" else { return nil }
                    if word == "{" { depth += 1 }
                    if word == "}" { depth -= 1 }
                }
            }
        }
        return (mods ?? []).map { "-mod=" + $0 } + (excluded ?? []).map { "-exclude_dlc=" + $0 }
    }
}
