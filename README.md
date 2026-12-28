# RayLiminal

[简体中文](README.zh-CN.md)

RayLiminal is a standalone Godot 4.5 app prototype for viewing three panels in a 3DoF workspace. The demo uses simulated head rotation and runs without glasses. It is a separate project from the RayNeoPlus browser workbench.

<img width="1920" height="1080" alt="image" src="https://github.com/user-attachments/assets/d48eb02f-23d7-43e8-bfa8-bea88d40b5a1" />

## Run

Import `project.godot` in Godot 4.5 and press F6 from the main scene or F5 from any scene. From the RayLiminal project directory you can also run:

```sh
godot --path .
```

- Drag the preview with a mouse or touch to look around. On desktop, W/A/S/D also looks around.
- Use **Recenter** or R to face the center panel again.
- Click or tap a panel to select it. You can also pick **Left**, **Center**, or **Right** in the toolbar.
- **Open image** loads a local PNG, JPEG, or WebP into the selected panel. **Demo** restores its sample content.
- **Edit panels** lets you drag a panel around the workspace. Use the fields to adjust its side angle, height, distance, size, yaw, pitch, and roll. WASD still controls the view while editing.
- **Spacing** sets the starting angle between the three panels. Individual transforms and spacing are saved locally. **Reset layout** restores their defaults.
- **Motion sweep** animates yaw, pitch, and roll with a timestamped mock pose source. Use the rate menu to try 60, 118, 120, 250, 500, or 1000 Hz. The status line shows the mock sample count and actual render FPS separately.
- **Fullscreen** or F11 toggles fullscreen. Escape exits fullscreen.

## Try it on an external monitor

Set the monitor to extended desktop, drag the app window onto it and choose **Fullscreen**. Move the view with a mouse or turn on **Motion sweep** to see perspective and the panels staying at their virtual locations. The preview produces one camera image. It can show perspective and rotation on any conventional display. It does not output separate left- and right-eye images.

## Android display preview

1. Select Left, Center, or Right in RayLiminal, then open **Displays → Start test panel**. Close the dialog. The selected panel should show a live Android clock. Repeat for other panels to exercise independent Android virtual displays.
2. Connect a monitor or glasses to a phone with USB-C video output. Open **Displays → Refresh** and choose a display, then tap **Present on selected display**. The external screen receives the spatial scene while the phone keeps the controls. If Android only exposes mirroring, the list is empty.
3. For real apps, start Shizuku in ADB mode as usual. Tap **Connect Shizuku**, grant RayLiminal permission, then wait for **Shizuku connected**. RayLiminal uses the running service without a separate Wireless Debugging pairing.
4. Select a panel, enter an installed app's package ID (for example, `com.android.settings`) and tap **Open app**. The dialog reports whether the selected package has a task on the intended display. Android and individual apps can still reject secondary-display launches.
5. Enable **App touch mode** and close the dialog. Tap or swipe directly over a live app panel in the preview. Turn off the mode to drag the view again. The dialog also has **App Back**, **Enter**, and a **Send text** field for the focused app field.

Virtual panels use Android's `VirtualDisplay` with an `ImageReader`. Separate external output uses an Android `Presentation`. External output attempts one frame copy per render tick. Virtual panels consume the newest available Android frame. Actual throughput depends on the device and the cost of reading back and copying the scene. Test panels and external output work without Shizuku. Real app panels use Shizuku in ADB mode without root. RayLiminal does not change DeX settings. Disable DeX auto-start in Samsung settings if that option is available, then use the display chooser to check what Android exposes. Disconnecting the display ends its presentation. Windows still uses the ordinary desktop preview.

## Linux app panels

Install Python 3, Xvfb, and the X11 and XTest runtime libraries. On Debian or Ubuntu the packages are `python3 xvfb libx11-6 libxtst6`. Install an X11 app such as `xterm` to test. If app launch reports missing Xvfb, install it and try Open app again. GPU warnings at startup can occur separately from launching app panels. Openbox is optional and supplies window management inside the virtual desktop when installed.

1. Pick **Left**, **Center**, or **Right**, then open **Displays**. Enter an app command such as `xterm` and select **Open app**.
2. Enable **App input mode** to click, drag, and type in the selected live panel. Turn it off to look around with the mouse. Use **Stop panel** to close the selected private display and its app.
3. To show RayLiminal on glasses or a monitor that Linux already detects, choose it in the **Displays** menu and use **Present 3D scene**. The selected monitor gets a separate fullscreen 3D window while the controls stay in the main window. Use **Stop output** in the controls or press Escape in the output window to close it.

Each live panel is a private Xvfb display. This works when RayLiminal itself is running on X11 or Wayland, as long as the launched app supports X11. These displays don't appear as monitors in GNOME or KDE, and existing windows cannot be dragged into them. Supported Chromium and Firefox launch commands get separate temporary profiles by default. Other single-instance apps may open an existing process elsewhere. RayLiminal removes its temporary display directories on exit.

Godot handles the shared spatial layout, panel hit-testing, texture upload, and normalized input coordinates. The Linux and Android adapters handle native display creation, frame delivery, and app input.

## RayNeo GT / GT Max tracking on Linux

