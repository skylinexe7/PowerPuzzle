#!/bin/bash
# PowerPuzzle：首次授权安装脚本
# 只做两件事：安装一个固定的本地特权助手 + 写入一条精确到该助手的 sudoers 白名单。
set -euo pipefail
umask 077

if [[ "$(id -u)" -ne 0 ]]; then
    echo "必须以管理员权限运行" >&2
    exit 2
fi

USER_NAME="${1:-}"
SRC_HELPER="${2:-}"
DEST_DIR="/Library/PrivilegedHelperTools"
DEST="$DEST_DIR/com.powerpuzzle.helper"
SUDOERS="/etc/sudoers.d/powerpuzzle"

if [[ ! "$USER_NAME" =~ ^[A-Za-z0-9._-]+$ ]]; then
    echo "用户名不合法" >&2
    exit 2
fi
if [[ ! -x "$SRC_HELPER" ]]; then
    echo "内置权限组件不存在或不可执行" >&2
    exit 2
fi
if [[ -L "$DEST_DIR" || -L "$DEST" || -L "$SUDOERS" ]]; then
    echo "拒绝覆盖符号链接" >&2
    exit 2
fi

# 只允许 root 拥有的真实目录；已存在时绝不修改系统目录的属主或权限。
if [[ ! -d "$DEST_DIR" ]]; then
    install -d -o root -g wheel -m 0755 "$DEST_DIR"
fi
if [[ "$(stat -f '%Su:%Sg' "$DEST_DIR")" != "root:wheel" ]]; then
    echo "权限组件目录归属异常" >&2
    exit 2
fi
if [[ -L /etc/sudoers.d || ! -d /etc/sudoers.d ]]; then
    echo "sudoers 包含目录异常" >&2
    exit 2
fi
if [[ "$(stat -f '%Su:%Sg' /etc/sudoers.d)" != "root:wheel" ]]; then
    echo "sudoers 包含目录归属异常" >&2
    exit 2
fi

# 先用 visudo 校验待替换的 sudoers 文件，通过后才更新。
TMP_SUDOERS="$(mktemp "/tmp/powerpuzzle-sudoers.XXXXXX")"
trap 'rm -f "$TMP_SUDOERS"' EXIT

cat > "$TMP_SUDOERS" <<EOF
# Managed by PowerPuzzle. Do not edit manually.
# Only the fixed helper entry below (no arguments) may run as root.
# The helper validates requests and only produces fixed pmset arguments plus bounded SMC fan writes.
$USER_NAME ALL=(root) NOPASSWD: $DEST
EOF

chown root:wheel "$TMP_SUDOERS"
chmod 0440 "$TMP_SUDOERS"
/usr/sbin/visudo -cf "$TMP_SUDOERS" >/dev/null

# 安装助手（root:wheel，0755）
install -o root -g wheel -m 0755 "$SRC_HELPER" "$DEST"

# 安装白名单（root:wheel，0440）
install -o root -g wheel -m 0440 "$TMP_SUDOERS" "$SUDOERS"

# 自检：助手必须能以 root 身份正常响应固定 ping 请求。
PING='{"op":"ping"}'
RESULT="$(printf '%s' "$PING" | "$DEST")" || {
    echo "权限组件自检失败" >&2
    exit 1
}
if [[ "$RESULT" != *'"ok":true'* ]]; then
    echo "权限组件自检返回异常" >&2
    exit 1
fi
echo "PowerPuzzle 权限组件已安装"
