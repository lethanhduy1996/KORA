//
//  FeatherApp.swift
//  Feather
//
//  Created by samara on 10.04.2025.
//

import SwiftUI
import Nuke
import IDeviceSwift
import OSLog
import Security

@main
struct FeatherApp: App {
    init() {
        let defaults = UserDefaults.standard
        // One-time migration for KORA 2.0.0 users; preserve custom endpoints
        // and the separate iDevice installation mode.
        if !defaults.bool(forKey: "kora.install.defaults.v1") {
            let existing = defaults.string(forKey: "kora.install.edgeBase") ?? ""
            if existing.isEmpty || existing.trimmingCharacters(in: CharacterSet(charactersIn: "/")) == ServerInstaller.koraDefaultEdgeBase {
                defaults.set(ServerInstaller.koraDefaultEdgeBase, forKey: "kora.install.edgeBase")
                if defaults.integer(forKey: "Feather.installationMethod") == 0 {
                    defaults.set(1, forKey: "Feather.serverMethod")
                }
            }
            defaults.set(true, forKey: "kora.install.defaults.v1")
        }
        defaults.register(defaults: [
            "kora.install.edgeBase": ServerInstaller.koraDefaultEdgeBase,
            "Feather.serverMethod": 1
        ])

        KoraNotify.shared.install()
        KoraLog.info("app", "khởi động KORA")
    }

	@UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
	
	let heartbeat = HeartbeatManager.shared
	
	@StateObject var downloadManager = DownloadManager.shared
	@StateObject private var languageStore = KoraLanguageStore.shared
	@State private var webClaimCode: String?
	@State private var webClaimEndpoint: URL?
	@State private var webClaimConfirm = false
	@State private var webClaimBusy = false
	@State private var webClaimResult = ""
	@State private var webClaimShowResult = false
	let storage = Storage.shared
	
	var body: some Scene {
		WindowGroup {
			VStack {
                if let code = storage.openError {
                    VStack(spacing: 12) {
                        Image(systemName: "externaldrive.badge.exclamationmark").font(.largeTitle)
                        Text("Chưa mở được dữ liệu KORA").font(.headline)
                        Text("KORA đã dừng mở thư viện để giữ dữ liệu. Hãy mở khóa máy, kiểm tra dung lượng và mở lại KORA. Không gỡ ứng dụng.").multilineTextAlignment(.center)
                        Text("Mã lỗi \(code)").font(.caption).textSelection(.enabled)
                    }.padding()
                } else {
                DownloadHeaderView(downloadManager: downloadManager)
					.transition(.move(edge: .top).combined(with: .opacity))
				VariedTabbarView()
					.environment(\.managedObjectContext, storage.context)
					.onOpenURL(perform: _handleURL)
					.transition(.move(edge: .top).combined(with: .opacity))
					.id(languageStore.language.rawValue)
                }
			}
			.environment(\.locale, languageStore.language.locale)
			.alert("Nhận chứng chỉ từ web", isPresented: $webClaimConfirm) {
				Button("Hủy", role: .cancel) {
					webClaimCode = nil
					webClaimEndpoint = nil
				}
				Button("Nhập chứng chỉ") {
					guard let code = webClaimCode, let endpoint = webClaimEndpoint else { return }
					webClaimCode = nil
					webClaimEndpoint = nil
					Task { await _receiveWebCertificate(code: code, endpoint: endpoint) }
				}
			} message: {
				Text("Tải và nhập bộ chứng chỉ đã được cấp cho bạn từ máy chủ đã cấu hình: \(webClaimEndpoint?.host ?? ""). Chỉ tiếp tục nếu bạn vừa yêu cầu nhận chứng chỉ.")
			}
			.alert("KORA", isPresented: $webClaimShowResult) {
				Button("OK", role: .cancel) { }
			} message: {
				Text(webClaimResult)
			}
			.animation(.smooth, value: downloadManager.manualDownloads.description)
			.onReceive(NotificationCenter.default.publisher(for: .heartbeatInvalidHost)) { _ in
				DispatchQueue.main.async {
					UIAlertController.showAlertWithOk(
						title: "InvalidHostID",
						message: .localized("Your pairing file is invalid and is incompatible with your device, please import a valid pairing file.")
					)
				}
			}
			// dear god help me
			.onAppear {
				if let style = UIUserInterfaceStyle(rawValue: UserDefaults.standard.integer(forKey: "Feather.userInterfaceStyle")) {
					UIApplication.topViewController()?.view.window?.overrideUserInterfaceStyle = style
				}
				
				UIApplication.topViewController()?.view.window?.tintColor = UIColor(Color(hex: UserDefaults.standard.string(forKey: "Feather.userTintColor") ?? "#E35C1A"))
			}
		}
	}
	
