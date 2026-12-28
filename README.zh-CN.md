# RayLiminal

[English](README.md)

RayLiminal 是基于 Godot 4.5 构建的三自由度（3DoF）工作区，可以显示应用和图片。演示模式会模拟头部转动，无需连接眼镜即可运行。RayLiminal 与网页版 RayNeoPlus 工作台是两个独立的项目。

<img width="1920" height="1080" alt="image" src="https://github.com/user-attachments/assets/b0e4bb9c-758a-4a12-9a76-60115cc64304" />

## 运行

在 Godot 4.5 中导入 `project.godot`，打开主场景后按 F6，或在任意场景中按 F5。也可以在 RayLiminal 项目目录中运行以下命令。

```sh
godot --path .
```

- 用鼠标或触摸拖动预览以转动视角。桌面端也可以使用 W/A/S/D。
- 点击**重新居中**或按 R，即可重新面向中间面板。
- 点击或轻触面板即可选中，初始工作区有一个面板。点击**添加面板**可创建更多面板，也可在工具栏按编号选择。
- 点击**打开图片**，将本地 PNG、JPEG 或 WebP 加载到选中的面板。点击**演示**可恢复示例内容。
- 开启**编辑布局**后，可以拖动面板改变其在空间中的位置，也可以使用数值框调整水平角度、垂直角度、距离、大小、偏航、俯仰和滚转。编辑时仍可使用 WASD 转动视角。
- **编辑布局**中的**间距**设置相邻面板之间的初始夹角。各面板的变换和间距会保存在本地。点击**重置布局**可恢复默认值。
- **设置**中的**模拟头部转动**使用带时间戳的模拟姿态数据驱动偏航、俯仰和滚转。可在采样率菜单中选择 60、118、120、250、500 或 1000 Hz。状态栏分别显示模拟样本数和实际渲染帧率。
- 点击**全屏**或按 F11 切换全屏，按 Esc 退出全屏。

## 在外接显示器上试用

将外接显示器设为扩展桌面，把应用窗口拖到该屏幕上，然后点击**全屏**。用鼠标转动视角，或开启**模拟头部转动**，即可观察透视变化以及面板在虚拟空间中的位置。预览使用单个摄像机画面，普通显示器即可呈现透视和旋转效果。预览不提供独立的左右眼画面。

## Android 显示预览

1. 在 RayLiminal 中选择一个面板，打开**显示器 → 启动测试面板**，然后关闭对话框。选中的面板应显示实时更新的 Android 时钟。可在其他面板重复操作，测试彼此独立的 Android 虚拟显示器。
2. 将显示器或眼镜连接到支持 USB-C 视频输出的手机。打开**显示器 → 刷新**，选择一个显示器，然后点击**在所选显示器上输出**。外接屏幕显示空间场景，控制界面留在手机上。如果 Android 只提供镜像输出，列表将为空。
3. 要打开实际应用，请先按平常的方式以 ADB 模式启动 Shizuku。点击**连接 Shizuku**，授予 RayLiminal 权限，并等待显示 Shizuku 已连接。RayLiminal 可使用正在运行的服务，无需单独进行无线调试配对。
4. 选择一个面板，按名称选择已安装的应用，然后点击**打开应用**。对话框会报告目标显示器上是否成功创建了该应用的任务。Android 系统和应用都可能拒绝在副屏上启动。
5. 关闭对话框后，在工作区工具栏中开启**应用输入**。现在可以直接在预览中的应用面板上轻触或滑动。关闭此模式后，拖动可再次转动视角。对话框中还有**应用返回**、**回车**和**发送文本**，可向应用中当前选中的文本框输入内容。

虚拟面板使用 Android 的 `VirtualDisplay` 和 `ImageReader`。独立的外接显示输出使用 Android 的 `Presentation`。每次渲染更新时，外接输出会尝试复制一帧。虚拟面板使用 Android 最新提供的画面。实际帧率取决于设备以及读取和复制场景画面的开销。测试面板和外接显示输出无需 Shizuku。运行实际应用的面板使用 ADB 模式下的 Shizuku，无需 root。RayLiminal 不会修改 DeX 设置。如果三星设备提供相关选项，可先关闭 DeX 自动启动，再通过显示器选择菜单查看 Android 提供的输出。拔掉外接显示器会结束该屏幕上的输出。Windows 目前使用普通桌面预览。

## Linux 应用面板

打开**显示器**可检查 Linux 应用面板是否已就绪。如果缺少依赖，请点击**复制安装命令**，在终端中运行该命令，然后点击**再次检查**。预览和外接屏幕的 3D 场景输出无需安装面板依赖。

解压 Linux 压缩包后，也可以运行以下命令。

```sh
./setup-linux.sh --check
./setup-linux.sh
```

