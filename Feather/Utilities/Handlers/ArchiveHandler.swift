//
//  ArchiveHandler.swift
//  Feather
//
//  Created by samara on 22.04.2025.
//

import Foundation
import UIKit.UIApplication
import Zip
import SwiftUI
import IDeviceSwift

final class ArchiveHandler: NSObject {
	@ObservedObject var viewModel: InstallerStatusViewModel
	
	private let _fileManager = FileManager.default
	private let _uuid = UUID().uuidString
	private var _payloadUrl: URL?
    private var staged: URL?
    private(set) var metadata: KoraInstallMetadata?
	
	private var _app: AppInfoPresentable
	private let _uniqueWorkDir: URL
	
	init(app: AppInfoPresentable, viewModel: InstallerStatusViewModel) {
		self.viewModel = viewModel
		self._app = app
		self._uniqueWorkDir = _fileManager.temporaryDirectory
			.appendingPathComponent("FeatherInstall_\(_uuid)", isDirectory: true)
		
		super.init()
	}
	
	func move() async throws {
		guard let appUrl = Storage.shared.getAppDirectory(for: _app) else {
			throw SigningFileHandlerError.appNotFound
		}
		
		let payloadUrl = _uniqueWorkDir.appendingPathComponent("Payload")
		let movedAppURL = payloadUrl.appendingPathComponent(appUrl.lastPathComponent)

		try _fileManager.createDirectoryIfNeeded(at: payloadUrl)
		
		try _fileManager.copyItem(at: appUrl, to: movedAppURL)
		_payloadUrl = payloadUrl
        staged = movedAppURL
	}
	
    func archive(forInstall: Bool) async throws -> URL {
        guard let app = staged, let payload = _payloadUrl else { throw SigningFileHandlerError.appNotFound }
        let output = _uniqueWorkDir.appendingPathComponent("Archive.ipa")
        let level: Int32
        switch ZipCompression(rawValue: Self.getCompressionLevel()) ?? .BestSpeed {
        case .NoCompression: level = 0
        case .BestSpeed: level = 1
        case .DefaultCompression: level = -1
        case .BestCompression: level = 9
        @unknown default: level = 1
        }
        defer { try? _fileManager.removeItem(at: payload) }
        metadata = try await Task.detached(priority: .userInitiated) { [self] in
            if forInstall { try KoraSigningReview.checkInstall(app) }
            var last = -1.0
            return try KoraIPAWriter.write(app: app, to: output, level: level, install: forInstall) { fraction in
                let now = ProcessInfo.processInfo.systemUptime
                if fraction < 1 && now - last < 0.15 { return }
                last = now
                Task { @MainActor in self.viewModel.packageProgress = fraction }
            }
        }.value
        return output
    }

	func moveToArchive(_ package: URL, shouldOpen: Bool = false) async throws -> URL? {
		let name = (_app.name ?? "KORA").replacingOccurrences(of: "/", with: "-")
        let version = (_app.version ?? "1").replacingOccurrences(of: "/", with: "-")
        try _fileManager.createDirectoryIfNeeded(at: _fileManager.archives)
        let fileName = KoraFileRules.exportName(UserDefaults.standard.string(forKey: "Kora.export.pattern") ?? "",
            name: name, version: version, bundle: _app.identifier ?? "KORA", stamp: Int(Date().timeIntervalSince1970))
        let target = _fileManager.archives.appendingPathComponent(fileName)
        let dest = _fileManager.fileExists(atPath: target.path) ? _fileManager.archives.appendingPathComponent("\(_uuid)_\(fileName)") : target
        try _fileManager.moveItem(at: package, to: dest)
		
		if shouldOpen {
			await MainActor.run {
				UIApplication.open(FileManager.default.archives.toSharedDocumentsURL()!)
			}
		}
		
		return dest
	}
	
	static func getCompressionLevel() -> Int {
		(UserDefaults.standard.object(forKey: "Feather.compressionLevel") as? Int) ?? ZipCompression.BestSpeed.rawValue
	}
}
