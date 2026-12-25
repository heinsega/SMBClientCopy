// File: src/ProgressWindowController.swift
// SMBClientCopy - SMB same-share client-side copy tool for macOS
// Copyright (C) 2026 heinsega
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

final class ProgressWindowController: NSWindowController, NSWindowDelegate {
    var onWindowClosed: (() -> Void)?

    private let sources: [URL]
    private let destination: URL
    private let engine = CopyEngine()

    private var titleLabel: NSTextField!
    private var fileNameLabel: NSTextField!
    private var progressIndicator: NSProgressIndicator!
    private var bytesLabel: NSTextField!
    private var speedAndEtaLabel: NSTextField!
    private var statusLabel: NSTextField!
    private var actionButton: NSButton!

    private var isFinished = false
    private var isCancelling = false
    private var autoCloseTimer: Timer?
    private var autoCloseRemaining = 0
    private let autoCloseSeconds = 10
    private var completionSound: NSSound?

    /// 结束态：决定完成/跳过/取消/出错时显示的文案，以及语言切换后如何重绘
    private enum EndState {
        case none
        case success
        case skipped
        case cancelled
        case failed(Error)
    }
    private var endState: EndState = .none
    private var countdownBase = ""

    // 进度阶段用于语言切换时重绘
    private var hasProgress = false
    private var currentFileNameText = ""
    private var lastSpeedBytesPerSec: Double = 0
    private var lastEtaSeconds: TimeInterval?
    private var lastBytesCopied: Int64 = 0
    private var lastTotalBytes: Int64 = 0

    private var languageObserver: NSObjectProtocol?

    init(sources: [URL], destination: URL) {
        self.sources = sources
        self.destination = destination

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 185),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.center()
        window.isReleasedWhenClosed = false

