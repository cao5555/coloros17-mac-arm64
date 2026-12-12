#!/usr/bin/env bash
# Run this once after ColorOS 17 finishes booting to:
# 1. Restore official static ColorOS 17 wallpaper (disables crashing 3D live wallpaper)
# 2. Ensure System Update (com.oplus.ota) is enabled and openable
# 3. Disable Qualcomm-only workloadclassifier
# 4. Apply smoothness & display tweaks
# 5. Batch-install built-in replacement APKs from ./download/apps/
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/env.sh"

echo "==> Waiting for ColorOS 17 VM via adb..."
adb wait-for-device
adb shell '
for i in $(seq 1 60); do
  if [ "$(getprop sys.boot_completed)" = "1" ]; then break; fi
  sleep 1
done
'

echo "==> Applying user-space fixes (Wallpaper, OTA, Smoothness)..."
adb shell '
pm disable com.android.wallpaper.livepicker/com.android.wallpaper.livepicker.service.video.op.Infiniti1VideoWallpaper 2>/dev/null || true
pm disable-user --user 0 com.android.wallpaper.livepicker 2>/dev/null || true
pm disable-user --user 0 com.qualcomm.qti.workloadclassifier 2>/dev/null || true
pm enable com.oplus.ota 2>/dev/null || true
pm enable com.oplus.ota/com.oplus.otaui.activity.EntryActivity 2>/dev/null || true
wm disable-blur 1
settings put global window_animation_scale 0.75
settings put global transition_animation_scale 0.75
settings put global animator_duration_scale 0.75
settings put system screen_off_timeout 1800000
cmd bluetooth_manager enable 2>/dev/null || true
'

echo "==> Installing built-in replacement APKs from download/apps/..."
shopt -s nullglob
APKS=("$SCRIPT_DIR"/download/apps/*.apk)
if [ ${#APKS[@]} -eq 0 ]; then
  echo "  [info] No APKs found in download/apps/. Run ./build.sh first or place APKs there."
else
  for apk in "${APKS[@]}"; do
    echo "  [install] $(basename "$apk")"
    adb install -r "$apk" || echo "  [warn] Failed to install $(basename "$apk")"
  done
fi

echo "==> Done! ColorOS 17 is ready to use."
