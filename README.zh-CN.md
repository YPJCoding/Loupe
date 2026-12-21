# Loupe

[English](README.md) | **简体中文**

轻量、极速、零第三方依赖的原生 macOS 应用启动器，基于 Swift 6 与 AppKit 打造，原生适配 macOS 26 Liquid Glass 与浅色/深色外观。

![Loupe 拼音与应用搜索（浅色 / 深色）](docs/images/search.png)

## 特性

- **原生 Liquid Glass 界面**：基于 `NSGlassEffectView` 与自定义圆角阴影层，内存占用极低，无缝适配浅色与深色外观。
- **中文拼音与首字母模糊搜索**：支持中文、英文、全拼、拼音首字母、多词边界匹配（如输入 `sz` 匹配「时钟」「系统设置」），结合启动频次智能排序。
- **内置高精度计算器**：直接输入算式实时出结果，支持四则运算、括号、幂运算、百分比、阶乘、`sqrt`/`sin`/`cos`/`log` 等函数与常量，按 `Return` 一键复制。
- **内置剪贴板历史（按需开启）**：本地保存最近 200 条文本与图片记录，支持模糊与拼音搜索、十六进制色块预览、置顶（`⌘⇧P`）、删除（`⌘⇧⌫`）、空格键居中液态玻璃大图预览与回车自动纯文本粘贴（`⇧Return` 粘贴原格式）；严格跳过密码管理器、安全输入框与文件引用，关闭总开关即停止监听并彻底清空本地数据。
- **自由拖拽与智能吸附**：拖动搜索栏可停靠在屏幕任意位置，内置屏幕中线与边缘对齐辅助线并自动记忆相对位置。
- **专注细节的效率体验**：
  - 应用搜索（默认 `⌥ Space`）与剪贴板历史（默认 `⇧⌘V`）均支持自由快捷键录制，实时检测内部、系统与外部应用冲突；
  - 跟随 macOS 系统语言自动切换简体中文与英文界面；
  - 可选唤出应用搜索时自动切换英文输入（剪贴板模式自动跳过），关闭后无感恢复原输入法；
  - 支持隐藏菜单栏图标（随时可通过快捷键、`⌘,` 或重新打开应用唤出）；
  - 原生三栏设置窗口（通用 / 剪贴板 / 关于）、自定义扫描目录、兼容 Homebrew Cask 软链、单实例防双开冲突、登录时打开。

## 界面预览

### 内置科学计算器
![Loupe 计算器（浅色 / 深色）](docs/images/calculator.png)

### 设置面板
![Loupe 设置面板（浅色 / 深色）](docs/images/settings.png)

## 系统要求

- **macOS 26 (Tahoe) 及以上**
- Apple Silicon（`arm64`）或 Intel（`x86_64`，需多架构构建）
- 从源码构建仅需 **Xcode 26** 或 **Command Line Tools for Swift 6.2**

## 安装

### 方式一：下载 Release 安装包

前往 GitHub **Releases** 页面下载最新 `.dmg` 或 `.zip`，将 `Loupe.app` 拖入 `/Applications` 或 `~/Applications`。

> **首次打开提示**：若下载的是未经过 Apple 公证（Ad-hoc 签名）的版本，macOS Gatekeeper 可能会拦截并提示「无法验证开发者」或「已损坏」。任选以下方式放行一次即可：
> 1. 在终端执行：`xattr -cr /Applications/Loupe.app`（如安装在用户目录则改为 `~/Applications/Loupe.app`）；
> 2. 或前往 **系统设置 → 隐私与安全性**，点击「仍要打开」。

### 方式二：从源码构建并安装

```bash
git clone https://github.com/YPJCoding/Loupe.git
cd Loupe

# 运行单元测试并构建 Release App
make verify

# 构建并原子安装到 ~/Applications/Loupe.app
make install
```

常用构建选项：

```bash
# 安装到 /Applications
make install INSTALL_DIR=/Applications

# 打包用于 GitHub Releases 的 .zip、.dmg 与 SHA256 校验文件
make dist VERSION=1.2.0

# 构建 Universal Binary（arm64 + x86_64）分发包
make dist VERSION=1.2.0 ARCHS="arm64 x86_64"

# 使用开发者证书签名（自动启用 Hardened Runtime 与时间戳）
make dist VERSION=1.2.0 APP_IDENTITY="Developer ID Application: Your Name (TEAMID)"
```

## 快捷键

| 快捷键 | 功能 |
| :--- | :--- |
| `⌥ Space`（可在设置中自由录制） | 切换显示 / 隐藏应用搜索 |
| `⇧⌘V`（按需开启，可在设置中自由录制） | 切换显示 / 隐藏剪贴板历史 |
| `↑` / `↓` / `Tab` / `⇧Tab` | 上下切换候选结果 |
| `Return` | 打开应用、复制计算结果，或纯文本自动粘贴剪贴板记录 |
| `⇧Return` | 以原富文本格式粘贴（剪贴板模式） |
| `Space` | 居中预览选中图片（剪贴板空查询时） |
| `⌘⇧P` / `⌘⇧⌫` | 置顶 / 删除选中记录（剪贴板模式） |
| `⌘ ,` | 打开设置窗口 |
| `Esc` | 关闭图片预览或收起启动器 |

## 目录结构

```text
├── App/                 # Info.plist、Liquid Glass 图标源文件与打包脚本
├── Sources/
│   ├── LoupeCore/       # 纯逻辑核心（搜索、拼音、计算器、剪贴板策略、多语言）
│   └── Loupe/           # AppKit 启动器与剪贴板界面、SQLite 持久化、SwiftUI 设置页与热键
├── Tests/LoupeTests/    # Swift Testing 单元测试套件
├── Package.swift
└── Makefile
```

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
