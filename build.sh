#!/usr/bin/env bash
# ==============================================================================
# ColorOS 17 on Apple Silicon (macOS ARM64) - All-in-One Automated Build Script
# All SDKs, images, AVDs, and temp files stay strictly inside this directory.
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# ---- Download URLs ----
JDK_URL="https://api.adoptium.net/v3/binary/latest/21/ga/mac/aarch64/jdk/hotspot/normal/eclipse"
CMDLINE_TOOLS_URL="https://dl.google.com/android/repository/commandlinetools-mac_arm64-16111833_latest.zip"
PLATFORM_TOOLS_URL="https://dl.google.com/android/repository/platform-tools_r37.0.3-darwin.zip"
ANDROID17_SYSIMG_URL="https://dl.google.com/android/repository/sys-img/android/arm64-v8a-37.0_r06.zip"
COLOROS17_GSI_URL="https://downloads.sourceforge.net/project/axisgsiupdates/coloros/ColorOS-17-PLK110-1789230075256-18092026-AxisGSI.zip"

# Built-in replacement APKs (downloaded via CLI into download/apps/)
APP_URLS=(
  "Via.apk|https://res.viayoo.com/v1/via-release-cn.apk"
  "F-Droid.apk|https://f-droid.org/F-Droid.apk"
  "Fossify-Calculator.apk|https://github.com/FossifyOrg/Calculator/releases/download/1.4.0/calculator-10-foss-release.apk"
  "Fossify-Clock.apk|https://github.com/FossifyOrg/Clock/releases/download/1.6.0/clock-10-foss-release.apk"
  "Fossify-Calendar.apk|https://github.com/FossifyOrg/Calendar/releases/download/1.12.2/calendar-25-foss-release.apk"
  "Fossify-Notes.apk|https://github.com/FossifyOrg/Notes/releases/download/1.7.0/notes-13-foss-release.apk"
  "Fossify-File-Manager.apk|https://github.com/FossifyOrg/File-Manager/releases/download/1.6.5/file-manager-17-foss-release.apk"
  "Fossify-Music-Player.apk|https://github.com/FossifyOrg/Music-Player/releases/download/1.8.6/musicplayer-19-foss-release.apk"
)

log() { printf "\n\033[1;34m==>\033[0m %s\n" "$*"; }
die() { printf "\n\033[1;31mERROR:\033[0m %s\n" "$*" >&2; exit 1; }

download_file() {
  local dest="$1"
  local url="$2"
  if [ -s "$dest" ]; then
    echo "  [skip] Already exists: $dest"
    return 0
  fi
  echo "  [curl] $url -> $dest"
  curl -fL -C - --retry 3 --progress-bar -o "${dest}.part" "$url"
  mv "${dest}.part" "$dest"
}

# ---- 1. Prerequisite Checks ----
log "1/8 Checking prerequisites..."
[ "$(uname -s)" = "Darwin" ] || die "This script requires macOS."
[ "$(uname -m)" = "arm64" ] || die "This script requires Apple Silicon (arm64)."

for cmd in python3 curl unzip tar; do
  command -v "$cmd" >/dev/null 2>&1 || die "Missing required command: $cmd"
done

DEBUGFS=""
E2FSCK=""
for dir in /opt/homebrew/opt/e2fsprogs/sbin /usr/local/opt/e2fsprogs/sbin; do
  if [ -x "$dir/debugfs" ] && [ -x "$dir/e2fsck" ]; then
    DEBUGFS="$dir/debugfs"
    E2FSCK="$dir/e2fsck"
    break
  fi
done
if [ -z "$DEBUGFS" ]; then
  if command -v brew >/dev/null 2>&1; then
    log "Installing e2fsprogs via Homebrew (needed for ext4 image patching)..."
    brew install e2fsprogs
    DEBUGFS="/opt/homebrew/opt/e2fsprogs/sbin/debugfs"
    E2FSCK="/opt/homebrew/opt/e2fsprogs/sbin/e2fsck"
  else
    die "e2fsprogs (debugfs/e2fsck) not found. Please install Homebrew and run: brew install e2fsprogs"
  fi
fi

mkdir -p sdk avd android_user tools images/coloros17 download/apps work/patches tmp

# ---- 2. Portable OpenJDK 21 ----
log "2/8 Setting up portable OpenJDK 21 (inside ./tools/jdk)..."
if [ ! -x "tools/jdk/Contents/Home/bin/java" ]; then
  download_file "download/openjdk21.tar.gz" "$JDK_URL"
  rm -rf tools/jdk && mkdir -p tools/jdk
  tar -xzf "download/openjdk21.tar.gz" --strip-components=1 -C tools/jdk
