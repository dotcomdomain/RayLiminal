"""Offline coverage of panel pacing, the saved KDE permission and window choice."""

import ctypes
import json
import os
from pathlib import Path
import sys
import tempfile
import types
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "linux_bridge"))

import desktop_window
import kwin_workspace
import panel_host


def delivered(fps, arrivals):
    pacer = panel_host.FramePacer(fps)
    count = 0
    for now in arrivals:
        if pacer.wait(now) <= 0:
            pacer.accept(now)
            count += 1
    return count


class PacingTests(unittest.TestCase):
    def test_reaches_the_selected_rate(self):
        for source in (60, 120, 144):
            for fps in (20, 30, 60, 120):
                if fps > source:
                    continue
                # Ten seconds with up to 2 ms of alternating jitter.
                arrivals = [100 + i / source + (i % 3 - 1) * 0.002 for i in range(source * 10)]
                self.assertAlmostEqual(delivered(fps, arrivals), fps * 10, delta=fps * 0.2,
                                       msg=f"{fps} FPS from {source} Hz")

    def test_a_pause_does_not_cause_a_burst(self):
        pacer = panel_host.FramePacer(60)
        pacer.accept(100)
        pacer.accept(200)
        self.assertGreater(pacer.wait(200.001), 0)


class ConvertTests(unittest.TestCase):
    def test_only_changed_bands_are_converted(self):
        panel = panel_host.Panel.__new__(panel_host.Panel)
        size = panel_host.BANDS * 8
        panel.bands = [b""] * panel_host.BANDS
        panel.pixels = bytearray(b"\xff" * size)
        source = ctypes.create_string_buffer(bytes(index % 251 for index in range(size)), size)
        address = ctypes.addressof(source)

        def expected():
            raw = source.raw
            return b"".join(bytes((raw[i + 2], raw[i + 1], raw[i], 255)) for i in range(0, size, 4))

        self.assertTrue(panel.convert(address))
        self.assertEqual(bytes(panel.pixels), expected())
        self.assertFalse(panel.convert(address))
        first = panel.bands[0]
        source[size - 2] = 77
        self.assertTrue(panel.convert(address))
        self.assertEqual(bytes(panel.pixels), expected())
        self.assertIs(panel.bands[0], first)


class FakeGLib:
    class Error(Exception):
        pass

    PRIORITY_DEFAULT = 0
    VariantType = types.SimpleNamespace(new=lambda signature: signature)

    @staticmethod
    def Variant(_signature, value):
        return value

    @staticmethod
    def unix_signal_add(*_args):
        return 1


class FakePortal(desktop_window.ScreenCast):
    """Answer portal requests the way KDE does, and note when it would show its dialog."""

    def __init__(self, permission, version=2):
        bus = types.SimpleNamespace(
            signal_subscribe=lambda *args: 1,
            call_with_unix_fd_list_sync=lambda *args: (
                types.SimpleNamespace(unpack=lambda: (0,)), types.SimpleNamespace(get=lambda index: 7)))
        gio = types.SimpleNamespace(
            BusType=types.SimpleNamespace(SESSION=0), bus_get_sync=lambda *args: bus,
            DBusSignalFlags=types.SimpleNamespace(NONE=0), DBusCallFlags=types.SimpleNamespace(NONE=0))
        super().__init__(gio, FakeGLib, interactive=True, permission=permission)
        self.version = version
        self.valid_token = "valid"
        self.remember = True
        self.dialogs = 0
        self.notices = []
        self.confirm = lambda notice: self.notices.append(notice) or True

    def call(self, _interface, method, parameters, signature=None, path=None):
        value = {"AvailableSourceTypes": 7} if method == "GetAll" else self.version
        return types.SimpleNamespace(unpack=lambda: (value,))

    def request(self, _interface, method, _signature, _arguments, options, slow_message=None):
        if method == "CreateSession":
            return {"session_handle": "/session"}
        if method == "SelectDevices":
            self.devices_options = options
        if method != "Start":
            return {}
        self.slow_message = slow_message
        if self.devices_options.get("restore_token") != self.valid_token:
            self.dialogs += 1
        result = {"streams": [(5, {"source_type": desktop_window.VIRTUAL_SOURCE})], "devices": 3}
        if self.remember and self.devices_options.get("persist_mode"):
            result["restore_token"] = "next"
        return result


class PermissionTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = Path(folder.name) / "kde-permission.json"

    def saved(self):
        return desktop_window.SavedPermission(self.path)

    def test_asks_once_and_survives_a_restart(self):
        first = FakePortal(self.saved())
        first.open()
        self.assertEqual((first.dialogs, first.notices), (1, [desktop_window.PERMISSION_NOTICE]))
        second = FakePortal(self.saved())
        second.valid_token = "next"
        second.open()
        self.assertEqual((second.dialogs, second.notices), (0, []))

    def test_an_invalid_permission_falls_back_to_one_dialog(self):
        self.saved().save("revoked")
        portal = FakePortal(self.saved())
        portal.open()
        self.assertEqual(portal.dialogs, 1)
        self.assertEqual(portal.slow_message, desktop_window.PERMISSION_EXPIRED)
        self.assertEqual(self.saved().token(), "next")

    def test_a_used_token_is_not_kept_without_a_new_one(self):
        self.saved().save("valid")
        portal = FakePortal(self.saved())
        portal.remember = False
        portal.open()
        self.assertEqual(self.saved().token(), "")

    def test_declining_the_notice_opens_nothing(self):
        portal = FakePortal(self.saved())
        portal.confirm = lambda _notice: False
        with self.assertRaises(RuntimeError):
            portal.open()
        self.assertEqual(portal.dialogs, 0)

    def test_old_portal_gets_no_persistence_options(self):
        portal = FakePortal(self.saved(), version=1)
        portal.open()
        self.assertEqual(set(portal.devices_options), {"types"})
        self.assertEqual(portal.notices, [])

    def test_owner_ignores_the_random_unit_part(self):
        owner = desktop_window.permission_owner
        prefix = "0::/user.slice/user-1000.slice/user@1000.service/app.slice/"
        self.assertEqual(owner(prefix + "app-org.kde.konsole-4242.scope\n"), "org.kde.konsole")
        self.assertEqual(owner(prefix + "app-rayliminal@6f1c.service\n"), "rayliminal")
        self.assertEqual(owner(prefix + "app-rayliminal.service\n"), "rayliminal")
        self.assertEqual(owner(prefix + "tab(4242).scope\n"), "")
        self.assertEqual(owner(""), "")


class CaptureTests(unittest.TestCase):
    def test_writes_the_newest_frame_to_the_requested_file(self):
        size = (4, 2)
        pixels = bytes(range(32))
        portal = types.SimpleNamespace(cancelled=False, closed=False)
        portal.open = lambda: (5, os.open(os.devnull, os.O_RDONLY))
        portal.glib = types.SimpleNamespace(MainContext=types.SimpleNamespace(
            default=lambda: types.SimpleNamespace(pending=lambda: False)))
        buffer = types.SimpleNamespace(get_size=lambda: 32, extract_dup=lambda start, length: pixels)

        class Sink:
            pulls = 0

            def emit(self, _signal, _timeout):
                self.pulls += 1
                portal.cancelled = self.pulls == 3
                return types.SimpleNamespace(get_buffer=lambda: buffer, get_caps=lambda: caps_of(size))

        def caps_of(shape):
            values = dict(zip(("width", "height"), shape))
            return types.SimpleNamespace(get_structure=lambda index: types.SimpleNamespace(get_value=values.get))

        probes, panel_caps = [], []
        source = types.SimpleNamespace(get_static_pad=lambda name: types.SimpleNamespace(
            get_current_caps=lambda: caps_of((1080, 1920)), add_probe=lambda kind, call: probes.append(call)))
        panel = types.SimpleNamespace(set_property=lambda name, value: panel_caps.append(value))
        elements = {"source": source, "panel": panel}
        pipeline = types.SimpleNamespace(
            set_state=lambda state: 1, get_by_name=lambda name: elements.get(name) or Sink(),
            get_bus=lambda: types.SimpleNamespace(pop_filtered=lambda events: None))
        gst = types.SimpleNamespace(
            parse_launch=lambda text: pipeline, MSECOND=1, State=types.SimpleNamespace(PLAYING=1, NULL=0),
            StateChangeReturn=types.SimpleNamespace(FAILURE=0),
            PadProbeType=types.SimpleNamespace(BUFFER=1), PadProbeReturn=types.SimpleNamespace(OK=1),
            Caps=types.SimpleNamespace(from_string=str), MessageType=types.SimpleNamespace(ERROR=1, EOS=2))
        with tempfile.TemporaryDirectory() as folder:
            target = Path(folder) / "panel-0.rgba"
            desktop_window.capture(portal, gst, Path(folder), *size, fps=60, frame_path=target)
            self.assertEqual(target.read_bytes(), desktop_window.FRAME_HEADER.pack(3, *size) + pixels)
            self.assertEqual(json.loads((Path(folder) / "sizes.json").read_text()),
                             {"stream": [1080, 1920], "monitor": None})
        for _ in range(2):
            probes[0](types.SimpleNamespace(get_current_caps=lambda: caps_of((2, 1))), None)
        self.assertEqual(len(panel_caps), 1)
        self.assertTrue(panel_caps[0].endswith("width=2,height=1"))


