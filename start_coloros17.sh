#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/env.sh"

# Launch the patched ColorOS 17 ARM64 AVD (HVF + Metal gfxstream)
exec emulator \
  -avd coloros17_test \
  -gpu host \
  -no-snapshot \
  -no-boot-anim \
  -selinux permissive \
  "$@"
