#!/usr/bin/env python3
"""Own private X11 servers and exchange latest frames with the spatial UI."""

import argparse
import ctypes as C
from configparser import ConfigParser, Error as ConfigError
import json
import os
import re
from pathlib import Path
import secrets
import select
import shlex
import shutil
import signal
import struct
import subprocess
import sys
import tempfile
import time

WIDTH, HEIGHT = 960, 540
FPS = 30
FRAME_HEADER = struct.Struct("<I")
X11_LIBRARY = "libX11.so.6"
XTEST_LIBRARY = "libXtst.so.6"
OPENBOX_CONFIG = """<openbox_config xmlns="http://openbox.org/3.4/rc">
  <focus><focusNew>yes</focusNew></focus>
  <desktops><number>1</number></desktops>
  <applications>
    <application class="*" type="normal">
      <maximized>yes</maximized>
    </application>
  </applications>
</openbox_config>
"""


def missing_dependencies():
    if sys.version_info < (3, 8):
        return ["Python 3.8+"]
    missing = []
    if not shutil.which("Xvfb"):
        missing.append("Xvfb")
    if not shutil.which("openbox"):
        missing.append("Openbox")
    for library in (X11_LIBRARY, XTEST_LIBRARY):
        try:
            C.CDLL(library)
        except OSError:
            missing.append(library)
    return missing


class XImage(C.Structure):
    _fields_ = [
        ("width", C.c_int), ("height", C.c_int), ("xoffset", C.c_int),
        ("format", C.c_int), ("data", C.c_void_p), ("byte_order", C.c_int),
        ("bitmap_unit", C.c_int), ("bitmap_bit_order", C.c_int),
        ("bitmap_pad", C.c_int), ("depth", C.c_int), ("bytes_per_line", C.c_int),
        ("bits_per_pixel", C.c_int), ("red_mask", C.c_ulong),
        ("green_mask", C.c_ulong), ("blue_mask", C.c_ulong),
    ]


def declare(library, name, result, *arguments):
    call = getattr(library, name)
    call.restype = result
    call.argtypes = arguments
    return call


class X11:
    def __init__(self):
        xlib = C.CDLL(X11_LIBRARY)
        xtst = C.CDLL(XTEST_LIBRARY)
        ptr, ulong, integer = C.c_void_p, C.c_ulong, C.c_int
        self.open = declare(xlib, "XOpenDisplay", ptr, C.c_char_p)
        self.close = declare(xlib, "XCloseDisplay", integer, ptr)
        self.root = declare(xlib, "XDefaultRootWindow", ulong, ptr)
        self.image = declare(xlib, "XGetImage", C.POINTER(XImage), ptr, ulong,
                             integer, integer, C.c_uint, C.c_uint, ulong, integer)
        self.destroy = declare(xlib, "XDestroyImage", integer, C.POINTER(XImage))
        self.move = declare(xtst, "XTestFakeMotionEvent", integer, ptr, integer, integer, integer, ulong)
        self.button = declare(xtst, "XTestFakeButtonEvent", integer, ptr, C.c_uint, integer, ulong)
        self.key = declare(xtst, "XTestFakeKeyEvent", integer, ptr, C.c_uint, integer, ulong)
        self.keysym = declare(xlib, "XStringToKeysym", ulong, C.c_char_p)
        self.keycode = declare(xlib, "XKeysymToKeycode", C.c_ubyte, ptr, ulong)
        self.lookup = declare(xlib, "XkbKeycodeToKeysym", ulong, ptr, C.c_ubyte, integer, integer)
        self.sync = declare(xlib, "XSync", integer, ptr, integer)
        self.focus = declare(xlib, "XSetInputFocus", integer, ptr, ulong, integer, ulong)
        self.pointer = declare(xlib, "XQueryPointer", integer, ptr, ulong, C.POINTER(ulong), C.POINTER(ulong),
                               *([C.POINTER(integer)] * 4), C.POINTER(C.c_uint))


def atomic_write(path, data):
    pending = path.with_suffix(".tmp")
    pending.write_bytes(data)
    pending.replace(path)


def auth_record(cookie):
    # FamilyWild keeps the same local cookie when -displayfd chooses the display number.
    fields = [b"", b"", b"MIT-MAGIC-COOKIE-1", cookie]
    return struct.pack(">H", 65535) + b"".join(struct.pack(">H", len(f)) + f for f in fields)


