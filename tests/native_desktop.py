"""Exercise the installed client through desktop services and real screen input."""
from contextlib import contextmanager
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import time
import unicodedata
import urllib.error
import urllib.request
import zipfile

from upload_smoke import TEST_TOKEN, read_url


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
def running(command, env, **options):
    with subprocess.Popen(command, env=env, **options) as process:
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

    try:
        return wait_for("a new share URL on the system clipboard", check)
    except AssertionError as error:
        request = urllib.request.Request(f"{url}/api/v1/uploads", headers={"Authorization": f"Bearer {TEST_TOKEN}"})
        with urllib.request.urlopen(request, timeout=5) as response:
            uploads = [item["name"] for item in json.load(response)["items"]]
        raise AssertionError(f"{error}. Server received: {uploads}") from error


@contextmanager
def default_config(config):
    location = Path.home() / "Library/Preferences" if MAC else Path(os.environ["LOCALAPPDATA"])
    destination = location / "grab/config.json"
    if destination.exists():
        raise RuntimeError(f"Native release tests require a clean user profile ({destination} exists)")
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_bytes(config.read_bytes())
    try:
        yield
    finally:
        destination.unlink()


@contextmanager
def explorer_action(installation):
    installer = installation / "explorer-menu.ps1"
    try:
        powershell("-File", installer)
        yield lambda path: powershell("-File", HERE / "explorer_upload.ps1", path)
    finally:
        powershell("-File", installer, "-Remove")


def pump_macos_events():
    from Foundation import NSDate, NSRunLoop

    NSRunLoop.currentRunLoop().runUntilDate_(NSDate.dateWithTimeIntervalSinceNow_(0.1))


@contextmanager
def finder_action(installation, output):
    from AppKit import NSApplicationActivateAllWindows, NSRunningApplication, NSWorkspace
    from HIServices import AXUIElementCopyAttributeValue, AXUIElementCreateApplication, AXUIElementPerformAction
    from PIL import ImageGrab

    def attribute(element, name):
        status, value = AXUIElementCopyAttributeValue(element, name, None)
        return value if status == 0 else None

    def menu_item(root, title, depth=4):
        if attribute(root, "AXTitle") == title:
            return root
        if depth:
            for child in attribute(root, "AXChildren") or ():
                result = menu_item(child, title, depth - 1)
                if result:
                    return result
        return None

    def press(item):
        status = AXUIElementPerformAction(item, "AXPress")
        assert status == 0, (attribute(item, "AXTitle"), status)

    def invoke(path):
        workspace = NSWorkspace.sharedWorkspace()
        if not workspace.selectFile_inFileViewerRootedAtPath_(str(path), str(path.parent)):
            subprocess.run(["/usr/bin/open", "-R", path], check=True, timeout=10)
        for finder in NSRunningApplication.runningApplicationsWithBundleIdentifier_("com.apple.finder"):
            finder.activateWithOptions_(NSApplicationActivateAllWindows)

        def active_finder():
            pump_macos_events()
            front = workspace.frontmostApplication()
            return front if front and front.bundleIdentifier() == "com.apple.finder" else None

        try:
            finder = wait_for("Finder to reveal the selected item", active_finder)
        except AssertionError:
            ImageGrab.grab().save(output / "finder-reveal-error.png")
            front = workspace.frontmostApplication()
            print(f"Active application after Finder reveal: {front.localizedName() if front else None}", flush=True)
            raise
        application = AXUIElementCreateApplication(finder.processIdentifier())
        bar = wait_for("Finder's menu bar", lambda: attribute(application, "AXMenuBar"))
        finder_menu = wait_for("the Finder menu", lambda: menu_item(bar, "Finder", depth=1))
        press(finder_menu)
        try:
            services = wait_for("Finder's Services menu", lambda: menu_item(finder_menu, "Services"))
            press(services)
            action = wait_for("Grab in Finder's Services menu", lambda: menu_item(services, MENU))
            ImageGrab.grab().save(output / "finder-services.png")
            press(action)
        except Exception:
            ImageGrab.grab().save(output / "finder-services-error.png")
            raise

    app = installation / "Grab.app"
    lsregister = ("/System/Library/Frameworks/CoreServices.framework/Frameworks/"
                  "LaunchServices.framework/Support/lsregister")
    subprocess.run([lsregister, "-f", app], check=True, timeout=10)
    try:
        yield invoke
    finally:
        def terminated(application):
            pump_macos_events()
            return application.isTerminated()

        for application in NSWorkspace.sharedWorkspace().runningApplications():
            if application.bundleURL() and Path(application.bundleURL().path()).resolve() == app.resolve():
                application.forceTerminate()
                wait_for("the Finder service process to close", lambda: terminated(application))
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
            names = {unicodedata.normalize("NFC", name): name for name in contents.namelist()}
            expected = f"{folder.name}/{sample.name}"
            assert names.keys() == {f"{folder.name}/", expected}, list(names)
            assert contents.read(names[expected]) == sample.read_bytes()
    return archive


