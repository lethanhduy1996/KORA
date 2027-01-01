//
//  ShareViewController.swift
//  KORA Share Extension
//
//  Nhận tệp .ipa / .tipa / .zip từ menu Chia sẻ của iOS (Safari, Files,
//  Telegram…), chép vào App Group rồi gọi KORA mở lên bằng URL scheme.
//
//  ⚠️ Cần làm trong Xcode (không tạo được từ trong app):
//  1. File → New → Target → Share Extension, tên "KoraShare".
//  2. Đặt file này làm lớp chính của target (xóa ShareViewController mặc định).
//  3. Signing & Capabilities → + App Groups → chọn group.com.duyle.vietsign
//     cho cả KORA và KoraShare.
//  4. Build Settings → Info.plist của target: NSExtensionActivationRule =
//     NSExtensionActivationSupportsFileWithMaxCount = 1
//  5. Trong KORA, FeatherApp._handleURL đã nhận "feather://import-shared".
//

import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    private let appGroup = "group.com.duyle.vietsign"

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        handle()
    }

    private func handle() {
        let providers = (extensionContext?.inputItems as? [NSExtensionItem])?
            .flatMap { $0.attachments ?? [] } ?? []

        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.data.identifier) }) else {
            finish("Không có tệp nào để nhập.")
            return
        }

        provider.loadFileRepresentation(forTypeIdentifier: UTType.data.identifier) { [weak self] url, error in
            guard let self else { return }
            guard let url else {
                self.finish(error?.localizedDescription ?? "Không đọc được tệp.")
                return
            }

            let ext = url.pathExtension.lowercased()
            guard ["ipa", "tipa", "zip"].contains(ext) else {
                self.finish("KORA chỉ nhận .ipa, .tipa và .zip.")
                return
            }

            guard
                let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: self.appGroup)
            else {
                self.finish("Thiếu App Group. Bật App Groups trong Xcode trước.")
                return
            }

            let inbox = container.appendingPathComponent("Inbox", isDirectory: true)
            try? FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)

            let destination = inbox.appendingPathComponent("\(UUID().uuidString).\(ext)")
            do {
                try FileManager.default.copyItem(at: url, to: destination)
                self.openApp()
            } catch {
                self.finish("Không chép được tệp: \(error.localizedDescription)")
            }
        }
    }

    private func openApp() {
        guard let url = URL(string: "feather://import-shared") else {
            finish(nil)
            return
        }
        extensionContext?.open(url) { [weak self] _ in
            self?.finish(nil)
        }
    }

    private func finish(_ message: String?) {
        DispatchQueue.main.async {
            if let message {
                let alert = UIAlertController(title: "KORA", message: message, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in
                    self.extensionContext?.completeRequest(returningItems: nil)
                })
                self.present(alert, animated: true)
            } else {
                self.extensionContext?.completeRequest(returningItems: nil)
            }
        }
    }
}