fi

source "$SCRIPT_DIR/env.sh"
java -version

# ---- 3. Android SDK (Command-line Tools, Platform-Tools, Emulator, Android 17 Base Image) ----
log "3/8 Setting up Android SDK & Android 17 ARM64 base image (inside ./sdk)..."
if [ ! -x "sdk/cmdline-tools/latest/bin/sdkmanager" ]; then
  download_file "download/cmdline-tools.zip" "$CMDLINE_TOOLS_URL"
  rm -rf sdk/cmdline-tools && mkdir -p sdk/cmdline-tools
  unzip -q "download/cmdline-tools.zip" -d sdk/cmdline-tools
  mv sdk/cmdline-tools/cmdline-tools sdk/cmdline-tools/latest
fi

if [ ! -x "sdk/platform-tools/adb" ]; then
  download_file "download/platform-tools_r37.0.3-darwin.zip" "$PLATFORM_TOOLS_URL"
  rm -rf sdk/platform-tools
  unzip -q "download/platform-tools_r37.0.3-darwin.zip" -d sdk/
  cat > sdk/platform-tools/package.xml << 'EOF'
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<ns2:repository xmlns:ns2="http://schemas.android.com/repository/android/common/02" xmlns:ns5="http://schemas.android.com/repository/android/generic/02">
  <license id="android-sdk-license" type="text">Android SDK License</license>
  <localPackage path="platform-tools" obsolete="false">
    <type-details xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:type="ns5:genericDetailsType"/>
    <revision><major>37</major><minor>0</minor><micro>3</micro></revision>
    <display-name>Android SDK Platform-Tools</display-name>
    <uses-license ref="android-sdk-license"/>
  </localPackage>
</ns2:repository>
EOF
fi

if [ ! -x "sdk/emulator/emulator" ]; then
  log "Installing Android Emulator via sdkmanager..."
  yes | sdkmanager --licenses >/dev/null || true
  sdkmanager "emulator"
fi

BASE_SYSDIR="sdk/system-images/android-37.0/default/arm64-v8a"
if [ ! -f "$BASE_SYSDIR/system.img" ]; then
  download_file "download/arm64-v8a-37.0_r06.zip" "$ANDROID17_SYSIMG_URL"
  rm -rf "$BASE_SYSDIR" && mkdir -p "sdk/system-images/android-37.0/default"
  unzip -q "download/arm64-v8a-37.0_r06.zip" -d "sdk/system-images/android-37.0/default/"
  cat > "$BASE_SYSDIR/package.xml" << 'EOF'
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<ns2:repository xmlns:ns2="http://schemas.android.com/repository/android/common/02" xmlns:ns5="http://schemas.android.com/repository/android/generic/02" xmlns:ns14="http://schemas.android.com/sdk/android/repo/sys-img2/05">
  <license id="android-sdk-license" type="text">Android SDK License</license>
  <localPackage path="system-images;android-37.0;default;arm64-v8a" obsolete="false">
    <type-details xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:type="ns14:sysImgDetailsType">
      <api-level>37</api-level>
      <extension-level>22</extension-level>
      <base-extension>true</base-extension>
      <tag><id>default</id><display>Default Android System Image</display></tag>
      <abi>arm64-v8a</abi>
    </type-details>
    <revision><major>6</major></revision>
    <display-name>ARM 64 v8a System Image</display-name>
    <uses-license ref="android-sdk-license"/>
  </localPackage>
</ns2:repository>
EOF
fi

# ---- 4. Download ColorOS 17 GSI ----
log "4/8 Downloading & extracting ColorOS 17 GSI (~3.1 GB)..."
COLOROS_ZIP="download/ColorOS-17-PLK110-1789230075256-18092026-AxisGSI.zip"
download_file "$COLOROS_ZIP" "$COLOROS17_GSI_URL"

if [ ! -f "images/coloros17/system.img" ]; then
  unzip -o "$COLOROS_ZIP" -d images/coloros17/
fi

# ---- 5. Download Built-in Replacement APKs via CLI ----
log "5/8 Downloading built-in replacement APKs via CLI..."
if [ "${SKIP_APPS:-0}" != "1" ]; then
  for entry in "${APP_URLS[@]}"; do
    fname="${entry%%|*}"
    url="${entry#*|}"
    download_file "download/apps/$fname" "$url" || echo "  [warn] Failed to download $fname (can retry later)"
  done