def verify_shortcut_installation(installation, desktop):
    if MAC:
        installer = installation / "Grab.app/Contents/Resources/install-shortcut.sh"
        label = "io.github.rickebo.grab.shortcut"
        agent = Path.home() / "Library/LaunchAgents" / f"{label}.plist"
        assert not agent.exists(), f"The test profile already has a Grab shortcut at {agent}"
        target = f"gui/{os.getuid()}/{label}"
        try:
            subprocess.run([installer], check=True, timeout=15)

            def running_at_login():
                result = subprocess.check_output(["launchctl", "print", target], text=True, timeout=5)
                return "state = running" in result and str(desktop.with_name("grab-shortcut").resolve()) in result

            wait_for("Grab's macOS login shortcut listener", running_at_login)
        finally:
            subprocess.run([installer, "--remove"], check=True, timeout=15)
        assert not agent.exists()
    else:
        import winreg

        def startup_command():
            try:
                with winreg.OpenKey(winreg.HKEY_CURRENT_USER, r"Software\Microsoft\Windows\CurrentVersion\Run") as key:
                    return winreg.QueryValueEx(key, "GrabScreenshotShortcut")[0]
            except FileNotFoundError:
                return None

        installer = installation / "shortcut.ps1"
        assert startup_command() is None, "The test profile already has a Grab shortcut"
        try:
            powershell("-File", installer)
            command = startup_command()
            assert command and command.startswith('"') and command.endswith('"'), command
            assert Path(command[1:-1]).resolve() == desktop.with_name("grab-shortcut.exe").resolve(), command
        finally:
            powershell("-File", installer, "-Remove")
        assert startup_command() is None


def prepare_windows_shortcut(output):
    import winreg
    from PIL import ImageGrab
    from pywinauto import Desktop
    from pywinauto.uia_defines import NoPatternInterfaceError

    def snipping_tool_disabled():
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, r"Control Panel\Keyboard") as key:
            try:
                return winreg.QueryValueEx(key, "PrintScreenKeyForSnippingEnabled")[0] == 0
            except FileNotFoundError:
                return False

    if snipping_tool_disabled():
        return

    os.startfile("ms-settings:easeofaccess-keyboard")
    settings = Desktop(backend="uia").window(title="Settings").wait("visible", timeout=20)

    def print_screen_toggle():
        for control in settings.descendants():
            if "print screen" not in control.window_text().lower():
                continue
            try:
                return control.iface_toggle
            except NoPatternInterfaceError:
                continue
        return None

    try:
        toggle = wait_for("the Print Screen toggle in Accessibility settings", print_screen_toggle)
        if toggle.CurrentToggleState:
            toggle.Toggle()
        wait_for("Windows to release the Print Screen shortcut", snipping_tool_disabled)
        print("Windows released Snipping Tool's Print Screen binding", flush=True)
    except Exception:
        ImageGrab.grab().save(output / "windows-keyboard-settings-error.png")
        raise
    finally:
        settings.close()


