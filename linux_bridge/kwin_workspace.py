"""Place regular desktop applications on a portal-created KWin output."""

from collections import Counter
import json
from pathlib import Path
import re
import subprocess
import tempfile
import time
import uuid


SERVICE = "org.kde.KWin"
SCRIPTING = "org.kde.kwin.Scripting"
CALLBACK = "org.rayliminal.Workspace"
CALLBACK_PATH = "/org/rayliminal/Workspace"
VIRTUAL_PREFIX = "Virtual-virtual-xdp-kde-"
SNAPSHOT = """
const windows = (workspace.stackingOrder || workspace.windowList()).filter(
    window => window.normalWindow && !window.skipTaskbar
);
send({
    outputs: workspace.screens.map(output => output.name),
    active: workspace.activeWindow ? String(workspace.activeWindow.internalId) : "",
    windows: windows.map(window => ({
        id: String(window.internalId),
        desktop: String(window.desktopFileName),
        appClass: String(window.resourceClass),
        title: String(window.caption),
        output: window.output ? window.output.name : ""
    }))
});
"""
MOVE = """
const output = workspace.screens.find(candidate => candidate.name === target.output);
const window = workspace.windowList().find(candidate =>
    candidate.normalWindow && String(candidate.internalId) === target.id);
if (output && window) {
    const place = window.frameGeometry;
    const before = {
        id: target.id, output: window.output ? window.output.name : "",
        geometry: {x: place.x, y: place.y, width: place.width, height: place.height},
        fullScreen: Boolean(window.fullScreen), minimized: Boolean(window.minimized), maximized: false
    };
    try {
        const full = workspace.clientArea(KWin.MaximizeArea, window);
        before.maximized = ["x", "y", "width", "height"].every(key => Math.abs(full[key] - place[key]) < 2);
    } catch (error) {}
    if (window.fullScreen) window.fullScreen = false;
    try { window.tile = null; } catch (error) {}
    if (window.maximizable) window.setMaximize(false, false);
    workspace.sendClientToScreen(window, output);
    window.minimized = false;
    if (window.maximizable) window.setMaximize(true, true);
    else if (window.resizeable) window.frameGeometry = output.geometry;
    workspace.activeWindow = window;
    send(before);
} else {
    send(false);
}
"""
GIVE_BACK = """
const output = workspace.screens.find(candidate => candidate.name === target.output);
const window = workspace.windowList().find(candidate => String(candidate.internalId) === target.id);
if (output && window) {
    if (window.maximizable) window.setMaximize(false, false);
    workspace.sendClientToScreen(window, output);
    if (target.maximized) window.setMaximize(true, true);
    else if (target.fullScreen) window.fullScreen = true;
    else window.frameGeometry = target.geometry;
    window.minimized = target.minimized;
}
send(true);
"""
WATCH_SIZE = """
const output = workspace.screens.find(candidate => candidate.name === target.output);
if (output) {
    const report = () => send({width: output.geometry.width, height: output.geometry.height,
                               scale: output.devicePixelRatio});
    output.geometryChanged.connect(report);
    output.scaleChanged.connect(report);
    report();
}
"""

FOCUS = """
const scene = workspace.windowList().find(window =>
    window.pid === target.pid && String(window.caption) === "RayLiminal Spatial Output");
const isVirtual = output => output && output.name.startsWith(target.prefix);
const onDesktop = output => output && !isVirtual(output) && !(scene && output === scene.output);
const active = workspace.activeWindow;
const result = {resume: active && isVirtual(active.output) ? String(active.internalId) : "", dx: 0, dy: 0};
let area = null;
if (target.side === "desktop") {
    // The topmost window is the one that was used last.
    const next = [...workspace.stackingOrder].reverse().find(window =>
        window.normalWindow && !window.minimized && onDesktop(window.output)
        && (window.onAllDesktops || window.desktops.includes(workspace.currentDesktop)));
    const screen = workspace.screens.find(onDesktop);
    area = next ? next.frameGeometry : screen ? screen.geometry : null;
    workspace.activeWindow = next || null;
} else if (scene) {
    const app = workspace.windowList().find(window =>
        String(window.internalId) === target.resume && isVirtual(window.output));
    area = scene.frameGeometry;
    workspace.activeWindow = app || scene;
}
const pointer = workspace.cursorPos;
if (area && !(pointer.x >= area.x && pointer.x < area.x + area.width
              && pointer.y >= area.y && pointer.y < area.y + area.height)) {
    result.dx = area.x + area.width / 2 - pointer.x;
    result.dy = area.y + area.height / 2 - pointer.y;
}
send(result);
"""

