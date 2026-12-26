"""Exercise the installed app, KDE screenshot portal, clipboard and Dolphin in virtual KWin."""
import argparse
import ast
import configparser
import csv
import contextlib
from contextlib import contextmanager
import io
from itertools import groupby
import json
import os
import pathlib
import shlex
import shutil
import struct
import subprocess
import sys
import tempfile
import time
import zipfile

from upload_smoke import TEST_TOKEN, local_address, read_url, run_server


@contextmanager
def background(command, log, env=None):
    with log.open("w") as output, subprocess.Popen(command, stdout=output, stderr=output, env=env) as child:
        try:
            yield child
        finally:
            if child.poll() is None:
                child.terminate()
                try:
                    child.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    child.kill()


def wait_for(predicate, message):
    deadline = time.monotonic() + 15
    while time.monotonic() < deadline:
        result = predicate()
        if result:
            return result
        time.sleep(0.15)
    raise AssertionError(message)


def clipboard():
    try:
        return subprocess.check_output(["wl-paste", "--type", "text", "--no-newline"], text=True,
                                       stderr=subprocess.DEVNULL, timeout=1)
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
        return ""


def overlay_count(log):
    return sum('.get_layer_surface(' in line and ', 3, "utility")' in line for line in log.splitlines())


def snip(working, input_driver, url, mode, size, overlays=1):
    subprocess.run([input_driver, "move", "140", "180"], check=True, timeout=3)
    log_path = working / f"{mode}.log"
    env = {**os.environ, "WAYLAND_DEBUG": "client"}
    if mode == "copy-region":
        env.update(GRAB_SERVER_URL="", GRAB_TOKEN="")
    with background(["grab", "snip"], log_path, env=env) as child:
        wait_for(lambda: overlay_count(log_path.read_text()) == overlays,
                 f"Grab did not open {overlays} KDE overlay surfaces")
        deadline = time.monotonic() + 18
        while child.poll() is None and time.monotonic() < deadline:
            time.sleep(0.7)
            if child.poll() is None:
                subprocess.run([input_driver, mode], check=True, timeout=3)
        assert child.poll() == 0, f"grab snip {mode} did not complete"
    if mode == "copy-region":
        png = subprocess.check_output(["wl-paste", "--type", "image/png"], timeout=5)
        assert struct.unpack_from(">II", png, 16) == size
        print("Copied a region without an upload destination", flush=True)
        return
    link = next(line for line in log_path.read_text().splitlines() if line.startswith(url + "/s/"))
    png, headers = read_url(link)
    assert headers["Content-Type"] == "image/png"
    assert png[:16] == b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR"
    assert struct.unpack_from(">II", png, 16) == size
    assert clipboard() == link
    print(f"KDE Wayland {mode} returned {size[0]}×{size[1]} and copied the share URL", flush=True)


def shortcut_snip(input_driver, url):
    bus = ["busctl", "--user", "call", "org.kde.kglobalaccel", "/kglobalaccel", "org.kde.KGlobalAccel"]
    spectacle = ["4", "org.kde.spectacle.desktop", "_launch", "Spectacle", "Launch Spectacle"]
    grab = ["4", "grab.desktop", "Snip", "grab", "Capture with Grab"]
    # Configure the same handoff as Plasma's shortcut settings on this isolated session.
    subprocess.run([*bus, "doRegister", "as", *grab], check=True, timeout=5)
    subprocess.run([*bus, "setForeignShortcut", "asai", *spectacle, "0"], check=True, timeout=5)
    assigned = subprocess.check_output([*bus, "setShortcut", "asaiu", *grab, "1", "16777225", "6"],
                                       text=True, timeout=5)
    assert assigned.strip() == "ai 1 16777225", assigned
    previous = clipboard()
    subprocess.run([input_driver, "move", "140", "180"], check=True, timeout=3)
    subprocess.run([input_driver, "print-screen"], check=True, timeout=3)

    def try_upload():
        link = clipboard()
        if link != previous and link.startswith(url + "/s/"):
            return link
        subprocess.run([input_driver, "region"], check=True, timeout=3)
        return None

    link = wait_for(try_upload, "Print Screen did not open the Grab snipper and produce a share")
    data, headers = read_url(link)
    assert headers["Content-Type"] == "image/png"
    assert struct.unpack_from(">II", data, 16) == (200, 150)
    print("KDE Print Screen opened Grab and uploaded a 200×150 region", flush=True)