def firefox_snap(args):
    executable = Path(shutil.which(args[0]) or args[0])
    if executable.name == "snap":
        return args[1:3] == ["run", "firefox"]
    if executable.name != "firefox":
        return False
    if executable.parent in (Path("/snap/bin"), Path("/var/lib/snapd/snap/bin")):
        return True
    try:
        with executable.open("rb") as launcher:
            prefix = launcher.read(8192)
        return prefix.startswith(b"#!") and any(
            command in prefix for command in (b"/snap/bin/firefox", b"snap run firefox")
        )
    except OSError:
        return False


def desktop_apps():
    data_home = os.environ.get("XDG_DATA_HOME") or str(Path.home() / ".local/share")
    data_dirs = (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":")
    roots = [data_home, *data_dirs, str(Path.home() / ".local/share/flatpak/exports/share"),
             "/var/lib/flatpak/exports/share", "/var/lib/snapd/desktop"]
    desktop = set(os.environ.get("XDG_CURRENT_DESKTOP", "").split(":")) - {""}
    entries, seen = {}, set()
    for root in filter(None, roots):
        directory = Path(root) / "applications"
        for path in sorted(directory.rglob("*.desktop")):
            app_id = str(path.relative_to(directory)).replace("/", "-")
            if app_id in seen:
                continue
            entry = ConfigParser(interpolation=None, strict=False)
            try:
                entry.read(path, encoding="utf-8")
                app = entry["Desktop Entry"]
                seen.add(app_id)
                if app.get("Type") != "Application":
                    continue
                if any(app.getboolean(key, fallback=False) for key in ("Hidden", "NoDisplay", "Terminal")):
                    continue
                if desktop and app.get("OnlyShowIn") and not desktop.intersection(app["OnlyShowIn"].split(";")):
                    continue
                if desktop.intersection(app.get("NotShowIn", "").split(";")):
                    continue
                if app.get("TryExec") and not shutil.which(app["TryExec"]):
                    continue
                name = app["Name"]
                argv = []
                for token in shlex.split(app["Exec"]):
                    if token == "%i":
                        if app.get("Icon"):
                            argv.extend(("--icon", app["Icon"]))
                        continue
                    expanded = re.sub(r"%([%cfFuUdkDnNvm])",
                                      lambda m: {"%": "%", "c": name, "k": str(path)}.get(m[1], ""), token)
                    if expanded:
                        argv.append(expanded)
                if argv and shutil.which(argv[0]):
                    entries[app_id] = (name, argv)
            except (OSError, UnicodeError, ConfigError, KeyError, ValueError):
                continue
    return entries


def xterm_defaults(args):
    options = args[1:args.index("-e")] if "-e" in args else args[1:]
    defaults = []
    if not any(option in options for option in ("-fn", "-font", "-fa", "-xrm")):
        defaults += ["-fa", "Monospace"]
    if not any(option in options for option in ("-fs", "-fn", "-font", "-xrm")):
        defaults += ["-fs", "16"]
    if not any(option in options for option in ("-geometry", "-fullscreen", "+fullscreen", "-xrm")):
        defaults += ["-geometry", "70x19+0+0"]
    return [args[0], *defaults, *args[1:]]


def recent_log(path):
    try:
        with path.open("rb") as log:
            log.seek(max(0, path.stat().st_size - 4096))
            lines = log.read(4096).decode(errors="replace").strip().splitlines()
    except OSError:
        return ""
    return " ".join(line.strip() for line in lines[-2:])[:280]


