// swiftc -whole-module-optimization preview/Settings.swift preview/ingame/Activation.swift tests/activation.swift -o /tmp/activation && /tmp/activation
import Foundation

@main
struct ActivationTests {
    static func checkPlayArguments() {
        func check(_ input: String, _ expected: [String]?, line: UInt = #line) {
            precondition(Activation.playArguments(from: Data(input.utf8)) == expected,
                         "Unexpected Play arguments at line \(line)")
        }
        check("", [])
        check("last_mods = {} last_dlcs = {}", [])
        check("last_mods={ \"mod/ck2_cleartext_2x.mod\" } last_dlcs={ dlc/dlc074.dlc }",
              ["-mod=mod/ck2_cleartext_2x.mod", "-exclude_dlc=dlc/dlc074.dlc"])
        check("last_dlcs={ dlc/dlc001.dlc \"dlc/dlc002.dlc\" }",
              ["-exclude_dlc=dlc/dlc001.dlc", "-exclude_dlc=dlc/dlc002.dlc"])
        check(#"last_mods={ "mod/Карта.mod.mod" "mod/Foo # } .mod" mod/z.mod }"#,
              ["-mod=mod/Карта.mod.mod", "-mod=mod/Foo # } .mod", "-mod=mod/z.mod"])
        check(#"player="last_mods={ mod/hidden.mod }" nested={ last_dlcs={ dlc/hidden.dlc } }"#, [])
        let legacy = Data([0xef,0xbb,0xbf]) + Data("player=\"".utf8) + Data([0xff]) + Data("""
            "\r\n# last_mods={mod/comment.mod}
            graphics={ size={x=1280 y=800} }
            last_dlcs={ dlc/dlc074.dlc }
            LAST_MODS = {
                "mod/Z first.mod.mod" # preserve order
                "mod/A.mod"
            }
            """.utf8)
        precondition(Activation.playArguments(from: legacy) == [
            "-mod=mod/Z first.mod.mod", "-mod=mod/A.mod", "-exclude_dlc=dlc/dlc074.dlc"
        ])
        let lossy = Data("last_mods={ mod/one.mod \"mod/".utf8) + Data([0xff]) + Data(".mod\" }".utf8)
        precondition(Activation.playArguments(from: lossy) == nil)
        for bad in [
            "last_mods", "last_mods = mod/a.mod", "last_mods {mod/a.mod}", "\"last_mods\"={mod/a.mod}",
            "last_mods={mod/a.mod", "last_mods={mod/a.mod}}",
            "last_mods={mod/a.mod} LAST_MODS={mod/b.mod}",
            "last_dlcs={} last_dlcs={}", "last_dlcs={ mod/b.mod }",
            "last_mods={mod/a.mod} last_dlcs={dlc/dlc074.dlc broken}",
            "last_mods={mod/a.mod mod/a.mod}", "last_mods={mod/a.mod {mod/b.mod}}",
            "last_mods={\"\"}", "last_mods={\"mod/a.mod}", "last_mods={ key=mod/a.mod }",
            "last_mods={ mod/a.mod.bak }", "last_mods={ -mod=mod/a.mod }",
            "last_mods={ \"mod/a\0b.mod\" }", "last_mods={ mod/../bad.mod }"
        ] {
            check(bad, nil)
        }
    }

    static func main() throws {
        checkPlayArguments()
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("Профиль = " + UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let path = root.appendingPathComponent("settings.txt")
        let clear = "mod/ck2_cleartext_2x.mod"
        let args = ["ck2", "-userdir=\(root.path)"]
        let title = "Crusader Kings II"
        let size = CGSize(width: 1000, height: 600)
        let launcher = Activation(arguments: args)
        precondition(Activation(arguments: ["ck2"]).settingsURL == SettingsFile.defaultURL)
        precondition(launcher.settingsURL == path && !launcher.skipLauncher)
        precondition(launcher.permitsPreview(title: title, size: size))
        precondition(launcher.permitsPreview(title: title, size: CGSize(width: 999, height: 601)))
        for dimensions in [CGSize(width: 998, height: 600), CGSize(width: 1002, height: 600),
                           CGSize(width: 1000, height: 598), CGSize(width: 1000, height: 602),
                           CGSize(width: 1280, height: 800)] {
            precondition(!launcher.permitsPreview(title: title, size: dimensions))
        }
        let profile = "graphics={ size={x=1000 y=600} gui_scale=1 fullScreen=no borderless=no } last_mods={\"\(clear)\"}"
        try Data(profile.utf8).write(to: path)
        for flags in [[], ["-mod=\(clear)"], ["-mod", clear], ["-mod", "mod/Other Mod.mod"]] {
            let launch = Activation(arguments: args + flags)
            precondition(launch.permitsPreview(title: title, size: size))
            for gameTitle in ["ck2", "CK2", "Crusader Kings II ", ""] {
                precondition(!launch.permitsPreview(title: gameTitle, size: size))
            }
            let direct = Activation(arguments: args + flags + ["-skiplauncher"])
            precondition(direct.skipLauncher && direct.settingsURL == path)
            precondition(!direct.permitsPreview(title: title, size: size))
            precondition(!direct.permitsPreview(title: "ck2", size: size))
        }
        let separate = Activation(arguments: ["ck2", "-mod", clear, "-USERDIR", "\"\(root.path)\"",
                                               "-exclude_dlc", "dlc/dlc074.dlc", "-SKIPLAUNCHER"])
        precondition(separate.settingsURL == path && separate.skipLauncher)
        precondition(!Activation(arguments: args + ["-mod", "-skiplauncher"]).skipLauncher)
        precondition(Activation(arguments: ["ck2", "-mod=mod/Other.mod", "-userdir", root.path]).settingsURL == path)
        print("OK — launcher-only preview, direct starts, profile arguments, mods and DLC selections")
    }
}
