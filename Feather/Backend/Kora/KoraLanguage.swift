//
//  KoraLanguage.swift
//  KORA
//
//  Đổi ngôn ngữ giao diện ngay trong app.
//  Thứ tự ưu tiên khi nạp bản dịch: ngôn ngữ đã chọn → zh-Hans (cho zh-Hant) → en → vi.
//

import Foundation
import SwiftUI
import Combine

enum KoraLanguage: String, CaseIterable, Identifiable {
    case vi
    case en
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"

    static let defaultsKey = "kora.language"
    static let fallback: KoraLanguage = .vi

    var id: String { rawValue }

    var title: String {
        switch self {
        case .vi: return "Tiếng Việt"
        case .en: return "English"
        case .zhHans: return "简体中文"
        case .zhHant: return "繁體中文"
        }
    }

    var subtitle: String {
        switch self {
        case .vi: return "Ngôn ngữ gốc của KORA"
        case .en: return "English interface"
        case .zhHans: return "简体中文界面"
        case .zhHant: return "繁體中文介面"
        }
    }

    /// Mã .lproj thật sự được nạp. Catalog hiện có zh-Hans, chưa có zh-Hant,
    /// nên zh-Hant dùng tạm nội dung zh-Hans thay vì rơi về tiếng Việt.
    var bundleCode: String {
        switch self {
        case .zhHant: return "zh-Hans"
        default: return rawValue
        }
    }

    var locale: Locale { Locale(identifier: bundleCode) }

    static var current: KoraLanguage {
        KoraLanguage(rawValue: UserDefaults.standard.string(forKey: defaultsKey) ?? "") ?? fallback
    }
}

extension Notification.Name {
    static let koraLanguageDidChange = Notification.Name("kora.language.didChange")
}

final class KoraLanguageStore: ObservableObject {
    static let shared = KoraLanguageStore()

    @Published var language: KoraLanguage {
        didSet {
            guard oldValue != language else { return }
            UserDefaults.standard.set(language.rawValue, forKey: KoraLanguage.defaultsKey)
            NotificationCenter.default.post(name: .koraLanguageDidChange, object: nil)
        }
    }

    private init() {
        UserDefaults.standard.register(defaults: [KoraLanguage.defaultsKey: KoraLanguage.fallback.rawValue])
        language = KoraLanguage.current
    }
}