SINGLE_WINDOW = "This app can only have one window. Open it again and choose that window."


class Workspace:
    def __init__(self, portal, directory):
        self.portal = portal
        self.gio, self.glib, self.bus = portal.gio, portal.glib, portal.bus
        self.directory = directory
        self.taken = None

    def call(self, path, interface, method, parameters=None, result=None, service=SERVICE):
        reply_type = self.glib.VariantType.new(result) if result else None
        return self.bus.call_sync(service, path, interface, method, parameters, reply_type,
                                  self.gio.DBusCallFlags.NONE, 3000, None)

    def start(self, script, target, receive, name):
        """Run a KWin script that passes its results to receive. Return the function that ends it."""
        variant = self.glib.Variant
        try:
            owner, = self.call("/org/freedesktop/DBus", "org.freedesktop.DBus", "GetNameOwner",
                               variant("(s)", (SERVICE,)), "(s)", service="org.freedesktop.DBus").unpack()
        except self.glib.Error as error:
            raise RuntimeError("RayLiminal could not connect to the Plasma window manager.") from error

        def report(_bus, sender, _path, _interface, _method, parameters, invocation):
            if sender != owner:
                invocation.return_dbus_error("org.rayliminal.Error.InvalidSender", "Expected KWin")
                return
            response, = parameters.unpack()
            invocation.return_value(None)
            receive(json.loads(response))

        schema = self.gio.DBusNodeInfo.new_for_xml(
            f'<node><interface name="{CALLBACK}"><method name="Report">'
            '<arg type="s" direction="in"/></method></interface></node>'
        )
        # Scripts can run side by side, so each one reports to its own path.
        callback_path = f"{CALLBACK_PATH}/{uuid.uuid4().hex}"
        registration = self.bus.register_object(
            callback_path, schema.interfaces[0], report, None, None,
        )
        path = None
        loaded = False

        def stop():
            if loaded:
                try:
                    self.call("/Scripting", SCRIPTING, "unloadScript", variant("(s)", (name,)), "(b)")
                except self.glib.Error:
                    pass
            self.bus.unregister_object(registration)
            if path is not None:
                path.unlink(missing_ok=True)

        try:
            with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", suffix=".js",
                                             dir=self.directory, delete=False) as file:
                path = Path(file.name)
                destination = json.dumps(self.bus.get_unique_name())
                file.write(f'const send = value => callDBus({destination}, "{callback_path}", '
                           f'"{CALLBACK}", "Report", JSON.stringify(value));\n')
                file.write("const target = " + json.dumps(target) + ";\n")
                file.write(script)
            script_id, = self.call("/Scripting", SCRIPTING, "loadScript",
                                   variant("(ss)", (str(path), name)), "(i)").unpack()
            if script_id < 0:
                raise RuntimeError("KWin could not load RayLiminal's window-placement script.")
            loaded = True
            self.call(f"/Scripting/Script{script_id}", "org.kde.kwin.Script", "run")
        except BaseException:
            stop()
            raise
        return stop

    def run(self, script, target=None, on_event=None):
        received = []
        loop = self.glib.MainLoop()

        def receive(response):
            if on_event is None:
                received.append(response)
                loop.quit()
            else:
                on_event(response)

        def expire():
            loop.quit()
            return self.glib.SOURCE_CONTINUE

        name = "rayliminal-" + uuid.uuid4().hex if on_event is None else "rayliminal-pointer-release"
        if on_event is not None:
            self.call("/Scripting", SCRIPTING, "unloadScript", self.glib.Variant("(s)", (name,)), "(b)")
        stop = self.start(script, target, receive, name)
        timeout = None
        try:
            if on_event is None:
                timeout = self.glib.timeout_add_seconds(3, expire)
            self.portal.waiter = loop
            loop.run()
            if on_event is not None:
                return None
            if not received:
                raise RuntimeError("KWin did not finish the window-placement request.")
            return received[0]
        finally:
            self.portal.waiter = None
            if timeout is not None:
                self.glib.source_remove(timeout)
            stop()

    def watch_size(self, output, resized):
        """Report the logical size and scale of an output now and after every change."""
        return self.start(WATCH_SIZE, {"output": output}, resized, "rayliminal-" + uuid.uuid4().hex)

    def reset_output(self, output, rotation="none"):
        """Replace the rotation and scale that Plasma remembered for our own virtual monitor."""
        if not output.startswith(VIRTUAL_PREFIX):
            return
        try:
            listing = subprocess.run(["kscreen-doctor", "-o"], capture_output=True, text=True, timeout=5).stdout
            # The name can contain dots, which kscreen-doctor uses as separators. The UUID has none.
            found = re.findall(rf"^Output: \d+ {re.escape(output)} ([^\s.]+)$",
                               re.sub(r"\x1b\[[\d;]*m", "", listing), re.MULTILINE)
            if len(found) == 1:
                subprocess.run(["kscreen-doctor", f"output.{found[0]}.rotation.{rotation}",
                                f"output.{found[0]}.scale.1"],
                               capture_output=True, timeout=5)
        except (OSError, subprocess.SubprocessError):
            pass  # The window then takes the shape of the turned monitor.

    def snapshot(self):
        return self.run(SNAPSHOT)

    def new_output(self, previous):
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline and not self.portal.cancelled and not self.portal.closed:
            current = self.snapshot()
            added = [name for name in current["outputs"]
                     if name.startswith(VIRTUAL_PREFIX) and name not in previous]
            if len(added) == 1:
                return added[0]
            if len(added) > 1:
                break
            time.sleep(0.15)
        raise RuntimeError("RayLiminal could not identify the new Plasma virtual monitor.")

    def place(self, application, output):
        desktop_id = Path(application.get_filename()).stem
        startup_class = application.get_startup_wm_class()
        binary = Path(application.get_executable()).name
        class_ids = {desktop_id.casefold(), desktop_id.rsplit(".", 1)[-1].casefold()}
        if startup_class:
            class_ids.add(startup_class.casefold())
        if binary not in {"env", "flatpak", "snap", "sh", "bash"}:
            class_ids.add(binary.casefold())
        snapshot = self.snapshot()
        previous_ids = {window["id"] for window in snapshot["windows"]}
        choices = matching_windows(snapshot, desktop_id, class_ids, output)
        new_window = next((action for action in application.list_actions()
                           if action.casefold().replace("-", "") == "newwindow"), None)
        # Never take over a window that is already open without asking.
        single = any(application.get_boolean(key) for key in ("SingleMainWindow", "X-GNOME-SingleWindow"))
        window = self.choose_window(choices, allow_new=not single) if choices else None
        chosen = window if window != "new" else None
        requested_new = window == "new" or (not choices and bool(matching_windows(
            snapshot, desktop_id, class_ids, output, include_assigned=True)))
        if requested_new and single:
            raise RuntimeError(SINGLE_WINDOW)
        if window is None or requested_new:
            if requested_new and new_window:
                application.launch_action(new_window, None)
            elif requested_new and binary in {"dolphin", "firefox", "firefox-esr"}:
                self.gio.Subprocess.new([application.get_executable(), "--new-window"],
                                        self.gio.SubprocessFlags.NONE)
            elif not application.launch([], None):
                raise RuntimeError("The desktop could not launch the selected app.")
            window = None
            deadline = time.monotonic() + 12
            while time.monotonic() < deadline and not self.portal.cancelled and not self.portal.closed:
                time.sleep(0.25)
                choices = matching_windows(self.snapshot(), desktop_id, class_ids, output)
                if requested_new:
                    choices = [candidate for candidate in choices if candidate["id"] not in previous_ids]
                if choices:
                    window = choices[0]
                    break
            if requested_new and window is None:
                raise RuntimeError(SINGLE_WINDOW)
        if window is None:
            raise RuntimeError("RayLiminal could not match the app's window. If it opened on the desktop, it is still running there.")
        if self.taken and self.taken["id"] != window["id"]:
            self.give_back()
        before = self.run(MOVE, {"id": window["id"], "output": output})
        if not before:
            raise RuntimeError("The app window or its virtual monitor closed before it could be moved.")
        if chosen and before["output"] != output:
            self.taken = before

    def give_back(self):
        """Return a window the user chose to the place and size it had."""
        if self.taken:
            taken, self.taken = self.taken, None
            try:
                self.run(GIVE_BACK, taken)
            except (RuntimeError, self.glib.Error):
                pass  # The window stays open. KWin moves it when the virtual monitor closes.

    def choose_window(self, windows, allow_new=False):
        labels = [window["title"] or window["appClass"] for window in windows]
        counts = Counter(labels)
        duplicates = Counter()
        entries = []
        for window, label in zip(windows, labels):
            if counts[label] > 1:
                duplicates[label] += 1
                label = f"{label} · {duplicates[label]}"
            entries.append({"id": window["id"], "label": label})
        if allow_new:
            entries.append({"id": "new", "label": "Open new window", "translate": True})
        answer = self.ask(entries, "This app is already open. Choose a window." if allow_new
                          else "This app has only one window. Choose it to move it here.")
        if allow_new and answer == "new":
            return "new"
        for window in windows:
            if answer == window["id"]:
                return window
        raise RuntimeError("Window selection cancelled.")

    def confirm(self, notice):
        return self.ask([{"id": "continue", "label": "Continue", "translate": True}], notice) == "continue"

    def ask(self, entries, heading):
        """Show a list in the glasses toolbar. Return the chosen id, or None without an answer."""
        token = uuid.uuid4().hex
        choices = self.directory / "window-choices.json"
        choice = self.directory / "window-choice.json"
        pending = choices.with_suffix(".tmp")
        pending.write_text(json.dumps({"token": token, "heading": heading, "entries": entries}))
        pending.replace(choices)
        deadline = time.monotonic() + 120
        try:
            context = self.glib.MainContext.default()
            while time.monotonic() < deadline and not self.portal.cancelled and not self.portal.closed:
                while context.pending():
                    context.iteration(False)
                if choice.exists():
                    answer = json.loads(choice.read_text())
                    choice.unlink()
                    if answer["token"] == token:
                        return answer["id"]
                time.sleep(0.05)
            return None
        finally:
            choices.unlink(missing_ok=True)


def matching_windows(snapshot, desktop_id, class_ids, output, include_assigned=False):
    desktop_id = desktop_id.casefold()
    matches = []
    for window in reversed(snapshot["windows"]):
        # A window already assigned to another panel belongs to that panel.
        if not include_assigned and window["output"].startswith(VIRTUAL_PREFIX) and window["output"] != output:
            continue
        desktop = Path(window["desktop"]).name.casefold()
        if desktop.endswith(".desktop"):
            desktop = desktop[:-8]
        if desktop == desktop_id:
            match = 4
        elif window["appClass"].casefold() in class_ids:
            match = 2
        else:
            continue
        matches.append((match, window["id"] == snapshot["active"], window))
    if not matches:
        return []
    # Prefer the desktop file match. Include every equally strong match.
    best = max(match for match, _, _ in matches)
    return [window for match, _, window in sorted(matches, key=lambda item: item[:2], reverse=True)
            if match == best]
