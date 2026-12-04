#!/bin/bash
# install.sh — Build sidecar-ctl, install `ipad` CLI, and register LaunchAgent
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
BIN_DIR="$HOME/.local/bin"
LIBEXEC_DIR="$HOME/.local/libexec"
CONF_DIR="$HOME/.config/ipad-sidecar"
CONF_FILE="$CONF_DIR/config"
STATE_DIR="$HOME/.local/var/state"
LOG_DIR="$HOME/.local/var/log"
LAUNCH_DIR="$HOME/Library/LaunchAgents"

if [ "$(uname -s)" != "Darwin" ]; then
  echo "仅支持 macOS。" >&2
  exit 1
fi

if ! command -v clang >/dev/null 2>&1; then
  echo "未找到 clang，请先运行 xcode-select --install。" >&2
  exit 1
fi

mkdir -p "$BIN_DIR" "$LIBEXEC_DIR" "$CONF_DIR" "$STATE_DIR" "$LOG_DIR" "$LAUNCH_DIR"

echo "[1/4] 编译 sidecar-ctl..."
clang -O2 -Wall -Wextra -fobjc-arc \
  -framework Foundation \
  -framework CoreGraphics \
  -F/System/Library/PrivateFrameworks -framework SidecarCore \
  -o "$LIBEXEC_DIR/sidecar-ctl" \
  "$REPO_DIR/src/sidecar-ctl.m"

echo "[2/4] 安装 ipad 命令到 $BIN_DIR/ipad..."
cp "$REPO_DIR/bin/ipad" "$BIN_DIR/ipad"
chmod +x "$BIN_DIR/ipad"

echo "[3/4] 初始化配置 $CONF_FILE..."
if [ ! -f "$CONF_FILE" ]; then
  cp "$REPO_DIR/config.example" "$CONF_FILE"
  echo "已生成默认配置，正在登记当前路由器网关 MAC..."
  "$BIN_DIR/ipad" home add || true
else
  echo "检测到已有配置，保持不变。"
fi

LAUNCHD_LABEL="com.local.ipad-sidecar"
AUTO_ENABLED="1"
# shellcheck disable=SC1090
source "$CONF_FILE"
LABEL="${LAUNCHD_LABEL:-com.local.ipad-sidecar}"
PLIST="$LAUNCH_DIR/${LABEL}.plist"

echo "[4/4] 安装并加载 LaunchAgent ($LABEL)..."
sed \
  -e "s|__HOME__|$HOME|g" \
  -e "s|__LABEL__|$LABEL|g" \
  "$REPO_DIR/launchd/com.local.ipad-sidecar.plist.template" >"$PLIST"
plutil -lint "$PLIST" >/dev/null

UID_NUM="$(id -u)"
launchctl bootout "gui/$UID_NUM/$LABEL" 2>/dev/null || true
if [ "${AUTO_ENABLED:-1}" = "1" ]; then
  launchctl bootstrap "gui/$UID_NUM" "$PLIST"
  launchctl kickstart -k "gui/$UID_NUM/$LABEL" || true
fi

echo
echo "安装完成。确保 $BIN_DIR 在你的 PATH 中，然后运行："
echo "  ipad status"
echo "  ipad"
