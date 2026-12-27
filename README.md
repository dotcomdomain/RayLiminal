# RayLiminal

RayLiminal is a standalone Godot 4.5 app prototype for viewing three panels in a 3DoF workspace. The demo uses simulated head rotation and runs without glasses. It is a separate project from the RayNeoPlus browser workbench.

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

## Timing notes

RayNeo specifies [120 Hz in 2D and 60 Hz in 3D](https://www.rayneo.com/blogs/news/rayneo-gt-max-refresh-rate-ppd-explained) for panel refresh. The GT Max USB IMU delivery rate and latency are unverified. [RayNeo Spatial reports about 118 Hz](https://github.com/william2535/ray-neo-fix/releases) for the Air 4 Pro on one setup. The other rates are simulation scenarios. The simulated timeline advances independently of the display refresh. Each render frame uses the most recent simulated pose. It does not simulate USB transport or benchmark motion-to-photon latency.

## How it fits together

`spatial_workspace.gd` owns the panel placement, perspective camera, and hit testing. It accepts textures and a quaternion in Godot coordinates. Rendering can respond to new head orientation while reusing the same panel textures. `main.gd` supplies simulated pose and panel sources. Godot presents the resulting image in the app's window.

This build has demo content and local images. Live capture, display creation, GT/GT Max USB motion data, glasses controls, and firmware features still need native integrations. The first version uses a shared Godot UI and renderer. Godot can export that project for Linux, Windows, macOS, Android, and iOS. Platform export and device testing are pending.

## Smoke test

```sh
godot --headless --path rayliminal -- --smoke-test
```

Run without `--headless` on a graphical desktop or under Xvfb to also check that the rendered preview contains a panel. The smoke check covers panel selection from simulated poses, recentering, local image loading, and restoring the demo texture, editing and reloading a transformed panel, and all simulated pose rates at 30, 60, and 120 render updates per second.

## Build the test packages

Use Godot 4.5.1 and its matching export templates. Configure the Android SDK, JDK and debug keystore in Godot's editor settings for the APK. The Android test package is signed with a debug key. Windows test builds are unsigned.

```sh
mkdir -p dist
godot --headless --path . --export-release "Linux x86_64" dist/RayLiminal.x86_64
godot --headless --path . --export-release "Windows x86_64" dist/RayLiminal.exe
godot --headless --path . --export-debug Android dist/RayLiminal.apk
```
