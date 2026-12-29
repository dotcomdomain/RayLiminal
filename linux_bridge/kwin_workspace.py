"""Arrange portal-created KWin outputs with small KWin scripts."""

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
OUTPUTS = "send(workspace.screens.map(output => output.name));"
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

class Workspace:
    def __init__(self, portal, directory):
        self.portal = portal
        self.gio, self.glib, self.bus = portal.gio, portal.glib, portal.bus
        self.directory = directory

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
                raise RuntimeError("KWin could not load RayLiminal's window script.")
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
                raise RuntimeError("KWin did not finish the window request.")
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

    def outputs(self):
        return self.run(OUTPUTS)

    def new_output(self, previous):
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline and not self.portal.cancelled and not self.portal.closed:
            added = [name for name in self.outputs()
                     if name.startswith(VIRTUAL_PREFIX) and name not in previous]
            if len(added) == 1:
                return added[0]
            if len(added) > 1:
                break
            time.sleep(0.15)
        raise RuntimeError("RayLiminal could not identify the new Plasma virtual monitor.")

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
