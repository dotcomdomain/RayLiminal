"""Offline coverage of Linux's USB matching and raw-report handoff."""

from pathlib import Path
import socket
import struct
import tempfile
import threading
import unittest
from unittest.mock import patch

from linux_bridge import rayneo_hid


class HidrawTests(unittest.TestCase):
    def test_only_gt_control_interface_matches(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            usb = root / "usb"
            interface = usb / "interface"
            hid = interface / "hid"
            hid.mkdir(parents=True)
            (usb / "idVendor").write_text("3941\n")
            (usb / "idProduct").write_text("af50\n")
            (interface / "bInterfaceClass").write_text("03\n")
            number = interface / "bInterfaceNumber"
            number.write_text("00\n")
            hidraw = root / "hidraw0"
            hidraw.mkdir()
            (hidraw / "device").symlink_to(hid)
            self.assertFalse(rayneo_hid.matches_glasses(hidraw))
            number.write_text("05\n")
            self.assertTrue(rayneo_hid.matches_glasses(hidraw))
            (usb / "idProduct").write_text("1234\n")
            self.assertFalse(rayneo_hid.matches_glasses(hidraw))

    def test_raw_stream_and_cleanup(self):
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as app, \
             socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as channel:
            app.bind(("127.0.0.1", 0))
            app.settimeout(1)
            channel.connect(app.getsockname())
            channel.setblocking(False)
            host, glasses = socket.socketpair(socket.AF_UNIX, socket.SOCK_SEQPACKET)
            with glasses:
                glasses.settimeout(1)
                with patch.object(rayneo_hid, "open_glasses", return_value=(host.detach(), 2)):
                    worker = threading.Thread(target=rayneo_hid.relay, args=(channel,), daemon=True)
                    worker.start()
                    session, peer = app.recvfrom(65)
                    try:
                        self.assertEqual(session, struct.pack("<BI", 2, 1))
                        for command in (0, 1):
                            app.sendto(bytes([command]), peer)
                            self.assertEqual(glasses.recv(65), bytes([0, 0x66, command]) + bytes(62))
                        report = bytes([0x99, 0x65, 64]) + bytes(61)
                        glasses.send(report)
                        forwarded = app.recv(65)
                        while forwarded.startswith(b"\x02"):
                            forwarded = app.recv(65)
                        self.assertEqual(forwarded, b"\x01" + report)
                    finally:
                        app.sendto(b"\xff", peer)
                        worker.join(1)
                    self.assertFalse(worker.is_alive())
                    self.assertEqual(glasses.recv(65), b"\x00\x66\x02" + bytes(62))
