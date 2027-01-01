//
//  SigningHandler.swift
//  Feather
//
//  Created by samara on 17.04.2025.
//

import Foundation
import ZsignC
import UIKit
import OSLog

final class SigningHandler: NSObject {
	private let _fileManager = FileManager.default
	private let _uuid = UUID().uuidString
	private var _movedAppPath: URL?
	// using uuid string is the best way to find the
	// app we want to sign, it does not matter what
	// type of app it is
	private var _app: AppInfoPresentable
	private var _options: Options
	private let _uniqueWorkDir: URL
	// the options struct is not gonna decode these so
	// we're just going to do this. If appicon is not
	// specified, we're not going to modify the app
	// icon. If the cert pair is not there, fallback
	// to adhoc signing (if the option is on, otherwise
	// throw an error
	var appIcon: UIImage?
	var appCertificate: CertificatePair?
	/// Bộ quyền cuối cùng đã gộp (dùng để đối chiếu sau khi ký)
	private var _resolvedEntitlements: [String: Any]?
	private var _restoreEntitlementsFile: URL?
	private var _didOverrideEntitlementsFile = false
	
	init(app: AppInfoPresentable, options: Options = OptionsManager.shared.options) {
		self._app = app
		self._options = options
		self._uniqueWorkDir = _fileManager.temporaryDirectory
			.appendingPathComponent("FeatherSigning_\(_uuid)", isDirectory: true)
		super.init()
	}
	
	func copy() async throws {
		guard let appUrl = Storage.shared.getAppDirectory(for: _app) else {
			throw SigningFileHandlerError.appNotFound
		}

		try _fileManager.createDirectoryIfNeeded(at: _uniqueWorkDir)
		
		let movedAppURL = _uniqueWorkDir.appendingPathComponent(appUrl.lastPathComponent)
		
		try _fileManager.copyItem(at: appUrl, to: movedAppURL)
		_movedAppPath = movedAppURL
		Logger.misc.info("[\(self._uuid)] Moved Payload to: \(movedAppURL.path)")
	}
	
	func modify() async throws {
		guard let movedAppPath = _movedAppPath else {
			throw SigningFileHandlerError.appNotFound
		}
		
		guard
			let infoDictionary = NSDictionary(
				contentsOf: movedAppPath.appendingPathComponent("Info.plist")
			)?.mutableCopy() as? NSMutableDictionary
		else {
			throw SigningFileHandlerError.infoPlistNotFound
		}
		
		if
			let identifier = _options.appIdentifier,
			let oldIdentifier = infoDictionary["CFBundleIdentifier"] as? String,
            oldIdentifier != identifier
		{
			try await _modifyPluginIdentifiers(old: oldIdentifier, new: identifier, for: movedAppPath)
		}
		
		try await _modifyDict(using: infoDictionary, with: _options, to: movedAppPath)
		
		if let icon = appIcon {
			try await _modifyDict(using: infoDictionary, for: icon, to: movedAppPath)
		}
		
		if let name = _options.appName {
			try await _modifyLocalesForName(name, for: movedAppPath)
		}
		
		if !_options.removeFiles.isEmpty {
			try await _removeFiles(for: movedAppPath, from: _options.removeFiles)
		}
		
		try await _removePresetFiles(for: movedAppPath)
		try await _removeWatchIfNeeded(for: movedAppPath)
		
		if _options.experiment_supportLiquidGlass {
			try await _locateMachosAndChangeToSDK26(for: movedAppPath)
		}
		
		if _options.experiment_replaceSubstrateWithEllekit {
			try await _inject(for: movedAppPath, with: _options)
		} else {
			if !_options.injectionFiles.isEmpty {
				try await _inject(for: movedAppPath, with: _options)
			}
		}
		
		// iOS "26" (19) needs special treatment
		try await _locateMachosAndFixupArm64eSlice(for: movedAppPath)
		
		if _options.signingOption == .default && appCertificate != nil {
			try await _mergeEntitlements(for: movedAppPath, with: _options)
		}
		
		let handler = ZsignHandler(appUrl: movedAppPath, options: _options, cert: appCertificate)
		try await handler.disinject()
		
		if
			_options.signingOption == .default,
			appCertificate != nil
		{
			try await handler.sign()
//		} else if _options.signingOption == .adhoc {
//			try await handler.adhocSign()
		} else if _options.signingOption == .onlyModify {
			//
		} else {
			throw SigningFileHandlerError.missingCertifcate
		}
		
		if let error = handler.hadError { throw error }
		
		// Kiểm hậu ký: quyền thực tế trong binary phải khớp bộ quyền theo chứng chỉ
		if _options.signingOption == .default, appCertificate != nil {
			try _verifySignedEntitlements(for: movedAppPath)
		}
		
		// Trả lại lựa chọn ban đầu của người dùng (file quyền tạm chỉ dùng cho lượt ký này)
		if _didOverrideEntitlementsFile {
			_options.appEntitlementsFile = _restoreEntitlementsFile
			_didOverrideEntitlementsFile = false
			_restoreEntitlementsFile = nil
		}
		
        try await self.move()
        try await self.addToDatabase()
	}
	
