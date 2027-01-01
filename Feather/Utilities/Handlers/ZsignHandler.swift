//
//  ZsignHandler.swift
//  Feather
//
//  Created by samara on 17.04.2025.
//

import Foundation
import CryptoKit
import Zsign
import UIKit
import OSLog

final class ZsignHandler {
	var hadError: Error?
	
	private var _appUrl: URL
	private var _options: Options
	private var _certificate: CertificatePair?
	
	init(
		appUrl: URL,
		options: Options = OptionsManager.shared.options,
		cert: CertificatePair? = nil
	) {
		self._appUrl = appUrl
		self._options = options
		self._certificate = cert
	}
	
	func disinject() async throws {
		guard !_options.disInjectionFiles.isEmpty else {
			return
		}
		
		let bundle = Bundle(url: _appUrl)
		let execPath = _appUrl.appendingPathComponent(bundle?.exec ?? "").relativePath
		
		if !Zsign.removeDylibs(appExecutable: execPath, using: _options.disInjectionFiles) {
			throw SigningFileHandlerError.disinjectFailed
		}
	}
	
	func sign() async throws {
		guard let cert = _certificate else {
			throw SigningFileHandlerError.missingCertifcate
		}

		// Đường dẫn entitlements: kiểm tra tồn tại trước khi đưa vào zsign,
		// tránh zsign lặng lẽ ký bằng bộ quyền rỗng (app mất hết quyền chứng chỉ).
		var entitlementsPath = _options.appEntitlementsFile?.path ?? ""
		if entitlementsPath.isEmpty {
			Logger.signing.error("Ký: chưa có file entitlements, zsign dùng mặc định của hồ sơ")
		} else if !FileManager.default.fileExists(atPath: entitlementsPath) {
			Logger.signing.error("Ký: file entitlements không tồn tại — \(entitlementsPath)")
			entitlementsPath = ""
		} else {
			Logger.signing.info("Ký: dùng entitlements \(entitlementsPath)")
		}
		
		guard let profileURL = Storage.shared.getFile(.provision, from: cert),
			  let original = try? Data(contentsOf: profileURL), !original.isEmpty else {
			throw KoraProfileCheck.Problem.unreadable
		}
		guard let identity = Storage.shared.getFile(.certificate, from: cert) else {
			throw KoraToolError("Không tìm được tệp P12 của chứng chỉ đang chọn.")
		}
		// Zsign can return early without running its completion handler.
		let signed = Zsign.sign(
			appPath: _appUrl.relativePath,
			provisionPath: profileURL.path,
			p12Path: identity.path,
			p12Password: cert.password ?? "",
			entitlementsPath: entitlementsPath,
			removeProvision: false,
			completion: { success in
				if !success { self.hadError = SigningFileHandlerError.signFailed }
			}
		)
		if hadError != nil { throw KoraToolError("Không ký được gói ứng dụng. Hãy kiểm tra Info.plist, tệp thực thi và các thành phần bên trong.") }
        guard signed else { throw KoraToolError("Không khởi tạo được bộ ký. Hãy kiểm tra P12, mật khẩu, hồ sơ và đường dẫn ứng dụng.") }
		try KoraProfileCheck.verify(app: _appUrl, original: original, remove: false)
	}
	
	func adhocSign() async throws {
		let _ = Zsign.sign(
			appPath: _appUrl.relativePath,
			entitlementsPath: _options.appEntitlementsFile?.path ?? "",
			adhoc: true,
			removeProvision: _options.removeProvisioning,
			completion: { success in
				if !success {
					self.hadError = SigningFileHandlerError.signFailed
				}
			}
		)
	}
}

// BEGIN KORA PROFILE CHECK
enum KoraProfileCheck {
    enum Problem: LocalizedError {
        case unreadable, missing, changed, unsealed, unexpected
        var errorDescription: String? {
            switch self {
            case .unreadable: return "Không đọc được hồ sơ cấp phép của chứng chỉ đã chọn."
            case .missing: return "Không tìm thấy hồ sơ cấp phép trong ứng dụng sau khi ký."
            case .changed: return "Hồ sơ trong ứng dụng khác với hồ sơ đã chọn."
            case .unsealed: return "Chữ ký tài nguyên không khớp với hồ sơ cấp phép."
            case .unexpected: return "Ứng dụng vẫn còn hồ sơ dù đã chọn xóa."
            }
        }
    }

    static func verify(app: URL, original: Data, remove: Bool) throws {
        let name = "embedded.mobileprovision"
        let destination = app.appendingPathComponent(name)
        let resources = app.appendingPathComponent("_CodeSignature/CodeResources")
        guard let data = try? Data(contentsOf: resources),
              let plist = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any],
              let files = plist["files2"] as? [String: Any] else {
            throw Problem.unsealed
        }
        if remove {
            guard !FileManager.default.fileExists(atPath: destination.path), files[name] == nil else {
                throw Problem.unexpected
            }
            return
        }
        guard let actual = try? Data(contentsOf: destination), !actual.isEmpty else { throw Problem.missing }
        guard actual == original else { throw Problem.changed }
        guard let entry = files[name] as? [String: Any],
              let digest = entry["hash2"] as? Data,
              digest == Data(CryptoKit.SHA256.hash(data: actual)) else { throw Problem.unsealed }
    }
}
// END KORA PROFILE CHECK
