// File: src/L10n.swift
// SMBClientCopy - SMB same-share client-side copy tool for macOS
// Copyright (C) 2026 heinsega
// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

enum AppLanguage: String, CaseIterable {
    case system = "system"
    case simplifiedChinese = "zh-Hans"
    case english = "en"
}

/// 极简内存内本地化：
/// - 偏好「跟随系统」时，系统首选语言是简体中文（zh-Hans）才用中文，其余一律英文；
/// - 菜单里可手动强制「简体中文」或「English」；切换后发送通知让已打开的窗口即时刷新文案。
enum L10n {
    static let didChangeNotification = Notification.Name("L10nDidChangeLanguage")
    private static let preferenceKey = "AppLanguage"

    static var preference: AppLanguage {
        get {
            if let raw = UserDefaults.standard.string(forKey: preferenceKey),
               let lang = AppLanguage(rawValue: raw) {
                return lang
            }
            return .system
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: preferenceKey)
        }
    }

    /// 当前实际生效的语言：简体中文或英文
    static var effective: AppLanguage {
        switch preference {
        case .simplifiedChinese:
            return .simplifiedChinese
        case .english:
            return .english
        case .system:
            let preferred = Locale.preferredLanguages.first ?? "en"
            return isSimplifiedChinese(preferred) ? .simplifiedChinese : .english
        }
    }

    static var isChinese: Bool { effective == .simplifiedChinese }

    /// 仅把简体中文系（zh-Hans / zh-CN / zh-SG / 裸 zh）判为中文；繁体（zh-Hant、zh-TW、zh-HK、zh-MO）一律英文
    private static func isSimplifiedChinese(_ identifier: String) -> Bool {
        let l = identifier.lowercased()
        if l.hasPrefix("zh-hant") || l.hasPrefix("zh-tw") || l.hasPrefix("zh-hk") || l.hasPrefix("zh-mo") {
            return false
        }
        return l == "zh" || l.hasPrefix("zh-hans") || l.hasPrefix("zh-cn") || l.hasPrefix("zh-sg")
    }

    /// 取当前语言对应文案
    static func t(_ zh: String, _ en: String) -> String {
        isChinese ? zh : en
    }

    /// 倒计时后缀，例如「 · 10 秒后自动关闭」/「 · closing in 10s」
    static func countdownSuffix(_ seconds: Int) -> String {
        t(" · \(seconds) 秒后自动关闭", " · closing in \(seconds)s")
    }
}