def verify(installation, desktop, fixture, config, url, env, output):
    output.mkdir(parents=True, exist_ok=True)
    permissions = mac_permissions(output) if MAC else None
    if MAC and os.environ.get("GITHUB_ACTIONS") == "true" and permissions["screenRecording"] and permissions["postEvents"]:
        dismiss_runner_network_prompt(output)
    failures = []
    try:
        verify_shortcut_installation(installation, desktop)
    except Exception as error:
        failures.append(error)
    try:
        if permissions is None or (permissions["screenRecording"] and permissions["postEvents"]):
            verify_screen(desktop, fixture, url, env, output)
        else:
            reason = f"macOS runner lacks screen recording or input access: {permissions}"
            if os.environ.get("GRAB_REQUIRE_NATIVE_DESKTOP") == "1":
                raise AssertionError(reason)
            print(f"::notice::{reason}", flush=True)
    except Exception as error:
        failures.append(error)
    try:
        action = finder_action(installation, output) if MAC else explorer_action(installation)
        with default_config(config):
            archive = verify_file_manager(action, config.parent, url)
        print(f"{'Finder Services' if MAC else 'File Explorer shell'} uploaded a file and directory", flush=True)
        if MAC:
            verify_macos_ui(desktop, env, config, archive, output)
        else:
            verify_windows_ui(desktop, env, config, archive, output)
    except Exception as error:
        failures.append(error)
    if failures:
        raise ExceptionGroup("Native desktop integration failed", failures)


def mac_permissions(output):
    from HIServices import AXIsProcessTrusted
    from Quartz import CGPreflightPostEventAccess, CGPreflightScreenCaptureAccess

    permissions = {
        "screenRecording": bool(CGPreflightScreenCaptureAccess()),
        "postEvents": bool(CGPreflightPostEventAccess()),
        "accessibility": bool(AXIsProcessTrusted()),
    }
    (output / "macos-permissions.json").write_text(json.dumps(permissions, indent=2) + "\n")
    return permissions


def dismiss_runner_network_prompt(output):
    import pyautogui
    from Foundation import NSData
    from PIL import ImageGrab
    from Vision import VNImageRequestHandler, VNRecognizeTextRequest

    screenshot = ImageGrab.grab()
    with io.BytesIO() as data:
        screenshot.save(data, format="PNG")
        png = data.getvalue()
    request = VNRecognizeTextRequest.alloc().init()
    handler = VNImageRequestHandler.alloc().initWithData_options_(NSData.dataWithBytes_length_(png, len(png)), {})
    success, error = handler.performRequests_error_([request], None)
    assert success, error
    labels = {}
    for item in request.results():
        [candidate] = item.topCandidates_(1)
        labels[candidate.string().replace("’", "'")] = item.boundingBox()
    prompt = " ".join(labels)
    if "Python" in prompt and "find devices" in prompt and "on local networks" in prompt and "Don't Allow" in labels:
        screenshot.save(output / "runner-local-network-prompt.png")
        button = labels["Don't Allow"]
        width, height = pyautogui.size()
        pyautogui.click((button.origin.x + button.size.width / 2) * width,
                        (1 - button.origin.y - button.size.height / 2) * height, button="left")


def capture_window(image, label, output):
    image = image.convert("RGB")
    image.save(output / f"{label}.png")
    assert image.width >= 420 and image.height >= 320, f"{label} is clipped: {image.size}"
    assert image.convert("L").entropy() > 0.6, f"{label} did not render visible controls"
    return image


def verify_revoked(archive):
    def revoked():
        try:
            read_url(archive)
        except urllib.error.HTTPError as error:
            if error.code == 404:
                return True
            raise
        return False

    wait_for("the archive's public link to be revoked", revoked)


