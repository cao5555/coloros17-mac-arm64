# ColorOS 17 on Apple Silicon (macOS ARM64)

在 Apple Silicon Mac（M 系列芯片）上，基于 **Android Emulator（QEMU + macOS HVF + `gfxstream` Metal GPU 硬件加速）** 与 **Android 17 ARM64 底座**，一键构建并流畅运行 **ColorOS 17（`V17.0.0`）** 虚拟机。

所有 SDK、JDK、镜像与虚拟磁盘默认**100% 落在项目所在目录**（推荐直接放在外置 APFS 固态硬盘中运行，**零占用内置 SSD**）。

---

## 核心特性

- **Apple Silicon Metal GPU 硬件加速**：直通 macOS Metal（`gfxstream` + OpenGL ES / Vulkan），无指令集转译，高帧率流畅渲染。
- **零侵入内置盘**：通过 `env.sh` 将 `ANDROID_HOME`、`ANDROID_AVD_HOME`、`ANDROID_USER_HOME`、`TMPDIR` 与便携版 OpenJDK 21 全部隔离在项目目录下。
- **「关于本机」与「系统更新」始终可正常打开**：
  - 替换 32 位 `mediaextractor` / `mediaserver` 为 64 位原生 ARM64 版本（解决 Apple Silicon 不支持 AArch32 导致的 `MediaPlayer` 卡死与关于本机 ANR）。
  - 自动启用 `com.oplus.ota`，系统更新页面与关于本机卡片均可秒开。
  - 发布版保持系统默认处理器识别（不包含硬编码的 `Apple M6` 覆盖）。
- **稳定无崩溃**：
  - 注入 `android.hardware.ethernet.xml`，修复 `OplusJPSbTetherManager` 开机空指针导致的 `system_server` 重启循环。
  - 二进制修补 `QPerformance.jar` 中 17 个高通私有 `native_perf_*` JNI 方法，彻底消除非高通平台的 `UnsatisfiedLinkError`。
- **蓝牙驱动修复**：自动停用冲突的 `bt_vhci_forwarder` 并将 `/dev/hvc5` 映射到 VirtIO 蓝牙端口 `/dev/vport8p3`，蓝牙开关可正常开启。
- **壁纸与内置应用补齐**：禁用崩溃的 3D 视频动态壁纸以恢复官方 ColorOS 17 高清静态壁纸；脚本自动通过 CLI 下载并批量安装精简掉的常用内置应用（Via 浏览器、F-Droid、Fossify 计算器/时钟/日历/便签/文件管理/音乐播放器）。

---

## 前置环境要求

- **设备**：Apple Silicon Mac（M1 / M2 / M3 / M4 / M5 / M6 等 `arm64` 架构）
- **系统**：macOS（已启用 Hypervisor.framework 与 Metal）
- **磁盘空间**：建议 **30 GB 以上** 可用空间，强烈推荐使用 **APFS 格式的外置 SSD**（不支持 FAT32；exFAT 不支持稀疏镜像与软链接，不推荐）
- **依赖工具**：
  - `Homebrew`（用于安装 `e2fsprogs`）
  - `e2fsprogs`（提供 `debugfs` 与 `e2fsck`，`build.sh` 会自动检测或通过 `brew install e2fsprogs` 安装）
  - macOS 自带的 `python3`、`curl`、`unzip`、`tar`
- **网络**：需能访问 Google SDK 仓库、Adoptium、SourceForge 与 GitHub Releases（如需代理，运行前设置 `export HTTP_PROXY=... HTTPS_PROXY=...` 即可）

---

## 实测本机机型

本项目已在以下真实环境中完整跑通并验证通过：

| 项目 | 配置 |
| :--- | :--- |
| **测试机型** | Mac mini（`Mac18,5`，Apple M6，12 核 CPU） |
| **本机内存** | 16 GB 统一内存 |
| **宿主系统** | macOS 27.3（arm64） |
| **存储介质** | 外置 APFS SSD（1 TB） |
| **虚拟分配** | 8 vCPU / 8 GB RAM / 32 GB 虚拟数据盘 / 1080×2400 @ 420 dpi |