从源码目录运行时，请使用 `./linux_bridge/setup-linux.sh`。脚本会检查 Python 3.8 或更高版本、Xvfb、Openbox、X11 和 XTest 运行库。需要安装时，脚本会调用 apt、DNF 或 pacman，由软件包管理器请求确认。其他发行版可使用系统的软件包管理器安装缺少的依赖。可以安装 `xterm` 等 X11 应用来测试面板。Openbox 在各个虚拟显示器中运行，应用主窗口打开时会自动最大化，对话框保留原有大小。

1. 选择一个面板并打开**显示器**。从已安装的桌面应用列表中选择应用，再点击**打开应用**。
2. 在工作区工具栏中开启**应用输入**，即可在所选的实时应用面板中点击、拖动和输入。关闭该模式后，可以用鼠标转动视角。点击**关闭面板**可关闭所选的专用显示器及其中运行的应用。
3. 要将 RayLiminal 显示在 Linux 已识别的眼镜或显示器上，请在**显示器**菜单中选中设备，再点击**输出 3D 场景**。所选显示器会打开独立的全屏 3D 窗口，控制界面留在主窗口。点击控制界面中的**停止输出**，或在输出窗口按 Esc，即可关闭输出。

每个实时面板都是一个独立的 Xvfb 显示器。只要启动的应用支持 X11，RayLiminal 本身既可以运行在 X11 上，也可以运行在 Wayland 上。这些显示器不会出现在 GNOME 或 KDE 的显示器设置中，也无法将已有的窗口拖入其中。受支持的 Chromium 和 Firefox 启动命令默认使用独立的临时配置文件。通过 Snap 启动 Firefox 时，临时配置文件和面板专用的 X11 认证文件会放在该 Snap 的公共目录中。未指定字体选项时，xterm 会使用较大的字体。如果应用提前退出，显示器菜单会显示最后几行日志。其他只允许运行单个实例的应用可能会在原有进程中打开。RayLiminal 退出时会删除临时显示目录。

Godot 负责公共的空间布局、面板命中检测、纹理上传和输入坐标归一化。Linux 和 Android 的适配器负责创建原生显示器、传输画面和处理应用输入。

## 眼镜内控制

Linux 或 Android 开启外接显示输出后，眼镜中会显示**应用**、**布局**、**打开应用**、**关闭应用**、**添加面板**、**删除面板**和**重新居中**。点击编号按钮可以切换选中的面板。在眼镜中选择应用，即可在该面板中打开它。滚动应用列表可查看更多应用。关闭应用会保留面板，删除面板会保留其他面板的位置。

- 在 Linux 上，将鼠标移到眼镜的输出画面。在**应用**模式下，可点击、滚动和输入。在**布局**模式下，按住左键拖动可移动面板，按住右键拖动可旋转，滚轮可缩放，Shift 加滚轮可调整距离。按 F2 切换模式，按 F3 重新居中。
- 在 Android 上，启动外接输出后，在手机上点击**触控板**。滑动移动光标，轻触执行点击。在应用模式下双指滑动可滚动，在布局模式下双指捏合可缩放面板。点击**拖动**或**旋转**可开始拖动，再轻触触控板结束。也可使用触控板上的文本输入框或返回按钮。Android 和 Shizuku 权限提示会显示在手机上。

## RayNeo GT / GT Max 头部追踪

Linux、Android 和 Windows 均通过 USB 直接读取 IMU 原始报告，并使用 RayLiminal 的共用追踪代码。通过 USB-C 连接眼镜，关闭其他眼镜控制应用，然后开启**眼镜追踪**。状态栏提示正在追踪后，请面向正前方，点击**重新居中**或按 R。预览和外接屏幕上的 3D 场景使用相同的头部朝向。追踪中断时画面会保持最后的姿态，收到有效数据后会重新居中。

### Android 和 Windows USB 访问权限

在 Android 上，请在系统提示中允许访问 USB 设备。追踪使用 Android 的 USB 主机功能，无需 Shizuku。在 Windows 上，请将 `rayliminal-tracking.exe` 和 `RayLiminal.exe` 放在同一文件夹。辅助程序通过 Windows HID 驱动打开 GT 系列的控制接口。

USB 适配器负责访问设备并开启或关闭 IMU 数据流。`tracking/rayneo_imu.gd` 负责数据包分帧、主板识别、时间戳处理、坐标轴转换和结合重力的陀螺仪数据融合。当前滤波器利用重力校正俯仰和滚转，偏航仍可能漂移。还需要使用实机验证 GT Max 在 Linux 和 Windows 上能否读取 HID 报告、Android 输出视频时能否访问 USB，以及三个平台上的坐标轴方向、漂移和重新连接表现。

