package io.github.rikkachunibyo.rayliminal;

import android.app.Activity;
import android.app.ActivityOptions;
import android.app.Presentation;
import android.content.Context;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.PixelFormat;
import android.graphics.RectF;
import android.hardware.display.DisplayManager;
import android.hardware.display.VirtualDisplay;
import android.media.Image;
import android.media.ImageReader;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.view.Display;
import android.view.Gravity;
import android.view.View;
import android.view.Window;
import android.view.WindowManager;
import android.widget.LinearLayout;
import android.widget.TextClock;
import android.widget.TextView;
import java.nio.ByteBuffer;
import java.util.concurrent.atomic.AtomicReference;

public final class DisplayBridge {
    public static final int WIDTH = 640;
    public static final int HEIGHT = 360;
    private static final int SLOT_COUNT = 3;
    private final Activity activity;
    private final DisplayManager manager;
    private final Handler ui = new Handler(Looper.getMainLooper());
    private final Slot[] slots = new Slot[SLOT_COUNT];
    private volatile String message = "Connect a display or start a virtual panel.";
    private volatile FrameView output;
    private Presentation presentation;

    private static final class Slot {
        final AtomicReference<byte[]> frame = new AtomicReference<>();
        ImageReader reader;
        VirtualDisplay display;
        Presentation pattern;
        volatile int displayId = Display.INVALID_DISPLAY;
        long lastFrame;
    }

    public DisplayBridge(Activity activity) {
        this.activity = activity;
        manager = (DisplayManager) activity.getSystemService(Context.DISPLAY_SERVICE);
        for (int i = 0; i < slots.length; i++) slots[i] = new Slot();
    }

    public String status() {
        return message;
    }

    public boolean isPresenting() {
        return output != null;
    }

    public boolean isPanelActive(int index) {
        return slots[index].displayId != Display.INVALID_DISPLAY;
    }

    public String[] externalDisplays() {
        return java.util.Arrays.stream(manager.getDisplays(DisplayManager.DISPLAY_CATEGORY_PRESENTATION))
                .filter(this::isExternalCandidate)
                .map(display -> display.getDisplayId() + ":" + display.getName())
                .toArray(String[]::new);
    }

    private boolean isExternalCandidate(Display display) {
        if (display.getDisplayId() == activity.getWindowManager().getDefaultDisplay().getDisplayId()
                || (display.getFlags() & Display.FLAG_PRIVATE) != 0) return false;
        for (Slot slot : slots) {
            if (display.getDisplayId() == slot.displayId) return false;
        }
        return true;
    }

    public void startOutput(int id) {
        ui.post(() -> {
            stopOutputOnUi();
            Display target = manager.getDisplay(id);
            if (target == null || !target.isValid() || !isExternalCandidate(target)) {
                message = "The selected external display is unavailable.";
                return;
            }
            Presentation window = new Presentation(activity, target);
            FrameView view = new FrameView(window.getContext());
            window.setContentView(view);
            configure(window);
            window.setOnDismissListener(dialog -> {
                if (presentation == window) {
                    presentation = null;
                    output = null;
                    message = "External presentation ended.";
                }
            });
            try {
                window.show();
                presentation = window;
                output = view;
                message = "Presenting on " + target.getName();
            } catch (RuntimeException error) {
                message = "Android refused the external presentation: " + error.getClass().getSimpleName();
            }
        });
    }

    public void stopOutput() {
        ui.post(this::stopOutputOnUi);
    }

    private void stopOutputOnUi() {
        Presentation old = presentation;
        presentation = null;
        output = null;
        if (old != null) old.dismiss();
        message = "External output stopped.";
    }

    public void presentFrame(byte[] pixels, int width, int height) {
        FrameView view = output;
        if (view != null && width > 0 && height > 0 && pixels.length == width * height * 4) {
            view.submit(new Frame(pixels, width, height));
        }
    }

    public void startPanel(int index) {
        ui.post(() -> {
            try {
                Slot slot = slots[index];
                if (slot.display == null) {
                    slot.reader = ImageReader.newInstance(WIDTH, HEIGHT, PixelFormat.RGBA_8888, 2);
                    slot.reader.setOnImageAvailableListener(reader -> readFrame(slot, reader), ui);
                    // OWN_CONTENT_ONLY ensures the phone screen is never mirrored into the panel.
                    int flags = DisplayManager.VIRTUAL_DISPLAY_FLAG_OWN_CONTENT_ONLY
                            | DisplayManager.VIRTUAL_DISPLAY_FLAG_PUBLIC
                            | DisplayManager.VIRTUAL_DISPLAY_FLAG_PRESENTATION;
                    slot.display = manager.createVirtualDisplay(
                            "RayLiminal panel " + (index + 1), WIDTH, HEIGHT, 160,
                            slot.reader.getSurface(), flags);
                    if (slot.display == null) throw new IllegalStateException("No virtual display was created");
                    slot.displayId = slot.display.getDisplay().getDisplayId();
                }
                showPattern(index, slot);
                message = "Android virtual display " + slot.displayId + " is active.";
            } catch (RuntimeException error) {
                releasePanel(slots[index]);
                message = "Virtual display unavailable: " + error.getClass().getSimpleName();
            }
        });
    }

