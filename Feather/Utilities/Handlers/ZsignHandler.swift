//
//  ZsignHandler.swift
//  Feather
//
//  Created by samara on 17.04.2025.
//

import Foundation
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
	
	/// Hồ sơ chứng chỉ (mobileprovision) của chứng chỉ đang dùng — phải tồn tại và không rỗng.
	private func _provisionPath(for cert: CertificatePair) -> String {
		guard
			let url = Storage.shared.getFile(.provision, from: cert),
			FileManager.default.fileExists(atPath: url.path),
			let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? NSNumber,
			size.intValue > 0
		else {
			Logger.signing.error("Ký: thiếu hồ sơ chứng chỉ (mobileprovision) — app sẽ không nhận được quyền")
			return ""
		}
		
		Logger.signing.info("Ký: nhúng hồ sơ \(url.lastPathComponent) (\(size.intValue) byte)")
		return url.path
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
		
		let provisionPath = _provisionPath(for: cert)
		
		// Ký đầy đủ: LUÔN nhúng file mobileprovision (removeProvision = false).
		// Bản cũ truyền !_options.removeProvisioning -> mặc định true -> zsign XOÁ
		// embedded.mobileprovision ngay sau khi ký, app cài được nhưng mất hết quyền.
		if _options.removeProvisioning {
			Logger.signing.error("Ký: bỏ qua tuỳ chọn 'Remove Provisioning' — KORA bắt buộc nhúng hồ sơ")
		}
		
		let _ = Zsign.sign(
			appPath: _appUrl.relativePath,
			provisionPath: provisionPath,
			p12Path: Storage.shared.getFile(.certificate, from: cert)?.path ?? "",
			p12Password: cert.password ?? "",
			entitlementsPath: entitlementsPath,
			removeProvision: false,
			completion: { success in
				if !success {
					self.hadError = SigningFileHandlerError.signFailed
				}
			}
		)
	}
	
	func adhocSign() async throws {
		let _ = Zsign.sign(
			appPath: _appUrl.relativePath,
			entitlementsPath: _options.appEntitlementsFile?.path ?? "",
			adhoc: true,
			removeProvision: false,
			completion: { success in
				if !success {
					self.hadError = SigningFileHandlerError.signFailed
				}
			}
		)
	}
}
