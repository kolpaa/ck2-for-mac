import Foundation

/// Use the same profile parser before launch and inside the running game.
@main
struct Apply {
    static func main() {
        let args = CommandLine.arguments
        let url: URL
        if args.dropFirst().first == "--launch" {
            url = Activation(arguments: Array(args.dropFirst(2))).settingsURL
        } else if args.count == 2, args[1].hasPrefix("/"), args[1].hasSuffix("/settings.txt") {
            url = URL(fileURLWithPath: args[1])
        } else {
            fputs("Usage: Apply --launch [game options] | /path/to/settings.txt\n", stderr)
            exit(64)
        }
        do {
            try QueuedSettings.apply(to: url)
        } catch {
            fputs("CK2 Preview — \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }
}
