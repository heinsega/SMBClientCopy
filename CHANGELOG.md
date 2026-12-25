# Changelog

## 0.1.0 — 2026-12-25

首个整理发布的版本。

### 功能
- 菜单栏常驻工具（LSUIElement），拦截 Finder 同 SMB 共享内的 ⌘V，改用本机 POSIX `read`/`write` 拷贝（4 MiB 缓冲、顺序读写、`.part` 临时文件 + 原子 rename、保留 mtime）。
- 支持多文件、空目录、嵌套目录、符号链接与 >4 GB 大文件；取消后清理临时文件。
- 冲突弹窗：保留两者 / 替换 / 跳过，支持「应用到全部冲突项目」；目录冲突整目录处理；同路径替换自动改为保留两者。
- 进度窗口：总进度条、当前文件、字节数、速度、剩余时间、取消；拷贝完成 / 全部跳过 / 取消均 10 秒倒计时自动关闭，仅拷贝报错不自动关闭。
- 完成音效：随包自合成 `completion.wav`（不依赖系统音频文件，缺失时回退系统 `Volume Mount.aif` / `Glass`）。
- Finder 服务菜单「客户端拷贝到当前窗口 (SMB)」保底入口（与 ⌘V 共用引擎，装后需重启 Finder 才出现）。
- 菜单：状态显示、启用/暂停 ⌘V 拦截、打开辅助功能设置、登录时自动启动（`SMAppService`）、语言、关于（含版本号 + 打开说明文档）、退出。
- 语言：跟随系统（仅简体中文用中文，其余一律英文）/ 简体中文 / English，切换即时生效。
- 应用图标 `AppIcon.icns`（蓝底圆角、居中大字 SMB / CLIENT COPY、自绘双页文档图形作低透明度背景）与 README 预览图；图标完全由 `tools/makeicon.swift` 自绘，不使用 SF Symbols。

### 安装包
- `tools/makeinstaller.sh` 使用 `pkgbuild` + `productbuild` 生成 `SMBClientCopy-<version>.pkg`，装入 `/Applications`。
- 修复安装向导中文乱码（HTML 增加 UTF-8 meta）；禁用 Installer bundle 重定位（`BundleIsRelocatable=false`），避免被装到已有同 id 副本；`postinstall` 使用 `launchctl asuser` 以当前登录用户自动启动并记录日志 `/var/log/SMBClientCopy-install.log`。

### 文档
- README 合并为中英合一单文件（`README.md`）；新增「背景与延伸阅读」，说明这是 macOS Finder 独有的问题、本工具不改服务器设置的定位，并列出群晖 KB、Dell PowerScale、SambaWiki 的相关资料。
- README「目录结构」顶层目录名由 `repo/` 改为 `SMBClientCopy/`，安装说明补充 GitHub Releases 链接；仓库新增 `.gitattributes`（文本统一 LF，`.wav`/`.icns`/`.png` 按二进制处理）。

### 许可与合规
- 以 **GPL-3.0-or-later** 发布：新增 `LICENSE`（GPLv3 全文）、各源文件与脚本添加 SPDX 头与版权行、`Info.plist` 增加 `NSHumanReadableCopyright`。
- 版权审查：修复 App 图标内嵌 SF Symbols（`doc.on.doc.fill`）的许可风险，改为自绘图形；确认无第三方代码、无 Apple 系统音频文件随包分发；发布目录附对应源码包。

### 其他
- 固定自签证书 `SMBClientCopy Local` 签名，重编译不丢辅助功能授权。
- 完整测试覆盖：编译 0 error 0 warning、引擎单测、1 GiB 延迟与网卡流量观测、4.82 GB 大文件逐字节比对、取消无残留、三态冲突、非 SMB 放行、Finder 服务菜单、中英切换与实时重绘、倒计时/报错行为、安装与自启动验收。
