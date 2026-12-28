#!/usr/bin/env python3
"""Relay RayNeo GT-series hidraw reports to the shared renderer over loopback."""

import argparse
import fcntl
import os
from pathlib import Path
import select
import socket
import struct
import time

HIDRAW = Path("/sys/class/hidraw")
DEV = Path("/dev")
REPORT_SIZE = 64
STOP = 0xff
HEARTBEAT = 0xfe


def matches_glasses(device):
    """Check the HID interface and its parent USB device before opening hidraw."""
    try:
        for interface in (device / "device").resolve(strict=True).parents:
            interface_number = interface / "bInterfaceNumber"
            if interface_number.is_file():
                usb = interface.parent
                return (
                    interface_number.read_text().strip() == "05"
                    and (interface / "bInterfaceClass").read_text().strip() == "03"
                    and (usb / "idVendor").read_text().strip().lower() == "3941"
                    and (usb / "idProduct").read_text().strip().lower() == "af50"
                )
    except OSError:
        pass  # The glasses may have been unplugged during enumeration.
    return False


def open_glasses():
    state = 0
    for device in sorted(HIDRAW.glob("hidraw*")):
        if not matches_glasses(device):
            continue
        fd = None
        try:
            fd = os.open(DEV / device.name, os.O_RDWR | os.O_NONBLOCK | os.O_NOFOLLOW)
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            if matches_glasses(device):
                return fd, 2
        except PermissionError:
            state = 4
        except OSError:
            if state != 4:
                state = 3
        if fd is not None:
            os.close(fd)
    return None, state


def send_command(fd, command):
    # hidraw expects a leading report ID of zero for an unnumbered report.
    frame = bytes((0, 0x66, command)) + bytes(REPORT_SIZE - 2)
    if os.write(fd, frame) != len(frame):
        raise OSError("Short RayNeo HID write")


def close_glasses(fd, imu_on):
    if imu_on:
        try:
            send_command(fd, 2)
        except OSError:
            pass
    os.close(fd)


def relay(channel):
    fd = None
    imu_on = False
    session = 0
    state = 0
    now = time.monotonic()
    deadline = now + 3.5
    next_scan = now
    next_status = now
    try:
        while (now := time.monotonic()) < deadline:
            if fd is None and now >= next_scan:
                fd, state = open_glasses()
                next_scan = now + 0.5
                if fd is not None:
                    session = (session + 1) & 0xffffffff
                    next_status = now
            if now >= next_status:
                channel.send(struct.pack("<BI", 2, session) if fd is not None else bytes([state]))
                next_status = now + 0.25

            readers = [channel] if fd is None else [channel, fd]
            ready, _, _ = select.select(readers, [], [], 0.05)
            try:
                if channel in ready:
                    packet = channel.recv(2)
                    if packet == bytes([STOP]):
                        return
                    if packet == bytes([HEARTBEAT]):
                        deadline = time.monotonic() + 3.5
                    if fd is not None and packet in (b"\x00", b"\x01"):
                        send_command(fd, packet[0])
                        imu_on = imu_on or packet[0] == 1
                if fd is not None and fd in ready:
                    data = os.read(fd, REPORT_SIZE)
                    if not data:
                        raise OSError("RayNeo HID closed")
                    channel.send(b"\x01" + data)
            except BlockingIOError:
                continue
            except OSError:
                if fd is None:
                    raise
                close_glasses(fd, imu_on)
                fd, state, imu_on = None, 0, False
                next_status = 0
                next_scan = time.monotonic() + 0.15
    finally:
        if fd is not None:
            close_glasses(fd, imu_on)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("port", type=int, choices=range(1, 65536), metavar="PORT")
    args = parser.parse_args()
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as channel:
        channel.connect(("127.0.0.1", args.port))
        channel.setblocking(False)
        try:
            relay(channel)
        except ConnectionRefusedError:
            pass  # RayLiminal closed before the next heartbeat.


if __name__ == "__main__":
    main()
