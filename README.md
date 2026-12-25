<p align="center"><img src="assets/icon-256.png" width="128" alt="SMBClientCopy 图标 / icon"></p>

<h1 align="center">SMBClientCopy</h1>

<p align="center">macOS 菜单栏小工具：在同一个 SMB 网络共享内复制文件时，改由本机客户端读写并显示进度，不走 NAS 服务器端拷贝。<br>
A tiny macOS menu bar utility: copies files within the same SMB share via the local client path with live progress, instead of letting the NAS do a server-side copy.</p>

<p align="center"><a href="#简体中文">简体中文</a> · <a href="#english">English</a></p>

---

<a id="简体中文"></a>
## 简体中文

### 这是什么

在 Finder 里把文件复制到**同一个 SMB 共享**（挂载卷）内的另一个目录时，macOS 的 `smbfs` 默认调用 `OsxCopyFile` 让 NAS 服务器端直接拷贝：整个过程不显示进度、无法取消，期间对整卷的 `stat` / `ls` / 目录浏览都会卡住（实测可卡 0.6 秒以上，重则拖垮 Premiere 等其他应用对该共享的访问）。

**SMBClientCopy** 常驻菜单栏，拦截 Finder 里的 ⌘V，改为本机用 POSIX `read` / `write`（4 MiB 缓冲区、单线程顺序读写）经客户端路径读取后写入，并实时显示进度、支持随时取消，不阻塞其他应用访问共享。它是为本机日常剪辑素材搬运做的轻量工具，当前版本 **0.1.0**。

### 背景与延伸阅读