	func move() async throws {
		guard let movedAppPath = _movedAppPath else {
			throw SigningFileHandlerError.appNotFound
		}
		
		var destinationURL = try await _directory()
		
		try _fileManager.createDirectoryIfNeeded(at: destinationURL)
		
		destinationURL = destinationURL.appendingPathComponent(movedAppPath.lastPathComponent)
		
		try _fileManager.moveItem(at: movedAppPath, to: destinationURL)
		Logger.misc.info("[\(self._uuid)] Moved App to: \(destinationURL.path)")
		
		try? _fileManager.removeItem(at: _uniqueWorkDir)
	}
	
	func addToDatabase() async throws {
		let app = try await _directory()
		
		guard let appUrl = _fileManager.getPath(in: app, for: "app") else {
			return
		}
		
		await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
			let bundle = Bundle(url: appUrl)
			
			Storage.shared.addSigned(
				uuid: _uuid,
				source: _app.source,
				certificate: _options.signingOption != .default ? nil : appCertificate,
				appName: bundle?.name,
				appIdentifier: bundle?.bundleIdentifier,
				appVersion: bundle?.version,
				appIcon: bundle?.iconFileName
			) { _ in
				Logger.signing.info("[\(self._uuid)] Added to database")
				continuation.resume()
			}
		}
		
		Storage.shared.copySourceMetadata(
			from: _app.uuid,
			to: _uuid,
			kind: .signed
		)
	}
	
	private func _directory() async throws -> URL {
		// Documents/Feather/Signed/\(UUID)
		_fileManager.signed(_uuid)
	}
	
	func clean() async throws {
		try _fileManager.removeFileIfNeeded(at: _uniqueWorkDir)
	}
}

extension SigningHandler {
	private func _modifyDict(using infoDictionary: NSMutableDictionary, with options: Options, to app: URL) async throws {
		if options.fileSharing { infoDictionary.setObject(true, forKey: "UISupportsDocumentBrowser" as NSCopying) }
		if options.itunesFileSharing { infoDictionary.setObject(true, forKey: "UIFileSharingEnabled" as NSCopying) }
		if options.proMotion { infoDictionary.setObject(true, forKey: "CADisableMinimumFrameDurationOnPhone" as NSCopying) }
		if options.gameMode { infoDictionary.setObject(true, forKey: "GCSupportsGameMode" as NSCopying)}
		if options.ipadFullscreen { infoDictionary.setObject(true, forKey: "UIRequiresFullScreen" as NSCopying) }
		if options.removeURLScheme { infoDictionary.removeObject(forKey: "CFBundleURLTypes") }
		
		if options.appAppearance != .default {
			infoDictionary.setObject(options.appAppearance.rawValue, forKey: "UIUserInterfaceStyle" as NSCopying)
		}
		if options.minimumAppRequirement != .default {
			infoDictionary.setObject(options.minimumAppRequirement.rawValue, forKey: "MinimumOSVersion" as NSCopying)
		}
		
		if options.experiment_disableLiquidGlass { infoDictionary.setObject(true, forKey: "UIDesignRequiresCompatibility" as NSCopying) }
		if options.experiment_supportLiquidGlass { infoDictionary.setObject(false, forKey: "UIDesignRequiresCompatibility" as NSCopying) }
		
		// useless crap
		if infoDictionary["UISupportedDevices"] != nil {
			infoDictionary.removeObject(forKey: "UISupportedDevices")
		}
		
		// MARK: Prominant values
		
		if let customIdentifier = options.appIdentifier {
			infoDictionary.setObject(customIdentifier, forKey: "CFBundleIdentifier" as NSCopying)
		}
		if let customName = options.appName {
			infoDictionary.setObject(customName, forKey: "CFBundleDisplayName" as NSCopying)
			infoDictionary.setObject(customName, forKey: "CFBundleName" as NSCopying)
		}
		if let customVersion = options.appVersion {
			infoDictionary.setObject(customVersion, forKey: "CFBundleShortVersionString" as NSCopying)
			infoDictionary.setObject(customVersion, forKey: "CFBundleVersion" as NSCopying)
		}
		
		try infoDictionary.write(to: app.appendingPathComponent("Info.plist"))
	}
	