    private void showPattern(int index, Slot slot) {
        if (slot.pattern != null) slot.pattern.dismiss();
        Presentation pattern = new Presentation(activity, slot.display.getDisplay());
        Context context = pattern.getContext();
        LinearLayout layout = new LinearLayout(context);
        layout.setBackgroundColor(0xff122337);
        layout.setOrientation(LinearLayout.VERTICAL);
        layout.setGravity(Gravity.CENTER);
        TextView title = new TextView(context);
        title.setText("Android virtual display " + (index + 1));
        title.setTextSize(24);
        title.setTextColor(0xff99e2cd);
        layout.addView(title);
        TextClock clock = new TextClock(context);
        clock.setTextSize(34);
        clock.setTextColor(Color.WHITE);
        clock.setFormat12Hour("h:mm:ss a");
        clock.setFormat24Hour("HH:mm:ss");
        layout.addView(clock);
        pattern.setContentView(layout);
        configure(pattern);
        pattern.show();
        slot.pattern = pattern;
    }

    public void launchApp(int index, String packageName) {
        ui.post(() -> {
            Slot slot = slots[index];
            if (slot.display == null) {
                message = "Start a virtual panel before launching an app.";
                return;
            }
            if (Build.VERSION.SDK_INT < 26) {
                message = "Launching external apps requires Android 8 or newer.";
                return;
            }
            ActivityOptions options = ActivityOptions.makeBasic();
            options.setLaunchDisplayId(slot.displayId);
            try {
                if (Build.VERSION.SDK_INT >= 33) {
                    activity.startIntentSenderForResult(
                            activity.getPackageManager().getLaunchIntentSenderForPackage(packageName),
                            -1, null, 0, 0, 0, options.toBundle());
                } else {
                    Intent intent = activity.getPackageManager().getLaunchIntentForPackage(packageName);
                    if (intent == null) {
                        message = "App not installed or not visible to Android.";
                        return;
                    }
                    activity.startActivity(intent, options.toBundle());
                }
                if (slot.pattern != null) {
                    slot.pattern.dismiss();
                    slot.pattern = null;
                }
                slot.frame.set(null);
                message = "Launch requested for display " + slot.displayId
                        + ". Android decides where the app opens.";
            } catch (Exception error) {
                message = "Android declined the launch: " + error.getClass().getSimpleName();
            }
        });
    }

    public byte[] pollPanelFrame(int index) {
        return slots[index].frame.getAndSet(null);
    }

    public void stopPanel(int index) {
        ui.post(() -> {
            releasePanel(slots[index]);
            message = "Virtual panel stopped.";
        });
    }

    public void close() {
        ui.post(() -> {
            stopOutputOnUi();
            for (Slot slot : slots) releasePanel(slot);
        });
    }

    private void releasePanel(Slot slot) {
        slot.displayId = Display.INVALID_DISPLAY;
        if (slot.pattern != null) slot.pattern.dismiss();
        if (slot.display != null) slot.display.release();
        if (slot.reader != null) slot.reader.close();
        slot.pattern = null;
        slot.display = null;
        slot.reader = null;
        slot.frame.set(null);
        slot.lastFrame = 0;
    }

    private static void readFrame(Slot slot, ImageReader reader) {
        if (slot.reader != reader || slot.displayId == Display.INVALID_DISPLAY) return;
        try (Image image = reader.acquireLatestImage()) {
            if (image == null || (slot.lastFrame != 0 && image.getTimestamp() - slot.lastFrame < 66_000_000L)) return;
            Image.Plane plane = image.getPlanes()[0];
            if (plane.getPixelStride() != 4) return;
            ByteBuffer source = plane.getBuffer();
            int start = source.position();
            int stride = plane.getRowStride();
            int line = WIDTH * 4;
            if ((long) start + (HEIGHT - 1L) * stride + line > source.limit()) return;
            byte[] pixels = new byte[line * HEIGHT];
            for (int row = 0; row < HEIGHT; row++) {
                source.position(start + row * stride);
                source.get(pixels, row * line, line);
            }
            slot.frame.set(pixels);
            slot.lastFrame = image.getTimestamp();
        }
    }

    private static void configure(Presentation presentation) {
        Window window = presentation.getWindow();
        if (window != null) {
            window.addFlags(WindowManager.LayoutParams.FLAG_FULLSCREEN | WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        }
    }

    private static final class Frame {
        final byte[] pixels;
        final int width;
        final int height;

        Frame(byte[] pixels, int width, int height) {
            this.pixels = pixels;
            this.width = width;
            this.height = height;
        }
    }

    private static final class FrameView extends View {
        private final AtomicReference<Frame> latest = new AtomicReference<>();
        private final Paint paint = new Paint(Paint.FILTER_BITMAP_FLAG);
        private final RectF destination = new RectF();
        private Bitmap bitmap;

        FrameView(Context context) {
            super(context);
        }

        void submit(Frame frame) {
            latest.set(frame);
            postInvalidateOnAnimation();
        }

        @Override protected void onDraw(Canvas canvas) {
            canvas.drawColor(Color.BLACK);
            Frame frame = latest.getAndSet(null);
            if (frame != null) {
                if (bitmap == null || bitmap.getWidth() != frame.width || bitmap.getHeight() != frame.height) {
                    bitmap = Bitmap.createBitmap(frame.width, frame.height, Bitmap.Config.ARGB_8888);
                }
                bitmap.copyPixelsFromBuffer(ByteBuffer.wrap(frame.pixels));
            }
            if (bitmap != null) {
                float scale = Math.min((float) getWidth() / bitmap.getWidth(), (float) getHeight() / bitmap.getHeight());
                float width = bitmap.getWidth() * scale;
                float height = bitmap.getHeight() * scale;
                float x = (getWidth() - width) / 2;
                float y = (getHeight() - height) / 2;
                destination.set(x, y, x + width, y + height);
                canvas.drawBitmap(bitmap, null, destination, paint);
            }
        }
    }
}
