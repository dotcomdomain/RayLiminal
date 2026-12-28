# RayLiminal

[简体中文](README.zh-CN.md)

RayLiminal is a 3DoF workspace for apps and images, built with Godot 4.5. The demo uses simulated head rotation and runs without glasses. It is a separate project from the RayNeoPlus browser workbench.

<img width="1920" height="1080" alt="image" src="https://github.com/user-attachments/assets/d48eb02f-23d7-43e8-bfa8-bea88d40b5a1" />

## Run

Import `project.godot` in Godot 4.5 and press F6 from the main scene or F5 from any scene. From the RayLiminal project directory you can also run:

```sh
godot --path .
```

- Drag the preview with a mouse or touch to look around. On desktop, W/A/S/D also looks around.
- Use **Recenter** or R to face the center panel again.
- Click or tap a panel to select it. The workspace starts with one panel. Click **Add panel** to create more and select them by number in the toolbar.
- **Open image** loads a local PNG, JPEG, or WebP into the selected panel. **Demo** restores its sample content.
- **Edit layout** lets you drag a panel around the workspace. Use the fields to adjust its side angle, height, distance, size, yaw, pitch, and roll. WASD still controls the view while editing.
- **Spacing** under **Edit layout** sets the starting angle between adjacent panels. Individual transforms and spacing are saved locally. **Reset layout** restores their defaults.
- **Motion sweep** under **Settings** animates yaw, pitch, and roll with a timestamped mock pose source. Use the rate menu to try 60, 118, 120, 250, 500, or 1000 Hz. The status line shows the mock sample count and actual render FPS separately.
- **Fullscreen** or F11 toggles fullscreen. Escape exits fullscreen.

## Try it on an external monitor

Set the monitor to extended desktop, drag the app window onto it and choose **Fullscreen**. Move the view with a mouse or turn on **Motion sweep** to see perspective and the panels staying at their virtual locations. The preview produces one camera image. It can show perspective and rotation on any conventional display. It does not output separate left- and right-eye images.

## Android display preview

1. Select a panel in RayLiminal, then open **Displays → Start test panel**. Close the dialog. The selected panel should show a live Android clock. Repeat for other panels to exercise independent Android virtual displays.
2. Connect a monitor or glasses to a phone with USB-C video output. Open **Displays → Refresh** and choose a display, then tap **Present on selected display**. The external screen receives the spatial scene while the phone keeps the controls. If Android only exposes mirroring, the list is empty.
3. For real apps, start Shizuku in ADB mode as usual. Tap **Connect Shizuku**, grant RayLiminal permission, then wait for **Shizuku connected**. RayLiminal uses the running service without a separate Wireless Debugging pairing.
4. Select a panel, choose an installed app by name, and tap **Open app**. The dialog reports whether the selected package has a task on the intended display. Android and individual apps can still reject secondary-display launches.
5. Close the dialog and enable **App input** in the workspace toolbar. Tap or swipe directly over a live app panel in the preview. Turn off the mode to drag the view again. The dialog also has **App Back**, **Enter**, and a **Send text** field for the focused app field.

Virtual panels use Android's `VirtualDisplay` with an `ImageReader`. Separate external output uses an Android `Presentation`. External output attempts one frame copy per render tick. Virtual panels consume the newest available Android frame. Actual throughput depends on the device and the cost of reading back and copying the scene. Test panels and external output work without Shizuku. Real app panels use Shizuku in ADB mode without root. RayLiminal does not change DeX settings. Disable DeX auto-start in Samsung settings if that option is available, then use the display chooser to check what Android exposes. Disconnecting the display ends its presentation. Windows still uses the ordinary desktop preview.

## Linux app panels

Open **Displays** to check whether Linux app panels are ready. If a dependency is missing, use **Copy setup command**, run it in a terminal, then click **Check again**. The preview and external 3D scene output work without app-panel dependencies.

From the extracted Linux archive, you can also run:

```sh
./setup-linux.sh --check
./setup-linux.sh
```

From a source checkout, use `./linux_bridge/setup-linux.sh` instead. The setup script checks Python 3.8+, Xvfb, Openbox, and the X11 and XTest libraries. It uses apt, DNF, or pacman when installation is needed and lets the package manager ask for approval. On other distributions, install the reported dependencies with your package manager. Install an X11 app such as `xterm` to test a panel. Openbox runs inside each virtual display and maximizes normal app windows when they open. Dialogs keep their own sizes.