def verify_windows_ui(desktop, env, config, archive, output):
    from PIL import ImageChops, ImageStat
    from pywinauto import Application

    def button(window, title):
        found = window.descendants(title=title, control_type="Button")
        return next((control for control in found if control.is_visible() and control.is_enabled()), None)

    with running([desktop], env) as process:
        app = Application(backend="uia").connect(process=process.pid, timeout=15)
        history = app.window(title="grab — Uploads").wait("visible", timeout=15)
        wait_for("the archive in Uploads", lambda: history.descendants(title="folder with spaces.zip"))
        capture_window(history.capture_as_image(), "uploads", output)
        wait_for("the Settings button", lambda: button(history, "Settings")).click_input()
        settings = app.window(title="grab Settings").wait("visible", timeout=15)
        before = capture_window(settings.capture_as_image(), "settings-upload", output)
        settings.type_keys("^2", vk_packet=False)
        archive_choice = wait_for("the TAR.ZST option in Settings",
                                  lambda: settings.descendants(title="TAR.ZST", control_type="RadioButton"))

        def archives_rendered():
            after = settings.capture_as_image().convert("RGB")
            difference = ImageChops.difference(before, after)
            return after if max(ImageStat.Stat(difference).mean) > 2 else None

        after = wait_for("the Files & archives page to render", archives_rendered)
        capture_window(after, "settings-archives", output)
        archive_choice[0].click_input()
        settings.type_keys("^s", vk_packet=False)
        wait_for("the saved archive format", lambda: json.loads(config.read_text()).get("archiveFormat") == "tar.zst")
        settings.type_keys("{ESC}")

        wait_for("the archive's Delete button", lambda: button(history, "Delete")).click_input()
        yes = wait_for("the delete confirmation", lambda: button(history, "Yes"))
        capture_window(history.capture_as_image(), "delete-confirmation", output)
        yes.click_input()
        verify_revoked(archive)


def mac_attribute(element, name):
    from HIServices import AXUIElementCopyAttributeValue

    status, value = AXUIElementCopyAttributeValue(element, name, None)
    return value if status == 0 else None


def mac_find(element, label, role=None, depth=8):
    if role is None or mac_attribute(element, "AXRole") == role:
        if label in (mac_attribute(element, "AXTitle"), mac_attribute(element, "AXValue")):
            return element
    if depth:
        for child in mac_attribute(element, "AXChildren") or ():
            result = mac_find(child, label, role, depth - 1)
            if result:
                return result
    return None


def mac_press(element):
    from HIServices import AXUIElementPerformAction

    assert AXUIElementPerformAction(element, "AXPress") == 0, f"Could not press {mac_attribute(element, 'AXTitle')}"


def mac_window(pid, title):
    from HIServices import AXUIElementCreateApplication, AXUIElementPerformAction, AXUIElementSetAttributeValue

    app = AXUIElementCreateApplication(pid)
    window = wait_for(title, lambda: mac_find(app, title, "AXWindow", depth=1))
    assert AXUIElementSetAttributeValue(app, "AXFrontmost", True) == 0, "Could not activate Grab's application"
    assert AXUIElementPerformAction(window, "AXRaise") == 0, f"Could not raise {title}"
    return window


def mac_press_named(window, label, role="AXButton"):
    mac_press(wait_for(label, lambda: mac_find(window, label, role)))


