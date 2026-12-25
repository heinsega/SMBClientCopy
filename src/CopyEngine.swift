// File: src/CopyEngine.swift
// SMBClientCopy - SMB same-share client-side copy tool for macOS
// Copyright (C) 2026 heinsega
// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Darwin

enum ConflictResolution {
    case replace
    case skip
    case keepBoth
}

struct ConflictDecision {
    let resolution: ConflictResolution
    let applyToAll: Bool
}

struct CopyProgress {
    let currentFileName: String
    let bytesCopied: Int64
    let totalBytes: Int64
    let speedBytesPerSec: Double
    let estimatedRemainingSeconds: TimeInterval?
}

enum CopyEngineError: LocalizedError {
    case cancelled
    case sourceNotFound(String)
    case destinationNotWritable(String)
    case openSourceFailed(String, Int32)
    case openDestFailed(String, Int32)
    case readFailed(String, Int32)
    case writeFailed(String, Int32)
    case diskFull(String)
    case createDirectoryFailed(String, Int32)
    case renameFailed(String, Int32)
    case statFailed(String, Int32)
    
    var errorDescription: String? {
        switch self {
        case .cancelled:
            return L10n.t("拷贝已取消", "Copy cancelled")
        case .sourceNotFound(let name):
            return L10n.t("源文件不存在或已消失：\(name)", "Source file no longer exists: \(name)")
        case .destinationNotWritable(let path):
            return L10n.t("目标目录不可写或权限不足：\(path)", "Destination folder is not writable (permission denied): \(path)")
        case .openSourceFailed(let name, let err):
            return L10n.t("无法打开源文件「\(name)」：\(String(cString: strerror(err)))",
                          "Cannot open source file “\(name)”: \(String(cString: strerror(err)))")
        case .openDestFailed(let name, let err):
            return L10n.t("无法创建目标文件「\(name)」：\(String(cString: strerror(err)))",
                          "Cannot create destination file “\(name)”: \(String(cString: strerror(err)))")
        case .readFailed(let name, let err):
            return L10n.t("读取文件「\(name)」失败：\(String(cString: strerror(err)))",
                          "Failed to read file “\(name)”: \(String(cString: strerror(err)))")
        case .writeFailed(let name, let err):
            return L10n.t("写入文件「\(name)」失败：\(String(cString: strerror(err)))",
                          "Failed to write file “\(name)”: \(String(cString: strerror(err)))")
        case .diskFull(let name):
            return L10n.t("写入「\(name)」时磁盘空间不足", "Not enough disk space while writing “\(name)”")
        case .createDirectoryFailed(let name, let err):
            return L10n.t("创建目录「\(name)」失败：\(String(cString: strerror(err)))",
                          "Failed to create folder “\(name)”: \(String(cString: strerror(err)))")
        case .renameFailed(let name, let err):
            return L10n.t("重命名临时文件「\(name)」失败：\(String(cString: strerror(err)))",
                          "Failed to rename temporary file “\(name)”: \(String(cString: strerror(err)))")
        case .statFailed(let name, let err):
            return L10n.t("读取文件属性「\(name)」失败：\(String(cString: strerror(err)))",
                          "Failed to read attributes of “\(name)”: \(String(cString: strerror(err)))")
        }
    }
}

final class CopyEngine {
    private struct CopyItem {
        let sourceURL: URL
        let destURL: URL
        let isDirectory: Bool
        let isSymlink: Bool
        let size: Int64
        let mtime: timespec
        let mode: mode_t
    }
    
    // 4 MiB 缓冲区
    private let bufferSize: Int = 4 * 1024 * 1024
    
    private let cancelLock = NSLock()
    private var _isCancelled: Bool = false
    
    var isCancelled: Bool {
        cancelLock.lock()
        defer { cancelLock.unlock() }
        return _isCancelled
    }
    
    func cancel() {
        cancelLock.lock()
        _isCancelled = true
        cancelLock.unlock()
    }
    
    /// 本轮实际进入拷贝阶段的项数（顶层项目全部被「跳过」时为 0），在 onCompletion 之前写入
    private(set) var copiedItemCount: Int = 0
    
    var onProgress: ((CopyProgress) -> Void)?
    var onConflict: ((String) -> ConflictDecision)?
    var onCompletion: ((Result<Void, Error>) -> Void)?
    