---

## 快速开始

### 1. 克隆仓库（建议放在外置 APFS 盘目录）

```bash
git clone https://github.com/cao5555/coloros17-mac-arm64.git
cd coloros17-mac-arm64
```

### 2. 一键下载、打补丁并构建镜像

```bash
chmod +x build.sh
./build.sh
```

`build.sh` 会自动完成：
1. 下载便携版 OpenJDK 21、Android Command-line Tools、Platform-Tools、Emulator 与 Android 17 ARM64 底座镜像到 `./sdk/` 与 `./tools/`；
2. 下载 ColorOS 17 GSI（AxisGSI `PLK110`）以及 8 个内置替代应用 APK 到 `./download/`；
3. 自动注入 `android.hardware.ethernet.xml`、`coloros_emu_fix.rc`、64 位 `mediaextractor`（含 SELinux 标签）、`mediaserver64` 软链，并对 `QPerformance.jar` 进行字节码修补；
4. 重新封装禁用校验的 `vbmeta` + 扩容版 GPT `super` 动态分区镜像，并生成 AVD 配置。

> 提示：如果只想构建系统镜像、跳过内置 APK 下载，可使用 `SKIP_APPS=1 ./build.sh`。

### 3. 启动 ColorOS 17 虚拟机

```bash
./start_coloros17.sh
```

### 4. 首次开机初始化（恢复壁纸 + 启用系统更新 + 批量安装内置应用）

等待虚拟机进入锁屏/桌面后，在另一个终端窗口执行一次：

```bash
./post_boot_setup.sh
```

---

## 技术原理与补丁一览

| 文件 | 作用 |
| :--- | :--- |
| [build.sh](build.sh) | 全自动下载依赖、拆包修补、生成 GPT `super` 与 AVD 的主入口脚本 |
| [env.sh](env.sh) | 将全部 Android SDK / AVD / JDK / 临时目录锁死在当前目录（外置盘友好） |
| [build_coloros17_img.py](build_coloros17_img.py) | 纯 Python 生成禁用 AVB 校验的 `vbmeta` 与包含 `system` + `system_dlkm` + `vendor` 的 GPT `super` 镜像 |
| [patch_qperformance_dex.py](patch_qperformance_dex.py) | 纯 Python 二进制修补 `QPerformance.jar` 的 DEX 字节码，将 17 个 `native_perf_*` 转为安全空实现 |
| [patches/android.hardware.ethernet.xml](patches/android.hardware.ethernet.xml) | 声明以太网特性，修复 `OplusJPSbTetherManager` 空指针崩溃 |
| [patches/coloros_emu_fix.rc](patches/coloros_emu_fix.rc) | 开机自动修复蓝牙串口、拉起 64 位 `media64`、停用无效相机 HAL 与实时模糊 |
| [start_coloros17.sh](start_coloros17.sh) | 启动外置盘 ColorOS 17 虚拟机（HVF + Metal + `-no-boot-anim`） |
| [post_boot_setup.sh](post_boot_setup.sh) | 首次开机后恢复官方静态壁纸、启用 `com.oplus.ota`、调优流畅度并安装内置 APK |

---

## 已知限制

- **相机与麦克风**：默认禁用（`hw.camera.*=none`、`hw.audioInput=no`）。
- **物理蓝牙设备**：目前驱动的是模拟器虚拟蓝牙控制器（RootCanal），蓝牙开关与协议栈均可正常开启；受 macOS 限制无法直接独占透传 Mac 内置蓝牙芯片，如需连接真实物理蓝牙耳机/手柄需外接 USB 蓝牙适配器做 QEMU USB 直通。
- **强风控应用**：部分依赖硬件级 TEE / StrongBox 或严格反作弊检测的金融/大型手游可能提示环境异常。

---

## 致谢与声明

- ColorOS 17 GSI 移植镜像来自开源社区 **Axis GSI Updates**，仅用于学习与技术研究。
- 本项目与 OPPO / OnePlus / Google 无官方关联。

---

> *Built with Antigravity (Gemini 4 Neon)*