协议参考资料包括采用 MIT 许可证的 [RayNeo USB SDK](https://github.com/wheaney/RayNeo-Air-3S-Pro-OpenVR)、[DroidDeck 的 Android USB 实现说明](https://github.com/Droid-Deck/DroidDeck/blob/main/docs/third-party/rayneo/README.md)和 [XR Linux Driver 的机型与坐标轴映射](https://github.com/wheaney/XRLinuxDriver/blob/main/src/devices/rayneo.c)。原生适配器和共用滤波器均在 RayLiminal 中实现。

## 原生 VR 模式

在 Linux 或 Windows 上将头显连接到 OpenXR 运行时。使用 WiVRn 时，请先将头显连接到服务器。点击**进入 VR**后，头显会显示空间工作区，桌面控制界面仍可使用。如果正在使用兼容性渲染器，请点击**重启进入 VR**，改用 Mobile 渲染器。重启后会恢复保存的布局，应用面板需要重新打开。点击**退出 VR**可停止头显渲染并保留桌面工作区。

从 Linux 压缩包直接启动 VR：

```sh
./RayLiminal.x86_64 --rendering-method mobile --xr-mode on -- --vr
```

从源码目录运行 `godot --path . --rendering-method mobile --xr-mode on -- --vr`。按住 A 或 X 约 0.7 秒，使用头显自己的重新居中功能，或点击**重新居中**可重置偏航角。VR 抵消头部位移，同时保留双眼间距。在使用 WiVRn 的 Quest 上，可以按住右手柄的 Oculus 或 Meta 键，让头显重新居中。RayLiminal 使用 OpenXR 的本地追踪空间接收该事件。

## 界面语言

使用**设置**中的语言选择菜单，可在英语和简体中文之间切换。选择**系统语言**后，界面语言会跟随操作系统。应用会将选择保存在本地。原生对话框和其他程序提供的诊断信息使用各自的语言设置。

应用内置的中文字体 RayLiminal Sans SC 是 [Noto Sans CJK SC](https://github.com/notofonts/noto-cjk/tree/main/Sans/OTF/SimplifiedChinese) 的子集，采用 [SIL 开放字体许可证](assets/OFL-RayLiminalSansSC.txt)。如果新增翻译使用了当前字体子集未覆盖的字形，请更新随应用附带的字体。

## 刷新率与采样率

RayNeo 标注的面板刷新率为 [2D 模式 120 Hz、3D 模式 60 Hz](https://www.rayneo.com/blogs/news/rayneo-gt-max-refresh-rate-ppd-explained)。GT Max 通过 USB 提供 IMU 数据的速率及延迟尚未确认。[RayNeo Spatial 报告](https://github.com/william2535/ray-neo-fix/releases)称，Air 4 Pro 在一套测试环境中约为 118 Hz。其他采样率用于模拟测试。模拟时间轴独立于显示刷新率运行，每次渲染使用最新的模拟姿态。此模拟不包含 USB 传输，也不能用于测量从头部移动到画面变化的延迟。

## 项目结构

- `ui/` 存放主场景和控制界面。
- `spatial/` 存放 3D 工作区和演示面板。
- `displays/` 存放各平台的显示适配器和独立输出窗口。
- `tracking/` 存放姿态模拟、共用的 USB 报告解析和 IMU 数据融合。

`spatial/spatial_workspace.gd` 管理面板摆放、透视摄像机和命中检测，并接收纹理及 Godot 坐标系下的四元数。渲染可以在复用面板纹理的同时响应头部朝向的变化。`ui/main.gd` 提供模拟姿态和面板内容来源。Godot 将渲染结果呈现在应用窗口中。

各平台共用 Godot 渲染器。Android 提供虚拟显示和外接场景输出，Linux 提供独立的 X11 应用面板。Linux、Android 和 Windows 各自使用原生 USB 接口，并共用姿态处理代码。与桌面合成器集成的虚拟显示器、眼镜控制和固件功能仍需实现相应的原生接口。

## 冒烟测试

```sh
godot --headless --path . -- --smoke-test
godot --headless --path . --script tests/rayneo_tracking.gd
godot --headless --path . --script tests/vr_pose.gd
```

在图形桌面上或通过 Xvfb 运行测试时，可以去掉 `--headless`，额外检查渲染预览中是否包含面板。冒烟测试覆盖根据模拟姿态选择面板、重新居中、加载本地图片、恢复演示纹理、编辑并重新加载面板变换，以及在每秒 30、60 和 120 次渲染更新时验证所有模拟采样率。

## 构建测试包

请使用 Godot 4.5.1 及其配套的导出模板。要构建包含原生接口的 APK，请在 Godot 中配置 Android SDK、JDK 17 和调试签名密钥库，并在终端中设置 `ANDROID_SDK_ROOT` 和 `JAVA_HOME`。安装与 Godot 版本配套的 Android 构建模板，以及 Android SDK Platform 35、Build Tools 35.0.0 和 NDK 28.1.13356709。构建脚本会将原生接口、Shizuku Provider 及固定版本的依赖加入生成的 Gradle 项目，然后导出经过调试签名的 ARM64 APK。Windows 构建脚本需要 MinGW-w64 x86-64 C++ 工具链，会生成两个未签名的可执行文件。分发时请将两者放在一起。

```sh
mkdir -p dist
./linux_bridge/build.sh
./windows_bridge/build.sh
./android_bridge/build-apk.sh
```
