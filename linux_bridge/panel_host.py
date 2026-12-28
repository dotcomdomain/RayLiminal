#!/usr/bin/env python3
"""Own private X11 servers and exchange latest frames with the spatial UI."""

import argparse
import ctypes as C
import json
import os
from pathlib import Path
import secrets
import select
import shlex
import shutil
import signal
import struct
import subprocess
import sys
import time

WIDTH, HEIGHT = 960, 540
FPS = 30
FRAME_HEADER = struct.Struct("<I")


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
        xlib = C.CDLL("libX11.so.6")
        xtst = C.CDLL("libXtst.so.6")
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


class Panel:
    def __init__(self, x11, directory, args):
        self.x11 = x11
        self.directory = directory
        self.server = self.app = self.wm = self.connection = None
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
            if shutil.which("openbox"):
                self.wm = self.spawn(["openbox"], "wm.log")
            program = Path(args[0]).name
            if program in ("chromium", "chromium-browser", "google-chrome", "google-chrome-stable"):
                if not any(arg.startswith("--user-data-dir") for arg in args[1:]):
                    args.insert(1, "--user-data-dir=" + str(directory / "browser-profile"))
            elif program == "firefox" and not any(arg in ("-profile", "--profile", "-P") for arg in args[1:]):
                profile = directory / "browser-profile"
                profile.mkdir()
                args[1:1] = ["--no-remote", "--profile", str(profile)]
            self.app = self.spawn(args, "app.log")
        except Exception:
            self.close()
            auth.unlink(missing_ok=True)
            raise
        finally:
            os.close(read_fd)
            if write_fd >= 0:
                os.close(write_fd)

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
                    if index not in (0, 1, 2):
                        continue
                    if action == "launch":
                        if index in slots:
                            raise ValueError("Stop the current panel before launching another app in it.")
                        if not shutil.which("Xvfb"):
                            raise RuntimeError("Xvfb is required for app panels. On Debian or Ubuntu, run: sudo apt install xvfb")
                        args = shlex.split(request["command"])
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
                    elif action == "key" and index in slots:
                        slots[index].keyboard(request["key"])
                except (OSError, RuntimeError, ValueError, KeyError, TypeError) as error:
                    last_status = display_status(str(error))
                finally:
                    path.unlink(missing_ok=True)
            for index, panel in list(slots.items()):
                failure = None
                try:
                    if panel.server.poll() is not None or panel.app.poll() is not None:
                        failure = display_status("Panel %d exited. See %s.", index + 1, f"panel-{index}/app.log")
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
    parser.add_argument("instance", type=Path)
    parser.add_argument("parent", type=int)
    args = parser.parse_args()
    try:
        main(args.instance, args.parent)
    except (OSError, RuntimeError) as error:
        atomic_write(args.instance / "status.json",
                     json.dumps({"message": str(error), "panels": []}).encode())
        sys.exit(1)