        super.init(window: window)
        window.delegate = self
        setupUI()
        bindEngine()
        languageObserver = NotificationCenter.default.addObserver(
            forName: L10n.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.relocalize()
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let observer = languageObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func setupUI() {
        guard let contentView = window?.contentView else { return }

        window?.title = L10n.t("SMB 客户端拷贝", "SMB Client Copy")

        titleLabel = makeLabel(text: destinationTitleText(), bold: true, size: 13)
        fileNameLabel = makeLabel(text: L10n.t("正在扫描文件...", "Scanning files..."), bold: false, size: 12)
        fileNameLabel.lineBreakMode = .byTruncatingMiddle
        fileNameLabel.textColor = .secondaryLabelColor

        progressIndicator = NSProgressIndicator()
        progressIndicator.style = .bar
        progressIndicator.isIndeterminate = false
        progressIndicator.minValue = 0
        progressIndicator.maxValue = 100
        progressIndicator.doubleValue = 0
        progressIndicator.translatesAutoresizingMaskIntoConstraints = false

        bytesLabel = makeLabel(text: "0 B / 0 B", bold: false, size: 11)
        bytesLabel.textColor = .secondaryLabelColor

        speedAndEtaLabel = makeLabel(text: idleSpeedText(), bold: false, size: 11)
        speedAndEtaLabel.textColor = .secondaryLabelColor
        speedAndEtaLabel.alignment = .right

        statusLabel = makeLabel(text: "", bold: false, size: 12)
        statusLabel.lineBreakMode = .byTruncatingTail

        actionButton = NSButton(title: L10n.t("取消", "Cancel"), target: self, action: #selector(actionButtonClicked(_:)))
        actionButton.bezelStyle = .rounded
        actionButton.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(titleLabel)
        contentView.addSubview(fileNameLabel)
        contentView.addSubview(progressIndicator)
        contentView.addSubview(bytesLabel)
        contentView.addSubview(speedAndEtaLabel)
        contentView.addSubview(statusLabel)
        contentView.addSubview(actionButton)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 18),
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),

            fileNameLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 6),
            fileNameLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            fileNameLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),

            progressIndicator.topAnchor.constraint(equalTo: fileNameLabel.bottomAnchor, constant: 12),
            progressIndicator.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            progressIndicator.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),

            bytesLabel.topAnchor.constraint(equalTo: progressIndicator.bottomAnchor, constant: 8),
            bytesLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),

            speedAndEtaLabel.topAnchor.constraint(equalTo: progressIndicator.bottomAnchor, constant: 8),
            speedAndEtaLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            speedAndEtaLabel.leadingAnchor.constraint(greaterThanOrEqualTo: bytesLabel.trailingAnchor, constant: 8),

            actionButton.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -16),
            actionButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            actionButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 80),

            statusLabel.centerYAnchor.constraint(equalTo: actionButton.centerYAnchor),
            statusLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            statusLabel.trailingAnchor.constraint(equalTo: actionButton.leadingAnchor, constant: -12)
        ])
    }

    private func makeLabel(text: String, bold: Bool, size: CGFloat) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size)
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }

    // MARK: - 本地化文案片段

    private func destinationTitleText() -> String {
        L10n.t("正在拷贝到「\(destination.lastPathComponent)」", "Copying to “\(destination.lastPathComponent)”")
    }

    private func idleSpeedText() -> String {
        L10n.t("速度：--  |  剩余时间：计算中...", "Speed: --  |  Time left: calculating...")
    }

    private func cancelledSpeedText() -> String {
        L10n.t("速度：--  |  剩余：--", "Speed: --  |  Left: --")
    }

    private func currentItemText(_ name: String) -> String {
        L10n.t("当前项目：\(name)", "Current item: \(name)")
    }

    private func progressSpeedText(speedBytesPerSec: Double, etaSeconds: TimeInterval?) -> String {
        let speedMB = speedBytesPerSec / (1024.0 * 1024.0)
        let speedStr = String(format: "%.1f MB/s", speedMB)
        let etaStr: String
        if let rem = etaSeconds {
            etaStr = formatDuration(rem)
        } else {
            etaStr = L10n.t("计算中...", "calculating...")
        }
        return L10n.t("速度：\(speedStr)  |  剩余：\(etaStr)", "Speed: \(speedStr)  |  Left: \(etaStr)")
    }

    // MARK: - 绑定

    private func bindEngine() {
        engine.onProgress = { [weak self] progress in
            DispatchQueue.main.async {
                self?.updateProgressUI(progress)
            }
        }

        engine.onConflict = { [weak self] fileName in
            var result = ConflictDecision(resolution: .keepBoth, applyToAll: false)
            DispatchQueue.main.sync {
                result = self?.promptConflictModal(fileName: fileName) ?? result
            }
            return result
        }

        engine.onCompletion = { [weak self] result in
            DispatchQueue.main.async {
                self?.handleCompletion(result)
            }
        }
    }

    func showAndStart() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        engine.start(sources: sources, destinationDirectory: destination)
    }

    @objc private func actionButtonClicked(_ sender: Any?) {
        if isFinished {
            close()
        } else {
            beginCancel()
        }
    }

    /// 进入取消流程：立刻冻结进度刷新并把速度/剩余时间置为不可用，等待引擎落定
    private func beginCancel() {
        guard !isCancelling else { return }
        isCancelling = true
        actionButton.isEnabled = false
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.stringValue = L10n.t("正在取消并清理临时文件...", "Cancelling and cleaning up temporary files...")
        speedAndEtaLabel.stringValue = cancelledSpeedText()
        engine.cancel()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if !isFinished {
            beginCancel()
            return false
        }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        autoCloseTimer?.invalidate()
        autoCloseTimer = nil
        onWindowClosed?()
    }

    private func updateProgressUI(_ progress: CopyProgress) {
        guard !isFinished && !isCancelling else { return }

        hasProgress = true
        currentFileNameText = progress.currentFileName
        lastSpeedBytesPerSec = progress.speedBytesPerSec
        lastEtaSeconds = progress.estimatedRemainingSeconds
        lastBytesCopied = progress.bytesCopied
        lastTotalBytes = progress.totalBytes

        fileNameLabel.stringValue = currentItemText(progress.currentFileName)

        if progress.totalBytes > 0 {
            let pct = (Double(progress.bytesCopied) / Double(progress.totalBytes)) * 100.0
            progressIndicator.doubleValue = min(100.0, max(0.0, pct))
        } else {
            progressIndicator.doubleValue = 100.0
        }

        let copiedStr = ByteCountFormatter.string(fromByteCount: progress.bytesCopied, countStyle: .file)
        let totalStr = ByteCountFormatter.string(fromByteCount: progress.totalBytes, countStyle: .file)
        bytesLabel.stringValue = "\(copiedStr) / \(totalStr)"

        speedAndEtaLabel.stringValue = progressSpeedText(
            speedBytesPerSec: progress.speedBytesPerSec,
            etaSeconds: progress.estimatedRemainingSeconds
        )
    }

    private func handleCompletion(_ result: Result<Void, Error>) {
        isFinished = true
        actionButton.title = L10n.t("关闭", "Close")
        actionButton.isEnabled = true

        switch result {
        case .success:
            if engine.copiedItemCount == 0 {
                // 全部顶层项目都在冲突处理时被「跳过」：没有实际拷贝任何内容，但同样 10 秒后自动关闭
                endState = .skipped
                progressIndicator.doubleValue = 0
                fileNameLabel.stringValue = L10n.t("没有项目需要拷贝", "Nothing to copy")
                statusLabel.textColor = .secondaryLabelColor
                startAutoCloseCountdown(base: L10n.t("已全部跳过", "All items skipped"))
            } else {
                endState = .success
                progressIndicator.doubleValue = 100.0
                fileNameLabel.stringValue = L10n.t("全部项目处理完毕", "All items processed")
                statusLabel.textColor = .systemGreen
                // 播放随包自带的完成音效，并开始 10 秒自动关闭倒计时
                playCompletionSound()
                startAutoCloseCountdown(base: L10n.t("拷贝完成", "Copy complete"))
            }
        case .failure(let error):
            if let copyErr = error as? CopyEngineError, case .cancelled = copyErr {
                // 进度条与字节数停在取消时的数值，文件名/速度行不再显示旧进度；取消同样 10 秒后自动关闭
                endState = .cancelled
                fileNameLabel.stringValue = L10n.t("已取消", "Cancelled")
                speedAndEtaLabel.stringValue = cancelledSpeedText()
                statusLabel.textColor = .secondaryLabelColor
                startAutoCloseCountdown(base: L10n.t("已取消（临时文件已清理）", "Cancelled (temporary files cleaned up)"))
            } else {
                // 拷贝报错：不自动关闭，等用户查看后手动关闭
                endState = .failed(error)
                statusLabel.textColor = .systemRed
                statusLabel.stringValue = error.localizedDescription
            }
        }
    }

    /// 完成音效优先播放随包自带的自合成音效 completion.wav（tools/makecompletion.py 生成，与 Finder 拷贝完成的
    /// Volume Mount 音色相近，无系统文件依赖）；万一资源缺失，依次退回系统 Volume Mount.aif、Glass
    private func playCompletionSound() {
        var sound: NSSound?
        if let bundled = Bundle.main.url(forResource: "completion", withExtension: "wav") {
            sound = NSSound(contentsOf: bundled, byReference: true)
        }
        if sound == nil {
            let finderPath = "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Volume Mount.aif"
            sound = NSSound(contentsOfFile: finderPath, byReference: true)
        }
        if sound == nil {
            sound = NSSound(named: NSSound.Name("Glass"))
        }
        completionSound = sound
        sound?.play()
    }

    /// 倒计时自动关闭窗口（拷贝完成 / 全部跳过 / 取消 均会倒计时；仅拷贝报错不自动关闭）
    private func startAutoCloseCountdown(base: String) {
        countdownBase = base
        autoCloseRemaining = autoCloseSeconds
        updateCountdownStatusText()
        autoCloseTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.autoCloseRemaining -= 1
            if self.autoCloseRemaining <= 0 {
                self.autoCloseTimer?.invalidate()
                self.autoCloseTimer = nil
                self.close()
            } else {
                self.updateCountdownStatusText()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        autoCloseTimer = timer
    }

    private func updateCountdownStatusText() {
        statusLabel.stringValue = countdownBase + L10n.countdownSuffix(autoCloseRemaining)
    }

    /// 切换语言后即时刷新当前窗口所有可见文案（不动正在进行的拷贝）
    private func relocalize() {
        window?.title = L10n.t("SMB 客户端拷贝", "SMB Client Copy")
        titleLabel.stringValue = destinationTitleText()
        actionButton.title = isFinished ? L10n.t("关闭", "Close") : L10n.t("取消", "Cancel")

        switch endState {
        case .none:
            if isCancelling {
                statusLabel.stringValue = L10n.t("正在取消并清理临时文件...", "Cancelling and cleaning up temporary files...")
                speedAndEtaLabel.stringValue = cancelledSpeedText()
            } else if hasProgress {
                fileNameLabel.stringValue = currentItemText(currentFileNameText)
                speedAndEtaLabel.stringValue = progressSpeedText(speedBytesPerSec: lastSpeedBytesPerSec, etaSeconds: lastEtaSeconds)
            } else {
                fileNameLabel.stringValue = L10n.t("正在扫描文件...", "Scanning files...")
                speedAndEtaLabel.stringValue = idleSpeedText()
            }
        case .success:
            fileNameLabel.stringValue = L10n.t("全部项目处理完毕", "All items processed")
            speedAndEtaLabel.stringValue = progressSpeedText(speedBytesPerSec: lastSpeedBytesPerSec, etaSeconds: lastEtaSeconds)
            countdownBase = L10n.t("拷贝完成", "Copy complete")
            updateCountdownStatusText()
        case .skipped:
            fileNameLabel.stringValue = L10n.t("没有项目需要拷贝", "Nothing to copy")
            speedAndEtaLabel.stringValue = progressSpeedText(speedBytesPerSec: lastSpeedBytesPerSec, etaSeconds: lastEtaSeconds)
            countdownBase = L10n.t("已全部跳过", "All items skipped")
            updateCountdownStatusText()
        case .cancelled:
            fileNameLabel.stringValue = L10n.t("已取消", "Cancelled")
            speedAndEtaLabel.stringValue = cancelledSpeedText()
            countdownBase = L10n.t("已取消（临时文件已清理）", "Cancelled (temporary files cleaned up)")
            updateCountdownStatusText()
        case .failed(let error):
            statusLabel.stringValue = error.localizedDescription
        }
    }

    private func promptConflictModal(fileName: String) -> ConflictDecision {
        guard self.window != nil else {
            return ConflictDecision(resolution: .keepBoth, applyToAll: false)
        }

        NSApp.activate(ignoringOtherApps: true)

        let alert = NSAlert()
        alert.messageText = L10n.t("目标位置已存在名为「\(fileName)」的项目", "An item named “\(fileName)” already exists in the destination")
        alert.informativeText = L10n.t("请选择处理方式：", "Choose how to handle it:")
        alert.alertStyle = .warning
        alert.addButton(withTitle: L10n.t("保留两者", "Keep Both"))
        alert.addButton(withTitle: L10n.t("替换", "Replace"))
        alert.addButton(withTitle: L10n.t("跳过", "Skip"))

        let checkbox = NSButton(checkboxWithTitle: L10n.t("应用到全部冲突项目", "Apply to all conflicts"), target: nil, action: nil)
        checkbox.state = .off
        alert.accessoryView = checkbox

        let response = alert.runModal()
        let applyAll = (checkbox.state == .on)

        switch response {
        case .alertFirstButtonReturn:
            return ConflictDecision(resolution: .keepBoth, applyToAll: applyAll)
        case .alertSecondButtonReturn:
            return ConflictDecision(resolution: .replace, applyToAll: applyAll)
        default:
            return ConflictDecision(resolution: .skip, applyToAll: applyAll)
        }
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let totalSec = max(0, Int(seconds.rounded()))
        let h = totalSec / 3600
        let m = (totalSec % 3600) / 60
        let s = totalSec % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        } else {
            return String(format: "%02d:%02d", m, s)
        }
    }
}