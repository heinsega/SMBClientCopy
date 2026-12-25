// File: src/PasteInterceptor.swift
// SMBClientCopy - SMB same-share client-side copy tool for macOS
// Copyright (C) 2026 heinsega
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import CoreGraphics
import Carbon.HIToolbox

final class PasteInterceptor {
    var onInterceptPaste: (([URL], URL) -> Void)?
    
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private(set) var isRunning: Bool = false
    
    func start() -> Bool {
        if isRunning { return true }
        guard AXIsProcessTrusted() else { return false }
        
        let eventMask: CGEventMask = (1 << CGEventType.keyDown.rawValue)
        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: { proxy, type, event, refcon -> Unmanaged<CGEvent>? in
                guard let refcon = refcon else {
                    return Unmanaged.passUnretained(event)
                }
                let interceptor = Unmanaged<PasteInterceptor>.fromOpaque(refcon).takeUnretainedValue()
                return interceptor.handleCGEvent(proxy: proxy, type: type, event: event)
            },
            userInfo: userInfo
        ) else {
            isRunning = false
            return false
        }
        
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            isRunning = false
            return false
        }
        
        self.eventTap = tap
        self.runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        isRunning = true
        return true
    }
    
    func stop() {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
        isRunning = false
    }
    
    private func handleCGEvent(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // 系统超时或用户禁用后自动恢复
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }
        
        guard type == .keyDown else {
            return Unmanaged.passUnretained(event)
        }
        
        // kVK_ANSI_V == 9
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        guard keyCode == Int64(kVK_ANSI_V) else {
            return Unmanaged.passUnretained(event)
        }
        
        // 严格要求只有 Command 键按下（排除 Option / Control / Shift）
        let flags = event.flags
        let requiredFlags: CGEventFlags = .maskCommand
        let forbiddenFlags: CGEventFlags = [.maskAlternate, .maskControl, .maskShift]
        guard flags.contains(requiredFlags) && flags.isDisjoint(with: forbiddenFlags) else {
            return Unmanaged.passUnretained(event)
        }
        
        // 条件 a: 前台应用为 Finder
        guard let frontApp = NSWorkspace.shared.frontmostApplication,
              frontApp.bundleIdentifier == "com.apple.finder" else {
            return Unmanaged.passUnretained(event)
        }
        
        // 条件 b: 剪贴板包含本地文件 URL
        let sources = FinderHelper.extractFileURLs(from: NSPasteboard.general)
        guard !sources.isEmpty else {
            return Unmanaged.passUnretained(event)
        }
        
        // 条件 c: 获取 Finder 目标目录并检查是否与所有源文件在同一 smbfs 挂载卷
        guard let destination = FinderHelper.getFinderInsertionLocation(),
              FinderHelper.areOnSameSMBVolume(sources: sources, destination: destination) else {
            return Unmanaged.passUnretained(event)
        }
        
        // 全部满足：触发客户端拷贝并吞掉按键事件（返回 nil）
        DispatchQueue.main.async { [weak self] in
            self?.onInterceptPaste?(sources, destination)
        }
        
        return nil
    }
}