def verify_macos_ui(desktop, env, config, archive, output):
    import pyautogui
    import Quartz
    from PIL import ImageChops, ImageGrab, ImageStat

    def capture(pid, title, label):
        windows = Quartz.CGWindowListCopyWindowInfo(Quartz.kCGWindowListOptionOnScreenOnly,
                                                   Quartz.kCGNullWindowID)
        candidates = [item for item in windows
                      if item["kCGWindowOwnerPID"] == pid and item["kCGWindowLayer"] == 0]
        assert candidates, f"No visible Grab window for {title}"
        window = next((item for item in candidates if item.get("kCGWindowName") == title), candidates[0])
        bounds = window["kCGWindowBounds"]
        screen = ImageGrab.grab()
        width, height = pyautogui.size()
        left, top = bounds["X"], bounds["Y"]
        right, bottom = left + bounds["Width"], top + bounds["Height"]
        rect = tuple(round(value * ratio) for value, ratio in zip(
            (left, top, right, bottom), (screen.width / width, screen.height / height) * 2))
        return capture_window(screen.crop(rect), label, output)

    with running([desktop], env) as process:
        history = mac_window(process.pid, "grab — Uploads")
        wait_for("the archive in Uploads", lambda: mac_find(history, "folder with spaces.zip"))
        capture(process.pid, "grab — Uploads", "uploads")
        mac_press_named(history, "Settings")
        settings = mac_window(process.pid, "grab Settings")
        before = capture(process.pid, "grab Settings", "settings-upload")
        pyautogui.hotkey("command", "2")
        mac_press_named(settings, "TAR.ZST", "AXRadioButton")
        wait_for("the updated TAR.ZST archive preview",
                 lambda: mac_find(settings, "my-folder uploads as my-folder.tar.zst"))
        after = capture(process.pid, "grab Settings", "settings-archives")
        assert max(ImageStat.Stat(ImageChops.difference(before, after)).mean) > 2, "Settings did not visibly change"
        mac_press_named(settings, "Save")
        wait_for("the saved archive format", lambda: json.loads(config.read_text()).get("archiveFormat") == "tar.zst")
        pyautogui.press("escape")

        history = mac_window(process.pid, "grab — Uploads")
        mac_press_named(history, "Delete")
        yes = wait_for("the delete confirmation", lambda: mac_find(history, "Yes", "AXButton"))
        capture(process.pid, "grab — Uploads", "delete-confirmation")
        mac_press(yes)
        verify_revoked(archive)


