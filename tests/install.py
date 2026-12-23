"""macOS integration tests. Pass an unpacked release directory or run from source.

The local Steam build is a read-only fixture. Tests
never launch the game and run each installer in a disposable home directory.
"""
import hashlib
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tarfile
import tempfile
import unittest


PACKAGE = Path(__file__).resolve().parents[1]
RELEASES = PACKAGE / "dist"
LEGACY_DIGESTS = {
    "4.6.1": "0e76e222cbe9d6e0fa38d8f5ed11354688a9b3fd5dd67fa981dc7f89aeb56246",
    "4.6": "d41f3918ab72637597daf581bce867ad82ce3e89ef111d9f5ebf2e145bfb6bc2",
    "4.5": "9db136d97a166e636d3c20831cfbb25de2a77bd805f7d748ee46eb962a7f5243",
    "4.4": "034653fa87980b1a484524914fa7162ce0e01713555abedd51809d7fc5929e8d",
    "4.3": "92280620a5d9ff1764db1fb78605420c82a4b7f59756eef7621a5dd4be6cc4bc",
    "4.0": "6ebeb611d2dfa39f75d5b8217f81424195b2830c2cd9a85d16613df4fc6bd575",
    "4.1": "7e7012f5bef260e80ed758efb01c30f55a7ef424fa33a3f37ab2a29e211e629b",
    "4.2": "703d7abbab9ad4f336684b1eee70b9a81525b696f61e45bcc290f466cbda86fa",
}
SUPPORT = Path("Library/Application Support")
GAME = SUPPORT / "Steam/steamapps/common/Crusader Kings II"
FIX = SUPPORT / "CK2 Launch Fix"
STATE = FIX / "CK2 for Mac 4.6.2"
PREVIEW = FIX / "Preview-4.6.2"
PREVIEW_ARCHIVE = "Preview.tar.gz"
SDL = Path("SDL2-2.32.10/SDL2.framework/Versions/A/SDL2")
GAME_BIN = Path("ck2.app/Contents/MacOS/ck2")
DEFINES = Path("gfx/FX/defines.fxh")
MOD_ID = "ck2_cleartext_2x"


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def files(directory):
    return {f.relative_to(directory): digest(f) for f in directory.rglob("*") if f.is_file()}