class MonitorShapeTests(unittest.TestCase):
    def monitor(self, chosen, width, height, scale=1.0, upright_works=True):
        workspace = types.SimpleNamespace(turned=[])

        def watch_size(_output, resized):
            workspace.resized = resized
            resized({"width": width, "height": height, "scale": scale})
            return lambda: None

        def reset_output(output, rotation="none"):
            workspace.rotation = rotation
            workspace.turned.append(output)
            if upright_works:
                workspace.resized({"width": 1920, "height": 1080, "scale": 1.0})

        workspace.watch_size, workspace.reset_output = watch_size, reset_output
        portal = types.SimpleNamespace(cancelled=False, closed=False, stream_size=None, glib=types.SimpleNamespace(
            MainContext=types.SimpleNamespace(default=lambda: types.SimpleNamespace(iteration=lambda block: False))))
        monitor = desktop_window.VirtualMonitor(portal, workspace, "Virtual-virtual-xdp-kde-", chosen)
        with patch.object(desktop_window.time, "monotonic", side_effect=range(100)):
            monitor.prepare()
        return monitor, workspace, portal

    def test_a_normal_monitor_gets_the_chosen_size(self):
        for chosen in ((960, 540), (1280, 720), (1920, 1080), (2560, 1440)):
            monitor, workspace, _ = self.monitor(chosen, 1920, 1080)
            self.assertEqual(monitor.requested, chosen)
            self.assertEqual(workspace.turned, [])

    def test_a_sideways_monitor_is_turned_upright(self):
        monitor, workspace, portal = self.monitor((1920, 1080), 1080, 1920)
        self.assertEqual(workspace.turned, ["Virtual-virtual-xdp-kde-"])
        self.assertEqual(monitor.requested, (1920, 1080))
        self.assertEqual(portal.stream_size, (1920, 1080))

    def test_a_remembered_scale_is_reset(self):
        _, workspace, portal = self.monitor((1920, 1080), 1280, 720, 1.5)
        self.assertEqual(len(workspace.turned), 1)
        self.assertEqual(portal.stream_size, (1920, 1080))

    def test_a_monitor_that_stays_sideways_keeps_its_shape(self):
        monitor, _, _ = self.monitor((1920, 1080), 1080, 1920, upright_works=False)
        self.assertEqual(monitor.requested, (1080, 1920))
        # 1129 x 1.7 is one pixel short. Asking for 1919 would resize the monitor again.
        monitor, _, _ = self.monitor((1920, 1080), 635, 1129, 1.7, upright_works=False)
        self.assertEqual(monitor.requested, (1080, 1920))

    def test_a_change_while_running_changes_the_stream(self):
        monitor, workspace, portal = self.monitor((1920, 1080), 1920, 1080)
        asked = []
        monitor.source = asked.append
        workspace.resized({"width": 720, "height": 1280, "scale": 1.5})
        workspace.resized({"width": 1280, "height": 720, "scale": 1.5})
        self.assertEqual(asked, [(1080, 1920), (1920, 1080)])
        self.assertEqual(portal.stream_size, (1280, 720))

    def test_a_window_turns_to_portrait_and_back(self):
        monitor, workspace, portal = self.monitor((1280, 720), 1920, 1080)
        portal.report, monitor.source = self.fail, lambda size: None
        for portrait, rotation, size in ((True, "right", (720, 1280)), (False, "none", (1280, 720)), (True, "right", (720, 1280))):
            monitor.turn(portrait)
            self.assertEqual(workspace.rotation, rotation)
            # Another report can come before the change. It must not undo the request.
            workspace.resized({"width": 1920 if portrait else 1080, "height": 1080 if portrait else 1920, "scale": 1.0})
            workspace.resized({"width": 1080 if portrait else 1920, "height": 1920 if portrait else 1080, "scale": 1.0})
            monitor.check_turn()
            self.assertEqual((monitor.chosen, monitor.requested, monitor.turning), (size, size, None))
        monitor.close()
        self.assertEqual(workspace.rotation, "none")

    def test_a_monitor_that_cannot_turn_stays_as_it_is(self):
        monitor, workspace, portal = self.monitor((1280, 720), 1920, 1080)
        messages = []
        portal.report = messages.append
        monitor.pixels = (1920, 1080)
        monitor.workspace = types.SimpleNamespace(reset_output=lambda _output, rotation: messages.append(rotation))
        monitor.turn(True)
        monitor.turning = 1
        monitor.check_turn()
        monitor.check_turn()
        self.assertEqual((messages, monitor.chosen), (["right", "none", "This window could not be turned."], (1280, 720)))

    def test_only_our_own_monitor_is_turned(self):
        listing = ("\x1b[01;32mOutput: \x1b[0;0m1 DP-1 aaaa-1\n\tRotation: 2\n"
                   "\x1b[01;32mOutput: \x1b[0;0m2 Virtual-virtual-xdp-kde-org.app.x bbbb-2\n"
                   "\x1b[01;32mOutput: \x1b[0;0m3 Virtual-virtual-xdp-kde-org.app.x-1 cccc-3\n")
        workspace = kwin_workspace.Workspace.__new__(kwin_workspace.Workspace)
        with patch.object(kwin_workspace.subprocess, "run",
                          return_value=types.SimpleNamespace(stdout=listing)) as run:
            workspace.reset_output("DP-1")
            run.assert_not_called()
            workspace.reset_output("Virtual-virtual-xdp-kde-org.app.x")
            self.assertEqual([call.args[0] for call in run.call_args_list],
                             [["kscreen-doctor", "-o"], ["kscreen-doctor", "output.bbbb-2.rotation.none", "output.bbbb-2.scale.1"]])
            workspace.reset_output("Virtual-virtual-xdp-kde-org.app.x", "right")
            self.assertEqual(run.call_args.args[0][1], "output.bbbb-2.rotation.right")
        with patch.object(kwin_workspace.subprocess, "run", side_effect=FileNotFoundError):
            workspace.reset_output("Virtual-virtual-xdp-kde-org.app.x")

    def test_pointer_uses_the_monitor_size(self):
        portal = FakePortal(None)
        portal.session, portal.stream_size = "/session", (1080, 1920)
        sent = []
        portal.call = lambda _interface, method, parameters, *_: sent.append((method, parameters))
        with patch.object(FakeGLib, "Variant", lambda signature, value: value):
            portal.forward_input(5, (1920, 1080), {
                "action": "portal_pointer", "button": 1, "pressed": True, "xy": [0.1, 0.25]})
        self.assertEqual(sent[0][1][-2:], (108.0, 480.0))

    def test_pointer_moves_between_the_screens(self):
        portal = FakePortal(None)
        portal.session = "/session"
        sent = []
        portal.call = lambda _interface, method, parameters, *_: sent.append((method, parameters))
        portal.forward_input(5, (1920, 1080), {"action": "portal_motion", "dx": -900, "dy": 20.5})
        self.assertEqual(sent, [("NotifyPointerMotion", ("/session", {}, -900.0, 20.5))])

    def test_a_frame_keeps_the_received_shape(self):
        for received, expected in (((1080, 1920), (1080, 1920)), ((800, 600), (800, 600)),
                                   ((3840, 2160), (1920, 1080)), ((3440, 1440), (2226, 932))):
            self.assertEqual(desktop_window.frame_size((1920, 1080), received), expected)


