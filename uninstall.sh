#!/bin/bash
# uninstall.sh — Stop LaunchAgent and remove installed files (keeps ~/.config by default)
set -euo pipefail

CONF_FILE="$HOME/.config/ipad-sidecar/config"
LAUNCHD_LABEL="com.local.ipad-sidecar"
if [ -f "$CONF_FILE" ]; then
  # shellcheck disable=SC1090
  source "$CONF_FILE"
fi
LABEL="${LAUNCHD_LABEL:-com.local.ipad-sidecar}"
PLIST="$HOME/Library/LaunchAgents/${LABEL}.plist"
UID_NUM="$(id -u)"

launchctl bootout "gui/$UID_NUM/$LABEL" 2>/dev/null || true
rm -f "$PLIST"
rm -f "$HOME/.local/bin/ipad"
rm -f "$HOME/.local/libexec/sidecar-ctl"
rm -rf "$HOME/.local/var/state/ipad-sidecar.state" "$HOME/.local/var/state/ipad-sidecar.lock"

echo "已卸载 LaunchAgent ($LABEL)、ipad 命令和 sidecar-ctl。"
echo "本地配置 ($CONF_FILE) 与日志已保留；如需彻底清除请手动删除。"
