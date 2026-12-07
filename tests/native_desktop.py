"""Exercise the installed client through desktop services and real screen input."""
from contextlib import contextmanager
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import time
import zipfile

from upload_smoke import read_url


MAC = sys.platform == "darwin"
MENU = "Upload and Copy Link with Grab"
HERE = Path(__file__).resolve().parent
FIXTURE_COLOR = (218, 37, 127)


def wait_for(description, action, timeout=15):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        value = action()
        if value:
            return value
        time.sleep(0.2)
    raise AssertionError(f"Timed out waiting for {description}")


@contextmanager
def running(command, env):
    with subprocess.Popen(command, env=env) as process:
        try:
            yield process
        finally:
            if process.poll() is None:
                process.terminate()
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait(timeout=5)


def powershell(*args):
    executable = Path(os.environ["SystemRoot"]) / "System32/WindowsPowerShell/v1.0/powershell.exe"
    return subprocess.check_output(
        [executable, "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", *args],
        text=True, timeout=20,
    )


def clipboard():
    if MAC:
        return subprocess.check_output(["/usr/bin/pbpaste"], text=True, timeout=5).strip()
    return powershell("-Command", "Get-Clipboard -Raw").strip()


def new_share(url, previous):
    def check():
        link = clipboard()
        return link if link.startswith(f"{url}/s/") and link != previous else None

    return wait_for("a new share URL on the system clipboard", check)


@contextmanager
def explorer_action(installation, config):
    # Explorer runs independently of the test process and reads the default settings file.
    destination = Path(os.environ["LOCALAPPDATA"]) / "grab/config.json"
    if destination.exists():
        raise RuntimeError(f"Native release tests require a clean Windows profile ({destination} exists)")
    destination.parent.mkdir(exist_ok=True)
    destination.write_bytes(config.read_bytes())
    installer = installation / "explorer-menu.ps1"
    try:
        powershell("-File", installer)
        yield lambda path: powershell("-File", HERE / "explorer_upload.ps1", path)
    finally:
        try:
            powershell("-File", installer, "-Remove")
        finally:
            destination.unlink()


@contextmanager
def finder_action(installation, desktop, env):
    from AppKit import NSPerformService, NSPasteboard, NSUpdateDynamicServices, NSWorkspace

    app = installation / "Grab.app"
    lsregister = ("/System/Library/Frameworks/CoreServices.framework/Frameworks/"
                  "LaunchServices.framework/Support/lsregister")
    subprocess.run([lsregister, "-f", app], check=True, timeout=10)
    try:
        NSUpdateDynamicServices()
        with running([desktop], env) as process:
            def app_registered():
                return any(item.processIdentifier() == process.pid and item.finishedLaunching()
                           for item in NSWorkspace.sharedWorkspace().runningApplications())

            wait_for("Grab to finish launching", app_registered)

            def invoke(path):
                board = NSPasteboard.pasteboardWithUniqueName()
                try:
                    board.declareTypes_owner_(["NSFilenamesPboardType"], None)
                    assert board.setPropertyList_forType_([str(path)], "NSFilenamesPboardType")
                    assert NSPerformService(MENU, board), f"macOS did not run the Grab Finder service for {path}"
                finally:
                    board.releaseGlobally()

            yield invoke
    finally:
        subprocess.run([lsregister, "-u", app], check=True, timeout=10)


def verify_file_manager(action, workspace, url):
    folder = workspace / "folder with spaces"
    folder.mkdir()
    sample = folder / "fîle & sample.txt"
    sample.write_bytes(b"native file manager upload")
    with action as invoke:
        previous = clipboard()
        invoke(sample)
        link = new_share(url, previous)
        assert read_url(link)[0] == sample.read_bytes()
        invoke(folder)
        archive = new_share(url, link)
        with zipfile.ZipFile(io.BytesIO(read_url(archive)[0])) as contents:
            assert contents.namelist() == [f"{folder.name}/", f"{folder.name}/{sample.name}"]
            assert contents.read(f"{folder.name}/{sample.name}") == sample.read_bytes()


def verify(installation, desktop, fixture, config, url, env, output):
    output.mkdir(parents=True, exist_ok=True)
    action = finder_action(installation, desktop, env) if MAC else explorer_action(installation, config)
    verify_file_manager(action, config.parent, url)
    print(f"{'Finder Services' if MAC else 'File Explorer shell'} uploaded a file and directory", flush=True)
    verify_screen(desktop, fixture, url, env, output)


def verify_screen(desktop, fixture, url, env, output):
    from PIL import Image, ImageChops, ImageGrab, ImageStat

    if MAC:
        from Quartz import CGPreflightPostEventAccess, CGPreflightScreenCaptureAccess

        permissions = {
            "screenRecording": bool(CGPreflightScreenCaptureAccess()),
            "postEvents": bool(CGPreflightPostEventAccess()),
        }
        (output / "macos-permissions.json").write_text(json.dumps(permissions, indent=2) + "\n")
        if not all(permissions.values()):
            reason = f"macOS runner lacks screen recording or input access: {permissions}"
            if os.environ.get("GRAB_REQUIRE_NATIVE_DESKTOP") == "1":
                raise AssertionError(reason)
            print(f"::notice::{reason}", flush=True)
            return

    import pyautogui as mouse

    def screenshot():
        return ImageGrab.grab().convert("RGB")

    def color_distance(image):
        center = image.getpixel((image.width // 2, image.height // 2))
        return max(abs(actual - expected) for actual, expected in zip(center, FIXTURE_COLOR))

    width, height = mouse.size()
    center = (width // 2, height // 2)
    fixture_env = {key: value for key, value in os.environ.items()
                   if not key.startswith(("QT_QPA_", "QT_QUICK_"))}
    with running([fixture, "Grab capture fixture", "#da257f"], fixture_env):
        wait_for("the colored desktop fixture", lambda: color_distance(screenshot()) < 4)
        source = screenshot()
        source.save(output / "capture-source.png")
        for mode in ("region", "display"):
            previous = clipboard()
            mouse.moveTo(*center)
            with running([desktop, "snip"], env):
                wait_for("the snipping overlay", lambda: color_distance(screenshot()) > 10)
                if mode == "region":
                    mouse.moveTo(center[0] - 80, center[1] - 55)
                    mouse.dragTo(center[0] + 80, center[1] + 55, duration=0.4)
                else:
                    mouse.press("d")
                screenshot().save(output / f"snip-{mode}.png")
                mouse.press("enter")
                link = new_share(url, previous)
                payload, headers = read_url(link)
                assert headers.get_content_type() == "image/png"
                with Image.open(io.BytesIO(payload)) as uploaded:
                    uploaded.load()
                    uploaded.save(output / f"uploaded-{mode}.png")
                    assert color_distance(uploaded.convert("RGB")) < 4, "The upload did not capture the fixture"
                    if mode == "region":
                        assert abs(uploaded.width - 160 * source.width / width) <= 4, uploaded.size
                        assert abs(uploaded.height - 110 * source.height / height) <= 4, uploaded.size
                        expected = Image.new("RGB", uploaded.size, FIXTURE_COLOR)
                        difference = ImageChops.difference(uploaded.convert("RGB"), expected)
                        assert max(ImageStat.Stat(difference).mean) < 4, "The selected crop contains other pixels"
                    else:
                        assert uploaded.size == source.size, (uploaded.size, source.size)