class InputSwitchTests(unittest.TestCase):
    def test_names_the_shortcut_from_kde(self):
        for keys, name in (([0x12000047], "Meta+Shift+G"), ([0, 0x1C000000 | 0x0100003B], "Meta+Ctrl+Alt+F12"),
                           ([0x10000000 | 0x01000006], "Meta+Ins"), ([0], ""), ([], "")):
            self.assertEqual(desktop_window.key_label(keys), name)

    def test_follows_the_side_and_remembers_the_app(self):
        started, idle = [], []
        workspace = types.SimpleNamespace(glib=types.SimpleNamespace(Error=FakeGLib.Error, idle_add=idle.append))

        def start(_script, target, receive, _name):
            started.append((target["side"], target["resume"], target["pid"]))
            receive({"resume": "{app}" if target["side"] == "desktop" else "", "dx": -900, "dy": 0})
            return lambda: started.append("stopped")

        workspace.start = start
        with tempfile.TemporaryDirectory() as folder:
            directory = Path(folder)
            switch = desktop_window.InputSwitch(workspace, directory, 42)
            self.assertTrue(switch.check())
            for serial, side in ((1, "desktop"), (1, "desktop"), (2, "glasses")):
                desktop_window.write_json(directory / "input-side.json", {"serial": serial, "side": side})
                switch.check()
                switch.check()
                while idle:
                    idle.pop()()
            self.assertEqual(started, [("desktop", "", 42), "stopped", ("glasses", "{app}", 42), "stopped"])
            self.assertEqual(json.loads((directory / "pointer-move.json").read_text()), {"dx": -900, "dy": 0})
            workspace.start = unittest.mock.Mock(side_effect=RuntimeError("no KWin"))
            desktop_window.write_json(directory / "input-side.json", {"serial": 3, "side": "desktop"})
            with patch.object(desktop_window.sys, "stderr"):
                self.assertTrue(switch.check())
                self.assertTrue(switch.check())
            workspace.start.assert_called_once()