	private func _modifyDict(using infoDictionary: NSMutableDictionary, for image: UIImage, to app: URL) async throws {
		let imageSizes = [
			(width: 120, height: 120, name: "FRIcon60x60@2x.png"),
			(width: 152, height: 152, name: "FRIcon76x76@2x~ipad.png")
		]
		
		for imageSize in imageSizes {
			let resizedImage = image.resize(imageSize.width, imageSize.height)
			let imageData = resizedImage.pngData()
			let fileURL = app.appendingPathComponent(imageSize.name)
			
			try imageData?.write(to: fileURL)
		}
		
		let cfBundleIcons: [String: Any] = [
			"CFBundlePrimaryIcon": [
				"CFBundleIconFiles": ["FRIcon60x60"],
				"CFBundleIconName": "FRIcon"
			]
		]
		
		let cfBundleIconsIpad: [String: Any] = [
			"CFBundlePrimaryIcon": [
				"CFBundleIconFiles": ["FRIcon60x60", "FRIcon76x76"],
				"CFBundleIconName": "FRIcon"
			]
		]
		
		infoDictionary["CFBundleIcons"] = cfBundleIcons
		infoDictionary["CFBundleIcons~ipad"] = cfBundleIconsIpad
		
		try infoDictionary.write(to: app.appendingPathComponent("Info.plist"))
	}
	
	private func _modifyLocalesForName(_ name: String, for app: URL) async throws {
		let localizationBundles = try _fileManager
			.contentsOfDirectory(at: app, includingPropertiesForKeys: nil)
			.filter { $0.pathExtension == "lproj" }
		
		localizationBundles.forEach { bundleURL in
			let plistURL = bundleURL.appendingPathComponent("InfoPlist.strings")
			
			guard
				_fileManager.fileExists(atPath: plistURL.path),
				let dictionary = NSMutableDictionary(contentsOf: plistURL)
			else {
				return
			}
			
			dictionary["CFBundleDisplayName"] = name
			dictionary.write(toFile: plistURL.path, atomically: true)
		}
	}
	
