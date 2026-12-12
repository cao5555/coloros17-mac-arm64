#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/env.sh"

# Launch the base Android 17 ARM64 AVD (HVF + Metal gfxstream)
exec emulator \
  -avd aosp17_base \
  -gpu host \
  -no-snapshot \
  -no-boot-anim \
  -selinux permissive \
  "$@"