class FakeWorkspace(kwin_workspace.Workspace):
    def __init__(self, windows, answer=None):
        self.windows = windows
        self.answer = answer
        self.taken = None
        self.returned = []
        self.glib = FakeGLib
        self.portal = types.SimpleNamespace(cancelled=False, closed=False)
        self.moved = None
        self.asked = False

    def snapshot(self):
        return {"outputs": [], "active": "", "windows": list(self.windows)}

    def run(self, _script, target=None, on_event=None):
        if _script == kwin_workspace.GIVE_BACK:
            self.returned.append(target["id"])
            return True
        self.moved = target["id"]
        return {"id": target["id"], "output": "DP-1"}

    def ask(self, entries, _heading):
        self.asked = True
        self.offered = [entry["id"] for entry in entries]
        return self.answer


class FakeApplication:
    def __init__(self, workspace):
        self.workspace = workspace
        self.launched = False
        self.single = False

    def get_filename(self):
        return "/usr/share/applications/org.kde.kate.desktop"

    def get_startup_wm_class(self):
        return None

    def get_executable(self):
        return "kate"

    def get_boolean(self, _key):
        return self.single

    def list_actions(self):
        return []

    def launch(self, _files, _context):
        self.launched = True
        self.workspace.windows.append(window("new"))
        return True