	private func _modifyPluginIdentifiers(
		old oldIdentifier: String,
		new newIdentifier: String,
		for app: URL
	) async throws {
		let pluginBundles = _enumerateFiles(at: app) {
			$0.hasSuffix(".app") || $0.hasSuffix(".appex")
		}
		
		for bundleURL in pluginBundles {
			let infoPlistURL = bundleURL.appendingPathComponent("Info.plist")
			
			guard let infoDict = NSDictionary(contentsOf: infoPlistURL)?.mutableCopy() as? NSMutableDictionary else {
				continue
			}
			
			var didChange = false
			
			// CFBundleIdentifier
			if let oldValue = infoDict["CFBundleIdentifier"] as? String {
				let newValue = oldValue.replacingOccurrences(of: oldIdentifier, with: newIdentifier)
				if oldValue != newValue {
					infoDict["CFBundleIdentifier"] = newValue
					didChange = true
				}
			}
			
			// WKCompanionAppBundleIdentifier
			if let oldValue = infoDict["WKCompanionAppBundleIdentifier"] as? String {
				let newValue = oldValue.replacingOccurrences(of: oldIdentifier, with: newIdentifier)
				if oldValue != newValue {
					infoDict["WKCompanionAppBundleIdentifier"] = newValue
					didChange = true
				}
			}
			if let extensionDict = (infoDict["NSExtension"] as? NSDictionary)?.mutableCopy() as? NSMutableDictionary {
				// NSExtension → NSExtensionAttributes → WKAppBundleIdentifier
				if
					let attributes = extensionDict["NSExtensionAttributes"] as? NSMutableDictionary,
					let oldValue = attributes["WKAppBundleIdentifier"] as? String
				{
					let newValue = oldValue.replacingOccurrences(of: oldIdentifier, with: newIdentifier)
					if oldValue != newValue {
						attributes["WKAppBundleIdentifier"] = newValue
						didChange = true
					}
				}
                
				// NSExtension → NSExtensionFileProviderDocumentGroup
				if
					let oldValue = extensionDict["NSExtensionFileProviderDocumentGroup"] as? String
				{
					let newValue = oldValue.replacingOccurrences(of: oldIdentifier, with: newIdentifier)
					if oldValue != newValue {
						extensionDict["NSExtensionFileProviderDocumentGroup"] = newValue
						didChange = true
					}
				}
                
				infoDict["NSExtension"] = extensionDict
			}
			
			if didChange {
				infoDict.write(to: infoPlistURL, atomically: true)
			}
		}
	}
	
	private func _removePresetFiles(for app: URL) async throws {
		var files = [
			"_CodeSignature", // Fallbaccck for some reason the locate doesnt work
			"embedded.mobileprovision", // Remove this because zsign doesn't replace it
			"com.apple.WatchPlaceholder", // Useless
			"SignedByEsign" // Useless
		].map {
			app.appendingPathComponent($0)
		}
		
		await files += try _locateCodeSignatureDirectories(for: app)
		
		for file in files {
			try _fileManager.removeFileIfNeeded(at: file)
		}
	}
	