- **这是 macOS Finder 独有的问题**：在同一 SMB 共享内复制时，是 Finder / macOS `smbfs` 选择了服务器端复制并让当前会话等待，期间整卷的 `stat`、`ls`、目录浏览都会卡住；在 Mac 终端里用 `cp` / `rsync`，或从 Windows、Linux 访问同一共享，都没有这个现象。我们实测的 SMB 2.0.2 与 SMB 3.0 共享行为一致。
- **本工具的定位**：不修改 NAS 或文件服务器的任何设置，也不改 `/etc/nsmb.conf` 等 Mac 系统配置，只在 Mac 本机拦截 Finder 的 ⌘V，用客户端路径读写完成复制；退出或卸载本工具后服务器行为原样不变。
- **厂商文档中常见的其他路线（需改服务器或系统设置，本工具不采用）**：
  - 群晖官方 KB [《为什么在对 Synology 系统进行大量读写操作时，macOS 15 应用会无响应或断开 SMB 连接？》](https://kb.synology.cn/zh-cn/DSM/tutorial/smb_macos15_finder_hang)建议：不使用时序备份时把「控制面板 → 文件服务 → SMB → 高级设置 → 常规」的**最大 SMB 协议**改为 SMB2；使用 Time Machine 时，DSM 7.4 及以上在「高级设置 → 其他」勾选**启用异步读取**，DSM 7.3 及更早则在 Mac 的 `/etc/nsmb.conf` 写入 `signing_required=yes`（并注明可能降低性能）。
  - Dell PowerScale [《Solution Design and Considerations for SMB Environments》](https://www.dell.com/en-us/infohub/articles/dell-powerscale-solution-design-and-considerations-for-smb-environments-2)说明 OneFS 的 SMB server-side copy 默认开启、可按集群全局关闭（`isi smb settings global modify --server-side-copy=no`），主要面向 Windows 客户端。
  - Dell [《PowerScale OneFS: macOS Client Performance and User Experience Optimization》](https://www.dell.com/en-us/infohub/articles/powerscale-onefs-macos-client-performance-and-user-experience-optimization)是一份 macOS 客户端搭配 OneFS 的通用调优指南（如集群侧禁用 Apple SMB extensions、`nsmb.conf`、关闭共享上的 Spotlight 等），并非专门针对同共享 Finder 复制卡死。
  - [SambaWiki: Server-Side Copy](https://wiki.samba.org/index.php/Server-Side_Copy)指出，Samba 上 OS X 客户端启用该特性需要 `vfs_fruit` 的 `fruit:copyfile = yes`。

### 功能特性

- **⌘V 拦截**：只在前台为 Finder、剪贴板是文件、且源与目标位于同一个 `smbfs` 挂载卷时接管；其余情况原样放行。跨卷、非 SMB 路径（如 `/tmp`、`~/Documents`）、非文件剪贴板、非 Finder 前台一律不拦截。
- **客户端引擎**：4 MiB 缓冲区顺序 `read` / `write`，支持多文件、空目录、嵌套目录递归、符号链接、>4 GB 大文件；保留修改时间（mtime）；先写临时文件 `.<名>.part` 再 `rename` 落盘，取消或失败自动清理。
- **冲突处理**：顶层项目逐个询问「保留两者 / 替换 / 跳过」，可勾选「应用到全部冲突项目」；保留两者自动命名为 `名称 2`、`名称 2.ext`；目录冲突整目录处理。
- **进度窗口**：总进度条、当前文件、已拷/总字节、实时速度与剩余时间、取消按钮；完成 / 全部跳过 / 取消后显示 10 秒倒计时并自动关闭（仅拷贝报错不自动关闭，红字提示等手动关闭）。
- **完成音效**：拷贝成功播放随包携带的自合成音效 `completion.wav`（近似 Finder 拷贝完成的低沉「铛」），不依赖并分发任何系统音频文件。
- **Finder 服务菜单**：访达 → 服务 →「客户端拷贝到当前窗口 (SMB)」，与 ⌘V 拦截共用引擎（装好后需重启一次 Finder 才出现）。
- **菜单栏菜单**：状态显示、启用/暂停 ⌘V 拦截、打开辅助功能设置、登录时自动启动（`SMAppService`）、语言（跟随系统 / 简体中文 / English）、关于（含版本号与说明文档入口）、退出。
- **中英双语**：默认跟随系统，仅简体中文用中文，其余一律英文；可手动切换并即时生效。
- **安装包**：`pkgbuild` + `productbuild` 生成，含中文欢迎页/结束页、UTF-8 编码、强制安装到 `/Applications`（禁用 Installer bundle 重定位）、装完自动启动一次。

### 系统要求

- macOS 15.0 或更高（`smbfs`、`SMAppService`、辅助功能 API 均按 macOS 15 编写）
- Apple Silicon（arm64）
- 仅构建时需要：Xcode Command Line Tools（`swiftc 6.x`，`-swift-version 5`）、`pkgbuild` / `productbuild`（`makeinstaller.sh`）
- 无任何第三方依赖，全部使用系统框架：AppKit、ApplicationServices、CoreGraphics、Carbon、Foundation、ServiceManagement

### 安装

从 [Releases](https://github.com/heinsega/SMBClientCopy/releases) 下载 `SMBClientCopy-0.1.0.pkg` 双击安装：

1. 安装包会把 `SMBClientCopy.app` 装到 `/Applications`，结束后自动启动一次（菜单栏出现图标）。
2. **首次必须授予辅助功能权限**（系统限制，安装包无法代替勾选）：点菜单栏图标 →「打开辅助功能设置...」→ 在「隐私与安全性 → 辅助功能」勾选 `SMBClientCopy`。菜单显示「状态：已就绪（⌘V 拦截运行中）」即生效。
3. 想让 Finder 服务菜单出现，执行一次 `killall Finder`（或在「活动监视器」里重启访达）。
4. 需要开机常驻可在菜单里勾选「登录时自动启动」。

> 说明：安装包与 App 使用本机自签证书签名，未经 Apple 公证；首次打开若被 Gatekeeper 拦截，请在「系统设置 → 隐私与安全性」里选择「仍要打开」。

**卸载**：把 `/Applications/SMBClientCopy.app` 拖进废纸篓，在「系统设置 → 隐私与安全性 → 辅助功能」中移除 `SMBClientCopy`，如勾选过登录启动记得在菜单里取消（或到登录项中移除）。

### 使用

- **正常复制**：在 Finder 里选中同一 SMB 共享内的文件按 ⌘V，自动改用本工具并弹出进度窗口。可随时点「取消」；完成后窗口显示「拷贝完成 · N 秒后自动关闭」，10 秒后自动关闭，也可点「关闭」提前关闭。
- **全部跳过 / 取消**：同样显示 10 秒倒计时并自动关闭；拷贝报错时红字显示原因、不自动关闭。
- **服务菜单保底入口**：访达 → 服务 →「客户端拷贝到当前窗口 (SMB)」（对当前 Finder 窗口中选中的项目生效；不同目录时先在源窗口选中，再切到目标窗口触发）。
- **语言**：菜单 →「语言」→ 跟随系统 / 简体中文 / English；切换后菜单和已打开的进度窗口立即刷新。
- **目录约定**：拷贝判断依赖 Finder 底部路径栏读取目标目录，请保持 Finder「显示 → 显示路径栏」开启（`defaults read com.apple.finder ShowPathbar` 为 1）。

### 构建

```bash
chmod +x build.sh
./build.sh
open build/SMBClientCopy.app
```

`build.sh` 会编译 `src/*.swift`、组装 `build/SMBClientCopy.app`（含 Info.plist、README.md、AppIcon.icns、completion.wav）。若本机存在固定自签证书 `SMBClientCopy Local`（`~/Library/Keychains/smbcopy-signing.keychain-db`）则用它签名，使重编译不掉辅助功能授权；否则回退 ad-hoc 签名并告警。

生成安装包：

```bash
./tools/makeinstaller.sh
# 产物：dist/SMBClientCopy-<版本>.pkg
```

重新生成图标 / 完成音效：

```bash
swift tools/makeicon.swift /tmp/AppIcon.iconset && iconutil -c icns /tmp/AppIcon.iconset -o AppIcon.icns
python3 tools/makecompletion.py completion.wav
```

### 目录结构

```
SMBClientCopy/
├── src/
│   ├── main.swift                    入口
│   ├── AppDelegate.swift             菜单栏、状态、关于、语言菜单、登录启动
│   ├── PasteInterceptor.swift        全局 ⌘V 事件拦截（CGEventTap）
│   ├── FinderHelper.swift            读取 Finder 路径栏目标目录、同卷判断、剪贴板解析
│   ├── CopyEngine.swift              POSIX 顺序拷贝引擎、临时文件、冲突、进度与取消
│   ├── ProgressWindowController.swift 进度窗口、完成音效、倒计时自动关闭、冲突弹窗
│   ├── ServiceHandler.swift          Finder 服务菜单入口
│   └── L10n.swift                    跟随系统/手动切换的轻量本地化
├── tools/
│   ├── makeinstaller.sh              生成 .pkg 安装包
│   ├── makeicon.swift                生成 AppIcon.icns
│   └── makecompletion.py             合成 completion.wav
├── assets/icon-256.png               README 图标预览
├── AppIcon.icns / completion.wav     随 App 打包的图标与完成音效
├── Info.plist                        版本号、NSServices 声明等
├── build.sh                          编译并签名 App
├── CHANGELOG.md
└── README.md（中文 + English）
```

### 工作原理与实现要点

- **拦截**：`CGEventTap` 监听 `.keyDown`，仅处理 ⌘V（无其他修饰键）；前台必须为 `com.apple.finder`；剪贴板用 `NSPasteboard` 读取 `fileURL`；目标目录通过辅助功能 API 读取 Finder 最前窗口底部路径栏的 `AXURL`（不依赖 AppleEvents / 自动化权限）；用 `statfs` 确认源与目标同属一个 `smbfs` 挂载点。
- **拷贝**：不调用 `copyfile` / `clonefile` / `FileManager.copyItem` / `cp`，全部手写 `open` / `read` / `write` / `fstat` / `rename` / `utimensat` 循环。
- **取消**：原子标志位，每 4 MiB 块检查一次，取消后立即停止并删除 `.part`。
- **同卷原地粘贴**：「替换」时若源与目标实为同一路径，自动改为保留两者，避免自我覆盖。
- **安装包**：`pkgbuild --analyze` 后把 `BundleIsRelocatable` 置为 `false`，避免机器上别处有同 bundle id 副本时被 Installer 重定位；欢迎页/结束页 HTML 带 `<meta charset="utf-8">`；`postinstall` 以当前登录用户 `open -g` 自动拉起 App，日志写入 `/var/log/SMBClientCopy-install.log`。

### 已知限制

- 仅 Apple Silicon / macOS 15+，未做 Universal 二进制。
- 安装包未做 Apple Developer ID 签名与公证。
- Finder 服务菜单项名称由 `Info.plist` 静态注册，固定为中文「客户端拷贝到当前窗口 (SMB)」，不随应用内语言菜单变化。
- 完成音效为自合成（`completion.wav`），并非 Finder 原始系统音频文件。
- 随 App 打包的 `README.md`（关于面板「打开说明文档」指向的文件）为中英双语合订本。

### 许可

本项目以 **GNU General Public License v3.0 or later（GPL-3.0-or-later）** 发布，完整条款见 [`LICENSE`](LICENSE)。

- 版权声明：Copyright (C) 2026 heinsega。
- 源代码即本仓库：`src/`、`tools/`、`build.sh`、`Info.plist` 等；随二进制分发的对应源码也一并打包在发布目录中。
- 图标（`AppIcon.icns`、`assets/icon-256.png`）由 `tools/makeicon.swift` 自绘生成；完成音效 `completion.wav` 由 `tools/makecompletion.py` 合成（用户手工微调）。不包含任何第三方代码或 Apple 系统音频素材。
- 运行时菜单栏图标在 App 内通过系统 `NSImage(systemSymbolName:)` 获取，属 SF Symbols License 允许的应用内 UI 用法，未打包进应用图标或商标素材。

---

<a id="english"></a>
## English

### What it is

When you copy files to another folder **on the same SMB share** (mounted volume) in Finder, macOS `smbfs` calls `OsxCopyFile` and lets the NAS copy them server-side: there is no progress, you cannot cancel, and `stat` / `ls` / directory browsing on the whole volume stalls (0.6 s+ in our tests, sometimes blocking other apps such as Premiere from using the share).

**SMBClientCopy** lives in the menu bar, intercepts ⌘V in Finder, and copies the files locally with POSIX `read` / `write` (4 MiB buffer, single-threaded sequential I/O) so data goes through the client path. It shows live progress, can be cancelled at any time, and does not block other apps using the share. It is a lightweight tool for moving editing media day to day. Current version: **0.1.0**.

### Background & further reading

- **This is a macOS Finder-only problem**: when copying inside the same SMB share, it is Finder / macOS `smbfs` that chooses a server-side copy and keeps the session waiting, stalling `stat`, `ls` and directory browsing on the whole volume. Using `cp` / `rsync` in Terminal on the same Mac, or accessing the same share from Windows or Linux, does not show this behaviour. The SMB 2.0.2 and SMB 3.0 shares we tested behaved the same way.
- **What this tool is for**: it changes no NAS or file-server setting and no macOS system configuration such as `/etc/nsmb.conf`. It only intercepts ⌘V in Finder on the Mac and copies through the client path; quit or remove the tool and the server behaves exactly as before.
- **Other routes seen in vendor documentation (these change server or system settings; this tool does not take them)**:
  - Synology KB [Why do macOS 15 apps become unresponsive or drop SMB connections during intensive read/write operations to Synology system?](https://kb.synology.cn/zh-cn/DSM/tutorial/smb_macos15_finder_hang) suggests setting the **maximum SMB protocol** to SMB2 (Control Panel → File Services → SMB → Advanced Settings → General) when Time Machine is not used; with Time Machine, enable **Asynchronous read** under Advanced Settings → Others on DSM 7.4+, or put `signing_required=yes` in `/etc/nsmb.conf` on the Mac for DSM 7.3 and earlier (noting performance may drop).
  - Dell PowerScale [Solution Design and Considerations for SMB Environments](https://www.dell.com/en-us/infohub/articles/dell-powerscale-solution-design-and-considerations-for-smb-environments-2) explains that OneFS SMB server-side copy is on by default and can be disabled cluster-wide (`isi smb settings global modify --server-side-copy=no`); it is aimed mainly at Windows clients.
  - Dell [PowerScale OneFS: macOS Client Performance and User Experience Optimization](https://www.dell.com/en-us/infohub/articles/powerscale-onefs-macos-client-performance-and-user-experience-optimization) is a general tuning guide for macOS clients on OneFS (e.g. disabling Apple SMB extensions on the cluster, `nsmb.conf`, disabling Spotlight on the share), not specifically about Finder same-share copy stalls.
  - [SambaWiki: Server-Side Copy](https://wiki.samba.org/index.php/Server-Side_Copy) notes that on Samba, OS X clients need `fruit:copyfile = yes` in `vfs_fruit` for this feature.

### Features

- **⌘V interception**: takes over only when Finder is frontmost, the pasteboard holds files, and every source and the destination are on the same `smbfs` mount. Everything else passes through untouched: cross-volume, non-SMB paths (e.g. `/tmp`, `~/Documents`), non-file pasteboards, non-Finder apps.
- **Client-side copy engine**: 4 MiB sequential `read` / `write`; supports multiple files, empty folders, nested folder recursion, symlinks, files larger than 4 GB; preserves modification time; writes to a temporary `.<name>.part` and renames on completion; cleans up on cancel or failure.
- **Conflict handling**: asks per top-level item: Keep Both / Replace / Skip, with "Apply to all conflicts"; Keep Both names items `Name 2`, `Name 2.ext`, etc.; folder conflicts are handled as a whole.
- **Progress window**: overall progress bar, current file, bytes copied / total, live speed and time left, Cancel button. After Copy complete / All items skipped / Cancelled the window shows a 10-second countdown and closes automatically; only copy errors stay open in red until you close them.
- **Completion sound**: plays the bundled self-synthesized `completion.wav` (a low "ding" similar to Finder's copy-complete chime). No Apple system audio file is redistributed.
- **Finder Services menu**: Finder → Services → "客户端拷贝到当前窗口 (SMB)" (restart Finder once after installing so it appears); shares the same engine as ⌘V interception.
- **Menu bar menu**: status line, enable/pause ⌘V interception, open Accessibility settings, Launch at Login (`SMAppService`), Language (Follow System / 简体中文 / English), About (shows version and a button to open the bundled documentation), Quit.
- **Bilingual UI**: follows the system language by default—Simplified Chinese only for Simplified Chinese systems, English for everything else—and can be switched manually with immediate effect.
- **Installer**: built with `pkgbuild` + `productbuild`; localized Chinese welcome/conclusion pages with UTF-8 encoding; forces installation into `/Applications` (Installer bundle relocation disabled); launches the app once after installation.

### Requirements

- macOS 15.0 or later (`smbfs`, `SMAppService` and Accessibility APIs target macOS 15)
- Apple Silicon (arm64)
- Build-time only: Xcode Command Line Tools (`swiftc 6.x`, `-swift-version 5`), `pkgbuild` / `productbuild` (for `makeinstaller.sh`)
- No third-party dependencies; only system frameworks: AppKit, ApplicationServices, CoreGraphics, Carbon, Foundation, ServiceManagement

### Installation

Download `SMBClientCopy-0.1.0.pkg` from [Releases](https://github.com/heinsega/SMBClientCopy/releases) and double-click to install:

1. The package installs `SMBClientCopy.app` into `/Applications` and launches it once when done (an icon appears in the menu bar).
2. **Accessibility permission must be granted once** (macOS does not allow the installer to do this): click the menu bar icon → "Open Accessibility Settings..." → enable `SMBClientCopy` under Privacy & Security → Accessibility. The menu shows "Status: Ready (⌘V interception active)" once it works.
3. To make the Finder Services item appear, run `killall Finder` once (or relaunch Finder from Activity Monitor).
4. Tick "Launch at Login" in the menu if you want it to stay resident after login.

> Note: the package and the app are signed with a local self-signed certificate and are not notarized by Apple. If Gatekeeper blocks the first launch, choose "Open Anyway" in System Settings → Privacy & Security.

**Uninstall**: drag `/Applications/SMBClientCopy.app` to the Trash, remove `SMBClientCopy` from System Settings → Privacy & Security → Accessibility, and untick Launch at Login in the menu (or remove it from Login Items) if you enabled it.

### Usage

- **Normal copy**: select files on the same SMB share in Finder and press ⌘V—the tool takes over and shows a progress window. You can click Cancel at any time; when finished the window shows "Copy complete · closing in 10s" and closes after 10 seconds (click Close to dismiss earlier).
- **All skipped / Cancelled**: also count down 10 seconds and close automatically; copy errors show in red and do **not** auto-close.
- **Services fallback**: Finder → Services → "客户端拷贝到当前窗口 (SMB)" acts on the items selected in the front Finder window (to copy into another folder, select in the source window first, then bring the destination window to front and invoke it).
- **Language**: menu → Language → Follow System / 简体中文 / English. The menu and any open progress windows refresh immediately.
- **Finder path bar**: determining the destination relies on reading Finder's bottom path bar via the Accessibility API; keep Finder → View → Show Path Bar enabled (`defaults read com.apple.finder ShowPathbar` = 1).

### Build

```bash
chmod +x build.sh
./build.sh
open build/SMBClientCopy.app
```

`build.sh` compiles `src/*.swift` and assembles `build/SMBClientCopy.app` (Info.plist, README.md, AppIcon.icns, completion.wav). If a fixed self-signed identity `SMBClientCopy Local` exists in `~/Library/Keychains/smbcopy-signing.keychain-db`, it is used for signing so Accessibility permission survives rebuilds; otherwise it falls back to ad-hoc signing with a warning.

Build the installer:

```bash
./tools/makeinstaller.sh
# Output: dist/SMBClientCopy-<version>.pkg
```

Regenerate icon / completion sound:

```bash
swift tools/makeicon.swift /tmp/AppIcon.iconset && iconutil -c icns /tmp/AppIcon.iconset -o AppIcon.icns
python3 tools/makecompletion.py completion.wav
```

### Repository layout

```
SMBClientCopy/
├── src/
│   ├── main.swift                    Entry point
│   ├── AppDelegate.swift             Menu bar, status, About, language menu, launch at login
│   ├── PasteInterceptor.swift        Global ⌘V event tap
│   ├── FinderHelper.swift            Finder path-bar destination, same-volume check, pasteboard parsing
│   ├── CopyEngine.swift              POSIX sequential copy engine, temp files, conflicts, progress, cancel
│   ├── ProgressWindowController.swift Progress window, completion sound, auto-close countdown, conflict dialogs
│   ├── ServiceHandler.swift          Finder Services entry point
│   └── L10n.swift                    Lightweight localization with system-follow / manual override
├── tools/
│   ├── makeinstaller.sh              Build the .pkg installer
│   ├── makeicon.swift                Generate AppIcon.icns
│   └── makecompletion.py             Synthesize completion.wav
├── assets/icon-256.png               README icon preview
├── AppIcon.icns / completion.wav     Bundled icon and completion sound
├── Info.plist                        Version, NSServices declaration, etc.
├── build.sh                          Compile and sign the app
├── CHANGELOG.md
└── README.md（中文 + English）
```

### How it works

- **Interception**: a `CGEventTap` on `.keyDown` watches for ⌘V (no other modifiers); Finder must be frontmost; the pasteboard is read through `NSPasteboard` for `fileURL`; the destination is read from Finder's front-window path bar via the Accessibility API (`AXURL`, no AppleEvents/Automation permission needed); `statfs` confirms sources and destination share the same `smbfs` mount.
- **Copy**: no `copyfile` / `clonefile` / `FileManager.copyItem` / `cp`; everything is a hand-written `open` / `read` / `write` / `fstat` / `rename` / `utimensat` loop.
- **Cancel**: atomic flag checked every 4 MiB chunk; stops promptly and removes the `.part` file.
- **Same-path Replace**: if source and destination resolve to the same path, Replace automatically becomes Keep Both to avoid destroying the source.
- **Installer**: after `pkgbuild --analyze`, `BundleIsRelocatable` is set to `false` so Installer will not relocate the bundle to another copy with the same bundle id; welcome/conclusion HTML carry `<meta charset="utf-8">`; `postinstall` launches the app as the console user with `open -g` and logs to `/var/log/SMBClientCopy-install.log`.

### Known limitations

- Apple Silicon / macOS 15+ only; no Universal binary.
- Installer is not signed with an Apple Developer ID and is not notarized.
- The Finder Services item title is statically registered in `Info.plist` as "客户端拷贝到当前窗口 (SMB)" and does not follow the in-app language switch.
- The bundled completion sound is self-synthesized, not the original Finder system sound file.
- The `README.md` bundled inside the app (opened by "Open Documentation" in About) contains both Chinese and English.

### License

Released under the **GNU General Public License v3.0 or later (GPL-3.0-or-later)**. See [`LICENSE`](LICENSE) for the full terms.

- Copyright (C) 2026 heinsega.
- The source code in this repository (`src/`, `tools/`, `build.sh`, `Info.plist`, etc.) is the complete Corresponding Source; a source archive is also shipped alongside the binary package in the release directory.
- The app icon (`AppIcon.icns`, `assets/icon-256.png`) is original artwork generated by `tools/makeicon.swift`; the completion sound `completion.wav` is synthesized by `tools/makecompletion.py` (then hand-tuned by the author). No third-party code or Apple system audio assets are included.
- The runtime menu bar glyph is obtained at runtime via `NSImage(systemSymbolName:)`, which is permitted in-app UI usage under the SF Symbols License; it is not embedded into the app icon or any trademark material.
