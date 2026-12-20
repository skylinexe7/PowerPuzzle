#!/bin/bash
# PowerPuzzle：移除本地特权助手与 sudoers 白名单（需要管理员权限）。
set -euo pipefail

if [[ "$(id -u)" -ne 0 ]]; then
    echo "必须以管理员权限运行" >&2
    exit 2
fi

rm -f "/etc/sudoers.d/powerpuzzle"
rm -f "/Library/PrivilegedHelperTools/com.powerpuzzle.helper"
echo "PowerPuzzle 本地权限组件已移除"
