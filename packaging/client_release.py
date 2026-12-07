"""Create a desktop release archive from the CMake build on the target OS."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import zipfile


ROOT = Path(__file__).resolve().parents[1]
PLATFORMS = ("linux-x86_64", "macos-arm64", "macos-x86_64", "windows-x86_64")


def copy_notices(stage, platform):
    notices = stage / "licenses"
    shutil.copytree(ROOT / "packaging" / "licenses", notices)
    if platform.startswith("macos-"):
        formulas = subprocess.check_output(
            ["brew", "deps", "--union", "--installed", "libarchive", "curl"], text=True
        ).splitlines()
        for formula in sorted(set(formulas) | {"libarchive", "curl"}):
            prefix = Path(subprocess.check_output(["brew", "--prefix", formula], text=True).strip())
            for path in prefix.iterdir():
                if path.is_file() and path.name.upper().startswith(("LICENSE", "COPYING", "COPYRIGHT", "NOTICE")):
                    shutil.copy2(path, notices / f"{prefix.name}-{path.name}")
    else:
        share = Path(os.environ["VCPKG_INSTALLATION_ROOT"]) / "installed" / "x64-windows" / "share"
        for path in share.glob("*/copyright"):
            shutil.copy2(path, notices / f"{path.parent.name}-copyright.txt")


def package(platform, version, build, dist):
    dist.mkdir(parents=True, exist_ok=True)
    name = f"grab-{version}-{platform}"
    with tempfile.TemporaryDirectory(prefix="grab-package-") as directory:
        stage = Path(directory)
        subprocess.run(["cmake", "--install", build, "--config", "Release", "--prefix", stage], check=True)
        for filename in ("README.md", "LICENSE"):
            shutil.copy2(ROOT / filename, stage)
        if platform == "linux-x86_64":
            subprocess.run(["tar", "-czf", dist / f"{name}.tar.gz", "-C", stage, "."], check=True)
            return

        copy_notices(stage, platform)
        archive = dist / f"{name}.zip"
        if platform.startswith("macos-"):
            app = stage / "grab-desktop.app"
            subprocess.run(["codesign", "--force", "--sign", "-", app / "Contents/MacOS/grab-shortcut"], check=True)
            subprocess.run(
                ["macdeployqt", app, f"-executable={app}/Contents/MacOS/grab",
                 f"-qmldir={ROOT / 'client/qml'}", "-codesign=-"],
                check=True,
            )
            # Qt deploys SQL plugins by default. Some depend on external database clients.
            sql_drivers = app / "Contents" / "PlugIns" / "sqldrivers"
            if sql_drivers.is_dir():
                shutil.rmtree(sql_drivers)
                subprocess.run(["codesign", "--force", "--sign", "-", app], check=True)
            app.rename(stage / "Grab.app")
            subprocess.run(["ditto", "-c", "-k", "--sequesterRsrc", stage, archive], check=True)
        else:
            shutil.copy2(ROOT / "packaging/windows/explorer-menu.ps1", stage)
            shutil.copy2(ROOT / "packaging/windows/shortcut.ps1", stage)
            binaries = stage / "bin"
            # vcpkg deploys the libarchive and libcurl DLLs beside the build executables.
            for path in (build / "Release").glob("*.dll"):
                shutil.copy2(path, binaries)
            subprocess.run(
                ["windeployqt", "--release", "--no-compiler-runtime", "--qmldir", ROOT / "client/qml",
                 "--dir", binaries, binaries / "grab-desktop.exe"],
                check=True,
            )
            with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as out:
                for path in sorted(stage.rglob("*")):
                    if path.is_file():
                        out.write(path, path.relative_to(stage))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--platform", required=True, choices=PLATFORMS)
    parser.add_argument("--version", required=True)
    parser.add_argument("--build", type=Path, default=Path("build"))
    parser.add_argument("--dist", type=Path, default=Path("dist"))
    args = parser.parse_args()
    package(args.platform, args.version, args.build.resolve(), args.dist.resolve())