1. Pick a panel and open **Displays**. Choose an installed desktop app and click **Open app**.
2. Enable **App input** in the workspace toolbar to click, drag, and type in the selected live panel. Turn it off to look around with the mouse. Use **Stop panel** to close the selected private display and its app.
3. To show RayLiminal on glasses or a monitor that Linux already detects, choose it in the **Displays** menu and use **Present 3D scene**. The selected monitor gets a separate fullscreen 3D window while the controls stay in the main window. Use **Stop output** in the controls or press Escape in the output window to close it.

Each live panel is a private Xvfb display. This works when RayLiminal itself is running on X11 or Wayland, as long as the launched app supports X11. These displays don't appear as monitors in GNOME or KDE, and existing windows cannot be dragged into them. Supported Chromium and Firefox launch commands get separate temporary profiles by default. Firefox launched through Snap uses the Snap’s common directory for its temporary profile and the panel’s private X11 authentication file. xterm opens with a larger font unless you supply your own font options. If an app exits early, the display menu shows the end of its log. Other single-instance apps may open an existing process elsewhere. RayLiminal removes its temporary display directories on exit.

Godot handles the shared spatial layout, panel hit-testing, texture upload, and normalized input coordinates. The Linux and Android adapters handle native display creation, frame delivery, and app input.

## Controls in the glasses

When presenting on Linux or Android, the glasses show a toolbar for **App**, **Layout**, **Open app**, **Close app**, **Add panel**, **Delete panel**, and **Recenter**. The numbered button cycles the selected panel. Choose an app in the glasses to open it on the selected panel. Scroll the list to see additional apps. **Close app** keeps the panel available, while **Delete panel** removes it and keeps the remaining panels in place.

- On Linux, move the mouse onto the glasses output. In **App** mode, clicks, scrolling, and typing go to the focused app panel. In **Layout** mode, left-drag moves a panel, right-drag rotates it, the wheel resizes it, and Shift + wheel adjusts distance. F2 switches modes and F3 recenters.
- On Android, tap **Trackpad** on the phone after starting external output. Swipe to move the cursor and tap to click. Two-finger swipes scroll in App mode and pinches resize panels in Layout mode. Tap **Drag** or **Rotate** to start a drag with the cursor, then tap the trackpad to release it. Use the trackpad’s text field or Back button as needed. Android and Shizuku permission prompts use the phone screen.

## RayNeo GT / GT Max head tracking

Linux, Android, and Windows read raw IMU reports directly over USB and use RayLiminal's shared tracking code. Plug in the glasses over USB-C, close other glasses-control apps, and enable **Glasses tracking**. When the status shows a live pose, face forward and click **Recenter** or press R. The preview and external 3D output use the same orientation. The view holds the last pose if tracking stops and recenters when valid data resumes.

### Android and Windows USB access

On Android, approve the system USB permission prompt. Tracking uses Android USB host access independently of Shizuku. On Windows, keep `rayliminal-tracking.exe` beside `RayLiminal.exe`. The helper opens the GT-series control interface through the Windows HID driver.

The USB adapters handle device access and start or stop the IMU stream. `tracking/rayneo_imu.gd` owns packet framing, board identification, tick timing, axis conversion and gravity-aided gyro fusion. The current filter corrects pitch and roll against gravity and can drift in yaw. Hardware checks still needed include the GT Max HID report access on Linux and Windows, Android USB access while video is active, axis signs, drift, and reconnect on all three platforms.