else
  echo "  [skip] SKIP_APPS=1 set"
fi

# ---- 6. Extract 64-bit mediaextractor & Patch QPerformance.jar ----
log "6/8 Preparing 64-bit mediaextractor and patching QPerformance.jar..."
if [ ! -f "work/patches/mediaextractor64" ]; then
  python3 -c '
import struct
with open("sdk/system-images/android-37.0/default/arm64-v8a/system.img", "rb") as f:
    super_off = 4096 * 512
    f.seek(super_off + 4096 * 3)
    hdr = f.read(128)
    descs = [struct.unpack("<III", hdr[80+i*12:80+(i+1)*12]) for i in range(4)]
    tables = f.read(struct.unpack("<I", hdr[44:48])[0])
    poff, pnum, pesz = descs[0]
    eoff, enum, eesz = descs[1]
    for i in range(pnum):
        p = tables[poff+i*pesz:poff+(i+1)*pesz]
        if p[:36].split(b"\x00",1)[0].decode() == "system":
            _, fext, _, _ = struct.unpack("<IIII", p[36:52])
            nsect, _, tdata, _ = struct.unpack("<QIQI", tables[eoff+fext*eesz:eoff+(fext+1)*eesz][:24])
            f.seek(super_off + tdata * 512)
            with open("work/base_system.img", "wb") as out:
                rem = nsect * 512
                while rem > 0:
                    c = f.read(min(16*1024*1024, rem))
                    out.write(c); rem -= len(c)
            break
'
  "$DEBUGFS" -R "dump /system/bin/mediaextractor work/patches/mediaextractor64" work/base_system.img
  rm -f work/base_system.img
fi

"$DEBUGFS" -R "dump /system/framework/QPerformance.jar work/QPerformance.jar" images/coloros17/system.img
python3 patch_qperformance_dex.py work/QPerformance.jar work/patches/QPerformance.jar

# ---- 7. Apply Release Patches to ColorOS 17 system.img (No Apple M6 CPU override) ----
log "7/8 Applying persistent release patches to images/coloros17/system.img..."
"$DEBUGFS" -R "dump /system/build.prop work/patches/system.build.prop" images/coloros17/system.img
python3 -c '
p = "work/patches/system.build.prop"
lines = [l for l in open(p).read().splitlines() if not l.startswith("persist.sys.sf.disable_blurs=")]
lines.append("persist.sys.sf.disable_blurs=1")
open(p, "w").write("\n".join(lines) + "\n")
'

"$DEBUGFS" -w images/coloros17/system.img << 'EOF'
rm /system/etc/permissions/android.hardware.ethernet.xml
write patches/android.hardware.ethernet.xml /system/etc/permissions/android.hardware.ethernet.xml
sif /system/etc/permissions/android.hardware.ethernet.xml mode 0100644
sif /system/etc/permissions/android.hardware.ethernet.xml uid 0
sif /system/etc/permissions/android.hardware.ethernet.xml gid 0

rm /system/etc/init/coloros_emu_fix.rc
write patches/coloros_emu_fix.rc /system/etc/init/coloros_emu_fix.rc
sif /system/etc/init/coloros_emu_fix.rc mode 0100644
sif /system/etc/init/coloros_emu_fix.rc uid 0
sif /system/etc/init/coloros_emu_fix.rc gid 0

rm /system/build.prop
write work/patches/system.build.prop /system/build.prop
sif /system/build.prop mode 0100644
sif /system/build.prop uid 0
sif /system/build.prop gid 0

rm /system/bin/mediaextractor
write work/patches/mediaextractor64 /system/bin/mediaextractor
sif /system/bin/mediaextractor mode 0100755
sif /system/bin/mediaextractor uid 0
sif /system/bin/mediaextractor gid 2000
ea_set /system/bin/mediaextractor security.selinux u:object_r:mediaextractor_exec:s0\000

rm /system/bin/mediaserver
symlink /system/bin/mediaserver /system/bin/mediaserver64

rm /system/framework/QPerformance.jar
rm /system/framework/QPerformance.jar.fsv_meta
write work/patches/QPerformance.jar /system/framework/QPerformance.jar
sif /system/framework/QPerformance.jar mode 0100644
sif /system/framework/QPerformance.jar uid 0
sif /system/framework/QPerformance.jar gid 0