class Panel:
    def __init__(self, x11, directory, args):
        self.x11 = x11
        self.directory = directory
        self.server = self.app = self.wm = self.connection = None
        self.snap_workspace = None
        self.sequence = 0
        self.previous = b""
        directory.mkdir(mode=0o700, parents=True, exist_ok=True)
        auth = directory / "authority"
        with open(auth, "xb", opener=lambda path, flags: os.open(path, flags, 0o600)) as file:
            file.write(auth_record(secrets.token_bytes(16)))
        read_fd, write_fd = os.pipe()
        try:
            with (directory / "xvfb.log").open("wb") as output:
                self.server = subprocess.Popen(
                    ["Xvfb", "-displayfd", str(write_fd), "-screen", "0",
                     f"{WIDTH}x{HEIGHT}x24", "-nolisten", "tcp", "-auth", str(auth)],
                    stdout=output, stderr=output, pass_fds=(write_fd,),
                )
            os.close(write_fd)
            write_fd = -1
            if not select.select([read_fd], [], [], 5)[0]:
                raise RuntimeError("Xvfb did not start. See xvfb.log.")
            number = os.read(read_fd, 64).decode().strip()
            if not number.isdigit():
                raise RuntimeError("Xvfb stopped before opening a display. See xvfb.log.")
            self.display = ":" + number
            self.environment = os.environ.copy()
            for name in ("WAYLAND_DISPLAY", "WAYLAND_SOCKET"):
                self.environment.pop(name, None)
            self.environment.update(
                DISPLAY=self.display, XAUTHORITY=str(auth), GDK_BACKEND="x11",
                QT_QPA_PLATFORM="xcb", MOZ_ENABLE_WAYLAND="0", XDG_SESSION_TYPE="x11",
            )
            # XOpenDisplay takes the authorization path from this process.
            original = os.environ.get("XAUTHORITY")
            os.environ["XAUTHORITY"] = str(auth)
            try:
                self.connection = x11.open(self.display.encode())
            finally:
                if original is None:
                    os.environ.pop("XAUTHORITY")
                else:
                    os.environ["XAUTHORITY"] = original
            if not self.connection:
                raise RuntimeError("Could not open the private X11 display.")
            self.root = x11.root(self.connection)
            self.wm = self.start_window_manager()
            if Path(args[0]).name == "env":
                end = 1
                while end < len(args) and re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", args[end]):
                    end += 1
                if end > 1 and end < len(args):
                    variables = dict(item.split("=", 1) for item in args[1:end])
                    self.environment.update({k: v for k, v in variables.items() if k not in
                                             ("DISPLAY", "XAUTHORITY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET")})
                    args = args[end:]
            program = Path(args[0]).name
            snap_firefox = firefox_snap(args)
            if snap_firefox and program != "snap" and shutil.which("snap"):
                args = ["snap", "run", "firefox", *args[1:]]
                program = "snap"
            if snap_firefox:
                # The Snap launcher can rediscover the desktop's Wayland socket
                # and select it even after we remove WAYLAND_DISPLAY.
                self.environment["DISABLE_WAYLAND"] = "1"
                # Snap can read its common directory. Keep the per-panel cookie there so
                # Firefox can authenticate without changing access to the X server.
                common = Path.home() / "snap" / "firefox" / "common"
                common.mkdir(mode=0o700, parents=True, exist_ok=True)
                self.snap_workspace = Path(tempfile.mkdtemp(prefix="rayliminal-", dir=common))
                snap_auth = self.snap_workspace / "authority"
                shutil.copy(auth, snap_auth)
                self.environment["XAUTHORITY"] = str(snap_auth)

            if program in ("chromium", "chromium-browser", "google-chrome", "google-chrome-stable"):
                if not any(arg.startswith("--user-data-dir=") for arg in args[1:]):
                    args.insert(1, "--user-data-dir=" + str(directory / "browser-profile"))
            elif snap_firefox or program in ("firefox", "firefox-esr"):
                if not any(arg in ("-profile", "--profile", "-P", "--ProfileManager", "-ProfileManager")
                           or arg.startswith(("--profile=", "-profile=")) for arg in args[1:]):
                    profile_root = self.snap_workspace if snap_firefox else directory
                    profile = profile_root / "browser-profile"
                    profile.mkdir()
                    index = 3 if program == "snap" else 1
                    args[index:index] = ["--profile", str(profile)]
            elif program == "dolphin" and "--new-window" not in args[1:]:
                args = [args[0], "--new-window", *args[1:]]
            elif program == "xterm":
                args = xterm_defaults(args)
            self.app = self.spawn(args, "app.log")
        except Exception:
            self.close()
            auth.unlink(missing_ok=True)
            raise
        finally:
            os.close(read_fd)
            if write_fd >= 0:
                os.close(write_fd)

    def start_window_manager(self):
        config = self.directory / "openbox.xml"
        config.write_text(OPENBOX_CONFIG, encoding="utf-8")
        return self.spawn(["openbox", "--config-file", str(config)], "wm.log")

    def spawn(self, argv, log):
        with (self.directory / log).open("wb") as output:
            return subprocess.Popen(argv, env=self.environment, stdin=subprocess.DEVNULL,
                                    stdout=output, stderr=output, start_new_session=True)

    def frame(self):
        image = self.x11.image(self.connection, self.root, 0, 0, WIDTH, HEIGHT, C.c_ulong(-1).value, 2)
        if not image:
            return
        try:
            spec = image.contents
            if (spec.bits_per_pixel, spec.byte_order, spec.red_mask, spec.green_mask, spec.blue_mask) != (
                32, 0, 0xff0000, 0xff00, 0xff
            ) or spec.bytes_per_line != WIDTH * 4:
                raise RuntimeError("Unsupported Xvfb pixel format.")
            raw = C.string_at(spec.data, WIDTH * HEIGHT * 4)
        finally:
            self.x11.destroy(image)
        if raw == self.previous:
            return
        self.previous = raw
        rgba = bytearray(raw)
        rgba[0::4], rgba[2::4] = raw[2::4], raw[0::4]
        rgba[3::4] = b"\xff" * (WIDTH * HEIGHT)
        self.sequence += 1
        atomic_write(self.directory / "frame.rgba", FRAME_HEADER.pack(self.sequence) + rgba)

    def mouse(self, start, end, duration):
        x11, connection = self.x11, self.connection
        x, y = start
        x11.move(connection, 0, x, y, 0)
        x11.sync(connection, 0)
        if self.wm is None:
            root, child = C.c_ulong(), C.c_ulong()
            coordinate = [C.c_int() for _ in range(4)]
            mask = C.c_uint()
            x11.pointer(connection, self.root, C.byref(root), C.byref(child),
                        *(C.byref(c) for c in coordinate), C.byref(mask))
            if child.value:
                x11.focus(connection, child.value, 2, 0)
        x11.button(connection, 1, 1, 0)
        if start != end:
            steps = max(1, min(16, duration // 20))
            for step in range(1, steps + 1):
                t = step / steps
                x11.move(connection, 0, round(x + (end[0] - x) * t), round(y + (end[1] - y) * t), 10)
        x11.button(connection, 1, 0, 0)
        x11.sync(connection, 0)

    def pointer_event(self, xy, button, pressed):
        x11, connection = self.x11, self.connection
        x, y = xy
        x11.move(connection, 0, x, y, 0)
        if 1 <= button <= 3:
            if pressed and self.wm is None:
                root, child = C.c_ulong(), C.c_ulong()
                coords = [C.c_int() for _ in range(4)]
                mask = C.c_uint()
                x11.pointer(connection, self.root, C.byref(root), C.byref(child),
                            *(C.byref(c) for c in coords), C.byref(mask))
                if child.value:
                    x11.focus(connection, child.value, 2, 0)
            x11.button(connection, button, int(pressed), 0)
        elif button in (4, 5) and pressed:
            x11.button(connection, button, 1, 0)
            x11.button(connection, button, 0, 0)
        x11.sync(connection, 0)

    def keyboard(self, key):
        x11, connection = self.x11, self.connection
        symbol = x11.keysym(key.encode("ascii", "ignore"))
        code = x11.keycode(connection, symbol)
        if not code:
            return
        shift = x11.keycode(connection, x11.keysym(b"Shift_L"))
        needs_shift = shift and x11.lookup(connection, code, 0, 0) != symbol and x11.lookup(connection, code, 0, 1) == symbol
        if needs_shift:
            x11.key(connection, shift, 1, 0)
        x11.key(connection, code, 1, 0)
        x11.key(connection, code, 0, 0)
        if needs_shift:
            x11.key(connection, shift, 0, 0)
        x11.sync(connection, 0)

    def close(self):
        if self.connection:
            self.x11.close(self.connection)
            self.connection = None
        for child in (self.app, self.wm, self.server):
            if child is None:
                continue
            try:
                if child is self.server:
                    child.terminate()
                else:
                    os.killpg(child.pid, signal.SIGTERM)
                child.wait(timeout=0.5)
            except ProcessLookupError:
                pass
            except subprocess.TimeoutExpired:
                if child is self.server:
                    child.kill()
                else:
                    os.killpg(child.pid, signal.SIGKILL)
                child.wait()
        if self.snap_workspace is not None:
            shutil.rmtree(self.snap_workspace, ignore_errors=True)


def display_status(template, *args):
    return {"message": template % args if args else template,
            "message_template": template, "message_args": args}


def main(instance, parent):
    instance.chmod(0o700)
    x11 = X11()
    slots = {}
    last_status = display_status("Linux display backend ready.")
    quitting = False

    def stop(signum, frame):
        nonlocal quitting
        quitting = True

    signal.signal(signal.SIGTERM, stop)
    try:
        while not quitting and os.getppid() == parent:
            for path in sorted(instance.glob("*.request")):
                try:
                    request = json.loads(path.read_text())
                    index, action = request["index"], request["action"]
                    if not isinstance(index, int) or index < 0:
                        continue
                    if action == "launch":
                        if index in slots:
                            raise ValueError("Stop the current panel before launching another app in it.")
                        if not shutil.which("Xvfb"):
                            raise RuntimeError("Xvfb is required for app panels. On Debian or Ubuntu, run: sudo apt install xvfb")
                        app = desktop_apps().get(request["app_id"])
                        if app is None:
                            last_status = display_status("The selected app is no longer available.")
                            continue
                        args = app[1]
                        if not args:
                            raise ValueError("Enter a Linux app command.")
                        if not shutil.which(args[0]):
                            last_status = display_status("App executable not found: %s. Install it or enter another command.", args[0])
                            continue
                        directory = instance / f"panel-{index}"
                        if directory.exists():
                            shutil.rmtree(directory)
                        slots[index] = Panel(x11, directory, args)
                        last_status = display_status("Panel %d running on %s.", index + 1, slots[index].display)
                    elif action == "stop" and index in slots:
                        slots.pop(index).close()
                        (instance / f"panel-{index}" / "frame.rgba").unlink(missing_ok=True)
                        last_status = display_status("Panel %d stopped.", index + 1)
                    elif action == "gesture" and index in slots:
                        slots[index].mouse(request["start"], request["end"], request["duration"])
                    elif action == "pointer" and index in slots:
                        slots[index].pointer_event(request["xy"], request["button"], request["pressed"])
                    elif action == "key" and index in slots:
                        slots[index].keyboard(request["key"])
                except (OSError, RuntimeError, ValueError, KeyError, TypeError) as error:
                    last_status = display_status(str(error))
                finally:
                    path.unlink(missing_ok=True)
            for index, panel in list(slots.items()):
                failure = None
                try:
                    children = ((panel.server, "xvfb.log"), (panel.wm, "wm.log"), (panel.app, "app.log"))
                    failed_log = next((name for child, name in children if child.poll() is not None), None)
                    if failed_log is not None:
                        log = panel.directory / failed_log
                        details = recent_log(log)
                        if details:
                            failure = display_status("Panel %d exited. %s", index + 1, details)
                        else:
                            failure = display_status("Panel %d exited. See %s.", index + 1, str(log))
                    else:
                        panel.frame()
                except (OSError, RuntimeError) as error:
                    failure = display_status(str(error))
                if failure is not None:
                    panel.close()
                    del slots[index]
                    (panel.directory / "frame.rgba").unlink(missing_ok=True)
                    last_status = failure
            state = json.dumps({**last_status, "panels": sorted(slots)}).encode()
            status = instance / "status.json"
            if not status.exists() or status.read_bytes() != state:
                atomic_write(status, state)
            time.sleep(1 / FPS)
    finally:
        for panel in slots.values():
            panel.close()
        shutil.rmtree(instance, ignore_errors=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--apps", action="store_true", help="list desktop apps")
    parser.add_argument("--check", action="store_true", help="report missing app-panel dependencies")
    parser.add_argument("instance", type=Path, nargs="?")
    parser.add_argument("parent", type=int, nargs="?")
    args = parser.parse_args()
    if args.apps:
        apps = [{"id": key, "label": app[0]} for key, app in desktop_apps().items()]
        print(json.dumps(sorted(apps, key=lambda app: (app["label"].casefold(), app["id"]))))
        sys.exit(0)
    if args.check:
        missing = missing_dependencies()
        print(json.dumps(missing))
        sys.exit(1 if missing else 0)
    if args.instance is None or args.parent is None:
        parser.error("instance and parent are required when starting the panel host")
    try:
        main(args.instance, args.parent)
    except (OSError, RuntimeError) as error:
        atomic_write(args.instance / "status.json",
                     json.dumps({"message": str(error), "panels": []}).encode())
        sys.exit(1)
