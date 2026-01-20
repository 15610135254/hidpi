# hidpi

这个仓库提供一个包装脚本 `hidpi_new.sh`，用于在 macOS 上启用/配置外接显示器的 HiDPI 分辨率。

它不会把上游项目的 `hidpi.sh` 提交到本仓库：

- 如果同目录下找不到 `hidpi.sh`，脚本会自动从 `xzhih/one-key-hidpi` 下载官方版本到 `hidpi_upstream.sh`
- 然后在本地派生出一个增强稳定性的脚本 `hidpi_new.derived.sh` 并执行

针对 Apple Silicon + HDMI/扩展坞等容易发生重连/枚举变化的场景，派生逻辑做了增强：

- 优先使用 EDID（包括从 ioreg 的 Metadata 中提取 EDID）来获得更稳定的 VID/PID
- 启用时保留并写入真实的 `IODisplayEDID`（base64）
- 同一台显示器若出现多个 ProductID，会复制生成多份 Override 作为兜底

## 使用

```bash
chmod +x ./hidpi_new.sh
./hidpi_new.sh
```

按脚本提示选择显示器、分辨率配置和图标即可。通常需要重启后生效。

## 注意

- 需要 sudo 权限写入 `/Library/Displays/Contents/Resources/Overrides`
- 如果你通过扩展坞/转接头连接，物理链路抖动会导致 macOS 降级到 720p/1080p，从而 HiDPI 选项消失；建议尽量使用 `USB-C -> DP` 直连