    func start(sources: [URL], destinationDirectory: URL) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            do {
                try self.executeCopy(sources: sources, destinationDirectory: destinationDirectory)
                self.onCompletion?(.success(()))
            } catch {
                self.onCompletion?(.failure(error))
            }
        }
    }
    
    private func executeCopy(sources: [URL], destinationDirectory: URL) throws {
        // 校验目标目录可写性
        if access(destinationDirectory.path, W_OK) != 0 {
            throw CopyEngineError.destinationNotWritable(destinationDirectory.path)
        }
        
        var globalConflictResolution: ConflictResolution? = nil
        var workItems: [CopyItem] = []
        var totalBytes: Int64 = 0
        
        // 第一阶段：解析顶层冲突并递归扫描目录树
        for src in sources {
            if isCancelled { throw CopyEngineError.cancelled }
            
            var st = stat()
            if lstat(src.path, &st) != 0 {
                throw CopyEngineError.sourceNotFound(src.lastPathComponent)
            }
            
            var targetDest = destinationDirectory.appendingPathComponent(src.lastPathComponent)
            
            // 检查目标是否已存在
            var destSt = stat()
            if lstat(targetDest.path, &destSt) == 0 {
                let resolution: ConflictResolution
                if let cached = globalConflictResolution {
                    resolution = cached
                } else if let handler = onConflict {
                    let decision = handler(src.lastPathComponent)
                    if decision.applyToAll {
                        globalConflictResolution = decision.resolution
                    }
                    resolution = decision.resolution
                } else {
                    resolution = .keepBoth
                }
                
                switch resolution {
                case .skip:
                    continue
                case .replace:
                    // 如果源与目标路径完全相同（原地粘贴），自动改为保留两者防止自我覆盖销毁
                    if src.standardizedFileURL.path == targetDest.standardizedFileURL.path {
                        targetDest = makeUniqueURL(for: targetDest)
                    } else {
                        try removeExistingItem(at: targetDest)
                    }
                case .keepBoth:
                    targetDest = makeUniqueURL(for: targetDest)
                }
            }
            
            try collectItems(source: src, destination: targetDest, items: &workItems, totalBytes: &totalBytes)
        }
        
        copiedItemCount = workItems.count
        
        // 第二阶段：执行拷贝
        let startTime = Date()
        var lastReportTime = Date.distantPast
        var totalCopied: Int64 = 0
        
        // 分配 4 MiB 堆内存缓冲
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: bufferSize, alignment: 4096)
        defer { buffer.deallocate() }
        
        reportProgress(currentFile: L10n.t("准备中...", "Preparing..."), copied: 0, total: totalBytes, startTime: startTime, force: true, lastReport: &lastReportTime)
        
        for item in workItems {
            if isCancelled { throw CopyEngineError.cancelled }
            
            reportProgress(
                currentFile: item.sourceURL.lastPathComponent,
                copied: totalCopied,
                total: totalBytes,
                startTime: startTime,
                force: false,
                lastReport: &lastReportTime
            )
            
            if item.isDirectory {
                try createDirectoryIfNeeded(at: item.destURL, mode: item.mode)
            } else if item.isSymlink {
                try copySymlink(item: item)
            } else {
                try copyRegularFile(
                    item: item,
                    buffer: buffer,
                    totalCopied: &totalCopied,
                    totalBytes: totalBytes,
                    startTime: startTime,
                    lastReport: &lastReportTime
                )
            }
        }
        
        // 第三阶段：逆序恢复目录的 mtime（确保子文件写入不会刷新父目录时间）
        for item in workItems.reversed() where item.isDirectory {
            applyMtime(url: item.destURL, mtime: item.mtime)
        }
        
        reportProgress(
            currentFile: L10n.t("完成", "Done"),
            copied: totalCopied,
            total: totalBytes,
            startTime: startTime,
            force: true,
            lastReport: &lastReportTime
        )
    }
    
    private func collectItems(source: URL, destination: URL, items: inout [CopyItem], totalBytes: inout Int64) throws {
        if isCancelled { throw CopyEngineError.cancelled }
        
        var st = stat()
        guard lstat(source.path, &st) == 0 else {
            throw CopyEngineError.sourceNotFound(source.lastPathComponent)
        }
        
        let fileType = st.st_mode & S_IFMT
        let isDir = (fileType == S_IFDIR)
        let isLink = (fileType == S_IFLNK)
        let size: Int64 = (!isDir && !isLink) ? Int64(st.st_size) : 0
        
        let item = CopyItem(
            sourceURL: source,
            destURL: destination,
            isDirectory: isDir,
            isSymlink: isLink,
            size: size,
            mtime: st.st_mtimespec,
            mode: st.st_mode & 0o777
        )
        items.append(item)
        totalBytes += size
        
        if isDir {
            guard let dirPtr = opendir(source.path) else {
                throw CopyEngineError.openSourceFailed(source.lastPathComponent, errno)
            }
            defer { closedir(dirPtr) }
            
            var childNames: [String] = []
            while let entry = readdir(dirPtr) {
                let name = withUnsafePointer(to: &entry.pointee.d_name) { ptr in
                    ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN)) { cStr in
                        String(cString: cStr)
                    }
                }
                if name == "." || name == ".." { continue }
                childNames.append(name)
            }
            
            childNames.sort()
            for childName in childNames {
                let childSrc = source.appendingPathComponent(childName)
                let childDst = destination.appendingPathComponent(childName)
                try collectItems(source: childSrc, destination: childDst, items: &items, totalBytes: &totalBytes)
            }
        }
    }
    
    private func createDirectoryIfNeeded(at url: URL, mode: mode_t) throws {
        let dirMode = mode != 0 ? mode : 0o755
        if mkdir(url.path, dirMode) != 0 {
            if errno != EEXIST {
                throw CopyEngineError.createDirectoryFailed(url.lastPathComponent, errno)
            }
        }
    }
    
    private func copySymlink(item: CopyItem) throws {
        var linkBuf = [CChar](repeating: 0, count: Int(PATH_MAX) + 1)
        let len = readlink(item.sourceURL.path, &linkBuf, Int(PATH_MAX))
        guard len >= 0 else {
            throw CopyEngineError.readFailed(item.sourceURL.lastPathComponent, errno)
        }
        linkBuf[len] = 0
        let targetStr = String(cString: linkBuf)
        
        _ = unlink(item.destURL.path)
        if symlink(targetStr, item.destURL.path) != 0 {
            throw CopyEngineError.writeFailed(item.destURL.lastPathComponent, errno)
        }
    }
    
    private func copyRegularFile(
        item: CopyItem,
        buffer: UnsafeMutableRawPointer,
        totalCopied: inout Int64,
        totalBytes: Int64,
        startTime: Date,
        lastReport: inout Date
    ) throws {
        let srcPath = item.sourceURL.path
        let finalDestURL = item.destURL
        let parentDir = finalDestURL.deletingLastPathComponent()
        let tempName = ".\(finalDestURL.lastPathComponent).part"
        let tempDestURL = parentDir.appendingPathComponent(tempName)
        
        let srcFd = open(srcPath, O_RDONLY)
        guard srcFd >= 0 else {
            let err = errno
            if err == ENOENT {
                throw CopyEngineError.sourceNotFound(item.sourceURL.lastPathComponent)
            }
            throw CopyEngineError.openSourceFailed(item.sourceURL.lastPathComponent, err)
        }
        defer { close(srcFd) }
        
        var st = stat()
        guard fstat(srcFd, &st) == 0 else {
            throw CopyEngineError.statFailed(item.sourceURL.lastPathComponent, errno)
        }
        let fileMode: mode_t = (st.st_mode & 0o777) != 0 ? (st.st_mode & 0o777) : 0o644
        
        _ = unlink(tempDestURL.path)
        
        let dstFd = open(tempDestURL.path, O_WRONLY | O_CREAT | O_TRUNC, fileMode)
        guard dstFd >= 0 else {
            let err = errno
            if err == EACCES || err == EPERM || err == EROFS {
                throw CopyEngineError.destinationNotWritable(parentDir.path)
            }
            throw CopyEngineError.openDestFailed(tempName, err)
        }
        
        var dstClosed = false
        var success = false
        defer {
            if !dstClosed {
                close(dstFd)
            }
            if !success {
                _ = unlink(tempDestURL.path)
            }
        }
        
        while true {
            if isCancelled {
                throw CopyEngineError.cancelled
            }
            
            let bytesRead = read(srcFd, buffer, bufferSize)
            if bytesRead == 0 {
                break
            }
            if bytesRead < 0 {
                let err = errno
                if err == EINTR { continue }
                throw CopyEngineError.readFailed(item.sourceURL.lastPathComponent, err)
            }
            
            var offset = 0
            while offset < bytesRead {
                if isCancelled {
                    throw CopyEngineError.cancelled
                }
                let ptr = buffer.advanced(by: offset)
                let written = write(dstFd, ptr, bytesRead - offset)
                if written < 0 {
                    let err = errno
                    if err == EINTR { continue }
                    if err == ENOSPC {
                        throw CopyEngineError.diskFull(finalDestURL.lastPathComponent)
                    }
                    throw CopyEngineError.writeFailed(finalDestURL.lastPathComponent, err)
                }
                offset += written
                totalCopied += Int64(written)
            }
            
            reportProgress(
                currentFile: item.sourceURL.lastPathComponent,
                copied: totalCopied,
                total: totalBytes,
                startTime: startTime,
                force: false,
                lastReport: &lastReport
            )
        }
        
        if isCancelled {
            throw CopyEngineError.cancelled
        }
        
        _ = fsync(dstFd)
        if close(dstFd) != 0 {
            dstClosed = true
            let err = errno
            if err == ENOSPC {
                throw CopyEngineError.diskFull(finalDestURL.lastPathComponent)
            }
            throw CopyEngineError.writeFailed(finalDestURL.lastPathComponent, err)
        }
        dstClosed = true
        
        if rename(tempDestURL.path, finalDestURL.path) != 0 {
            throw CopyEngineError.renameFailed(finalDestURL.lastPathComponent, errno)
        }
        
        applyMtime(url: finalDestURL, mtime: st.st_mtimespec)
        success = true
    }
    
    private func applyMtime(url: URL, mtime: timespec) {
        var times = [
            timespec(tv_sec: 0, tv_nsec: Int(UTIME_NOW)),
            mtime
        ]
        _ = utimensat(AT_FDCWD, url.path, &times, AT_SYMLINK_NOFOLLOW)
    }
    
    private func makeUniqueURL(for url: URL) -> URL {
        let dir = url.deletingLastPathComponent()
        let ext = url.pathExtension
        let baseName = url.deletingPathExtension().lastPathComponent
        
        var index = 2
        while true {
            let candidateName: String
            if ext.isEmpty {
                candidateName = "\(baseName) \(index)"
            } else {
                candidateName = "\(baseName) \(index).\(ext)"
            }
            let candidateURL = dir.appendingPathComponent(candidateName)
            var st = stat()
            if lstat(candidateURL.path, &st) != 0 {
                return candidateURL
            }
            index += 1
        }
    }
    
    private func removeExistingItem(at url: URL) throws {
        var st = stat()
        guard lstat(url.path, &st) == 0 else { return }
        
        if (st.st_mode & S_IFMT) == S_IFDIR {
            if let dirPtr = opendir(url.path) {
                while let entry = readdir(dirPtr) {
                    let name = withUnsafePointer(to: &entry.pointee.d_name) { ptr in
                        ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN)) { cStr in
                            String(cString: cStr)
                        }
                    }
                    if name == "." || name == ".." { continue }
                    try removeExistingItem(at: url.appendingPathComponent(name))
                }
                closedir(dirPtr)
            }
            if rmdir(url.path) != 0 {
                throw CopyEngineError.destinationNotWritable(url.path)
            }
        } else {
            if unlink(url.path) != 0 {
                throw CopyEngineError.destinationNotWritable(url.path)
            }
        }
    }
    
    private func reportProgress(
        currentFile: String,
        copied: Int64,
        total: Int64,
        startTime: Date,
        force: Bool,
        lastReport: inout Date
    ) {
        let now = Date()
        if !force && now.timeIntervalSince(lastReport) < 0.08 {
            return
        }
        lastReport = now
        
        let elapsed = now.timeIntervalSince(startTime)
        let speed: Double = elapsed > 0.05 ? Double(copied) / elapsed : 0
        let remaining: TimeInterval?
        if speed > 1024 && total > copied {
            remaining = Double(total - copied) / speed
        } else if copied >= total && total > 0 {
            remaining = 0
        } else {
            remaining = nil
        }
        
        let progress = CopyProgress(
            currentFileName: currentFile,
            bytesCopied: copied,
            totalBytes: total,
            speedBytesPerSec: speed,
            estimatedRemainingSeconds: remaining
        )
        onProgress?(progress)
    }
}
