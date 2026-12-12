# ColorOS 17 on Apple Silicon (macOS ARM64)

Build and run **ColorOS 17 (`V17.0.0`, Android 17)** smoothly on Apple Silicon Macs (M-series) using **Android Emulator (QEMU + macOS Hypervisor.framework + `gfxstream` Metal GPU acceleration)** with an **Android 17 ARM64 base**.

All SDKs, portable OpenJDK, system images, and virtual disks stay **100% inside the project directory** (recommended on an external APFS SSD — **zero internal SSD usage**).

---

## Features

- **Native Apple Silicon Metal GPU Acceleration**: Hardware-accelerated OpenGL ES / Vulkan via `gfxstream` → Metal, running native ARM64 with zero binary translation.
- **Zero Internal SSD Footprint**: `env.sh` isolates `ANDROID_HOME`, `ANDROID_AVD_HOME`, `ANDROID_USER_HOME`, `TMPDIR`, and portable OpenJDK 21 strictly inside the workspace directory.
- **Working "About Device" & "Software Update" Pages**:
  - Replaces 32-bit `mediaextractor` / `mediaserver` with native 64-bit ARM64 binaries (fixes `MediaPlayer` hangs and About Device ANRs on 64-bit-only Apple Silicon).
  - Automatically enables `com.oplus.ota` so Software Update and About Device always open cleanly.
  - Release builds keep default processor reporting (no hardcoded custom CPU name override).
- **Crash-Free Stability**:
  - Injects `android.hardware.ethernet.xml` to prevent the `OplusJPSbTetherManager` `NullPointerException` bootloop in `system_server`.
  - Binary-patches all 17 Qualcomm-proprietary `native_perf_*` JNI methods in `QPerformance.jar` into safe Dalvik no-ops, eliminating `UnsatisfiedLinkError` crashes on non-Qualcomm hardware.
- **Bluetooth Fix**: Stops the conflicting `bt_vhci_forwarder` and maps `/dev/hvc5` to the VirtIO Bluetooth port `/dev/vport8p3`, allowing Bluetooth to toggle on cleanly.
- **Official Wallpaper & Built-in App Suite**: Disables the crashing 3D live wallpaper to restore the official static ColorOS 17 wallpaper, and automatically downloads & installs essential replacement apps via CLI (Via Browser, F-Droid, and Fossify Calculator / Clock / Calendar / Notes / File Manager / Music Player).

---

## Prerequisites

- **Hardware**: Apple Silicon Mac (M1 / M2 / M3 / M4 / M5 / M6, `arm64`)
- **OS**: macOS with Hypervisor.framework and Metal
- **Storage**: **30 GB+ free space** (an external **APFS** SSD is strongly recommended; FAT32 is unsupported and exFAT lacks sparse image / symlink support)
- **Tools**:
  - `Homebrew` (used to install `e2fsprogs`)
  - `e2fsprogs` (`debugfs` and `e2fsck`; `build.sh` auto-detects or installs via `brew install e2fsprogs`)
  - Built-in macOS `python3`, `curl`, `unzip`, `tar`
- **Network**: Access to Google Android SDK repository, Adoptium, SourceForge, and GitHub Releases (set `HTTP_PROXY` / `HTTPS_PROXY` if needed)

---

## Tested Host Machine

Verified end-to-end on the following hardware:

| Component | Specification |
| :--- | :--- |
| **Host Model** | Mac mini (`Mac18,5`, Apple M6, 12-core CPU) |
| **Host RAM** | 16 GB Unified Memory |
| **Host OS** | macOS 27.3 (`arm64`) |
| **Storage** | External APFS SSD (1 TB) |
| **VM Allocation** | 8 vCPUs / 8 GB RAM / 32 GB virtual userdata / 1080×2400 @ 420 dpi |

---

## Quick Start

### 1. Clone the repository (recommended on an external APFS SSD)

```bash
git clone https://github.com/cao5555/coloros17-mac-arm64.git
cd coloros17-mac-arm64
```

### 2. Download, patch, and build the ColorOS 17 image

```bash
chmod +x build.sh
./build.sh
```

`build.sh` automatically:
1. Downloads portable OpenJDK 21, Android Command-line Tools, Platform-Tools, Android Emulator, and the Android 17 ARM64 base image into `./sdk/` and `./tools/`.
2. Downloads the ColorOS 17 GSI (AxisGSI `PLK110`) and 8 built-in replacement APKs into `./download/`.
3. Applies persistent patches (`android.hardware.ethernet.xml`, `coloros_emu_fix.rc`, 64-bit `mediaextractor` with SELinux context, `mediaserver64` symlink, and binary-patched `QPerformance.jar`).
4. Repacks a disabled-AVB `vbmeta` and expanded GPT `super` dynamic partition image, and generates the AVD configuration.

> Tip: Set `SKIP_APPS=1 ./build.sh` to skip downloading the built-in replacement APKs.

### 3. Launch the ColorOS 17 VM

```bash
./start_coloros17.sh
```

### 4. First-boot setup (restore wallpaper, enable OTA, install built-in APKs)

Once ColorOS 17 boots to the lock screen / home screen, run in a second terminal:

```bash
./post_boot_setup.sh
```

---

## Architecture & Files

| File | Description |
| :--- | :--- |
| [build.sh](build.sh) | End-to-end CLI downloader, image patcher, super builder, and AVD configurator |
| [env.sh](env.sh) | Isolates Android SDK, AVD, portable JDK, and temp directories inside the workspace |
| [build_coloros17_img.py](build_coloros17_img.py) | Pure-Python builder for disabled `vbmeta` and GPT `super` (`system` + `system_dlkm` + `vendor`) |
| [patch_qperformance_dex.py](patch_qperformance_dex.py) | Pure-Python DEX binary patcher replacing 17 `native_perf_*` JNI methods with safe no-ops |
| [patches/android.hardware.ethernet.xml](patches/android.hardware.ethernet.xml) | Declares Ethernet feature to fix the `OplusJPSbTetherManager` boot crash |
| [patches/coloros_emu_fix.rc](patches/coloros_emu_fix.rc) | Init script fixing Bluetooth UART, 64-bit `media64`, broken camera HAL spam, and blurs |
| [start_coloros17.sh](start_coloros17.sh) | Launches the ColorOS 17 AVD with HVF + Metal `gfxstream` and `-no-boot-anim` |
| [post_boot_setup.sh](post_boot_setup.sh) | Post-boot script restoring static wallpaper, enabling `com.oplus.ota`, and installing APKs |

---

## Known Limitations

- **Camera & Microphone**: Disabled by default (`hw.camera.*=none`, `hw.audioInput=no`).
- **Physical Bluetooth Peripherals**: Uses Android Emulator's virtual RootCanal Bluetooth controller (Bluetooth toggle, stack, and app permissions work). macOS does not allow exclusive passthrough of the built-in Apple Bluetooth chip; connecting physical Bluetooth devices requires an external USB Bluetooth dongle with QEMU USB passthrough.
- **Strict Integrity / Anti-Cheat Apps**: Banking apps or games requiring hardware-backed TEE / StrongBox attestation or strict emulator detection may refuse to run.

---

## Credits & Disclaimer

- ColorOS 17 GSI image is sourced from the community **Axis GSI Updates** project, for educational and research purposes only.
- Not affiliated with OPPO, OnePlus, or Google.

---

> *Built with Antigravity (Gemini 4 Neon)*
