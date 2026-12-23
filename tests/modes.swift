// swiftc -whole-module-optimization preview/Modes.swift tests/modes.swift -o /tmp/modes && /tmp/modes
// Optionally pass a CK2 system.log from the same display to compare the lists.
import Foundation

@main
struct ModesTest {
    static func main() throws {
        let presets: [(Int, Int, Double)] = [
            (1280, 800, 1), (1440, 900, 1), (1512, 982, 1.1),
            (1800, 1125, 1.25), (1920, 1080, 1.25), (1920, 1200, 1.5),
            (2560, 1440, 1.75), (2560, 1600, 1.75), (3024, 1964, 2),
            (3840, 2160, 2.5), (7680, 4320, 3), (1147, 745, 1)
        ]
        for (width, height, scale) in presets {
            let size = Resolution(width: width, height: height)
            precondition(size.suggestedScale == scale, "\(size)")
        }

        let modes = Resolution.available()
        let panel = Resolution.native
        precondition(panel.width > 0 && panel.height > 0)
        precondition(!modes.isEmpty && Set(modes).count == modes.count)
        precondition(modes == modes.sorted { ($0.width, $0.height) > ($1.width, $1.height) })
        for size in modes + [Resolution(width: 1280, height: 2048), Resolution(width: 2050, height: 1210)] {
            let scale = size.suggestedScale
            precondition((1...3).contains(scale) && abs(scale * 20 - (scale * 20).rounded()) < 1e-8)
            precondition(scale == 1 || (Double(size.width) / scale >= 1279.99 &&
                                         Double(size.height) / scale >= 799.99))
        }
        if CommandLine.arguments.count > 1 {
            let log = try String(contentsOfFile: CommandLine.arguments[1], encoding: .isoLatin1)
            let expected = log.split(whereSeparator: \.isNewline).compactMap { line -> Resolution? in
                guard let match = line.range(of: "Usable res: ") else { return nil }
                let values = line[match.upperBound...].split(separator: " ")
                guard values.count >= 2, let w = Int(values[0]), let h = Int(values[1]) else { return nil }
                return Resolution(width: w, height: h)
            }
            precondition(Set(expected) == Set(modes), "Delta: \(Set(expected).symmetricDifference(modes))")
        }
        print("OK — \(modes.count) display modes, native \(panel.width) × \(panel.height)")
    }
}
