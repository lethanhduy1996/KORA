//
//  Storage+Shared.swift
//  Feather
//
//  Created by samara on 17.04.2025.
//

import CoreData
import UIKit
import NimbleExtensions

// MARK: - Class extension: Apps (Shared)
extension Storage {
	func getUuidDirectory(for app: AppInfoPresentable) -> URL? {
		guard let uuid = app.uuid else { return nil }
		return app.isSigned
			? FileManager.default.signed(uuid)
			: FileManager.default.unsigned(uuid)
	}
	
	func getAppDirectory(for app: AppInfoPresentable) -> URL? {
		guard let url = getUuidDirectory(for: app) else { return nil }
		return FileManager.default.getPath(in: url, for: "app")
	}
	
    private static let removalQueue = DispatchQueue(label: "kora.storage.remove-apps", qos: .utility)

    func deleteApp(for app: AppInfoPresentable) {
        deleteApps([app])
    }

    // Capture stable identities on the view context; never pass live Core Data objects to the worker.
    func deleteApps(_ apps: [AppInfoPresentable]) {
        guard !apps.isEmpty else { return }
        context.perform { [self] in
            let records = apps.compactMap { $0 as? NSManagedObject }.filter {
                $0.managedObjectContext === self.context && !$0.isDeleted && ($0 is Signed || $0 is Imported)
            }
            guard !records.isEmpty else { return }
            do {
                if records.contains(where: { $0.isInserted }) { try context.save() }
            } catch {
                Self.removalError("Không lưu được thay đổi. Chưa xóa ứng dụng.")
                return
            }
            let ids = Array(Set(records.map { $0.objectID }))
            let worker = container.newBackgroundContext()

            Self.removalQueue.async {
                var folders: [URL] = []
                var committed = false
                worker.performAndWait {
                    worker.undoManager = nil
                    var keys = Set<String>()
                    do {
                        for id in ids {
                            guard let row = try? worker.existingObject(with: id),
                                  let entry = row as? AppInfoPresentable, !row.isDeleted else { continue }
                            if let key = entry.uuid {
                                guard UUID(uuidString: key) != nil else { throw CocoaError(.fileReadInvalidFileName) }
                                keys.insert(key)
                                folders.append(entry.isSigned ? FileManager.default.signed(key) : FileManager.default.unsigned(key))
                            }
                            worker.delete(row)
                        }
                        let list = Array(keys)
                        for offset in stride(from: 0, to: list.count, by: 400) {
                            let batch = Array(list[offset..<min(offset + 400, list.count)])
                            let request: NSFetchRequest<AppSourceMetadata> = AppSourceMetadata.fetchRequest()
                            request.predicate = NSPredicate(format: "appUUID IN %@", batch)
                            for source in try worker.fetch(request) { worker.delete(source) }
                        }
                        if worker.hasChanges { try worker.save() }
                        committed = true
                    } catch {
                        worker.rollback()
                    }
                }
                guard committed else {
                    Self.removalError("Không xóa được ứng dụng. Tệp gốc vẫn được giữ.")
                    return
                }
                // Only remove the exact signed/unsigned UUID directory after a successful commit.
                var failures = 0
                for folder in folders {
                    autoreleasepool {
                        do { try FileManager.default.removeItem(at: folder) }
                        catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile { }
                        catch { failures += 1 }
                    }
                }
                if failures > 0 { Self.removalError("Đã xóa khỏi danh sách nhưng chưa dọn hết tệp trên máy.") }
            }
        }
    }

    private static func removalError(_ message: String) {
        DispatchQueue.main.async {
            UIAlertController.showAlertWithOk(title: "Xóa ứng dụng", message: message, isCancel: true)
        }
    }
	
	func getCertificate(from app: AppInfoPresentable) -> CertificatePair? {
		if let signed = app as? Signed {
			return signed.certificate
		}
		return nil
	}
}

// MARK: - Helpers
struct AnyApp: Identifiable {
	let base: AppInfoPresentable
	var archive: Bool = false
	
	var id: String {
		base.uuid ?? UUID().uuidString
	}
}

protocol AppInfoPresentable {
	var name: String? { get }
	var version: String? { get }
	var identifier: String? { get }
	var date: Date? { get }
	var icon: String? { get }
	var uuid: String? { get }
	var source: URL? { get }
	var isSigned: Bool { get }
	
}

extension Signed: AppInfoPresentable {
	var isSigned: Bool { true }
}

extension Imported: AppInfoPresentable {
	var isSigned: Bool { false }
}