def window(identifier, output="DP-1"):
    return {"id": identifier, "desktop": "org.kde.kate", "appClass": "kate", "title": identifier, "output": output}


@patch.object(kwin_workspace.time, "sleep", lambda _seconds: None)
class PlacementTests(unittest.TestCase):
    def place(self, windows, answer=None, single=False):
        workspace = FakeWorkspace(windows, answer)
        application = FakeApplication(workspace)
        application.single = single
        workspace.place(application, "Virtual-virtual-xdp-kde--1")
        return workspace, application

    def test_an_open_window_is_never_taken_without_asking(self):
        workspace, application = self.place([window("older"), window("recent")], "older")
        self.assertEqual(workspace.offered, ["recent", "older", "new"])
        self.assertEqual((workspace.moved, application.launched), ("older", False))
        with self.assertRaises(RuntimeError):
            self.place([window("recent")], None)

    def test_a_new_window_leaves_the_open_one_alone(self):
        workspace, application = self.place([window("open")], "new")
        self.assertEqual((workspace.moved, application.launched, workspace.taken), ("new", True, None))

    def test_open_starts_an_app_that_is_not_running(self):
        workspace, application = self.place([])
        self.assertEqual((workspace.moved, workspace.asked, application.launched), ("new", False, True))

    def test_window_in_another_panel_stays_there(self):
        workspace, application = self.place([window("taken", "Virtual-virtual-xdp-kde-")])
        self.assertEqual((workspace.moved, application.launched), ("new", True))

    def test_an_app_with_one_window_offers_no_new_one(self):
        workspace, _ = self.place([window("only")], "only", single=True)
        self.assertEqual(workspace.offered, ["only"])
        with self.assertRaisesRegex(RuntimeError, "only have one window"):
            self.place([window("taken", "Virtual-virtual-xdp-kde-")], single=True)

    def test_a_chosen_window_goes_back_once(self):
        workspace, application = self.place([window("first"), window("second")], "first")
        workspace.answer = "second"
        workspace.place(application, "Virtual-virtual-xdp-kde--1")
        self.assertEqual(workspace.returned, ["first"])
        workspace.give_back()
        workspace.give_back()
        self.assertEqual(workspace.returned, ["first", "second"])


class IconTests(unittest.TestCase):
    def test_finds_pictures_godot_can_load(self):
        with tempfile.TemporaryDirectory() as folder:
            icons = Path(folder) / "icons/hicolor/scalable/apps"
            icons.mkdir(parents=True)
            (icons / "kate.svg").touch()
            self.assertEqual(panel_host.find_icon("kate", ["/missing", folder]), str(icons / "kate.svg"))
            self.assertEqual(panel_host.find_icon(str(icons / "kate.svg"), []), str(icons / "kate.svg"))
            self.assertEqual(panel_host.find_icon("other", [folder]), "")
            self.assertEqual(panel_host.find_icon("", [folder]), "")


class AskTests(unittest.TestCase):
    def test_answer_travels_through_the_panel_directory(self):
        with tempfile.TemporaryDirectory() as folder:
            directory = Path(folder)
            context = types.SimpleNamespace(pending=lambda: False)
            workspace = kwin_workspace.Workspace.__new__(kwin_workspace.Workspace)
            workspace.directory = directory
            workspace.portal = types.SimpleNamespace(cancelled=False, closed=False)
            workspace.glib = types.SimpleNamespace(
                MainContext=types.SimpleNamespace(default=lambda: context))

            def answer(_seconds):
                question = json.loads((directory / "window-choices.json").read_text())
                self.assertEqual(question["heading"], "Notice")
                (directory / "window-choice.json").write_text(
                    json.dumps({"token": question["token"], "id": "continue"}))

            with patch.object(kwin_workspace.time, "sleep", answer):
                self.assertTrue(workspace.confirm("Notice"))
            self.assertEqual(list(directory.iterdir()), [])


if __name__ == "__main__":
    unittest.main()
