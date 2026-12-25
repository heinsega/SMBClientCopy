<p align="center"><img src="assets/icon-256.png" width="128" alt="SMBClientCopy 图标 / icon"></p>

<h1 align="center">SMBClientCopy</h1>

<p align="center"><a id="zh"></a><a href="#zh">简体中文</a> · <a href="#en">English</a></p>

---

## 简体中文

在同一个 SMB 共享内用 Finder 复制文件时，绕过卡顿的 NAS 服务器端拷贝，改由 Mac 本机读写并显示实时进度。

> **系统要求**：macOS 15.0+（仅支持 Apple Silicon）

### 解决什么问题

在同一个 SMB 共享内使用 Finder 粘贴文件时，系统默认触发服务器端直接拷贝，导致无进度条、无法取消，且整卷目录访问冻结（容易拖垮剪辑软件）。本工具常驻菜单栏拦截粘贴快捷键，改用本地路径顺序读写，不改动 NAS 或系统底层配置。

### 安装与授权

前往 [Releases](https://github.com/heinsega/SMBClientCopy/releases) 下载 `.pkg` 安装包并运行（将安装至应用程序目录）：

1. **首次打开放行**：软件使用本机自签证书签名、未经 Apple 公证。首次打开若被拦截，请前往「系统设置 → 隐私与安全性」点击「仍要打开」。
2. **开启辅助功能**：点击菜单栏图标 →「打开辅助功能设置...」，在「隐私与安全性 → 辅助功能」中勾选本应用，菜单显示「就绪」即生效。
3. **显示访达路径栏（必填）**：在访达顶部菜单开启「显示 → 显示路径栏」，工具依赖它识别目标文件夹。
4. **启用访达服务菜单（可选）**：终端执行 `killall Finder` 重启访达，即可在访达顶部菜单的「访达 → 服务」中看到备用拷贝入口。

*卸载方法：将应用移入废纸篓，并在辅助功能与登录项列表中移除即可。*

### 日常使用

* **自动接管**：在同一 SMB 卷内选中文件按粘贴键，自动弹出进度窗（支持随时取消、冲突处理与大文件传输）。跨卷或本地路径粘贴原样放行。
* **备用入口**：若快捷键未触发，可通过「访达 → 服务」手动执行当前窗口拷贝。
* **界面设置**：支持在菜单栏切换中英界面、暂停拦截或设置开机自启。

### 源码构建

需安装 Xcode 命令行工具，无第三方依赖：

```bash
./build.sh                 # 编译应用至 build 目录
./tools/makeinstaller.sh   # 打包生成 .pkg 安装器
```

### 已知限制

* 仅兼容搭载 Apple 芯片且运行 macOS 15 及以上系统的设备。
* 未使用 Apple Developer ID 签名与公证，首次运行需手动放行。
* 安装向导页面仅提供中文。
* 访达服务菜单项名称固定为中文，不随应用语言设置切换。

### 开源协议

基于 [GPL-3.0-or-later](https://github.com/heinsega/SMBClientCopy/blob/main/LICENSE) 协议开源，Copyright (C) 2026 heinsega。

---

<a id="en"></a>

## English

Copies files within the same SMB share in Finder via the local client path with live progress, bypassing the blocking server-side copy on the NAS.

> **Requirements**: macOS 15.0+ (Apple Silicon only)

### What it solves

When you paste files inside the same SMB share in Finder, macOS defaults to a server-side copy: no progress bar, no cancel, and directory access on the whole volume freezes (often stalling editing apps). SMBClientCopy lives in the menu bar, intercepts the paste shortcut, and copies files sequentially via the local client path — without changing any NAS or system configuration.

### Install & permissions

Download the `.pkg` from [Releases](https://github.com/heinsega/SMBClientCopy/releases) and run it (it installs into /Applications):

1. **Allow the first launch**: the app is signed with a local self-signed certificate and not notarized by Apple. If the first launch is blocked, go to System Settings → Privacy & Security and click "Open Anyway".
2. **Enable Accessibility**: open the menu bar icon → "Open Accessibility Settings…", then enable SMBClientCopy under Privacy & Security → Accessibility. The menu shows "Ready" once active.
3. **Show Finder's path bar (required)**: in Finder, enable View → Show Path Bar. The tool relies on it to determine the destination folder.
4. **Enable the Finder Services item (optional)**: run `killall Finder` in Terminal to relaunch Finder, then the fallback copy entry appears in Finder → Services.

*Uninstall: move the app to the Trash, and remove it from Accessibility and Login Items.*

### Usage

* **Automatic takeover**: select files within the same SMB volume and press ⌘V. A progress window appears (supports cancel, conflict handling, and large files). Paste across volumes or to local paths is passed through to Finder.
* **Fallback**: if the shortcut does not trigger, use Finder → Services to copy into the current window.
* **Menu bar**: switch between Chinese and English UI, pause interception, or enable Launch at Login.

### Build from source

Requires Xcode Command Line Tools; no third-party dependencies:

```bash
./build.sh                 # build the app into build/
./tools/makeinstaller.sh   # build the .pkg installer
```

### Known limitations

* Apple Silicon and macOS 15 or later only.
* Not signed with an Apple Developer ID and not notarized; the first launch requires manual approval.
* The installer wizard pages are available in Chinese only.
* The Finder Services item name is fixed in Chinese and does not follow the in-app language setting.

### License

Released under [GPL-3.0-or-later](https://github.com/heinsega/SMBClientCopy/blob/main/LICENSE), Copyright (C) 2026 heinsega.