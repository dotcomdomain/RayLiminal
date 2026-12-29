# RayLiminal

[简体中文](README.zh-CN.md)

RayLiminal is a 3DoF workspace for apps and images, built with Godot 4.5. It also runs without glasses. Without tracking the view stays still. It is a separate project from the RayNeoPlus browser workbench.

<img width="1920" height="1080" alt="image" src="https://github.com/user-attachments/assets/d48eb02f-23d7-43e8-bfa8-bea88d40b5a1" />

## Run

Import `project.godot` in Godot 4.5 and press F6 from the main scene or F5 from any scene. From the RayLiminal project directory you can also run:

```sh
godot --path .
```

Choose a display and select **Present 3D scene**. Open an app from the workspace toolbar to create its window. Use **Window tools** to open images, save or load named workspaces, set spacing, or reset the layout. The main window handles display selection, tracking, and language.

## Android external display

Connect the glasses or monitor and select it under **Displays**. For installed apps, connect to your running Shizuku service in the same settings dialog. Open apps from the glasses toolbar. The phone’s **Trackpad** sends mouse and keyboard input to that toolbar and the selected app.

## Linux app panels

Open **Displays** in RayLiminal. If **Install Linux support** appears, click it and approve the system package prompt. Select the glasses or external display and click **Present 3D scene**.

In the glasses toolbar, choose **Open app**. On Plasma Wayland, RayLiminal creates and manages a virtual monitor inside your desktop session. If the app is already open, RayLiminal asks which of its windows to use, or opens a new one. To change that later, use **Window tools → Choose another window** in the glasses. Firefox keeps its live tabs and sign-ins. With the **RayLiminal Spatial Pointer** KWin effect enabled, move the mouse between panels and the toolbar as you would on a regular desktop. Click a panel to focus the app, then type, scroll, or drag. Closing a panel removes its virtual monitor and leaves the app running. KDE asks once for pointer and keyboard permission. The glasses toolbar tells you before the question opens on your desktop. Allow it and leave the checkbox selected. RayLiminal then reuses that permission after restarts. KDE keeps one permission per way of starting RayLiminal, so it asks again if you switch from the app menu to a terminal.

Other supported Linux sessions launch apps on a private X11 display. **Attach desktop window** mirrors an existing window when supported by the system's ScreenCast portal. Input for mirrored windows stays with the desktop.


### Plasma spatial pointer

The Linux build can install the effect from **Displays → Install KDE spatial pointer**. Approve the system prompt once. Use a build that matches your KWin version. To build the effect from source against your installed development package:

```sh
cmake -S linux_bridge/kwin_effect -B build/kwin-pointer
cmake --build build/kwin-pointer -j2
```

Install `rayliminal-pointer.so` into the Qt plugin directory under `kwin/effects/plugins`, then enable **RayLiminal Spatial Pointer** in KDE System Settings → Desktop Effects. Reopen RayLiminal's target display after enabling it.

The effect keeps a workspace cursor, maps its position into the projected panel under it and uses KWin's own pointer and focus delivery. It keeps an active drag with the starting panel until button release. It stops routing when the presentation closes or its state expires.

## Controls in the glasses

**Open app** in the glasses toolbar is a launcher. Type to search, use the arrow keys to move, and press Enter to open the marked app. Apps you used recently come first. If an app is already open on Plasma, RayLiminal asks whether to use one of its windows or open a new one. A window you choose fills the glasses window and goes back to its old place when you release it. **Release app** leaves the app running on your desktop. Window title bars let you select, move, maximize, restore, or close a window. Drag the lower-right handle to resize. The round button in the title bar, or **Window tools → Follow my head**, keeps one window in view. It rests while you look around it and glides after you when you turn further. Drag it to choose its spot in view. Turn it off the same way and it returns to its place. On Plasma, app windows also have a button beside it that turns them to portrait and back. The app then lays itself out for the tall window. Workspaces remember this. The desktop manager handles display selection, capture quality, setup, tracking, and language. App capture defaults to **1920 × 1080 at 60 FPS**. You can also choose 20, 30 or 120 FPS. Plasma runs its virtual monitors at 60 Hz, so app windows there stay at 60. A shared monitor or window can reach 120. On Android, 120 needs Android 14 and a phone screen running at 120 Hz. Resolution and frame-rate changes apply to new windows. Linux also offers **Share entire monitor** and **Share desktop window** through the system portal. These mirrored sources are view-only. A saved external output can reopen when it reconnects. Workspace profiles save app assignments and window transforms. Only these two entries open the system sharing dialog.

- On Linux, move the mouse onto the glasses output. In **App** mode, clicks, scrolling, and typing go to the focused app panel. In **Layout** mode, left-drag moves a panel, right-drag rotates it, the wheel resizes it, and Shift + wheel adjusts distance. F2 switches modes and F3 recenters.
- On Plasma, **Meta+Shift+G** switches keyboard and mouse between the glasses and the desktop. All windows stay open. A bar in the glasses view shows when they are on the desktop, and a click into that view also brings them back. If no app window is open, move the mouse out of the glasses screen yourself. You can change the key in System Settings → Keyboard → Shortcuts, under KWin. **Meta+Shift+Escape** still closes all app windows in the glasses and leaves the apps running.
- On Android, tap **Trackpad** on the phone after starting external output. Swipe to move the cursor and tap to click. Two-finger swipes scroll in App mode and pinches resize panels in Layout mode. Hold one finger to drag. In Layout mode, tap with two fingers to start rotating the selected panel, then tap again to release it. Use the trackpad’s text field or Back button as needed. Android and Shizuku permission prompts use the phone screen.

## RayNeo GT / GT Max head tracking