def verify_screen(desktop, fixture, url, env, output):
    import pyautogui as mouse
    from PIL import Image, ImageChops, ImageGrab, ImageStat

    def screenshot():
        return ImageGrab.grab().convert("RGB")

    def color_distance(image):
        center = image.getpixel((image.width // 2, image.height // 2))
        return max(abs(actual - expected) for actual, expected in zip(center, FIXTURE_COLOR))

    @contextmanager
    def snip(mode):
        if mode != "region":
            with running([desktop, "snip"], snip_env) as process:
                yield process.pid
                assert process.wait(timeout=10) == 0, "Grab did not close normally after copying the link"
            return

        shortcut = desktop.with_name(f"grab-shortcut{desktop.suffix}")
        log_path = output / "shortcut.log"
        with log_path.open("w") as log, running([shortcut], snip_env, stdout=log, stderr=subprocess.STDOUT) as listener:
            def reported(prefix):
                lines = log_path.read_text().splitlines()
                assert listener.poll() is None, f"Screenshot shortcut exited: {lines}"
                return next((line for line in lines if line.startswith(prefix)), None)

            wait_for("the screenshot shortcut to be registered", lambda: reported("ready"))
            if MAC:
                mouse.hotkey("command", "shift", "9")
            else:
                mouse.press("printscreen")
            line = wait_for("the shortcut to launch Grab", lambda: reported("capture "))
            pid = int(line.split()[1])
            if MAC:
                def closed():
                    state = subprocess.run(["/bin/ps", "-o", "state=", "-p", str(pid)],
                                           capture_output=True, text=True, timeout=5).stdout.strip()
                    return not state or state.startswith("Z")

                try:
                    yield pid
                    wait_for("Grab to close after copying the link", closed)
                finally:
                    if not closed():
                        os.kill(pid, 15)
            else:
                import win32api
                import win32con
                import win32event

                handle = win32api.OpenProcess(win32con.SYNCHRONIZE | win32con.PROCESS_TERMINATE, False, pid)
                try:
                    yield pid
                    assert win32event.WaitForSingleObject(handle, 10000) == win32event.WAIT_OBJECT_0
                finally:
                    if win32event.WaitForSingleObject(handle, 0) == win32event.WAIT_TIMEOUT:
                        win32api.TerminateProcess(handle, 1)
                    handle.Close()
        print("The installed screenshot shortcut launched Grab and returned a share link", flush=True)

    width, height = mouse.size()
    center = (width // 2, height // 2)
    config = Path(env["GRAB_CONFIG_FILE"])
    snip_config = config.with_name("snip-fixture.json")
    settings = json.loads(config.read_text())
    snip_env = {**env, "GRAB_CONFIG_FILE": str(snip_config)}
    fixture_env = {key: value for key, value in os.environ.items()
                   if not key.startswith(("QT_QPA_", "QT_QUICK_"))}
    with running([fixture, "Grab capture fixture", "#da257f", "--pattern"], fixture_env):
        wait_for("the colored desktop fixture", lambda: color_distance(screenshot()) < 4)
        source = screenshot()
        source.save(output / "capture-source.png")
        scale_x, scale_y = source.width / width, source.height / height
        toolbar = (source.width // 2, round(36 * scale_y))
        source_toolbar = source.getpixel(toolbar)

        def overlay_visible():
            pixel = screenshot().getpixel(toolbar)
            return max(abs(before - after) for before, after in zip(source_toolbar, pixel)) > 30

        def capture(mode):
            settings["captureMode"] = mode
            snip_config.write_text(json.dumps(settings))
            previous = clipboard()
            mouse.moveTo(*center)
            with snip(mode) as pid:
                if MAC:
                    window = mac_window(pid, "grab screenshot selection")
                else:
                    wait_for("the snipping overlay", overlay_visible)
                time.sleep(0.25)
                mouse.click(*center, button="left")
                if mode == "region":
                    mouse.moveTo(center[0] - 80, center[1] - 55)
                    mouse.dragTo(center[0] + 80, center[1] + 55, duration=0.4, button="left")
                overlay = screenshot()
                overlay.save(output / f"snip-{mode}.png")
                assert max(ImageStat.Stat(ImageChops.difference(source, overlay)).mean) > 2, \
                    f"The {mode} overlay did not visibly change the screen"
                if MAC:
                    mac_press_named(window, "Upload")
                else:
                    mouse.press("enter")
                link = new_share(url, previous)
                payload, headers = read_url(link)
                assert headers.get_content_type() == "image/png"
                with Image.open(io.BytesIO(payload)) as uploaded:
                    uploaded.load()
                    uploaded.save(output / f"uploaded-{mode}.png")
                    assert color_distance(uploaded.convert("RGB")) < 4, "The upload did not capture the fixture"
                    if mode == "region":
                        assert abs(uploaded.width - 160 * scale_x) <= 4, uploaded.size
                        assert abs(uploaded.height - 110 * scale_y) <= 4, uploaded.size
                        x, y = round((center[0] - 80) * scale_x), round((center[1] - 55) * scale_y)
                        expected = source.crop((x, y, x + uploaded.width, y + uploaded.height))
                        diff = ImageChops.difference(uploaded.convert("RGB"), expected)
                    else:
                        assert uploaded.size == source.size, (uploaded.size, source.size)
                        interior = (source.width // 4, source.height // 4, source.width * 3 // 4, source.height * 3 // 4)
                        diff = ImageChops.difference(uploaded.convert("RGB").crop(interior), source.crop(interior))
                    assert max(ImageStat.Stat(diff).mean) < 8, f"The {mode} did not match the fixture pixels"
            print(f"Packaged snip uploaded the correct {mode}", flush=True)

        failures = []
        for mode in ("region", "display"):
            try:
                capture(mode)
            except Exception as error:
                screenshot().save(output / f"snip-{mode}-error.png")
                error.add_note(f"Capture mode: {mode}")
                failures.append(error)
        if failures:
            raise ExceptionGroup("Packaged screen capture failed", failures)
