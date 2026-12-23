"""Build the CK2 launcher preview payload before running the root build.py."""
import gzip
from hashlib import sha256
import io
from pathlib import Path
import subprocess
import tarfile
import tempfile


ROOT = Path(__file__).resolve().parents[2]
LIB = ROOT / "lib"
TARGET = "x86_64-apple-macosx13.0"  # CK2 itself runs as x86_64, including under Rosetta.
SDL = "SDL2-2.32.10"
SDL_SHA256 = "e2caffadb054f21ca6b4bea84c2b667ac3a5712cba25bd347a48adb46fb0e175"
BUNDLE = "Preview-4.6.2"
SAMPLES = ("normandy.jpg", "ruler.png", "portrait.png", "alerts.png", "status.png", "minimap.png")


def run(*args):
    subprocess.run(args, cwd=ROOT, check=True)


def checked(path, expected=None):
    if path.is_symlink() or not path.is_file():
        raise ValueError(f"Expected a regular file: {path}")
    data = path.read_bytes()
    if expected and sha256(data).hexdigest() != expected:
        raise ValueError(f"Checksum mismatch: {path}")
    return data


def compile_preview(work):
    archive = LIB / f"{SDL}.tar.gz"
    checked(archive, SDL_SHA256)
    run("tar", "-xzf", archive, "-C", work)
    run("clang", "-target", TARGET, "-fblocks", "-c", "preview/ingame/Start.m", "-o", work / "start.o")
    swift = ("swiftc", "-swift-version", "5", "-parse-as-library", "-O",
             "-whole-module-optimization", "-target", TARGET)
    common = ("preview/Settings.swift", "preview/QueuedSettings.swift", "preview/ingame/Activation.swift")
    run(*swift, "-emit-library", "-module-name", "ClearTextOverlay",
        "-Xlinker", "-install_name", "-Xlinker", "@rpath/Preview.dylib",
        "-F", work / SDL, "-import-objc-header", "preview/ingame/Input.h",
        "-Xlinker", "-reexport_framework", "-Xlinker", "SDL2",
        "-Xlinker", "-rpath", "-Xlinker", f"@loader_path/../{SDL}",
        work / "start.o", "preview/Gameplay.swift", "preview/Glyphs.swift",
        "preview/Model.swift", "preview/Modes.swift", "preview/Scenes.swift",
        *common, "preview/GameScreen.swift", "preview/ingame/Court.swift", "preview/ingame/Theatre.swift",
        "preview/ingame/Play.swift", "preview/ingame/Overlay.swift", "-o", work / "Preview.dylib")
    run(*swift, *common, "preview/ingame/Apply.swift", "-o", work / "Apply")
    for binary in ("Preview.dylib", "Apply"):
        run("codesign", "-f", "-s", "-", "--timestamp=none", work / binary)
        run("codesign", "--verify", "--strict", work / binary)


def payload(work):
    for binary in ("Preview.dylib", "Apply"):
        yield binary, 0o755, checked(work / binary)
    manifest = {}
    for line in (LIB / "mod.sha256").read_text().splitlines():
        digest, name = line.split("  ", 1)
        manifest[name] = digest
    for size in (18, 22, 36):
        for extension in ("fnt", "tga"):
            target = f"fonts/vic_{size}.{extension}"
            name = f"ck2_cleartext_2x/gfx/{target}"
            yield target, 0o644, checked(ROOT / "mod" / name, manifest[name])
    for name in SAMPLES:
        yield f"Samples/{name}", 0o644, checked(ROOT / "preview/Samples" / name)


def build(work):
    compile_preview(work)
    archive = work / "Preview.tar.gz"
    # Keep owner names, absolute paths and local timestamps out of both headers.
    with archive.open("wb") as file, gzip.GzipFile(filename="", mode="wb", fileobj=file, mtime=0) as compressed:
        with tarfile.open(fileobj=compressed, mode="w", format=tarfile.USTAR_FORMAT) as tar:
            for name, mode, data in payload(work):
                if str(Path.home()).encode() in data or str(work).encode() in data:
                    raise ValueError(f"Local build path in {name}")
                item = tarfile.TarInfo(f"{BUNDLE}/{name}")
                item.size = len(data)
                item.mode = mode
                tar.addfile(item, io.BytesIO(data))
    manifest = work / "preview.sha256"
    manifest.write_text("".join(f"{sha256(checked(path)).hexdigest()}  {path.name}\n"
                                for path in (LIB / "ck2-launch", archive)))
    for output in (archive, manifest):
        output.replace(LIB / output.name)
    print((LIB / manifest.name).read_text(), end="")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(dir=LIB, prefix=".preview-") as directory:
        build(Path(directory))