Linux, Android, and Windows read raw IMU reports directly over USB and use RayLiminal's shared tracking code. Plug in the glasses over USB-C, close other glasses-control apps, and enable **Glasses tracking**. When the status shows a live pose, face forward and click **Recenter** or press R. The preview and external 3D output use the same orientation. The view holds the last pose if tracking stops and recenters when valid data resumes.

### USB access

On Linux, if the status shows that USB permission was denied, click **Allow glasses tracking** beside it and approve the system prompt. Then unplug the glasses and reconnect them.

On Android, approve the system USB permission prompt. Tracking uses Android USB host access independently of Shizuku. On Windows, keep `rayliminal-tracking.exe` beside `RayLiminal.exe`. The helper opens the GT-series control interface through the Windows HID driver.

The USB adapters handle device access and start or stop the IMU stream. `tracking/rayneo_imu.gd` owns packet framing, board identification, tick timing, axis conversion and gravity-aided gyro fusion. The current filter corrects pitch and roll against gravity and can drift in yaw. Hardware checks still needed include the GT Max HID report access on Linux and Windows, Android USB access while video is active, axis signs, drift, and reconnect on all three platforms.

Protocol references include the MIT-licensed [RayNeo USB SDK](https://github.com/wheaney/RayNeo-Air-3S-Pro-OpenVR), [DroidDeck's Android USB implementation notes](https://github.com/Droid-Deck/DroidDeck/blob/main/docs/third-party/rayneo/README.md), and [XR Linux Driver's model and axis mappings](https://github.com/wheaney/XRLinuxDriver/blob/main/src/devices/rayneo.c). The native adapters and shared filter are implemented in RayLiminal.

## Native VR mode

On Linux or Windows, connect the headset to your OpenXR runtime. For WiVRn, connect to the server before starting RayLiminal. Use **Enter VR** to show the workspace in the headset while keeping the desktop controls available. In Compatibility mode, **Enter VR** asks before restarting with the Mobile renderer. Restarting restores the saved layout. Saved app windows are reopened as the workspace becomes available. The headset toolbar accepts desktop mouse input or a controller trigger and includes a virtual keyboard under **Window tools**. **Exit VR** stops headset rendering and leaves the desktop workspace open.

From the Linux package:

```sh
./RayLiminal.x86_64 --rendering-method mobile --xr-mode on -- --vr
```

From source, run `godot --path . --rendering-method mobile --xr-mode on -- --vr`. Hold A or X for about 0.7 seconds, use the headset’s recenter action, or click **Recenter** to reset yaw. VR cancels head translation and keeps the headset’s stereo eye spacing. On Quest with WiVRn, hold the right Oculus or Meta button to request the headset’s own recenter. RayLiminal uses OpenXR’s local tracking space so it can follow that recenter event.

## Interface language

Use the language selector in the main window to switch between English and 简体中文 (Simplified Chinese). The system option follows your OS language and the app saves your selection locally. Native dialogs and diagnostic details from other programs follow their own language settings.

Chinese interface glyphs are bundled as RayLiminal Sans SC, a subset of [Noto Sans CJK SC](https://github.com/notofonts/noto-cjk/tree/main/Sans/OTF/SimplifiedChinese) under the [SIL Open Font License](assets/OFL-RayLiminalSansSC.txt). Update the bundled subset when adding translated characters outside its coverage.

## Timing notes

RayNeo specifies [120 Hz in 2D and 60 Hz in 3D](https://www.rayneo.com/blogs/news/rayneo-gt-max-refresh-rate-ppd-explained) for panel refresh. The GT Max USB IMU delivery rate and latency are unverified. [RayNeo Spatial reports about 118 Hz](https://github.com/william2535/ray-neo-fix/releases) for the Air 4 Pro on one setup.

## How it fits together

- `ui/` contains the main scene and controls.
- `spatial/` contains the 3D workspace and demo panels.
- `displays/` contains platform display adapters and the separate output window.
- `tracking/` contains shared USB report parsing and IMU fusion.

`spatial/spatial_workspace.gd` owns the panel placement, perspective camera, and hit testing. It accepts textures and a quaternion in Godot coordinates. Rendering can respond to new head orientation while reusing the same panel textures. `ui/main.gd` supplies the head pose and panel sources. Godot presents the resulting image in the app's window.

The Godot renderer is shared across platforms. Android has a virtual display and external presentation bridge. Linux has independent X11 app panels. Linux, Android, and Windows use their native USB transports with shared pose processing. Desktop compositor-integrated virtual monitors, glasses controls and firmware features still need native integrations.

## Smoke test

```sh
godot --headless --path . -- --smoke-test
for test in tests/*.gd; do godot --headless --path . --script "$test"; done
python3 -m unittest discover -s tests
```

Run without `--headless` on a graphical desktop or under Xvfb to also check that the rendered preview contains a panel. The smoke check covers panel selection from head poses, a still view without tracking, recentering, local image loading, restoring the demo texture, and editing and reloading a transformed panel.

## Build the test packages

Use Godot 4.5.1 and its matching export templates. For the bridge-enabled APK, configure the Android SDK, JDK 17 and debug keystore in Godot. Set `ANDROID_SDK_ROOT` and `JAVA_HOME` in the shell. Install the matching Godot Android build template, Android SDK Platform 35, Build Tools 35.0.0 and NDK 28.1.13356709. The script adds the native bridge, the Shizuku provider and its pinned libraries to the generated Gradle project, then exports the debug-signed ARM64 APK. The Windows script requires a MinGW-w64 x86-64 C++ toolchain and builds two unsigned executables. Distribute both files together.

```sh
mkdir -p dist
./linux_bridge/build.sh
./windows_bridge/build.sh
./android_bridge/build-apk.sh
```
