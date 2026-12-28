package io.github.rikkachunibyo.rayliminal;

import android.app.Activity;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.hardware.usb.UsbConstants;
import android.hardware.usb.UsbDevice;
import android.hardware.usb.UsbDeviceConnection;
import android.hardware.usb.UsbEndpoint;
import android.hardware.usb.UsbInterface;
import android.hardware.usb.UsbManager;
import android.os.SystemClock;

import java.io.ByteArrayOutputStream;
import java.util.concurrent.atomic.AtomicInteger;

public final class RayNeoUsb {
    private static final int GT_VENDOR = 0x3941;
    private static final int GT_PRODUCT = 0xaf50;
    private static final int CONTROL_INTERFACE = 5;
    private static final int REPORT_SIZE = 64;
    private static final Object USB_LOCK = new Object();
    private final Activity activity;
    private final UsbManager usb;
    private final AtomicInteger requested = new AtomicInteger();
    private final ByteArrayOutputStream reports = new ByteArrayOutputStream();
    private volatile boolean running;
    private volatile String status = "Looking for RayNeo glasses…";
    private volatile int session;

    public RayNeoUsb(Activity activity) {
        this.activity = activity;
        usb = activity.getSystemService(UsbManager.class);
    }

    public void start() {
        running = true;
        Thread worker = new Thread(this::run, "RayLiminal-RayNeo");
        worker.setDaemon(true);
        worker.start();
    }

    public void stop() {
        running = false;
    }

    public int getSession() {
        return session;
    }

    public String getStatus() {
        return status;
    }

    public byte[] takeReports() {
        synchronized (reports) {
            byte[] result = reports.toByteArray();
            reports.reset();
            return result;
        }
    }

    public void send(int command) {
        if (command == 0 || command == 1) requested.getAndUpdate(bits -> bits | (1 << command));
    }

    private void run() {
        String prompted = null;
        if (usb == null) {
            status = "Android USB host access is unavailable.";
            return;
        }
        while (running && !activity.isDestroyed()) {
            UsbDevice device = findGlasses();
            if (device == null) {
                prompted = null;
                status = "Connect RayNeo GT or GT Max over USB.";
            } else if (!usb.hasPermission(device)) {
                status = "Allow USB access to the glasses. Toggle tracking to retry permission.";
                if (!device.getDeviceName().equals(prompted)) {
                    prompted = device.getDeviceName();
                    try {
                        requestPermission(device);
                    } catch (RuntimeException error) {
                        status = "Android could not request USB access.";
                        return;
                    }
                }
            } else {
                synchronized (USB_LOCK) {
                    if (running && stream(device)) continue;
                }
            }
            SystemClock.sleep(350);
        }
    }

    private UsbDevice findGlasses() {
        for (UsbDevice candidate : usb.getDeviceList().values()) {
            if (candidate.getVendorId() == GT_VENDOR && candidate.getProductId() == GT_PRODUCT) return candidate;
        }
        return null;
    }

    private void requestPermission(UsbDevice device) {
        // Poll hasPermission on the worker. No receiver or intent extras are required.
        Intent reply = new Intent(activity.getPackageName() + ".USB_TRACKING_PERMISSION")
                .setPackage(activity.getPackageName());
        int flags = PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT;
        usb.requestPermission(device, PendingIntent.getBroadcast(activity, device.getDeviceId(), reply, flags));
    }

    private boolean stream(UsbDevice device) {
        Endpoints endpoints = findEndpoints(device);
        if (endpoints == null) {
            status = "RayNeo USB interface 5 is unavailable.";
            return false;
        }
        UsbDeviceConnection connection = null;
        try {
            connection = usb.openDevice(device);
            if (connection == null || !connection.claimInterface(endpoints.control, true)) {
                status = "Cannot open the RayNeo USB interface. Close other glasses apps.";
                return false;
            }
            boolean imuEnabled = false;
            try {
                requested.set(0);
                takeReports();
                session++;
                status = "";
                byte[] buffer = new byte[endpoints.input.getMaxPacketSize()];
                long nextCheck = 0;
                while (running && !activity.isDestroyed()) {
                    int commands = requested.getAndSet(0);
                    for (int command = 0; command <= 1; command++) {
                        if ((commands & (1 << command)) == 0) continue;
                        if (!write(connection, endpoints.output, command)) {
                            status = "RayNeo USB command failed. Reconnecting…";
                            return false;
                        }
                        if (command == 1) imuEnabled = true;
                    }
                    int count = connection.bulkTransfer(endpoints.input, buffer, buffer.length, 50);
                    if (count > 0) {
                        synchronized (reports) {
                            if (reports.size() + count > 16384) reports.reset();
                            reports.write(buffer, 0, count);
                        }
                    } else {
                        SystemClock.sleep(5);
                    }
                    long now = SystemClock.elapsedRealtime();
                    if (now >= nextCheck) {
                        if (!usb.getDeviceList().containsKey(device.getDeviceName())) return true;
                        nextCheck = now + 350;
                    }
                }
            } finally {
                if (imuEnabled) write(connection, endpoints.output, 2);
                connection.releaseInterface(endpoints.control);
            }
        } catch (RuntimeException error) {
            status = "RayNeo USB connection failed. Reconnecting…";
            return false;
        } finally {
            if (connection != null) connection.close();
        }
        return true;
    }

    private static boolean write(UsbDeviceConnection connection, UsbEndpoint endpoint, int command) {
        byte[] report = new byte[REPORT_SIZE];
        report[0] = 0x66;
        report[1] = (byte) command;
        if (endpoint != null && connection.bulkTransfer(endpoint, report, report.length, 150) == report.length) {
            return true;
        }
        // HID SET_REPORT on interface 5, output report type, unnumbered report.
        return connection.controlTransfer(0x21, 0x09, 0x0200, CONTROL_INTERFACE,
                report, report.length, 150) == report.length;
    }

    private static Endpoints findEndpoints(UsbDevice device) {
        for (int i = 0; i < device.getInterfaceCount(); i++) {
            UsbInterface candidate = device.getInterface(i);
            if (candidate.getId() != CONTROL_INTERFACE || candidate.getAlternateSetting() != 0 ||
                    candidate.getInterfaceClass() != UsbConstants.USB_CLASS_HID) continue;
            UsbEndpoint input = null;
            UsbEndpoint output = null;
            for (int index = 0; index < candidate.getEndpointCount(); index++) {
                UsbEndpoint endpoint = candidate.getEndpoint(index);
                if (endpoint.getType() != UsbConstants.USB_ENDPOINT_XFER_INT ||
                        endpoint.getMaxPacketSize() < REPORT_SIZE) continue;
                if (endpoint.getDirection() == UsbConstants.USB_DIR_IN) input = endpoint;
                else output = endpoint;
            }
            if (input != null) return new Endpoints(candidate, input, output);
        }
        return null;
    }

    private static final class Endpoints {
        final UsbInterface control;
        final UsbEndpoint input;
        final UsbEndpoint output;

        Endpoints(UsbInterface control, UsbEndpoint input, UsbEndpoint output) {
            this.control = control;
            this.input = input;
            this.output = output;
        }
    }
}