rm /system/framework/boot-QPerformance.vdex
rm /system/framework/boot-QPerformance.vdex.fsv_meta
rm /system/framework/arm/boot-QPerformance.art
rm /system/framework/arm/boot-QPerformance.art.fsv_meta
rm /system/framework/arm/boot-QPerformance.oat
rm /system/framework/arm/boot-QPerformance.oat.fsv_meta
rm /system/framework/arm/boot-QPerformance.vdex
rm /system/framework/arm/boot-QPerformance.vdex.fsv_meta
rm /system/framework/arm64/boot-QPerformance.art
rm /system/framework/arm64/boot-QPerformance.art.fsv_meta
rm /system/framework/arm64/boot-QPerformance.oat
rm /system/framework/arm64/boot-QPerformance.oat.fsv_meta
rm /system/framework/arm64/boot-QPerformance.vdex
rm /system/framework/arm64/boot-QPerformance.vdex.fsv_meta
rm /system/framework/oplus/arm64/boot-QPerformance.art
rm /system/framework/oplus/arm64/boot-QPerformance.art.fsv_meta
rm /system/framework/oplus/arm64/boot-QPerformance.oat
rm /system/framework/oplus/arm64/boot-QPerformance.oat.fsv_meta
rm /system/framework/oplus/arm64/boot-QPerformance.vdex
rm /system/framework/oplus/arm64/boot-QPerformance.vdex.fsv_meta
EOF

"$E2FSCK" -fy images/coloros17/system.img || true

# ---- 8. Build GPT super + disabled vbmeta & Create AVD ----
log "8/8 Packing GPT super image and configuring AVD..."
python3 build_coloros17_img.py

mkdir -p sdk/system-images/coloros-17/default
ln -sfn "$SCRIPT_DIR/images/coloros17_sysdir" sdk/system-images/coloros-17/default/arm64-v8a

HOST_CORES=$(sysctl -n hw.ncpu)
VM_CORES=$(( HOST_CORES > 8 ? 8 : (HOST_CORES > 4 ? HOST_CORES - 2 : 4) ))
HOST_RAM_GB=$(( $(sysctl -n hw.memsize) / 1024 / 1024 / 1024 ))
VM_RAM_MB=$(( HOST_RAM_GB >= 16 ? 8192 : 6144 ))

mkdir -p avd/coloros17_test.avd
cat > avd/coloros17_test.ini << EOF
avd.ini.encoding=UTF-8
path=$SCRIPT_DIR/avd/coloros17_test.avd
path.rel=avd/coloros17_test.avd
target=android-37.0
EOF

cat > avd/coloros17_test.avd/config.ini << EOF
AvdId=coloros17_test
abi.type=arm64-v8a
avd.ini.displayname=ColorOS 17 (Apple Silicon)
avd.ini.encoding=UTF-8
disk.dataPartition.size=32G
fastboot.chosenSnapshotFile=
fastboot.forceChosenSnapshotBoot=no
fastboot.forceColdBoot=yes
fastboot.forceFastBoot=no
hw.accelerometer=yes
hw.arc=false
hw.audioInput=no
hw.audioOutput=yes
hw.battery=yes
hw.camera.back=none
hw.camera.front=none
hw.cpu.arch=arm64
hw.cpu.ncore=$VM_CORES
hw.dPad=no
hw.device.name=pixel_7
hw.gps=yes
hw.gpu.enabled=yes
hw.gpu.mode=host
hw.initialOrientation=Portrait
hw.keyboard=yes
hw.lcd.density=420
hw.lcd.height=2400
hw.lcd.width=1080
hw.mainKeys=no
hw.ramSize=$VM_RAM_MB
hw.sdCard=yes
hw.sensors.orientation=yes
hw.sensors.proximity=yes
hw.trackBall=no
image.sysdir.1=system-images/coloros-17/default/arm64-v8a/
runtime.network.latency=none
runtime.network.speed=full
showDeviceFrame=no
skin.dynamic=yes
tag.display=Default Android System Image
tag.id=default
vm.heapSize=512
EOF

chmod +x env.sh start_coloros17.sh post_boot_setup.sh build.sh

log "Build complete! (${VM_CORES} vCPUs, ${VM_RAM_MB} MB RAM)"
echo "Next steps:"
echo "  1. Start VM:          ./start_coloros17.sh"
echo "  2. In a 2nd terminal: ./post_boot_setup.sh   (restores wallpaper, enables OTA, installs built-in APKs)"
