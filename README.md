# hidpi

这个仓库只提供单文件脚本 `hidpi_new.sh`，用于在 macOS 上启用/配置外接显示器的 HiDPI 分辨率。

脚本不依赖任何外部文件，也不会下载上游脚本，复制单个文件即可使用。

原作者项目地址：https://github.com/xzhih/one-key-hidpi

针对 Apple Silicon + HDMI/扩展坞等容易发生重连/枚举变化的场景，脚本做了增强：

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
- 如果使用扩展坞连接显示器，可能出现断连/降级，建议按以下步骤恢复：
  - 拔插扩展坞和 HDMI 线
  - 扩展坞断电 10 秒再上电
  - 然后重新进显示器设置看 2K 是否回来