	private func _handleURL(_ url: URL) {
		if ["vietsign", "kora"].contains(url.scheme ?? ""), url.host == "claim-certificate" {
			guard !webClaimBusy, !webClaimConfirm else { return }
			guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
				  (parts.path.isEmpty || parts.path == "/"), parts.fragment == nil,
				  parts.queryItems?.count == 1,
				  let item = parts.queryItems?.first, item.name == "code",
				  let code = item.value, WebCertificateClaim.validCode(code) else {
				_webClaimNotice("Mã nhận chứng chỉ không hợp lệ.")
				return
			}
			guard let endpoint = WebCertificateClaim.endpoint(UserDefaults.standard.string(forKey: WebCertificateClaim.endpointKey) ?? "") else {
				_webClaimNotice("Vào Chứng chỉ → Nhận từ web để cấu hình địa chỉ HTTPS của dịch vụ ký trước khi nhận.")
				return
			}
			webClaimEndpoint = endpoint
			webClaimCode = code
			webClaimConfirm = true
			return
		}
		if url.scheme == "feather" {
			/// feather://import-certificate?p12=<base64>&mobileprovision=<base64>&password=<base64>
			if url.host == "import-certificate" {
				guard
					let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
					let queryItems = components.queryItems
				else {
					return
				}
				
				func queryValue(_ name: String) -> String? {
					queryItems.first(where: { $0.name == name })?.value?.removingPercentEncoding
				}
				
				guard
					let p12Base64 = queryValue("p12"),
					let provisionBase64 = queryValue("mobileprovision"),
					let passwordBase64 = queryValue("password"),
					let passwordData = Data(base64Encoded: passwordBase64),
					let password = String(data: passwordData, encoding: .utf8)
				else {
					return
				}
				
				let generator = UINotificationFeedbackGenerator()
				generator.prepare()
				
				guard
					let p12URL = FileManager.default.decodeAndWrite(base64: p12Base64, pathComponent: ".p12"),
					let provisionURL = FileManager.default.decodeAndWrite(base64: provisionBase64, pathComponent: ".mobileprovision"),
					FR.checkPasswordForCertificate(for: p12URL, with: password, using: provisionURL)
				else {
					generator.notificationOccurred(.error)
					return
				}
				
				FR.handleCertificateFiles(
					p12URL: p12URL,
					provisionURL: provisionURL,
					p12Password: password
				) { error in
					if let error = error {
						UIAlertController.showAlertWithOk(title: .localized("Error"), message: error.localizedDescription)
					} else {
						generator.notificationOccurred(.success)
					}
				}
				
				return
			}
			/// feather://export-certificate?callback_template=<template>
			/// ?callback_template=: This is how we callback to the application requesting the certificate, this will be a url scheme
			/// 	example: livecontainer%3A%2F%2Fcertificate%3Fcert%3D%24%28BASE64_CERT%29%26password%3D%24%28PASSWORD%29
			/// 	decoded: livecontainer://certificate?cert=$(BASE64_CERT)&password=$(PASSWORD)
			/// $(BASE64_CERT) and $(PASSWORD) must be presenting in the callback template so we can replace them with the proper content
			if url.host == "export-certificate" {
				guard
					let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
				else {
					return
				}
				
				let queryItems = components.queryItems?.reduce(into: [String: String]()) { $0[$1.name.lowercased()] = $1.value } ?? [:]
				guard let callbackTemplate = queryItems["callback_template"]?.removingPercentEncoding else { return }
				
				FR.exportCertificateAndOpenUrl(using: callbackTemplate)
			}
			/// feather://import-shared  (tệp Share Extension đưa vào App Group)
			if url.host == "import-shared" {
				let files = KoraWidgetBridge.drainSharedFiles()
				guard !files.isEmpty else { return }
				Task { @MainActor in
					KoraImportQueue.shared.add(files)
					KoraLog.info("share", "nhận \(files.count) tệp từ Share Extension")
				}
				return
			}
			/// feather://source/<url>
			if let fullPath = url.validatedScheme(after: "/source/") {
				FR.handleSource(fullPath) { }
			}
			/// feather://install/<url.ipa>
			if
				let fullPath = url.validatedScheme(after: "/install/"),
				let downloadURL = URL(string: fullPath)
			{
				UIAlertController.showAlertWithCancel(
					title: .localized("Install"),
					message: .localized("Do you want to download and install this file?") + "\n\n\(downloadURL)",
					actions: [
						UIAlertAction(title: .localized("Install"), style: .default) { _ in
							_ = DownloadManager.shared.startDownload(from: downloadURL)
						}
					]
				)
			}
		} else {
			if url.pathExtension == "ipa" || url.pathExtension == "tipa" {
				if FileManager.default.isFileFromFileProvider(at: url) {
					guard url.startAccessingSecurityScopedResource() else { return }
					FR.handlePackageFile(url) { _ in }
				} else {
					FR.handlePackageFile(url) { _ in }
				}
				
				return
			}
		}
	}
	@MainActor
	private func _webClaimNotice(_ message: String) {
		webClaimResult = message
		webClaimShowResult = true
	}