def accessible_named(parent, name):
    if parent.get_name() == name:
        return parent
    for index in range(parent.get_child_count()):
        child = parent.get_child_at_index(index)
        if child is not None:
            matching = accessible_named(child, name)
            if matching is not None:
                return matching
    return None


def dolphin_upload(working, input_driver, url):
    subprocess.run([input_driver, "move", "140", "180"], check=True, timeout=3)
    bus_args = ["gdbus", "call", "--session", "--dest", "org.a11y.Bus", "--object-path", "/org/a11y/bus"]
    raw_address = subprocess.check_output(bus_args + ["--method", "org.a11y.Bus.GetAddress"], text=True, timeout=5)
    address, = ast.literal_eval(raw_address)
    os.environ["AT_SPI_BUS_ADDRESS"] = address

    service = configparser.ConfigParser(interpolation=None)
    service.read("/usr/share/dbus-1/accessibility-services/org.a11y.atspi.Registry.service")
    registry = shlex.split(service["D-BUS Service"]["Exec"])
    with background(registry, working / "atspi.log"):
        activate_dolphin_menu(working, input_driver, url)


def screen_text_position(screenshot, target, page_mode="11"):
    # Some Wayland dialogs and popups are missing from the accessibility tree.
    screenshot.unlink(missing_ok=True)
    subprocess.run(["spectacle", "--background", "--nonotify", "--output", screenshot],
                   check=True, timeout=8, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    text = subprocess.check_output(["tesseract", screenshot, "stdout", "--psm", page_mode, "tsv"], text=True,
                                   timeout=5, stderr=subprocess.DEVNULL)
    words = [entry for entry in csv.DictReader(io.StringIO(text), delimiter="\t") if entry["text"].strip()]
    for _, line in groupby(words, key=lambda row: (row["block_num"], row["par_num"], row["line_num"])):
        items = list(line)
        text = [row["text"].lower() for row in items]
        for i, first in enumerate(items):
            if text[i:i + len(target)] == target:
                return (str(int(first["left"]) + int(first["width"]) // 2),
                        str(int(first["top"]) + int(first["height"]) // 2))
    return None


def activate_dolphin_menu(working, input_driver, url):
    import gi
    gi.require_version("Atspi", "2.0")
    from gi.repository import Atspi, GLib

    Atspi.init()
    desktop = Atspi.get_desktop(0)
    directory = working / "ShareFolder"
    directory.mkdir()
    (directory / "sample.txt").write_text("hello from Dolphin\n")
    previous_link = clipboard()
    with background(["dolphin", "--new-window", "--select", str(directory)], working / "dolphin.log",
                    env={**os.environ, "QT_LINUX_ACCESSIBILITY_ALWAYS_ON": "1"}):
        def find(name):
            try:
                return accessible_named(desktop, name)
            except GLib.Error:
                return None

        fixture = wait_for(lambda: find(directory.name), "Dolphin did not expose the selected fixture")
        box = fixture.get_component_iface().get_extents(Atspi.CoordType.SCREEN)
        assert box.width > 0 and box.height > 0
        center = (str(box.x + box.width // 2), str(box.y + box.height // 2))
        subprocess.run([input_driver, "menu", *center], check=True, timeout=3)
        time.sleep(0.35)
        position = screen_text_position(working / "dolphin-menu.png", ["upload", "and", "copy", "link"], page_mode="6")
        assert position, "Dolphin did not show the installed upload action"
        subprocess.run([input_driver, "activate", *position], check=True, timeout=3)

        def new_link():
            link = clipboard()
            return link if link != previous_link and link.startswith(url + "/s/") else None

        link = wait_for(new_link, "Dolphin did not copy a new share URL")
        contents, _ = read_url(link)
        with zipfile.ZipFile(io.BytesIO(contents)) as archive:
            assert archive.read("ShareFolder/sample.txt") == b"hello from Dolphin\n"
        print("Dolphin uploaded the selected folder and copied its working ZIP share URL", flush=True)


def covered_window(working, input_driver, url, fixture):
    target = "TARGET"
    color = "#c62248"
    cover = "COVER"
    with background([fixture, target, color], working / "target.log"):
        time.sleep(0.7)
        with background([fixture, cover, "#164bcc"], working / "cover.log"):
            time.sleep(0.7)
            log_path = working / "window.log"
            with background(["grab", "window"], log_path, env={**os.environ, "WAYLAND_DEBUG": "client"}) as child:
                def choose_target():
                    if overlay_count(log_path.read_text()):
                        return True
                    assert child.poll() is None, "Grab exited during window capture"
                    position = screen_text_position(working / "picker.png", target.lower().split())
                    if position:
                        # The label identifies the card. Click inside the card below its header.
                        x, y = position
                        subprocess.run([input_driver, "click", x, str(int(y) + 32)], check=True, timeout=3)
                    return False

                wait_for(choose_target, "The KDE picker did not open a preview of the covered window")
                deadline = time.monotonic() + 16
                while child.poll() is None and time.monotonic() < deadline:
                    time.sleep(0.7)
                    subprocess.run([input_driver, "display"], check=True, timeout=3)
                assert child.poll() == 0, "Grab did not upload the selected window"

            log = log_path.read_text()
            link = next(line for line in log.splitlines() if line.startswith(url + "/s/"))
            data, headers = read_url(link)
            assert headers["Content-Type"] == "image/png"
            image = working / "covered.png"
            image.write_bytes(data)
            subprocess.run([fixture, "--check-color", image, color], check=True, timeout=10)
            assert clipboard() == link
            print("Captured the covered window and downloaded its published PNG", flush=True)


def wayland_session(working, input_driver, grabd, window_fixture, displays):
    address = local_address()
    url = f"http://{address}"
    config = pathlib.Path(os.environ["GRAB_CONFIG_FILE"])
    config.write_text(json.dumps({"serverUrl": url, "token": TEST_TOKEN}))
    try:
        # The private virtual compositor has no installed Plasma session or trusted client list.
        kwin_env = {**os.environ, "KWIN_WAYLAND_NO_PERMISSION_CHECKS": "1",
                    "KWIN_SCREENSHOT_NO_PERMISSION_CHECKS": "1"}
        with contextlib.ExitStack() as session:
            if window_fixture:
                session.enter_context(background(["pipewire"], working / "pipewire.log"))
                pipewire_socket = pathlib.Path(os.environ["XDG_RUNTIME_DIR"]) / "pipewire-0"
                wait_for(pipewire_socket.is_socket, "PipeWire did not create its socket")
                session.enter_context(background(["wireplumber"], working / "wireplumber.log"))
            with background(["kwin_wayland", "--virtual", "--width", "960", "--height", "640",
                             "--output-count", str(displays),
                             "--socket", os.environ["WAYLAND_DISPLAY"], "--no-lockscreen"], working / "kwin.log",
                            env=kwin_env):
                socket = pathlib.Path(os.environ["XDG_RUNTIME_DIR"]) / os.environ["WAYLAND_DISPLAY"]
                wait_for(socket.is_socket, "KWin did not create its Wayland socket")
                if displays == 1:
                    subprocess.run(["kbuildsycoca6"], check=True, timeout=10)
                for app_id in ("", "grab", "grab-desktop"):
                    subprocess.run(["gdbus", "call", "--session", "--dest", "org.freedesktop.impl.portal.PermissionStore",
                                    "--object-path", "/org/freedesktop/impl/portal/PermissionStore", "--method",
                                    "org.freedesktop.impl.portal.PermissionStore.SetPermission",
                                    "screenshot", "true", "screenshot", app_id, "['yes']"], check=True, timeout=10)
                probe = ["gdbus", "call", "--session", "--dest", "org.freedesktop.portal.Desktop",
                         "--object-path", "/org/freedesktop/portal/desktop", "--method",
                         "org.freedesktop.DBus.Properties.Get", "org.freedesktop.portal.Screenshot", "version"]
                if subprocess.run(probe, timeout=15).returncode:
                    # KWin can activate the portal before its Wayland socket exists. The portal
                    # then omits Screenshot even after the KDE backend becomes available.
                    service = configparser.ConfigParser(interpolation=None)
                    service.read("/usr/share/dbus-1/services/org.freedesktop.portal.Desktop.service")
                    command = shlex.split(service["D-BUS Service"]["Exec"]) + ["--replace"]
                    session.enter_context(background(command, working / "portal.log"))
                    wait_for(lambda: subprocess.run(probe, timeout=5, capture_output=True).returncode == 0,
                             "The isolated desktop did not expose a screenshot portal")
                with run_server(grabd, working / "storage", address, url, os.environ):
                    if displays == 2:
                        snip(working, input_driver, url, "second-region", (200, 150), overlays=2)
                    else:
                        if window_fixture:
                            covered_window(working, input_driver, url, window_fixture)
                        snip(working, input_driver, url, "copy-region", (200, 150))
                        shortcut_snip(input_driver, url)
                        snip(working, input_driver, url, "display", (960, 640))
                        dolphin_upload(working, input_driver, url)
    except Exception:
        for log in sorted(working.glob("*.log")):
            print(f"\n{log.name}\n{log.read_text()[-4000:]}", file=sys.stderr)
        picker = working / "picker.png"
        if picker.exists():
            subprocess.run(["tesseract", picker, "stdout", "--psm", "11"], timeout=5, check=False)
        if diagnostics := os.environ.get("GRAB_KDE_DIAGNOSTICS"):
            directory = pathlib.Path(diagnostics) / f"display-count-{displays}"
            directory.mkdir(parents=True, exist_ok=True)
            for pattern in ("*.png", "*.log"):
                for artifact in working.glob(pattern):
                    shutil.copy2(artifact, directory)
        raise


def isolated_session(grabd, install, protocol, window_fixture, displays):
    with tempfile.TemporaryDirectory(prefix="grab-kde-") as temp:
        working = pathlib.Path(temp)
        env = os.environ.copy()
        for key in ("DISPLAY", "DBUS_SESSION_BUS_ADDRESS", "AT_SPI_BUS_ADDRESS", "QT_PLUGIN_PATH", "QML_IMPORT_PATH",
                    "GRAB_SERVER_URL", "GRAB_TOKEN"):
            env.pop(key, None)
        for name in ("XDG_CONFIG_HOME", "XDG_CACHE_HOME", "XDG_DATA_HOME", "XDG_RUNTIME_DIR"):
            path = working / name.lower()
            path.mkdir(mode=0o700)
            env[name] = str(path)
        pictures = working / "Pictures"
        pictures.mkdir()
        config = pathlib.Path(env["XDG_CONFIG_HOME"])
        (config / "user-dirs.dirs").write_text(f'XDG_PICTURES_DIR="{pictures}"\n')
        (config / "kwinrc").write_text("[Windows]\nPlacement=Maximizing\n")
        shutil.copytree(install / "share/kio", pathlib.Path(env["XDG_DATA_HOME"]) / "kio")
        env.update(WAYLAND_DISPLAY="grab-smoke", QT_QPA_PLATFORM="wayland", QT_QUICK_BACKEND="software",
                   XDG_CURRENT_DESKTOP="KDE", KDE_SESSION_VERSION="6", QT_LINUX_ACCESSIBILITY_ALWAYS_ON="1",
                   LC_ALL="C.UTF-8",
                   PATH=str(install / "bin") + os.pathsep + env["PATH"], GRAB_CONFIG_FILE=str(config / "grab.json"),
                   XDG_DATA_DIRS=str(install / "share") + ":/usr/local/share:/usr/share")
        header = working / "fake-input-client.h"
        code = working / "fake-input-protocol.c"
        driver = working / "input"
        for target, output in (("client-header", header), ("private-code", code)):
            subprocess.run(["wayland-scanner", target, protocol, output], check=True)
        subprocess.run(["cc", pathlib.Path(__file__).with_name("wayland_input.c"), code,
                        "-I", working, "-lwayland-client", "-o", driver], check=True)
        command = ["dbus-run-session", "--", sys.executable, __file__, "--session", working, "--displays", str(displays),
                   "--input-driver", driver, "--grabd", grabd]
        if window_fixture:
            command += ["--window-fixture", window_fixture.resolve()]
        subprocess.run(command, env=env, check=True, timeout=150)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--grabd", type=pathlib.Path, required=True)
    parser.add_argument("--install", type=pathlib.Path)
    parser.add_argument("--window-fixture", type=pathlib.Path)
    parser.add_argument("--protocol", default="/usr/share/plasma-wayland-protocols/fake-input.xml")
    parser.add_argument("--session", type=pathlib.Path, help=argparse.SUPPRESS)
    parser.add_argument("--displays", type=int, choices=(1, 2), help=argparse.SUPPRESS)
    parser.add_argument("--input-driver", type=pathlib.Path, help=argparse.SUPPRESS)
    args = parser.parse_args()
    if args.session:
        wayland_session(args.session, args.input_driver, args.grabd, args.window_fixture, args.displays)
    elif args.install:
        isolated_session(args.grabd.resolve(), args.install.resolve(), args.protocol, args.window_fixture, 1)
        isolated_session(args.grabd.resolve(), args.install.resolve(), args.protocol, None, 2)
    else:
        parser.error("--install is required")