class Installation(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="CK2 macOS ")
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name).resolve() / "Игрок 1"
        self.game = self.home / GAME
        self.app = self.game / "ck2.app"
        self.binary = self.game / GAME_BIN
        self.wrapper = self.binary.with_name("ck2-launch")
        self.plist = self.app / "Contents/Info.plist"
        self.profile = self.home / "Documents/Paradox Interactive/Crusader Kings II"
        self.mod = self.profile / "mod" / MOD_ID
        self.descriptor = self.mod.with_suffix(".mod")
        self.runtime = self.home / FIX / SDL
        self.preview = self.home / PREVIEW

        for item in (GAME_BIN, DEFINES):
            (self.game / item).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(Path.home() / GAME / item, self.game / item)
        installed = (Path.home() / GAME / "ck2.app/Contents/Info.plist").read_bytes()
        self.plist.write_bytes(installed.replace(b">ck2-launch<", b">ck2<"))
        self.stock = self.plist.read_bytes()
        self.shader = (PACKAGE / "lib/defines.prefix").read_bytes() + (self.game / DEFINES).read_bytes()
        self.unrelated = {
            "settings.txt": b'gui_scale=1.500000\r\nlast_mods={ "mod/other.mod" }\r\n',
            "settings.txt.cleartext-pending": b"pending display settings\n",
            "mod/other.mod": b'name="other"\n',
            "mod/other/gfx/FX/simple.lua": b"-- custom\n",
            "save games/Моя партия.ck2": b"private save\x00",
        }
        for name, data in self.unrelated.items():
            path = self.profile / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)

    def invoke(self, action, *args, success=True, package=None):
        home = str(self.home)
        result = subprocess.run(
            [(package or PACKAGE) / (action + ".command"), *args],
            cwd=self.home, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60,
            env=dict(HOME=home, TMPDIR=home, ZDOTDIR=home, PATH="/usr/bin:/bin:/usr/sbin:/sbin",
                     LANG="en_US.UTF-8"),
        )
        self.assertEqual(result.returncode == 0, success, result.stdout + result.stderr)
        if success:
            self.assertEqual(result.stderr, "")
        for name, data in self.unrelated.items():
            self.assertEqual((self.profile / name).read_bytes(), data, name)
        return result

    def check_installed(self):
        self.assertEqual(plistlib.loads(self.plist.read_bytes()),
                         dict(plistlib.loads(self.stock), CFBundleExecutable="ck2-launch"))
        self.assertEqual(self.wrapper.read_bytes(), (PACKAGE / "lib/ck2-launch").read_bytes())
        self.assertIn(f"/{PREVIEW.name}".encode(), self.wrapper.read_bytes())
        self.assertTrue(os.access(self.wrapper, os.X_OK))
        with tarfile.open(PACKAGE / "lib" / PREVIEW_ARCHIVE) as tar:
            expected_preview = {
                Path(item.name).relative_to(self.preview.name): hashlib.sha256(tar.extractfile(item).read()).hexdigest()
                for item in tar if item.isfile()
            }
        self.assertIn(Path("Preview.dylib"), expected_preview)
        self.assertTrue(os.access(self.preview / "Apply", os.X_OK))
        self.assertEqual(files(self.preview), expected_preview)
        self.assertEqual(digest(self.runtime), "bc96277325b2e1dc75a13cf70f5ddcf63005d29e93f54a8b7adc7f5c3c017b91")
        self.assertEqual(digest(self.descriptor), digest(PACKAGE / "mod" / self.descriptor.name))
        expected = files(PACKAGE / "mod" / MOD_ID)
        linear = (self.mod / "gfx/FX/buttonstate_linear.lua").read_bytes()
        point = linear.replace(b'local filter = "Linear"', b'local filter = "Point"')
        self.assertNotEqual(point, linear)
        expected[Path("gfx/FX/buttonstate.lua")] = hashlib.sha256(point).hexdigest()
        expected[DEFINES] = hashlib.sha256(self.shader).hexdigest()
        self.assertEqual(files(self.mod), expected)
        for item in (GAME_BIN, DEFINES):
            self.assertEqual(digest(self.game / item), digest(Path.home() / GAME / item))

    def test_install_repeat_repair_and_undo(self):
        stock = files(self.game), files(self.profile)
        message = self.invoke("Install").stdout
        self.assertIn("только в лаунчере до нажатия Play", message)
        self.assertNotIn("в оконном режиме", message)
        self.assertIn("⌥P", message)
        self.assertIn("UI Preview", message)
        self.assertIn("Fullscreen", message)
        self.check_installed()
        self.invoke("Install", self.app)
        self.check_installed()
        # Steam validation may restore Info.plist and remove the extra launcher.
        self.plist.write_bytes(self.stock)
        self.wrapper.unlink()
        self.invoke("Install")
        self.check_installed()
        self.invoke("Uninstall", self.app)
        self.assertEqual((files(self.game), files(self.profile)), stock)
        self.assertFalse(self.preview.exists())

    def extract_legacy(self, version="4.0"):
        directory = RELEASES / "withdrawn" if version == "4.2" else RELEASES
        archive = directory / f"CK2-for-Mac-{version}.zip"
        if not archive.is_file():
            self.skipTest(f"Requires the original {version} release archive in {directory}")
        self.assertEqual(digest(archive), LEGACY_DIGESTS[version])
        subprocess.run(["/usr/bin/unzip", "-q", archive, "-d", self.home.parent], check=True)
        return self.home.parent / f"CK2 for Mac {version}"

    def test_upgrade_41_restores_previous_launcher_and_rollback(self):
        self.check_upgrade_and_rollback("4.1")

    def test_upgrade_43_restores_embedded_preview_and_launcher(self):
        self.check_upgrade_and_rollback("4.3")

    def test_upgrade_44_restores_fullscreen_preview_and_launcher(self):
        self.check_upgrade_and_rollback("4.4")

    def test_upgrade_45_restores_english_preview_and_launcher(self):
        self.check_upgrade_and_rollback("4.5")

    def test_upgrade_46_restores_apply_on_play_and_launcher(self):
        self.check_upgrade_and_rollback("4.6")

    def test_upgrade_461_restores_preview_and_launcher(self):
        self.check_upgrade_and_rollback("4.6.1")

    def check_upgrade_and_rollback(self, version):
        old = self.extract_legacy(version)
        stock = files(self.home)
        self.invoke("Install", package=old)
        previous = files(self.home)
        previous_mod = files(self.mod)
        old_wrapper = self.wrapper.read_bytes()
        self.invoke("Install")
        self.check_installed()
        self.assertEqual(files(self.mod), previous_mod)
        self.assertNotEqual(self.wrapper.read_bytes(), old_wrapper)
        self.assertEqual((self.home / STATE / "ck2-launch").read_bytes(), old_wrapper)
        shutil.rmtree(self.preview)
        self.invoke("Install")
        self.check_installed()
        self.invoke("Uninstall")
        self.assertEqual(files(self.home), previous)
        self.assertFalse(self.preview.exists())
        self.invoke("Uninstall", package=old)
        self.assertEqual(files(self.home), stock)

    def test_missing_41_launcher_backup_stops_rollback(self):
        self.invoke("Install", package=self.extract_legacy("4.1"))
        self.invoke("Install")
        (self.home / STATE / "ck2-launch").unlink()
        previous = files(self.home)
        for action in ("Install", "Uninstall"):
            self.invoke(action, success=False)
            self.assertEqual(files(self.home), previous)

    def check_refused_42(self):
        previous = files(self.home)
        error = self.invoke("Install", success=False).stderr
        self.assertIn("Uninstall.command", error)
        self.assertIn("4.2", error)
        self.assertEqual(files(self.home), previous)
        self.assertFalse((self.home / STATE).exists())
        self.assertFalse(self.preview.exists())

    def test_refuse_42_after_steam_removed_launcher(self):
        state = self.home / FIX / "CK2 for Mac 4.2"
        state.mkdir(parents=True)
        (state / "app").write_text(f"{self.app}\n")
        self.check_refused_42()

    def test_require_42_removal_before_upgrade(self):
        old = self.extract_legacy("4.1")
        withdrawn = self.extract_legacy("4.2")
        self.invoke("Install", package=old)
        previous = files(self.home)
        self.invoke("Install", package=withdrawn)
        self.check_refused_42()
        self.invoke("Uninstall", package=withdrawn)
        self.assertEqual(files(self.home), previous)
        # A stray 4.2 wrapper must not enter the rollback snapshot either.
        shutil.copy2(withdrawn / "lib/ck2-launch", self.wrapper)
        self.check_refused_42()
        shutil.copy2(old / "lib/ck2-launch", self.wrapper)
        self.invoke("Install")
        self.check_installed()
        self.invoke("Uninstall")
        self.assertEqual(files(self.home), previous)

    def test_never_restore_42_from_valid_snapshot(self):
        withdrawn = self.extract_legacy("4.2")
        self.invoke("Install", package=self.extract_legacy("4.1"))
        self.invoke("Install")
        backup = self.home / STATE / "ck2-launch"
        contents = backup.with_name("contents")
        old_digest = digest(backup)
        shutil.copy2(withdrawn / "lib/ck2-launch", backup)
        contents.write_text(contents.read_text().replace(old_digest, digest(backup)))
        previous = files(self.home)
        error = self.invoke("Uninstall", success=False).stderr
        self.assertIn("4.2", error)
        self.assertEqual(files(self.home), previous)

    def test_upgrade_and_undo_both_releases(self):
        old = self.extract_legacy()
        stock = files(self.home)
        self.invoke("Install", package=old)
        previous = files(self.home)
        previous_mod = files(self.mod)
        self.invoke("Install")
        self.check_installed()
        self.assertNotEqual(files(self.mod), previous_mod)
        self.assertEqual(files(self.home / STATE / MOD_ID), previous_mod)
        self.invoke("Install")
        self.invoke("Uninstall")
        self.assertEqual(files(self.home), previous)
        self.invoke("Uninstall", package=old)
        self.assertEqual(files(self.home), stock)

    def test_upgrade_preserves_existing_mod_and_fix(self):
        old = self.extract_legacy()
        shutil.copytree(old / "mod" / MOD_ID, self.mod)
        (self.mod / DEFINES).write_bytes(self.shader)
        descriptor = (PACKAGE / "mod" / self.descriptor.name).read_bytes()
        self.descriptor.write_bytes(descriptor.replace(b"CK2 for Mac - ClearText 2x (EN)",
                                                       b"ClearText 2x (English)"))
        self.plist.write_bytes(self.stock.replace(b">ck2<", b">ck2-launch<"))
        shutil.copy2(old / "lib/ck2-launch", self.wrapper)
        (self.home / FIX).mkdir()
        subprocess.run(["/usr/bin/tar", "-xzf", PACKAGE / "lib/SDL2-2.32.10.tar.gz",
                        "-C", self.home / FIX], check=True)
        previous = files(self.game), files(self.profile), digest(self.runtime)
        self.invoke("Install")
        self.check_installed()
        self.invoke("Uninstall")
        self.assertEqual((files(self.game), files(self.profile), digest(self.runtime)), previous)

    def test_refuse_modified_legacy_installation(self):
        self.invoke("Install", package=self.extract_legacy())
        # A local override in the new shader's location must not be overwritten.
        (self.mod / "gfx/FX/buttonstate.lua").write_text("-- custom\n")
        previous = files(self.home)
        self.invoke("Install", success=False)
        self.assertEqual(files(self.home), previous)

    def test_protect_damaged_backup(self):
        self.invoke("Install", package=self.extract_legacy())
        self.invoke("Install")
        (self.home / STATE / MOD_ID / DEFINES).unlink()
        previous = files(self.home)
        for action in ("Install", "Uninstall"):
            self.invoke(action, success=False)
            self.assertEqual(files(self.home), previous)

    def test_external_disk_first_launch(self):
        # A newly installed game can have no Documents profile at all.
        self.unrelated = {}
        self.profile.rename(self.home / "Профиль до установки")
        library = self.home / "Внешний диск [Steam]"
        vdf = self.home / SUPPORT / "Steam/steamapps/libraryfolders.vdf"
        vdf.write_text(f'"libraryfolders"\n{{\n"1"\n{{\n"path"\t"{library}"\n}}\n}}\n')
        target = library / "steamapps/common/Crusader Kings II"
        target.parent.mkdir(parents=True)
        self.game.rename(target)
        self.game = target
        self.app = target / "ck2.app"
        self.plist = self.app / "Contents/Info.plist"
        self.wrapper = self.app / "Contents/MacOS/ck2-launch"
        self.invoke("Install")
        self.check_installed()
        self.assertFalse((self.profile / "settings.txt").exists())
        self.invoke("Uninstall")
        self.assertEqual(self.stock, self.plist.read_bytes())
        self.assertFalse(self.runtime.exists())
        self.assertFalse(self.preview.exists())
        self.assertFalse(self.wrapper.exists())

    def test_no_changes_on_unsupported_build(self):
        self.binary.write_bytes(b"another build")
        previous = files(self.game), files(self.profile)
        self.invoke("Install", success=False)
        self.assertEqual((files(self.game), files(self.profile)), previous)

    def test_protect_user_changes(self):
        self.invoke("Install")
        (self.mod / DEFINES).write_bytes(b"// custom shader\n")
        previous = files(self.game), files(self.profile)
        for action in ("Install", "Uninstall"):
            self.invoke(action, success=False)
            self.assertEqual((files(self.game), files(self.profile)), previous)

    def test_protect_preview_changes(self):
        self.invoke("Install")
        (self.preview / "Preview.dylib").write_bytes(b"custom library")
        previous = files(self.home)
        for action in ("Install", "Uninstall"):
            self.invoke(action, success=False)
            self.assertEqual(files(self.home), previous)

    def test_refuse_foreign_preview_directory(self):
        self.preview.mkdir(parents=True)
        (self.preview / "custom.txt").write_text("keep this")
        previous = files(self.home)
        self.invoke("Install", success=False)
        self.assertEqual(files(self.home), previous)

    def test_preview_payload_integrity(self):
        package = self.home.parent / "broken release"
        shutil.copytree(PACKAGE / "lib", package / "lib")
        shutil.copytree(PACKAGE / "mod", package / "mod")
        shutil.copy2(PACKAGE / "Install.command", package)
        previous = files(self.home)
        for name in (PREVIEW_ARCHIVE, "ck2-launch", "preview.sha256"):
            target = package / "lib" / name
            with target.open("ab") as f:
                f.write(b"unexpected change")
            self.invoke("Install", package=package, success=False)
            self.assertEqual(files(self.home), previous)
            shutil.copy2(PACKAGE / "lib" / name, target)

    @unittest.skipIf(os.getuid() == 0, "Requires ordinary account permissions")
    def test_partial_install_rolls_back(self):
        previous = files(self.home)
        # Fail after the preview, mod and SDL have been staged and installed.
        self.binary.parent.chmod(0o555)
        try:
            self.invoke("Install", success=False)
        finally:
            self.binary.parent.chmod(0o755)
        self.assertEqual(files(self.home), previous)
        self.assertFalse(self.preview.exists())
        self.assertFalse(any(self.home.rglob(".ck2mac.*")))

    def test_preserve_other_launcher(self):
        self.wrapper.write_bytes(b"custom wrapper")
        previous = files(self.home)
        self.invoke("Install", success=False)
        self.assertEqual(files(self.home), previous)


if __name__ == "__main__":
    if len(sys.argv) > 1:
        PACKAGE = Path(sys.argv.pop(1)).resolve(strict=True)
    unittest.main(verbosity=2)
