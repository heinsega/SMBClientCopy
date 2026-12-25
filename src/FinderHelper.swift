// File: src/FinderHelper.swift
// SMBClientCopy - SMB same-share client-side copy tool for macOS
// Copyright (C) 2026 heinsega
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import ApplicationServices
import Foundation
import Darwin

struct SMBVolumeInfo: Equatable {
    let fsTypeName: String
    let mountOnName: String
}

enum FinderHelper {
    /// 获取目标路径的文件系统挂载信息
    static func getVolumeInfo(for url: URL) -> SMBVolumeInfo? {
        var statBuf = statfs()
        let path = url.path
        guard statfs(path, &statBuf) == 0 else {
            return nil
        }
        
        let fsType = withUnsafePointer(to: &statBuf.f_fstypename) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: Int(MFSTYPENAMELEN)) { cStr in
                String(cString: cStr)
            }
        }
        
        let mntOn = withUnsafePointer(to: &statBuf.f_mntonname) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { cStr in
                String(cString: cStr)
            }
        }
        
        return SMBVolumeInfo(fsTypeName: fsType, mountOnName: mntOn)
    }
    
    /// 通过 Accessibility API 读取 Finder 最前窗口的路径栏，得到插入目标目录。
    /// 不使用 AppleEvents/AppleScript（不需要「自动化 → 访达」权限），调用方需已获得辅助功能权限。
    /// 语义对齐 Finder 的 insertion location：选中文件夹 → 该文件夹；选中文件或无选中 → 窗口所在目录；桌面 → nil。
    static func getFinderInsertionLocation() -> URL? {
        guard let finder = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "com.apple.finder" }) else {
            return nil
        }
        let axApp = AXUIElementCreateApplication(finder.processIdentifier)
        AXUIElementSetMessagingTimeout(axApp, 0.25)
        
        var winRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &winRef) == .success,
              let winRef = winRef else {
            return nil
        }
        let window = winRef as! AXUIElement
        
        guard let urls = readPathBarURLs(in: window), !urls.isEmpty else {
            return nil
        }
        
        // 路径栏末尾可能跟着「当前选中项」：从后往前取最后一个仍是目录的路径
        let desktopURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop").standardizedFileURL
        for url in urls.reversed() {
            var st = stat()
            guard stat(url.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else { continue }
            let targetURL = url.standardizedFileURL
            // 目标为 ~/Desktop 时一律不拦截
            if targetURL.path == desktopURL.path { return nil }
            return targetURL
        }
        return nil
    }
    
    /// 读取 Finder 窗口底部路径栏（AXList，子元素为带 AXURL 的 AXStaticText）里的各级路径（按从根到当前项顺序）
    private static func readPathBarURLs(in window: AXUIElement) -> [URL]? {
        var queue: [(AXUIElement, Int)] = [(window, 0)]
        var visited = 0
        while !queue.isEmpty && visited < 160 {
            let (el, depth) = queue.removeFirst()
            visited += 1
            if stringAttribute(el, "AXRole") == "AXList" {
                var kidsRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(el, "AXChildren" as CFString, &kidsRef) == .success,
                   let kids = kidsRef as? [AXUIElement], let first = kids.first,
                   stringAttribute(first, "AXRole") == "AXStaticText",
                   hasAttribute(first, "AXURL") {
                    var urls: [URL] = []
                    for child in kids {
                        var urlRef: CFTypeRef?
                        guard AXUIElementCopyAttributeValue(child, "AXURL" as CFString, &urlRef) == .success else { continue }
                        if let url = urlRef as? URL {
                            urls.append(url)
                        } else if let s = urlRef as? String, let url = URL(string: s) {
                            urls.append(url)
                        }
                    }
                    return urls
                }
            }
            if depth < 3 {
                var kidsRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(el, "AXChildren" as CFString, &kidsRef) == .success,
                   let kids = kidsRef as? [AXUIElement] {
                    for k in kids { queue.append((k, depth + 1)) }
                }
            }
        }
        return nil
    }
    
    private static func stringAttribute(_ el: AXUIElement, _ name: String) -> String {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success else { return "" }
        return (v as? String) ?? ""
    }
    
    private static func hasAttribute(_ el: AXUIElement, _ name: String) -> Bool {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success
    }
    
    /// 从剪贴板提取本地文件 URL 列表
    static func extractFileURLs(from pasteboard: NSPasteboard) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true
        ]
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL], !urls.isEmpty else {
            return []
        }
        return urls.filter { $0.isFileURL }
    }
    
    /// 校验所有源文件与目标目录是否位于同一个 smbfs 挂载卷
    static func areOnSameSMBVolume(sources: [URL], destination: URL) -> Bool {
        guard !sources.isEmpty else { return false }
        guard let destVol = getVolumeInfo(for: destination), destVol.fsTypeName == "smbfs" else {
            return false
        }
        
        for src in sources {
            guard FileManager.default.fileExists(atPath: src.path) else {
                return false
            }
            guard let srcVol = getVolumeInfo(for: src),
                  srcVol.fsTypeName == "smbfs",
                  srcVol.mountOnName == destVol.mountOnName else {
                return false
            }
        }
        return true
    }
}
