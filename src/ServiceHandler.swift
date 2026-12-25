// File: src/ServiceHandler.swift
// SMBClientCopy - SMB same-share client-side copy tool for macOS
// Copyright (C) 2026 heinsega
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

final class ServiceHandler: NSObject {
    var onServiceCopyRequest: (([URL], URL) -> Void)?
    
    @objc func copyClientSideToFrontWindow(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let sources = FinderHelper.extractFileURLs(from: pboard)
        guard !sources.isEmpty else {
            error.pointee = L10n.t("未从 Finder 获取到有效文件", "No valid files received from Finder") as NSString
            return
        }
        
        guard let destination = FinderHelper.getFinderInsertionLocation() else {
            error.pointee = L10n.t("无法获取 Finder 当前窗口目录（或当前为桌面）", "Cannot determine the front Finder window's folder (or it is the Desktop)") as NSString
            return
        }
        
        onServiceCopyRequest?(sources, destination)
    }
}
