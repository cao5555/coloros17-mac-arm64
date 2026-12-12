#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/env.sh"

# 启动外置盘上的 ColorOS 17 优化版虚拟机（HVF + Metal gfxstream，跳过卡住的开机动画）
exec emulator \
  -avd coloros17_test \
  -gpu host \
  -no-snapshot \
  -no-boot-anim \
  -selinux permissive \
  "$@"
