# ScreenOff

极简原生 Swift macOS 状态栏工具：左键一键关闭显示屏，移动鼠标或按下键盘即刻唤醒。

## 核心特性

- **左键一键息屏**：点击状态栏显示器图标，延迟 `0.5 秒`（默认，可调）后调用系统原生 `/usr/bin/pmset displaysleepnow` 关闭显示屏，与系统自动息屏效果完全一致；移动鼠标或敲击键盘即刻唤醒。
- **防误触延迟与撤回**：松手缓冲避免鼠标抬起瞬间的微动立即唤醒屏幕；倒计时期间图标轻微变淡，再次左键可取消本次息屏。
- **右键（或 `Control + 左键`）快捷设置**：
  - **息屏延迟**：支持 `0 秒（立刻）` / `0.5 秒（推荐）` / `1 秒` / `2 秒`（自动记忆）
  - **开机自动启动**：通过 macOS 原生 `SMAppService` 管理登录项
  - **退出 ScreenOff**（`⌘Q`）
- **极致轻量与纯净**：纯状态栏常驻应用（`LSUIElement = true`），不占 Dock、无后台轮询、零第三方依赖，自动适配深浅色状态栏。

## 系统要求

- macOS 13.0（Ventura）及以上
- Apple Silicon（M 系列）与 Intel Mac（Universal 2 通用二进制）

## 下载与安装

前往 [Releases](https://github.com/zbytju/ScreenOff/releases) 下载 `ScreenOff-v1.0.0-macOS-universal.dmg`（或 `.zip`）：

1. 打开 `.dmg`，将 `ScreenOff.app` 拖入 `Applications`（应用程序）目录。
2. 由于个人开源项目未购买 Apple Developer ID 公证，首次打开如遇“无法验证开发者”或“已损坏”提示，可在终端执行一次清除隔离属性后打开：

```bash
xattr -cr /Applications/ScreenOff.app
open /Applications/ScreenOff.app
```

## 从源码编译与打包

```bash
chmod +x scripts/build.sh

# 编译 Universal 2 通用版（arm64 + x86_64）
./scripts/build.sh

# 编译并安装到 /Applications 且立即启动
./scripts/build.sh --install --launch

# 打包发布用 DMG + ZIP + SHA256SUMS.txt（输出到 dist/）
./scripts/build.sh --package
```

## License

[MIT License](LICENSE) © 2026 Young
