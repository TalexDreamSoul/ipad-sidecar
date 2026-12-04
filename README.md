# ipad-sidecar

面向 macOS 的命令行随航（Sidecar）连接工具。它会在 iPad 广播 `WiFiP2P` 标志后再发起无线连接，并支持在家里网络下自动连入。

## 背景

在 macOS 上通过控制中心连接 iPad 随航时，常会遇到瞬间失败的报错：`SidecarErrorDomain Code=-203 ("SidecarErrorDeviceWiFiNotEnabled")`。

iPad 锁屏或刚亮屏的前 4 s～5 s 内，蓝牙广播里还没有带上 `WiFiP2P` 标志位。即使 iPad 的 Wi-Fi 开着，Mac 本地的 `SidecarRelay` 也会在 20 ms 内拒绝连接并弹出错误提示。

本工具直接读取 `SidecarCore.framework` 里设备的实时状态位（`0x200` 对应 `WiFiP2P`），确认就绪后再发起连接，避免误报弹窗和反复重试。

## 核心机制

- 按网关 MAC 判断是否在家：新版 macOS 对命令行隐藏了 Wi-Fi 名称（SSID，显示为 `<redacted>`）。本工具改读默认路由器的 ARP MAC 地址并与本地配置比对，无需定位权限；开启代理 TUN 或 VPN 时，会回退读取 `en0` 的 DHCP 路由。
- 不弹 `-203` 假报错：后台每 20 s 巡检一次，单次耗时约 0.1 s。只有 Mac 未锁屏、未息屏、处于家里网络且 iPad 已广播 `WiFiP2P` 时才发起连接。
- 尊重手动断开：执行 `ipad off`，或在 Mac 和 iPad 都亮屏时手动断开随航，后台会暂停自动重连，直到下次 Mac 锁屏解锁、离开再回家，或手动执行 `ipad` 时才恢复。

## 环境要求

- macOS（依赖私有框架 `SidecarCore.framework`，已在 macOS 27.0 实测通过；后续系统版本若调整私有接口，需要同步适配）
- Xcode Command Line Tools（用于编译 `src/sidecar-ctl.m`，可运行 `xcode-select --install` 安装）
- Mac 与 iPad 登录同一 Apple ID，且蓝牙与 Wi-Fi 已开启

## 安装与配置

在连接家里网络时克隆仓库并执行安装脚本：

```bash
git clone https://github.com/TalexDreamSoul/ipad-sidecar.git
cd ipad-sidecar
./install.sh
```

`install.sh` 会依次完成四步：

1. 编译 `src/sidecar-ctl.m` 并安装到 `~/.local/libexec/sidecar-ctl`。
2. 安装命令行脚本到 `~/.local/bin/ipad`。
3. 生成本地配置文件 `~/.config/ipad-sidecar/config`，将当前路由器网关 MAC 写入 `HOME_GATEWAY_MACS`。
4. 渲染并加载 LaunchAgent（默认标签 `com.local.ipad-sidecar`）。

请确认 `~/.local/bin` 已加入 `PATH`。个人设备 UUID 和路由器 MAC 只保存在本机 `~/.config/ipad-sidecar/config`，不会提交到仓库。

## 常用命令

```bash
ipad                # 连接 iPad；若 WiFiP2P 未就绪，自动等待最多 25 s
ipad --wait 40      # 自定义等待超时时间（单位：秒）
ipad --force        # 跳过 WiFiP2P 检查直接尝试连接（如 USB 有线场景）
ipad off            # 断开连接，并暂挂后台自动重连
ipad status         # 查看在家状态、iPad 就绪标志、连接状态与后台服务
ipad auto on|off    # 开启或关闭在家自动连入
ipad home           # 查看已登记的家里路由器 MAC 与当前匹配结果
ipad home add       # 将当前网络的路由器 MAC 加入家里列表
ipad log            # 查看最近 30 条日志
```

如需锁定特定 iPad，先运行 `ipad status` 查看设备 UUID，再填入 `~/.config/ipad-sidecar/config` 的 `IPAD_UUID`。留空时默认连接发现的第一台 iPad。

## 卸载

```bash
./uninstall.sh
```

卸载脚本会停用并删除 LaunchAgent、`~/.local/bin/ipad` 和 `~/.local/libexec/sidecar-ctl`，本地配置文件与日志默认保留。

## 许可协议

MIT License