Protocol references include the MIT-licensed [RayNeo USB SDK](https://github.com/wheaney/RayNeo-Air-3S-Pro-OpenVR), [DroidDeck's Android USB implementation notes](https://github.com/Droid-Deck/DroidDeck/blob/main/docs/third-party/rayneo/README.md), and [XR Linux Driver's model and axis mappings](https://github.com/wheaney/XRLinuxDriver/blob/main/src/devices/rayneo.c). The native adapters and shared filter are implemented in RayLiminal.

## Native VR mode

On Linux or Windows, connect the headset to your OpenXR runtime. For WiVRn, connect to the server before starting RayLiminal. Use **Enter VR** to show the workspace in the headset while keeping the desktop controls available. A Compatibility-mode launch offers **Restart in VR** to switch to the Mobile renderer. Restarting restores the saved layout. Live app panels must be reopened after the restart. **Exit VR** stops headset rendering and leaves the desktop workspace open.

From the Linux package:

```sh
./RayLiminal.x86_64 --rendering-method mobile --xr-mode on -- --vr
```

From source, run `godot --path . --rendering-method mobile --xr-mode on -- --vr`. Hold A or X for about 0.7 seconds, use the headset’s recenter action, or click **Recenter** to reset yaw. VR cancels head translation and keeps the headset’s stereo eye spacing. On Quest with WiVRn, hold the right Oculus or Meta button to request the headset’s own recenter. RayLiminal uses OpenXR’s local tracking space so it can follow that recenter event.

## Interface language

Use the language selector under **Settings** to switch between English and 简体中文 (Simplified Chinese). The system option follows your OS language and the app saves your selection locally. Native dialogs and diagnostic details from other programs follow their own language settings.

Chinese interface glyphs are bundled as RayLiminal Sans SC, a subset of [Noto Sans CJK SC](https://github.com/notofonts/noto-cjk/tree/main/Sans/OTF/SimplifiedChinese) under the [SIL Open Font License](assets/OFL-RayLiminalSansSC.txt). Update the bundled subset when adding translated characters outside its coverage.

## Timing notes

RayNeo specifies [120 Hz in 2D and 60 Hz in 3D](https://www.rayneo.com/blogs/news/rayneo-gt-max-refresh-rate-ppd-explained) for panel refresh. The GT Max USB IMU delivery rate and latency are unverified. [RayNeo Spatial reports about 118 Hz](https://github.com/william2535/ray-neo-fix/releases) for the Air 4 Pro on one setup. The other rates are simulation scenarios. The simulated timeline advances independently of the display refresh. Each render frame uses the most recent simulated pose. It does not simulate USB transport or benchmark motion-to-photon latency.

## How it fits together

- `ui/` contains the main scene and controls.
- `spatial/` contains the 3D workspace and demo panels.
- `displays/` contains platform display adapters and the separate output window.
- `tracking/` contains pose simulation, shared USB report parsing and IMU fusion.

`spatial/spatial_workspace.gd` owns the panel placement, perspective camera, and hit testing. It accepts textures and a quaternion in Godot coordinates. Rendering can respond to new head orientation while reusing the same panel textures. `ui/main.gd` supplies simulated pose and panel sources. Godot presents the resulting image in the app's window.

The Godot renderer is shared across platforms. Android has a virtual display and external presentation bridge. Linux has independent X11 app panels. Linux, Android, and Windows use their native USB transports with shared pose processing. Desktop compositor-integrated virtual monitors, glasses controls and firmware features still need native integrations.

## Smoke test

```sh
godot --headless --path . -- --smoke-test
godot --headless --path . --script tests/rayneo_tracking.gd
godot --headless --path . --script tests/vr_pose.gd
```

Run without `--headless` on a graphical desktop or under Xvfb to also check that the rendered preview contains a panel. The smoke check covers panel selection from simulated poses, recentering, local image loading, and restoring the demo texture, editing and reloading a transformed panel, and all simulated pose rates at 30, 60, and 120 render updates per second.

## Build the test packages

Use Godot 4.5.1 and its matching export templates. For the bridge-enabled APK, configure the Android SDK, JDK 17 and debug keystore in Godot. Set `ANDROID_SDK_ROOT` and `JAVA_HOME` in the shell. Install the matching Godot Android build template, Android SDK Platform 35, Build Tools 35.0.0 and NDK 28.1.13356709. The script adds the native bridge, the Shizuku provider and its pinned libraries to the generated Gradle project, then exports the debug-signed ARM64 APK. The Windows script requires a MinGW-w64 x86-64 C++ toolchain and builds two unsigned executables. Distribute both files together.

```sh
mkdir -p dist
./linux_bridge/build.sh
./windows_bridge/build.sh
./android_bridge/build-apk.sh
```
