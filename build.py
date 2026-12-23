"""Build the portable macOS release using Python's standard library."""
from hashlib import sha256
from pathlib import Path
import io
import tarfile
import zipfile

ROOT = Path(__file__).resolve().parent
VERSION = "4.6.2"
RELEASE = "CK2 for Mac"
PREVIEW = f"Preview-{VERSION}"
OUT = ROOT / "dist" / (RELEASE.replace(" ", "-") + ".zip")
files = [
    "README.md", "screenshots/preview.jpg", "screenshots/map.jpg",
    "screenshots/map-before.png", "screenshots/map-after.png",
    "screenshots/character-before.png", "screenshots/character-after.png",
    "screenshots/menu-before.png", "screenshots/menu-after.png",
    "screenshots/tutorial-before.png", "screenshots/tutorial-after.png",
    "Install.command", "Uninstall.command",
    "lib/manage.zsh", "lib/steam.zsh", "lib/ck2-launch",
    "lib/defines.prefix", "lib/mod.sha256", "lib/mod-legacy.sha256",
    "lib/SDL-LICENSE.txt", "lib/SDL2-2.32.10.tar.gz",
    "lib/preview.sha256", "lib/Preview.tar.gz",
    "mod/ck2_cleartext_2x.mod",
]
for row in (ROOT / "lib/mod.sha256").read_text().splitlines():
    expected, name = row.split("  ")
    assert name.startswith("ck2_cleartext_2x/") and ".." not in name
    if name == "ck2_cleartext_2x/gfx/FX/defines.fxh":
        continue
    if name == "ck2_cleartext_2x/gfx/FX/buttonstate.lua":
        template = ROOT / "mod" / Path(name).with_name("buttonstate_linear.lua")
        data = template.read_bytes()
        assert data.count(b'local filter = "Linear"') == 1
        assert sha256(data.replace(b'local filter = "Linear"', b'local filter = "Point"')).hexdigest() == expected
        continue
    name = "mod/" + name
    assert sha256((ROOT / name).read_bytes()).hexdigest() == expected, name
    files.append(name)
assert len(files) == len(set(files)) == 38
preview_manifest = (ROOT / "lib/preview.sha256").read_text().splitlines()
assert sorted(preview_manifest) == sorted(
    f"{sha256((ROOT / 'lib' / name).read_bytes()).hexdigest()}  {name}"
    for name in ("ck2-launch", "Preview.tar.gz")
)
installer = (ROOT / "lib/manage.zsh").read_text()
assert f"release={VERSION}" in installer.splitlines()
assert PREVIEW in (ROOT / "lib/ck2-launch").read_text()
for manifest in ("mod.sha256", "mod-legacy.sha256"):
    digest = sha256((ROOT / "lib" / manifest).read_bytes()).hexdigest()
    assert f'verify "$lib/{manifest}" {digest}' in installer, manifest
executables = {"Install.command", "Uninstall.command", "lib/ck2-launch"}
OUT.parent.mkdir(exist_ok=True)
blob = io.BytesIO()
with zipfile.ZipFile(blob, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for name in files:
        p = ROOT / name
        assert p.is_file() and not p.is_symlink() and ROOT in p.resolve().parents
        data = p.read_bytes()
        assert str(Path.home()).encode() not in data and b"settings.txt\x00" not in data
        info = zipfile.ZipInfo(f"{RELEASE}/{name}", date_time=(2026, 12, 23, 0, 0, 0))
        info.create_system = 3
        info.external_attr = (0o100755 if name in executables else 0o100644) << 16
        info.compress_type = zipfile.ZIP_STORED if name.endswith(".gz") else zipfile.ZIP_DEFLATED
        z.writestr(info, data, compresslevel=9)
with zipfile.ZipFile(blob) as z:
    assert z.testzip() is None
    for name in files:
        assert z.read(f"{RELEASE}/{name}") == (ROOT / name).read_bytes()
    with tarfile.open(fileobj=io.BytesIO(z.read(f"{RELEASE}/lib/SDL2-2.32.10.tar.gz"))) as tar:
        for item in tar:
            assert item.name.startswith("SDL2-2.32.10") and ".." not in item.name
            assert not item.uname and not item.gname
            if item.issym():
                assert not item.linkname.startswith("/") and ".." not in item.linkname
            elif item.isfile():
                assert str(Path.home()).encode() not in tar.extractfile(item).read()
            else:
                assert item.isdir()
    with tarfile.open(fileobj=io.BytesIO(z.read(f"{RELEASE}/lib/Preview.tar.gz"))) as tar:
        contents = set()
        for item in tar:
            path = Path(item.name)
            assert path.parts[0] == PREVIEW and ".." not in path.parts
            assert not item.uname and not item.gname
            if item.isdir():
                continue
            assert item.isfile() and path not in contents, item.name
            assert str(Path.home()).encode() not in tar.extractfile(item).read()
            contents.add(path)
        assert Path(PREVIEW, "Preview.dylib") in contents
        assert tar.getmember(f"{PREVIEW}/Apply").mode & 0o100
        for folder in ("fonts", "Samples"):
            assert any(path.parent == Path(PREVIEW, folder) for path in contents)
OUT.write_bytes(blob.getvalue())
print(OUT, len(blob.getvalue()), sha256(blob.getvalue()).hexdigest())
