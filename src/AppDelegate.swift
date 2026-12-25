// File: src/AppDelegate.swift
// SMBClientCopy - SMB same-share client-side copy tool for macOS
// Copyright (C) 2026 heinsega
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import ApplicationServices
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var toggleMenuItem: NSMenuItem!
    private var statusMenuItem: NSMenuItem!
    private var openPrefsMenuItem: NSMenuItem!
    private var launchAtLoginMenuItem: NSMenuItem!
    private var languageMenuItem: NSMenuItem!
    private var languageOptionItems: [NSMenuItem] = []
    private var aboutMenuItem: NSMenuItem!
    private var quitMenuItem: NSMenuItem!

    private let interceptor = PasteInterceptor()
    private let serviceHandler = ServiceHandler()
    private var activeControllers: [ProgressWindowController] = []
    private var permissionTimer: Timer?

    private let kEnabledKey = "IsPasteInterceptionEnabled"

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [kEnabledKey: true])

        NSApp.servicesProvider = serviceHandler
        NSUpdateDynamicServices()

        setupStatusBar()
        setupCallbacks()

        let trusted = checkAccessibility(prompt: true)
        updateUIState(isTrusted: trusted)

        if trusted && UserDefaults.standard.bool(forKey: kEnabledKey) {
            _ = interceptor.start()
        }

        startPermissionPolling()
    }

    func applicationWillTerminate(_ notification: Notification) {
        permissionTimer?.invalidate()
        interceptor.stop()
    }

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            if let img = NSImage(systemSymbolName: "doc.on.doc.fill", accessibilityDescription: "SMBClientCopy") {
                img.isTemplate = true
                button.image = img
            } else {
                button.title = "SMB"
            }
        }

        let menu = NSMenu()

        statusMenuItem = NSMenuItem(title: L10n.t("状态：正在检查权限...", "Status: checking permissions..."), action: nil, keyEquivalent: "")
        statusMenuItem.isEnabled = false
        menu.addItem(statusMenuItem)

        menu.addItem(NSMenuItem.separator())

        toggleMenuItem = NSMenuItem(title: L10n.t("启用 ⌘V 拦截", "Enable ⌘V Interception"), action: #selector(toggleInterception(_:)), keyEquivalent: "")
        toggleMenuItem.target = self
        menu.addItem(toggleMenuItem)

        openPrefsMenuItem = NSMenuItem(title: L10n.t("打开辅助功能设置...", "Open Accessibility Settings..."), action: #selector(openAccessibilitySettings(_:)), keyEquivalent: "")
        openPrefsMenuItem.target = self
        menu.addItem(openPrefsMenuItem)

        launchAtLoginMenuItem = NSMenuItem(title: L10n.t("登录时自动启动", "Launch at Login"), action: #selector(toggleLaunchAtLogin(_:)), keyEquivalent: "")
        launchAtLoginMenuItem.target = self
        menu.addItem(launchAtLoginMenuItem)
        refreshLaunchAtLoginState()

        // 语言子菜单：跟随系统 / 简体中文 / English
        languageMenuItem = NSMenuItem(title: L10n.t("语言", "Language"), action: nil, keyEquivalent: "")
        let languageSubmenu = NSMenu()
        let languageOptions: [(AppLanguage, String, String)] = [
            (.system, "跟随系统", "Follow System"),
            (.simplifiedChinese, "简体中文", "简体中文"),
            (.english, "English", "English"),
        ]
        languageOptionItems = []
        for (lang, zh, en) in languageOptions {
            let item = NSMenuItem(title: L10n.t(zh, en), action: #selector(selectLanguage(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = lang.rawValue
            languageSubmenu.addItem(item)
            languageOptionItems.append(item)
        }
        languageMenuItem.submenu = languageSubmenu
        menu.addItem(languageMenuItem)
        refreshLanguageState()

        menu.addItem(NSMenuItem.separator())

        aboutMenuItem = NSMenuItem(title: L10n.t("关于 SMBClientCopy…", "About SMBClientCopy…"), action: #selector(showAbout(_:)), keyEquivalent: "")
        aboutMenuItem.target = self
        menu.addItem(aboutMenuItem)

        quitMenuItem = NSMenuItem(title: L10n.t("退出", "Quit"), action: #selector(quitApp(_:)), keyEquivalent: "q")
        quitMenuItem.target = self
        menu.addItem(quitMenuItem)

        menu.delegate = self
        statusItem.menu = menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        // 打开菜单时刷新状态：登录项可能已在系统设置里被改动，辅助功能权限也可能刚授予
        applyLocalizedTitles()
        refreshLaunchAtLoginState()
        refreshLanguageState()
        updateUIState(isTrusted: AXIsProcessTrusted())
    }

    private func applyLocalizedTitles() {
        openPrefsMenuItem.title = L10n.t("打开辅助功能设置...", "Open Accessibility Settings...")
        toggleMenuItem.title = L10n.t("启用 ⌘V 拦截", "Enable ⌘V Interception")
        launchAtLoginMenuItem.title = L10n.t("登录时自动启动", "Launch at Login")
        languageMenuItem.title = L10n.t("语言", "Language")
        let zhTitles = ["跟随系统", "简体中文", "English"]
        let enTitles = ["Follow System", "简体中文", "English"]
        for (i, item) in languageOptionItems.enumerated() {
            item.title = L10n.t(zhTitles[i], enTitles[i])
        }
        aboutMenuItem.title = L10n.t("关于 SMBClientCopy…", "About SMBClientCopy…")
        quitMenuItem.title = L10n.t("退出", "Quit")
    }

    private func refreshLanguageState() {
        let current = L10n.preference
        for item in languageOptionItems {
            let raw = item.representedObject as? String
            item.state = (raw == current.rawValue) ? .on : .off
        }
    }

    @objc private func selectLanguage(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let lang = AppLanguage(rawValue: raw) else { return }
        L10n.preference = lang
        applyLocalizedTitles()
        refreshLanguageState()
        updateUIState(isTrusted: AXIsProcessTrusted())
        NotificationCenter.default.post(name: L10n.didChangeNotification, object: nil)
    }

    private func refreshLaunchAtLoginState() {
        // 仅当已成功注册且系统未要求额外批准时显示勾选
        launchAtLoginMenuItem.state = (SMAppService.mainApp.status == .enabled) ? .on : .off
    }

    @objc private func toggleLaunchAtLogin(_ sender: Any?) {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled || service.status == .requiresApproval {
                try service.unregister()
                refreshLaunchAtLoginState()
            } else {
                try service.register()
                refreshLaunchAtLoginState()
                if service.status == .requiresApproval {
                    showLoginItemApprovalAlert()
                }
            }
        } catch {
            refreshLaunchAtLoginState()
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = L10n.t("无法修改「登录时自动启动」", "Could Not Change “Launch at Login”")
            alert.informativeText = L10n.t(
                "\(error.localizedDescription)\n\n如果 SMBClientCopy.app 当前位于临时目录或已移动位置，请先把它放到固定位置（如「应用程序」文件夹）再试。",
                "\(error.localizedDescription)\n\nIf SMBClientCopy.app is in a temporary or moved location, move it to a permanent place (such as the Applications folder) and try again."
            )
            alert.alertStyle = .warning
            alert.addButton(withTitle: L10n.t("好", "OK"))
            alert.runModal()
        }
    }

    private func showLoginItemApprovalAlert() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L10n.t("需要在系统设置中允许后台运行", "Allow in System Settings to Run in Background")
        alert.informativeText = L10n.t(
            "已在「登录项」中登记 SMBClientCopy，但系统要求在「系统设置 -> 通用 -> 登录项与扩展」里允许它后台运行，之后才会随登录自动启动。",
            "SMBClientCopy has been registered in Login Items, but macOS requires you to allow it to run in the background under System Settings -> General -> Login Items & Extensions before it starts at login."
        )
        alert.alertStyle = .informational
        alert.addButton(withTitle: L10n.t("打开系统设置", "Open System Settings"))
        alert.addButton(withTitle: L10n.t("稍后", "Later"))
        if alert.runModal() == .alertFirstButtonReturn {
            if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    private func setupCallbacks() {
        interceptor.onInterceptPaste = { [weak self] sources, destination in
            self?.startCopyTask(sources: sources, destination: destination)
        }

        serviceHandler.onServiceCopyRequest = { [weak self] sources, destination in
            self?.startCopyTask(sources: sources, destination: destination)
        }
    }

    func startCopyTask(sources: [URL], destination: URL) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            let controller = ProgressWindowController(sources: sources, destination: destination)
            controller.onWindowClosed = { [weak self, weak controller] in
                guard let self = self, let controller = controller else { return }
                self.activeControllers.removeAll { $0 === controller }
            }
            self.activeControllers.append(controller)
            controller.showAndStart()
        }
    }

    @objc private func toggleInterception(_ sender: NSMenuItem) {
        let current = UserDefaults.standard.bool(forKey: kEnabledKey)
        let next = !current
        UserDefaults.standard.set(next, forKey: kEnabledKey)

        let trusted = checkAccessibility(prompt: next)
        if next {
            if trusted {
                let started = interceptor.start()
                if !started {
                    UserDefaults.standard.set(false, forKey: kEnabledKey)
                }
            } else {
                showAccessibilityAlert()
            }
        } else {
            interceptor.stop()
        }

        updateUIState(isTrusted: trusted)
    }

    @objc private func openAccessibilitySettings(_ sender: Any?) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func showAbout(_ sender: Any?) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        alert.messageText = L10n.t("SMBClientCopy 版本 \(version)", "SMBClientCopy version \(version)")
        alert.informativeText = L10n.t(
            """
            在 Finder 里复制同一个网络共享（SMB）内的文件时，macOS 默认让 NAS 服务器端直接拷贝：不显示进度、无法取消，还会把整卷的目录操作卡住。

            本工具常驻菜单栏，拦截 Finder 的 ⌘V，改由本机按 4 MiB 缓冲区顺序读取后写入，显示实时进度、可随时取消，且不阻塞其他应用访问该共享。

            用法：
            • 勾选「启用 ⌘V 拦截」并授予辅助功能权限；
            • 在同一个网络共享内正常复制文件，自动改用本工具；
            • 冲突时逐项询问：保留两者 / 替换 / 跳过；
            • 也可用 Finder 菜单「访达 → 服务 → 客户端拷贝到当前窗口 (SMB)」。

            完整的权限、冲突处理规则和状态说明见「打开说明文档」。
            """,
            """
            When you copy files within the same network share (SMB) in Finder, macOS lets the NAS copy them server-side by default: no progress, no cancel, and directory operations on the whole volume stall.

            This tool lives in the menu bar, intercepts ⌘V in Finder, and copies the files locally with sequential reads and 4 MiB writes instead—showing live progress, allowing cancel at any time, and without blocking other apps using the share.

            Usage:
            • Tick “Enable ⌘V Interception” and grant Accessibility permission;
            • Copy files as usual within the same network share—the tool takes over automatically;
            • On conflict, choose per item: Keep Both / Replace / Skip;
            • You can also use the SMB client copy service under Finder → Services.

            See “Open Documentation” for permissions, conflict rules and status details.
            """
        )
        alert.alertStyle = .informational
        alert.addButton(withTitle: L10n.t("打开说明文档", "Open Documentation"))
        alert.addButton(withTitle: L10n.t("关闭", "Close"))

        if alert.runModal() == .alertFirstButtonReturn {
            revealReadme()
        }
    }

    /// 在访达中显示随 App 打包的 README.md；缺失时退而显示 App 本身所在位置
    private func revealReadme() {
        if let url = Bundle.main.url(forResource: "README", withExtension: "md") {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
        }
    }

    @objc private func quitApp(_ sender: Any?) {
        NSApp.terminate(nil)
    }

    private func checkAccessibility(prompt: Bool) -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    private func startPermissionPolling() {
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            let trusted = AXIsProcessTrusted()
            let wantEnabled = UserDefaults.standard.bool(forKey: self.kEnabledKey)

            if trusted && wantEnabled && !self.interceptor.isRunning {
                _ = self.interceptor.start()
            } else if !trusted && self.interceptor.isRunning {
                self.interceptor.stop()
            }
            self.updateUIState(isTrusted: trusted)
        }
    }

    private func updateUIState(isTrusted: Bool) {
        let wantEnabled = UserDefaults.standard.bool(forKey: kEnabledKey)
        toggleMenuItem.state = (wantEnabled && isTrusted) ? .on : .off

        if !isTrusted {
            statusMenuItem.title = L10n.t("状态：未获辅助功能权限（拦截未生效）", "Status: Accessibility permission required (interception off)")
        } else if interceptor.isRunning {
            statusMenuItem.title = L10n.t("状态：已就绪（⌘V 拦截运行中）", "Status: Ready (⌘V interception active)")
        } else {
            statusMenuItem.title = L10n.t("状态：已获权限（拦截已暂停）", "Status: Permission granted (interception paused)")
        }
    }

    private func showAccessibilityAlert() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L10n.t("需要辅助功能权限", "Accessibility Permission Required")
        alert.informativeText = L10n.t(
            "SMBClientCopy 需要辅助功能权限以监听 Finder 中的 ⌘V 快捷键。请在「系统设置 -> 隐私与安全性 -> 辅助功能」中勾选本应用。\n\n在此之前，您仍可通过 Finder 菜单栏「Finder -> 服务 -> 客户端拷贝到当前窗口」使用本工具。",
            "SMBClientCopy needs Accessibility permission to watch for ⌘V in Finder. Turn it on under System Settings -> Privacy & Security -> Accessibility.\n\nUntil then you can still use the tool from the SMB client copy service under Finder -> Services."
        )
        alert.alertStyle = .informational
        alert.addButton(withTitle: L10n.t("打开系统设置", "Open System Settings"))
        alert.addButton(withTitle: L10n.t("稍后", "Later"))

        if alert.runModal() == .alertFirstButtonReturn {
            openAccessibilitySettings(nil)
        }
    }
}