	@MainActor
	private func _receiveWebCertificate(code: String, endpoint: URL) async {
		guard !webClaimBusy else { return }
		webClaimBusy = true
		defer { webClaimBusy = false }
		do {
			try await WebCertificateClaim.receive(code: code, endpoint: endpoint)
			_webClaimNotice("Đã xử lý nhập chứng chỉ. Hãy kiểm tra trong kho Chứng chỉ.")
		} catch {
			_webClaimNotice((error as? WebCertificateClaim.Failure)?.message ?? "Không thể nhập chứng chỉ. Hãy kiểm tra mạng và yêu cầu mã nhận mới.")
		}
	}
}

// HTTPS claim only. No private keys or passwords in the URL, logs or app bundle.
enum WebCertificateClaim {
	static let endpointKey = "vietsign.webCertificateEndpoint"

	enum Failure: Error {
		case response, size, payload, expired, mismatch
		var message: String {
			switch self {
			case .response: return "Máy chủ từ chối yêu cầu hoặc mã đã hết hạn."
			case .size: return "Gói chứng chỉ vượt quá giới hạn dung lượng."
			case .payload: return "Gói chứng chỉ không đúng định dạng hoặc mật khẩu không hợp lệ."
			case .expired: return "Hồ sơ cấp phép đã hết hạn."
			case .mismatch: return "Chứng chỉ P12 không khớp với hồ sơ cấp phép."
			}
		}
	}

	private struct Payload: Decodable {
		let p12: String
		let mobileprovision: String
		let password: String
		let nickname: String?
	}

	private final class NoRedirect: NSObject, URLSessionTaskDelegate {
		func urlSession(_ session: URLSession, task: URLSessionTask,
						willPerformHTTPRedirection response: HTTPURLResponse,
						newRequest request: URLRequest,
						completionHandler: @escaping (URLRequest?) -> Void) {
			completionHandler(nil)
		}
	}

	static func endpoint(_ value: String) -> URL? {
		guard let parts = URLComponents(string: value.trimmingCharacters(in: .whitespacesAndNewlines)),
			  parts.scheme?.lowercased() == "https", let host = parts.host, !host.isEmpty,
			  parts.user == nil, parts.password == nil, parts.fragment == nil, parts.query == nil,
			  parts.port == nil || parts.port == 443,
			  !parts.path.isEmpty, parts.path != "/" else { return nil }
		return parts.url
	}

	static func validCode(_ code: String) -> Bool {
		let bytes = code.utf8
		return (32...256).contains(bytes.count) && bytes.allSatisfy {
			(65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
		}
	}

	@MainActor
	static func receive(code: String, endpoint: URL) async throws {
		guard validCode(code), Self.endpoint(endpoint.absoluteString) == endpoint else { throw Failure.payload }
		let config = URLSessionConfiguration.ephemeral
		config.timeoutIntervalForRequest = 20
		config.timeoutIntervalForResource = 45
		config.httpShouldSetCookies = false
		config.urlCache = nil
		config.requestCachePolicy = .reloadIgnoringLocalCacheData
		let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
		defer { session.invalidateAndCancel() }
		var req = URLRequest(url: endpoint)
		req.httpMethod = "POST"
		req.setValue("application/json", forHTTPHeaderField: "Content-Type")
		req.setValue("application/json", forHTTPHeaderField: "Accept")
		req.httpBody = try JSONSerialization.data(withJSONObject: ["code": code])
		let (bytes, response) = try await session.bytes(for: req)
		guard let http = response as? HTTPURLResponse, http.statusCode == 200,
			  http.url == endpoint, http.mimeType == "application/json" else { throw Failure.response }
		let limit = 4 * 1024 * 1024
		guard http.expectedContentLength <= Int64(limit) else { throw Failure.size }
		var data = Data()
		for try await byte in bytes {
			guard data.count < limit else { throw Failure.size }
			data.append(byte)
		}
		guard let payload = try? JSONDecoder().decode(Payload.self, from: data),
			  let p12 = Data(base64Encoded: payload.p12), !p12.isEmpty,
			  let profile = Data(base64Encoded: payload.mobileprovision), !profile.isEmpty,
			  payload.password.utf8.count <= 1024 else { throw Failure.payload }

		let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
											   attributes: [.protectionKey: FileProtectionType.complete])
		defer { try? FileManager.default.removeItem(at: folder) }
		let p12URL = folder.appendingPathComponent("cert.p12")
		let profileURL = folder.appendingPathComponent("cert.mobileprovision")
		try p12.write(to: p12URL, options: [.atomic, .completeFileProtection])
		try profile.write(to: profileURL, options: [.atomic, .completeFileProtection])
		guard let decoded = CertificateReader(profileURL).decoded else { throw Failure.payload }
		guard decoded.ExpirationDate > Date() else { throw Failure.expired }
		var items: CFArray?
		let options = [kSecImportExportPassphrase as String: payload.password] as CFDictionary
		guard SecPKCS12Import(p12 as CFData, options, &items) == errSecSuccess,
			  let identities = items as? [[String: Any]],
			  !identities.isEmpty else { throw Failure.payload }
		var matched = false
		for item in identities {
			guard let raw = item[kSecImportItemIdentity as String],
				  CFGetTypeID(raw as CFTypeRef) == SecIdentityGetTypeID() else { continue }
			let identity = raw as! SecIdentity
			var cert: SecCertificate?
			if SecIdentityCopyCertificate(identity, &cert) == errSecSuccess, let cert = cert,
			   decoded.DeveloperCertificates?.contains(SecCertificateCopyData(cert) as Data) == true {
				matched = true
				break
			}
		}
		guard matched else { throw Failure.mismatch }
		guard FR.checkPasswordForCertificate(for: p12URL, with: payload.password, using: profileURL) else { throw Failure.payload }
		try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
			FR.handleCertificateFiles(p12URL: p12URL, provisionURL: profileURL,
									  p12Password: payload.password,
									  certificateName: String((payload.nickname ?? "Chứng chỉ từ web").prefix(100))) { error in
				if let error = error { continuation.resume(throwing: error) }
				else { continuation.resume(returning: ()) }
			}
		}
	}
}

