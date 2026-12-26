//
//  IPAHandler.swift
//  Feather
//
//  Created by samara on 11.04.2025.
//

import Foundation
import Zip
import SwiftUI

final class AppFileHandler: NSObject, @unchecked Sendable {
	private static let extractionQueue = DispatchQueue(label: "kora.import.extract", qos: .userInitiated)
    private var movedPayload = false
    private let _fileManager = FileManager.default
	private let _uuid = UUID().uuidString
	private let _uniqueWorkDir: URL
	var uniqueWorkDirPayload: URL?

	private var _ipa: URL
	private let _install: Bool
	private let _download: Download?
	private let _sourceProvenance: SourceAppProvenance?
	
	init(
		file ipa: URL,
		install: Bool = false,
		download: Download? = nil,
		sourceProvenance: SourceAppProvenance? = nil
	) {
		self._ipa = ipa
		self._install = install
		self._download = download
		self._sourceProvenance = sourceProvenance ?? download?.sourceProvenance
		self._uniqueWorkDir = _fileManager.temporaryDirectory
			.appendingPathComponent("FeatherImport_\(_uuid)", isDirectory: true)
		
		super.init()
	}
	
    // Coordinate document-provider reads and stream in bounded chunks, off the UI thread.
    func copy() async throws {
        let source = _ipa
        let destination = _uniqueWorkDir.appendingPathComponent("input.ipa")
        let download = _download
        await MainActor.run {
            download?.importStage = "Đang đọc và sao chép tệp"
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try self._fileManager.createDirectoryIfNeeded(at: self._uniqueWorkDir)
                    try self._fileManager.removeFileIfNeeded(at: destination)
                    var coordinationError: NSError?
                    var result: Result<Void, Error>?
                    let read: (URL) -> Void = { readable in
                        result = Result {
                            let info = try readable.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
                            guard info.isRegularFile == true, info.isSymbolicLink != true else { throw ImportedFileHandlerError.copyFailed }
                            let size = Int64(info.fileSize ?? 0)
                            guard size > 0 else { throw ImportedFileHandlerError.emptyFile }
                            // Local snapshots can share APFS blocks without a user-space read/write pass.
                            if readable.standardizedFileURL.path.hasPrefix(URL(fileURLWithPath: NSHomeDirectory()).standardizedFileURL.path + "/") {
                                try self._fileManager.copyItem(at: readable, to: destination)
                                let copiedSize = try destination.resourceValues(forKeys: [.fileSizeKey]).fileSize
                                guard Int64(copiedSize ?? 0) == size else { throw ImportedFileHandlerError.copyFailed }
                                return
                            }
                            if let available = try? self._uniqueWorkDir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
                               available < size {
                                throw ImportedFileHandlerError.insufficientSpace
                            }
                            guard self._fileManager.createFile(atPath: destination.path, contents: nil) else {
                                throw ImportedFileHandlerError.copyFailed
                            }
                            let input = try FileHandle(forReadingFrom: readable)
                            defer { try? input.close() }
                            let output = try FileHandle(forWritingTo: destination)
                            defer { try? output.close() }
                            var copied: Int64 = 0
                            var last = Date.distantPast
                            while true {
                                let count: Int = try autoreleasepool {
                                    guard let bytes = try input.read(upToCount: 1024 * 1024), !bytes.isEmpty else { return 0 }
                                    guard Int64(bytes.count) <= size - copied else { throw ImportedFileHandlerError.copyFailed }
                                    try output.write(contentsOf: bytes)
                                    return bytes.count
                                }
                                if count == 0 { break }
                                copied += Int64(count)
                                let now = Date()
                                if now.timeIntervalSince(last) >= 0.2 {
                                    last = now
                                    let progress = min(0.2, 0.2 * Double(copied) / Double(size))
                                    DispatchQueue.main.async { download?.unpackageProgress = progress }
                                }
                            }
                            guard copied == size else { throw ImportedFileHandlerError.copyFailed }
                        }
                    }
                    // Copies returned by the import picker are already inside our sandbox.
                    let home = URL(fileURLWithPath: NSHomeDirectory()).standardizedFileURL.path + "/"
                    if source.standardizedFileURL.path.hasPrefix(home) {
                        read(source)
                    } else {
                        let coordinator = NSFileCoordinator(filePresenter: nil)
                        coordinator.coordinate(readingItemAt: source, options: [], error: &coordinationError, byAccessor: read)
                    }
                    if let error = coordinationError { throw error }
                    guard let result else { throw ImportedFileHandlerError.copyFailed }
                    try result.get()
                    continuation.resume()
                } catch { continuation.resume(throwing: error) }
            }
        }
        _ipa = destination
    }

    func extract() async throws {
        let download = _download
        await MainActor.run {
            download?.importStage = "Đang giải nén IPA"
            download?.unpackageProgress = 0.2
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            Self.extractionQueue.async {
                do {
                    Zip.addCustomFileExtension("ipa")
                    Zip.addCustomFileExtension("tipa")
                    var last = Date.distantPast
                    try Zip.unzipFile(self._ipa, destination: self._uniqueWorkDir, overwrite: true, password: nil, progress: { progress in
                        let now = Date()
                        guard progress.isFinite, now.timeIntervalSince(last) >= 0.2 else { return }
                        last = now
                        let fraction = 0.2 + 0.75 * max(0, min(1, progress))
                        DispatchQueue.main.async {
                            if let download = download {
                                download.unpackageProgress = fraction
                                #if !targetEnvironment(macCatalyst)
                                if #available(iOS 26.0, *) {
                                    BackgroundTaskManager.shared.updateProgress(for: download.id, progress: download.overallProgress)
                                }
                                #endif
                            }
                        }
                    })
                    try? self._fileManager.removeItem(at: self._uniqueWorkDir.appendingPathComponent("input.ipa"))
                    self.uniqueWorkDirPayload = self._uniqueWorkDir.appendingPathComponent("Payload")
                    continuation.resume()
                } catch { continuation.resume(throwing: error) }
            }
        }
        await MainActor.run {
            download?.unpackageProgress = 0.95
            download?.importStage = "Đang lưu vào thư viện"
        }
    }

	func move() async throws {
		guard let payloadURL = uniqueWorkDirPayload else {
			throw ImportedFileHandlerError.payloadNotFound
		}
		
		let destinationURL = try await _directory()
		
		guard _fileManager.fileExists(atPath: payloadURL.path) else {
			throw ImportedFileHandlerError.payloadNotFound
		}
		
		try _fileManager.createDirectoryIfNeeded(at: destinationURL.deletingLastPathComponent())
		try _fileManager.moveItem(at: payloadURL, to: destinationURL)
		movedPayload = true
		
		try? _fileManager.removeItem(at: _uniqueWorkDir)
	}
	
    func addToDatabase() async throws {
        let app = try await _directory()
        guard let appUrl = _fileManager.getPath(in: app, for: "app"), let bundle = Bundle(url: appUrl),
              let identifier = bundle.bundleIdentifier else {
            throw ImportedFileHandlerError.payloadNotFound
        }
        let name = bundle.name
        let version = bundle.version
        let icon = bundle.iconFileName
        let uuid = _uuid
        let provenance = _sourceProvenance
        let download = _download
        try await MainActor.run {
            var failure: Error?
            Storage.shared.addImported(uuid: uuid, source: provenance?.sourceRepositoryURL,
                appName: name, appIdentifier: identifier, appVersion: version, appIcon: icon) { failure = $0 }
            if let failure { throw failure }
            if let provenance {
                Storage.shared.addSourceMetadata(for: uuid, kind: .imported, provenance: provenance)
            }
            download?.unpackageProgress = 1
        }
    }

    func discardImportedPayload() async throws {
        if movedPayload {
            let destination = try await _directory()
            try _fileManager.removeFileIfNeeded(at: destination)
        }
    }

	private func _directory() async throws -> URL {
		// Documents/Feather/Unsigned/\(UUID)
		_fileManager.unsigned(_uuid)
	}
	
	func clean() async throws {
		try _fileManager.removeFileIfNeeded(at: _uniqueWorkDir)
	}
}

private enum ImportedFileHandlerError: LocalizedError {
    case payloadNotFound, emptyFile, insufficientSpace, copyFailed
    var errorDescription: String? {
        switch self {
        case .payloadNotFound: return "IPA không chứa ứng dụng hợp lệ trong Payload."
        case .emptyFile: return "Tệp trống hoặc chưa tải xong."
        case .insufficientSpace: return "Không đủ dung lượng trống để sao chép IPA."
        case .copyFailed: return "Không thể sao chép đầy đủ tệp IPA."
        }
    }
}
