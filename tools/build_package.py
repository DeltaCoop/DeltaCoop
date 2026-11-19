"""Assemble a distributable package: <out>/DeltaCoop (+ <out>/DeltaCoop.zip).

    python tools/build_package.py [--out builds/package_dev]     test / development builds
    python tools/build_package.py --release                      the release folder builds/package

The release folder is only written with --release, and never over an existing versioned release zip
(builds/package/DeltaCoop-<version>.zip is left untouched in any case).

Contents: self-contained sidecar and patcher (no .NET needed), the mod sources the
patcher applies (src/game), DeltaCoop.ps1 + .cmd wrappers, player docs. It contains NO
game files — the zip is scanned and the build fails if anything game-like is inside.
"""
import os, shutil, subprocess, sys, zipfile, re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RELEASE_DIR = os.path.join(ROOT, "builds", "package")
if "--release" in sys.argv:
    BASE = RELEASE_DIR
else:
    BASE = os.path.abspath(sys.argv[sys.argv.index("--out") + 1]) if "--out" in sys.argv else os.path.join(ROOT, "builds", "package_dev")
    if os.path.normcase(BASE) == os.path.normcase(RELEASE_DIR):
        sys.exit("refusing to write the release folder without --release")
OUT = os.path.join(BASE, "DeltaCoop")
ZIP = os.path.join(BASE, "DeltaCoop.zip")
STEAM_DLL = os.path.join(ROOT, "src", "sidecar", "bin", "Release", "net10.0", "steam_api64.dll")


# anything game-like (data, audio, the executable, language files, saves, patches) must never ship
GAME_FILE = re.compile(r"(\.win$|\.ogg$|\.wav$|DELTARUNE\.exe$|audiogroup.*\.dat$|[\\/]lang[\\/]|options\.ini$|dr\.ini$|filech|[\\/]mus[\\/]|[\\/]work[\\/]|\.xdelta$)", re.I)


def game_files(names):
    """The names in a package listing that look like game files."""
    return [n for n in names if GAME_FILE.search(n)]


def run(*a):
    r = subprocess.run(a, capture_output=True, text=True)
    if r.returncode != 0:
        print(r.stdout[-2000:], r.stderr[-2000:]); sys.exit("command failed: " + " ".join(a))


def main():
    print("output:", BASE)
    if os.path.exists(OUT): shutil.rmtree(OUT)
    os.makedirs(OUT)
    print("publishing sidecar + patcher (self-contained win-x64)...")
    run("dotnet", "publish", os.path.join(ROOT, "src", "sidecar", "DeltaCoop.Sidecar.csproj"), "-c", "Release", "-r", "win-x64",
        "--self-contained", "true", "-p:DebugType=none", "-o", os.path.join(OUT, "sidecar"))
    run("dotnet", "publish", os.path.join(ROOT, "tools", "patcher", "DeltaCoop.Patcher.csproj"), "-c", "Release", "-r", "win-x64",
        "--self-contained", "true", "-p:DebugType=none", "-o", os.path.join(OUT, "patcher"))
    os.makedirs(os.path.join(OUT, "patcher", "umt"))
    for dll in ("UndertaleModLib.dll", "Underanalyzer.dll"):
        shutil.copy2(os.path.join(ROOT, "UndertaleModTool", dll), os.path.join(OUT, "patcher", "umt"))
    if not os.path.exists(STEAM_DLL): sys.exit("steam_api64.dll (flat-API redistributable) not found at " + STEAM_DLL)
    shutil.copy2(STEAM_DLL, os.path.join(OUT, "sidecar"))
    open(os.path.join(OUT, "sidecar", "steam_appid.txt"), "w").write("480")
    shutil.rmtree(os.path.join(OUT, "sidecar", "logs"), ignore_errors=True)
    shutil.copytree(os.path.join(ROOT, "src", "game"), os.path.join(OUT, "mod"))
    for f in os.listdir(os.path.join(ROOT, "dist")):
        shutil.copy2(os.path.join(ROOT, "dist", f), OUT)

    if os.path.exists(ZIP): os.remove(ZIP)
    with zipfile.ZipFile(ZIP, "w", zipfile.ZIP_DEFLATED) as z:
        for d, _, files in os.walk(OUT):
            for f in files:
                full = os.path.join(d, f)
                z.write(full, os.path.join("DeltaCoop", os.path.relpath(full, OUT)))
    with zipfile.ZipFile(ZIP) as z:
        names = z.namelist()
    hits = game_files(names)
    if hits:
        os.remove(ZIP); sys.exit("GAME FILES IN PACKAGE: " + ", ".join(hits[:10]))
    top = sorted({n.split("/")[1] for n in names if n.count("/") >= 1})
    print(f"package: {ZIP}  ({os.path.getsize(ZIP) / 1e6:.1f} MB, {len(names)} files)")
    print("scan: no game files.  top level:", ", ".join(top))


if __name__ == "__main__":
    main()