	// horrible edge-case
	private func _removeWatchIfNeeded(for app: URL) async throws {
		let watchDir = app.appendingPathComponent("Watch")
		guard _fileManager.fileExists(atPath: watchDir.path) else { return }
		
		let contents = try _fileManager.contentsOfDirectory(at: watchDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
		
		for app in contents where app.pathExtension == "app" {
			let infoPlist = app.appendingPathComponent("Info.plist")
			if !_fileManager.fileExists(atPath: infoPlist.path) {
				try? _fileManager.removeItem(at: app)
			}
		}
	}
	
	private func _removeFiles(for app: URL, from appendingComponent: [String]) async throws {
		let filesToRemove = appendingComponent.map {
			app.appendingPathComponent($0)
		}
		
		for url in filesToRemove {
			try _fileManager.removeFileIfNeeded(at: url)
		}
	}
	
	private func _inject(for app: URL, with options: Options) async throws {
		let handler = TweakHandler(app: app, options: options)
		try await handler.getInputFiles()
	}
	
	private func _locateMachosAndChangeToSDK26(for app: URL) async throws {
		if let url = Bundle(url: app)?.executableURL {
			LCPatchMachOForSDK26(app.appendingPathComponent(url.relativePath).relativePath)
		}
	}
	
	private func _locateCodeSignatureDirectories(for app: URL) async throws -> [URL] {
		_enumerateFiles(at: app) { $0.hasSuffix("_CodeSignature") }
	}
	
	// this is mainly for CydiaSubstrate where it often contains legacy arm64e slices
	// which cause the app to crash when loaded on ios 26+,
	// avoids `(cpu type/subtype in slice (arm64e.old) does not match fat header (arm64e))`
	private func _locateMachosAndFixupArm64eSlice(for app: URL) async throws {
		let machoFiles = _enumerateFiles(at: app) {
			$0.hasSuffix(".dylib") || $0.hasSuffix(".framework")
		}
		
		for fileURL in machoFiles {
			switch fileURL.pathExtension {
			case "dylib":
				LCPatchMachOFixupARM64eSlice(fileURL.path)
			case "framework":
				if
					let bundle = Bundle(url: fileURL),
					let execURL = bundle.executableURL
				{
					LCPatchMachOFixupARM64eSlice(execURL.path)
				}
			default:
				continue
			}
		}
	}
	
	// Gộp entitlements: hồ sơ (mobileprovision) là "luật", binary + file tay là "nguyện vọng".
	// Kết quả: app nhận ĐỦ toàn bộ quyền mà chứng chỉ đã cấp.
	private func _mergeEntitlements(for app: URL, with options: Options) async throws {
		guard let cert = self.appCertificate else {
			Logger.signing.error("[khoan] Không có chứng chỉ — bỏ qua bước gộp quyền")
			return
		}
		
		let profile = CertificateReader(Storage.shared.getFile(.provision, from: cert)).decoded
		if profile == nil {
			Logger.signing.error("[\(self._uuid)] Không đọc được hồ sơ (mobileprovision) — chỉ dùng quyền nhúng trong binary")
		}
		let profileName = profile?.Name ?? "không đọc được hồ sơ"
		let profileEntitlements = profile?.Entitlements ?? [:]
		var teamIdentifier = profile?.TeamIdentifier.first ?? ""
		if teamIdentifier.isEmpty {
			// Hồ sơ không rõ team → đoán từ application-identifier của binary gốc
			if
				let binPath = Bundle(url: app)?.executableURL,
				let raw = LCGetMachOEntitlements(binPath.path),
				let binary = (try? PropertyListSerialization.propertyList(
					from: raw,
					options: [],
					format: nil
				)) as? [String: Any],
				let appID = binary["application-identifier"] as? String,
				let prefix = appID.split(separator: ".").first,
				prefix.count >= 10
			{
				teamIdentifier = String(prefix)
			}
		}
		if teamIdentifier.isEmpty {
			Logger.signing.error("[khoan] Không xác định được team id — bỏ qua bước gộp quyền để tránh ký hỏng")
			return
		}
		let bundleIdentifier = options.appIdentifier
			?? Bundle(url: app)?.bundleIdentifier
			?? _app.identifier
			?? ""
		let allowedKeys = Array(profileEntitlements.keys)
		
		var merged: [String: Any] = [:]
		
		// 1) Lấy TOÀN BỘ quyền trong hồ sơ, thay wildcard bằng bundle id mới.
		//    Riêng nhóm key "miền/kênh" thì wildcard là của Apple, không được thay.
		let wildcardLockedKeys: Set<String> = [
			"com.apple.developer.associated-domains",
			"com.apple.developer.icloud-container-identifiers",
			"com.apple.developer.icloud-container-development-container-identifiers",
			"aps-environment",
			"com.apple.developer.aps-environment"
		]
		for (key, value) in profileEntitlements {
			if wildcardLockedKeys.contains(key) {
				merged[key] = value.value
			} else {
				merged[key] = _resolveWildcards(value.value, bundleIdentifier: bundleIdentifier)
			}
		}
		
		// 1b) Hồ sơ không khai quyền (profile lạ / chứng chỉ doanh nghiệp tối giản):
		//     giữ nguyên bộ quyền binary đang có, không để app mất sạch quyền.
		if merged.isEmpty {
			Logger.signing.error("[khoan] Hồ sơ không có mục Entitlements — dùng bộ quyền của binary")
		}
		
		// 2) Gộp quyền mà binary gốc đang có (chỉ khi hồ sơ cho phép key đó)
		if
			let binPath = Bundle(url: app)?.executableURL,
			let raw = LCGetMachOEntitlements(binPath.path),
			let binary = (try? PropertyListSerialization.propertyList(
				from: raw,
				options: [],
				format: nil
			)) as? [String: Any]
		{
			merged = _mergeEntitlementsDictionary(
				binary,
				into: merged,
				allowed: allowedKeys,
				bundleIdentifier: bundleIdentifier
			)
		}
		
		// 3) Gộp file entitlements người dùng tự chọn (không ghi đè quyền của hồ sơ)
		if
			let custom = options.appEntitlementsFile,
			let customData = try? Data(contentsOf: custom),
			let customDict = (try? PropertyListSerialization.propertyList(
				from: customData,
				options: [],
				format: nil
			)) as? [String: Any]
		{
			merged = _mergeEntitlementsDictionary(
				customDict,
				into: merged,
				allowed: allowedKeys,
				bundleIdentifier: bundleIdentifier
			)
		}
		
		// 4) Định danh phải khớp team + bundle id mới
		merged["application-identifier"] = "\(teamIdentifier).\(bundleIdentifier)"
		merged["com.apple.developer.team-identifier"] = teamIdentifier
		if merged["get-task-allow"] == nil {
			merged["get-task-allow"] = true
		}
		
		// 4b) Chuẩn hoá các quyền iOS luôn cần có, theo đúng định dạng chứng chỉ cấp
		//     (thiếu bộ này thì app cài được nhưng mở lên chết ngay hoặc không lấy được dữ liệu)
		let appIDPrefix = profile?.ApplicationIdentifierPrefix?.first ?? teamIdentifier
		if merged["com.apple.developer.team-identifier"] as? String == nil {
			merged["com.apple.developer.team-identifier"] = teamIdentifier
		}
		// "com.apple.token" — quyền lấy token của hệ thống, luôn giữ
		if allowedKeys.contains("com.apple.token"), merged["com.apple.token"] == nil {
			merged["com.apple.token"] = true
		}
		// iCloud container mặc định: "iCloud.<bundle>" nếu hồ sơ cấp icloud-services
		if
			let services = merged["com.apple.developer.icloud-services"] as? [Any],
			!services.isEmpty,
			merged["com.apple.developer.icloud-container-identifiers"] == nil
		{
			merged["com.apple.developer.icloud-container-identifiers"] = ["iCloud.\(bundleIdentifier)"]
		}
		// ubiquity-kv-store phải trùng container để app ghi được NSUbiquitousKeyValueStore
		if
			merged["com.apple.developer.ubiquity-kvstore-identifier"] == nil,
			let containers = merged["com.apple.developer.icloud-container-identifiers"] as? [Any],
			let first = containers.first as? String
		{
			merged["com.apple.developer.ubiquity-kvstore-identifier"] = first.replacingOccurrences(
				of: "iCloud.",
				with: "\(appIDPrefix)."
			)
		}
		// Nhóm app (app-groups) rỗng thì xoá hẳn — để nguyên mảng rỗng cũng làm cài đặt trục trặc
		if let groups = merged["com.apple.security.application-groups"] as? [Any], groups.isEmpty {
			merged.removeValue(forKey: "com.apple.security.application-groups")
		}
		
		// 5) keychain-access-groups: giữ đủ nhóm của hồ sơ + nhóm riêng của app
		if allowedKeys.isEmpty || _profileAllows("keychain-access-groups", allowed: allowedKeys) {
			merged["keychain-access-groups"] = _resolvedKeychainGroups(
				merged["keychain-access-groups"],
				teamIdentifier: teamIdentifier,
				bundleIdentifier: bundleIdentifier
			)
		}
		
		// Bỏ mọi giá trị không hợp lệ với plist (Data/NSNull lạ) để bước ký không vỡ
		var sanitized = merged
		for (key, value) in merged
		where !PropertyListSerialization.propertyList(value, isValidFor: .xml) {
			sanitized.removeValue(forKey: key)
			Logger.signing.debug("[\(self._uuid)] Bỏ quyền không hợp lệ plist: \(key)")
		}
		merged = sanitized
		
		let plistData = try PropertyListSerialization.data(
			fromPropertyList: merged,
			format: .xml,
			options: 0
		)
		
		let tempEntitlementsURL = _uniqueWorkDir
			.appendingPathComponent(UUID().uuidString)
			.appendingPathExtension("plist")
		
		try plistData.write(to: tempEntitlementsURL, options: .atomic)
		
		// Không ghi đè lựa chọn của người dùng: nếu họ tự chọn file thì tôn trọng,
		// còn không thì dùng file gộp tạm cho lượt ký này.
		let previousCustomFile = _options.appEntitlementsFile
		self._restoreEntitlementsFile = previousCustomFile
		self._didOverrideEntitlementsFile = true
		_options.appEntitlementsFile = tempEntitlementsURL
		_options.mergeEntitlements = true
		
		self._resolvedEntitlements = merged
		
		let keyList = merged.keys.sorted().joined(separator: ", ")
		Logger.signing.info(
			"[\(self._uuid)] Entitlements: \(merged.count) quyền · team \(teamIdentifier) · \(bundleIdentifier) · profile=\(profileName) · custom=\(previousCustomFile?.lastPathComponent ?? "không")"
		)
		Logger.signing.debug("[\(self._uuid)] Quyền đã gộp: \(keyList)")
	}
	
	// MARK: - Helpers cho entitlements
	
	// Thay wildcard của hồ sơ bằng bundle id mới.
	// "TEAMID.*" -> "TEAMID.<bundle>"; "*" -> "<bundle>"; "com.x.y.*" -> "com.x.y.<bundle-tiền-tố-còn-lại>"
	private func _resolveWildcards(_ value: Any, bundleIdentifier: String) -> Any {
		if let stringValue = value as? String {
			return _resolveWildcardString(stringValue, bundleIdentifier: bundleIdentifier)
		} else if let arrayValue = value as? [Any] {
			return arrayValue.map { _resolveWildcards($0, bundleIdentifier: bundleIdentifier) }
		} else if let dictValue = value as? [String: Any] {
			return dictValue.mapValues { _resolveWildcards($0, bundleIdentifier: bundleIdentifier) }
		} else if let anyCodable = value as? AnyCodable {
			return _resolveWildcards(anyCodable.value, bundleIdentifier: bundleIdentifier)
		}
		return value
	}
	
	private func _resolveWildcardString(_ string: String, bundleIdentifier: String) -> String {
		guard string.contains("*") else { return string }
		guard bundleIdentifier.contains(".") else {
			return string.replacingOccurrences(of: "*", with: bundleIdentifier)
		}
		
		let leaf = bundleIdentifier.components(separatedBy: ".").last ?? bundleIdentifier
		let root = bundleIdentifier.components(separatedBy: ".").first ?? bundleIdentifier
		let prefix = String(bundleIdentifier.dropLast(leaf.count))
		
		// "TEAMID.*" hoặc "1A2B3C4D5E.*"
		if string.hasSuffix(".*") {
			let head = String(string.dropLast(1)) // còn giữ dấu chấm đầu
			if head.count == 11, head.last == "." {
				return head + bundleIdentifier
			}
			return prefix + leaf
		}
		// "com.*"
		if string == "com.*" {
			return "com." + leaf
		}
		// "com.example.*"
		if string.hasSuffix("*"), string.dropLast().hasSuffix(".") {
			return String(string.dropLast()) + leaf
		}
		// "*" trần
		if string == "*" {
			return "\(root).\(leaf)"
		}
		return string.replacingOccurrences(of: "*", with: bundleIdentifier)
	}
	
	/// Đối chiếu entitlements SAU khi ký với bộ quyền mong đợi (đã gộp theo hồ sơ).
	/// Thiếu định danh ứng dụng / team = ký hỏng -> ném lỗi; thiếu quyền phụ chỉ ghi log.
	private func _verifySignedEntitlements(for app: URL) throws {
		guard let expected = _resolvedEntitlements, !expected.isEmpty else { return }
		guard
			let binPath = Bundle(url: app)?.executableURL,
			let raw = LCGetMachOEntitlements(binPath.path),
			let actual = (try? PropertyListSerialization.propertyList(
				from: raw,
				options: [],
				format: nil
			)) as? [String: Any]
		else {
			Logger.signing.error("Hậu ký: không đọc được entitlements trong binary")
			return
		}
		
		let missing = expected.keys.filter { actual[$0] == nil }.sorted()
		if missing.isEmpty {
			Logger.signing.info("Hậu ký: đủ \(expected.count) quyền theo chứng chỉ")
		} else {
			Logger.signing.error("Hậu ký: thiếu \(missing.count) quyền — \(missing.joined(separator: ", "))")
		}
		
		guard
			actual["application-identifier"] != nil,
			actual["com.apple.developer.team-identifier"] != nil
		else {
			Logger.signing.error("Hậu ký: mất application-identifier/team-identifier")
			throw SigningFileHandlerError.signFailed
		}
	}
	
	/// Hồ sơ có cấp key này không? (đúng tên, hoặc hồ sơ có wildcard bao tên đó)
	private func _profileAllows(_ key: String, allowed: [String]) -> Bool {
		if allowed.isEmpty { return true }
		if allowed.contains(key) { return true }
		return allowed.contains { pattern in
			guard pattern.hasSuffix("*") else { return false }
			return key.hasPrefix(String(pattern.dropLast()))
		}
	}
	
	private func _mergeEntitlementsDictionary(
		_ incoming: [String: Any],
		into base: [String: Any],
		allowed: [String],
		bundleIdentifier: String
	) -> [String: Any] {
		var result = base
		
		for (key, rawValue) in incoming {
			// key ngoài hồ sơ thì bỏ — thêm vào sẽ làm cài đặt thất bại
			guard _profileAllows(key, allowed: allowed) else { continue }
			
			let value = _resolveWildcards(rawValue, bundleIdentifier: bundleIdentifier)
			
			if let existing = result[key] {
				if let existingArray = existing as? [Any], let newArray = value as? [Any] {
					result[key] = _unionArrays(existingArray, newArray)
				} else if
					let existingDict = existing as? [String: Any],
					let newDict = value as? [String: Any]
				{
					var mergedDict = existingDict
					for (subKey, subValue) in newDict where mergedDict[subKey] == nil {
						mergedDict[subKey] = subValue
					}
					result[key] = mergedDict
				}
				// hồ sơ là luật: giá trị của hồ sơ thắng khi xung đột
			} else {
				result[key] = value
			}
		}
		
		return result
	}
	
	private func _unionArrays(_ lhs: [Any], _ rhs: [Any]) -> [Any] {
		var result = lhs
		let existing = Set(lhs.compactMap { $0 as? String })
		
		for item in rhs {
			if let string = item as? String {
				if !existing.contains(string) { result.append(string) }
			} else if !result.contains(where: { "\($0)" == "\(item)" }) {
				result.append(item)
			}
		}
		
		return result
	}
	
	private func _resolvedKeychainGroups(
		_ raw: Any?,
		teamIdentifier: String,
		bundleIdentifier: String
	) -> [String] {
		var groups: [String] = []
		
		if let list = raw as? [Any] {
			for item in list {
				guard let group = item as? String, !group.isEmpty else { continue }
				
				if group.contains("*") {
					groups.append(group.replacingOccurrences(of: "*", with: bundleIdentifier))
				} else if group.count >= 11, group[group.index(group.startIndex, offsetBy: 10)] == "." {
					// nhóm do team cũ cấp → đổi sang team của chứng chỉ đang ký
					let suffix = group.suffix(from: group.index(group.startIndex, offsetBy: 11))
					groups.append("\(teamIdentifier).\(suffix)")
				} else {
					// ví dụ com.apple.token — giữ nguyên
					groups.append(group)
				}
			}
		}
		
		groups.append("\(teamIdentifier).\(bundleIdentifier)")
		
		var seen = Set<String>()
		return groups.filter { seen.insert($0).inserted }
	}
	
	private func _enumerateFiles(at base: URL, where predicate: (String) -> Bool) -> [URL] {
		guard let fileEnum = _fileManager.enumerator(atPath: base.path) else {
			return []
		}
		
		var results: [URL] = []
		
		while let file = fileEnum.nextObject() as? String {
			if predicate(file) {
				results.append(base.appendingPathComponent(file))
			}
		}
		
		return results
	}
}

enum SigningFileHandlerError: Error, LocalizedError {
	case appNotFound
	case infoPlistNotFound
	case missingCertifcate
	case disinjectFailed
	case signFailed
	
	var errorDescription: String? {
		switch self {
		case .appNotFound: "Unable to locate bundle path."
		case .infoPlistNotFound: "Unable to locate info.plist path."
		case .missingCertifcate: "No certificate was specified."
		case .disinjectFailed: "Removing mach-O load paths failed."
		case .signFailed: "Signing failed."
		}
	}
}