RayLiminal reads the OpenTrack output from [XR Linux Driver](https://github.com/wheaney/XRLinuxDriver#supported-devices). Use the upstream driver version that lists GT / GT Max support (2.12.x or newer). [Install the base driver](https://github.com/wheaney/XRLinuxDriver#setup) and configure its OpenTrack output:

```sh
xr_driver_cli --opentrack-app
xr_driver_cli --opentrack-app-ip 127.0.0.1
xr_driver_cli --opentrack-app-port 4242
```

Connect the glasses, let the driver calibrate, and enable **Glasses tracking** in RayLiminal. **Recenter** or R sets the current orientation as straight ahead. The status line shows whether pose data is arriving. If the feed stops, the view stays at the last pose. The first sample after reconnect recenters it. Use only one application listening on UDP port 4242.

The external driver owns USB access, board-specific axis correction and IMU fusion. RayLiminal converts its rotations to the shared Godot coordinate system and updates both the control preview and the scene-only output. The driver should be the only app claiming the glasses' IMU interface.

## Direct USB tracking on Android and Windows

Plug in the glasses over USB-C, close any other glasses-control app, and enable **Glasses tracking**. On Android, approve the system USB permission prompt. USB tracking uses Android USB host access independently of Shizuku. On Windows, keep `rayliminal-tracking.exe` beside `RayLiminal.exe`. It uses the Windows HID driver and looks for the GT-series control interface. When the status shows the model and live tracking, face forward and use **Recenter**. The scene uses the same head orientation in the preview and any external presentation.

The USB adapters handle device access and start or stop the IMU stream. `tracking/rayneo_imu.gd` owns packet framing, board identification, tick timing, axis conversion and gravity-aided gyro fusion. The current filter corrects pitch and roll against gravity and can drift in yaw. Hardware checks still needed include the GT Max's Windows HID report sizes, Android USB access while video is active, axis signs, drift, and reconnect on both platforms.

Protocol references include the MIT-licensed [RayNeo USB SDK](https://github.com/wheaney/RayNeo-Air-3S-Pro-OpenVR), [DroidDeck's Android USB implementation notes](https://github.com/Droid-Deck/DroidDeck/blob/main/docs/third-party/rayneo/README.md), and [XR Linux Driver's model and axis mappings](https://github.com/wheaney/XRLinuxDriver/blob/main/src/devices/rayneo.c). The native adapters and shared filter are implemented in RayLiminal.

## Interface language

Use the language selector beside the spacing control to switch between English and 简体中文 (Simplified Chinese). The system option follows your OS language and the app saves your selection locally. Native dialogs and diagnostic details from other programs follow their own language settings.

Chinese interface glyphs are bundled as RayLiminal Sans SC, a subset of [Noto Sans CJK SC](https://github.com/notofonts/noto-cjk/tree/main/Sans/OTF/SimplifiedChinese) under the [SIL Open Font License](assets/OFL-RayLiminalSansSC.txt). Update the bundled subset when adding translated characters outside its coverage.

## Timing notes

RayNeo specifies [120 Hz in 2D and 60 Hz in 3D](https://www.rayneo.com/blogs/news/rayneo-gt-max-refresh-rate-ppd-explained) for panel refresh. The GT Max USB IMU delivery rate and latency are unverified. [RayNeo Spatial reports about 118 Hz](https://github.com/william2535/ray-neo-fix/releases) for the Air 4 Pro on one setup. The other rates are simulation scenarios. The simulated timeline advances independently of the display refresh. Each render frame uses the most recent simulated pose. It does not simulate USB transport or benchmark motion-to-photon latency.

## How it fits together

- `ui/` contains the main scene and controls.
- `spatial/` contains the 3D workspace and demo panels.
- `displays/` contains platform display adapters and the separate output window.
- `tracking/` contains pose simulation, USB IMU processing and the XR Linux Driver receiver.

`spatial/spatial_workspace.gd` owns the panel placement, perspective camera, and hit testing. It accepts textures and a quaternion in Godot coordinates. Rendering can respond to new head orientation while reusing the same panel textures. `ui/main.gd` supplies simulated pose and panel sources. Godot presents the resulting image in the app's window.

The Godot renderer is shared across platforms. Android has a virtual display and external presentation bridge. Linux has independent X11 app panels. Linux uses XR Linux Driver for glasses tracking. Android and Windows use their native USB transports. Desktop compositor-integrated virtual monitors, glasses controls and firmware features still need native integrations.

## Smoke test

```sh
godot --headless --path . -- --smoke-test
godot --headless --path . --script tests/rayneo_tracking.gd
```

Run without `--headless` on a graphical desktop or under Xvfb to also check that the rendered preview contains a panel. The smoke check covers panel selection from simulated poses, recentering, local image loading, and restoring the demo texture, editing and reloading a transformed panel, and all simulated pose rates at 30, 60, and 120 render updates per second.

## Build the test packages

Use Godot 4.5.1 and its matching export templates. For the bridge-enabled APK, configure the Android SDK, JDK 17 and debug keystore in Godot. Set `ANDROID_SDK_ROOT` and `JAVA_HOME` in the shell. Install the matching Godot Android build template, Android SDK Platform 35, Build Tools 35.0.0 and NDK 28.1.13356709. The script adds the native bridge, the Shizuku provider and its pinned libraries to the generated Gradle project, then exports the debug-signed ARM64 APK. The Windows script requires a MinGW-w64 x86-64 C++ toolchain and builds two unsigned executables. Distribute both files together.

```sh
mkdir -p dist
godot --headless --path . --export-release "Linux x86_64" dist/RayLiminal.x86_64
./windows_bridge/build.sh
./android_bridge/build-apk.sh
```