class AppDelegate: NSObject, UIApplicationDelegate {
	func application(
		_ application: UIApplication,
		didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
	) -> Bool {
		_createPipeline()
		_createDocumentsDirectories()
		ResetView.clearWorkCache()
		_addDefaultCertificates()
		return true
	}
	
	private func _createPipeline() {
		DataLoader.sharedUrlCache.diskCapacity = 0
		
		let pipeline = ImagePipeline {
			let dataLoader: DataLoader = {
				let config = URLSessionConfiguration.default
				config.urlCache = nil
				return DataLoader(configuration: config)
			}()
			let dataCache = try? DataCache(name: "thewonderofyou.Feather.datacache") // disk cache
			let imageCache = Nuke.ImageCache() // memory cache
			dataCache?.sizeLimit = 500 * 1024 * 1024
			imageCache.costLimit = 100 * 1024 * 1024
			$0.dataCache = dataCache
			$0.imageCache = imageCache
			$0.dataLoader = dataLoader
			$0.dataCachePolicy = .automatic
			$0.isStoringPreviewsInMemoryCache = false
		}
		
		ImagePipeline.shared = pipeline
	}
	
	private func _createDocumentsDirectories() {
		let fileManager = FileManager.default

		let directories: [URL] = [
			fileManager.archives,
			fileManager.certificates,
			fileManager.signed,
			fileManager.unsigned
		]
		
		for url in directories {
			try? fileManager.createDirectoryIfNeeded(at: url)
		}
	}
	
	private func _addDefaultCertificates() {
		guard
			UserDefaults.standard.bool(forKey: "feather.didImportDefaultCertificates") == false,
			let signingAssetsURL = Bundle.main.url(forResource: "signing-assets", withExtension: nil)
		else {
			return
		}
		
		do {
			let folderContents = try FileManager.default.contentsOfDirectory(
				at: signingAssetsURL,
				includingPropertiesForKeys: nil,
				options: .skipsHiddenFiles
			)
			
			for folderURL in folderContents {
				guard folderURL.hasDirectoryPath else { continue }
				
				let certName = folderURL.lastPathComponent
				
				let p12Url = folderURL.appendingPathComponent("cert.p12")
				let provisionUrl = folderURL.appendingPathComponent("cert.mobileprovision")
				let passwordUrl = folderURL.appendingPathComponent("cert.txt")
				
				guard
					FileManager.default.fileExists(atPath: p12Url.path),
					FileManager.default.fileExists(atPath: provisionUrl.path),
					FileManager.default.fileExists(atPath: passwordUrl.path)
				else {
					Logger.misc.warning("Skipping \(certName): missing required files")
					continue
				}
				
				let password = try String(contentsOf: passwordUrl, encoding: .utf8)
				
				FR.handleCertificateFiles(
					p12URL: p12Url,
					provisionURL: provisionUrl,
					p12Password: password,
					certificateName: certName,
					isDefault: true
				) { _ in
					
				}
			}
			UserDefaults.standard.set(true, forKey: "feather.didImportDefaultCertificates")
		} catch {
			Logger.misc.error("Failed to list signing-assets: \(error)")
		}
	}

}
