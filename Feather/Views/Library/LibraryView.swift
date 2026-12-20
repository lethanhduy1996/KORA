//
//  ContentView.swift
//  Feather
//
//  Created by samara on 10.04.2025.
//

import SwiftUI
import CoreData
import NimbleViews
import UniformTypeIdentifiers
import UIKit

// MARK: - View
struct LibraryView: View {
	@StateObject var downloadManager = DownloadManager.shared
	@StateObject var updateManager = UpdateManager.shared
	
	@State private var _selectedInfoAppPresenting: AnyApp?
	@State private var _selectedSigningAppPresenting: AnyApp?
	@State private var _selectedInstallAppPresenting: AnyApp?
	@State private var _isDownloadingPresenting = false
	@State private var _alertDownloadString: String = "" // for _isDownloadingPresenting
	@State private var _updateCheckRotation = 0.0
	@State private var _isUpdateCheckCompleteVisible = false
	
	// MARK: Selection State
	@State private var _selectedAppUUIDs: Set<String> = []
	@State private var _editMode: EditMode = .inactive
	@State private var _confirmBulkDelete = false
	
	@State private var _searchText = ""
	@State private var _selectedScope: Scope = .all
	
	
	@Namespace private var _namespace
	
	// horror
	private func filteredAndSortedApps<T>(from apps: FetchedResults<T>) -> [T] where T: NSManagedObject {
		apps.filter {
			_searchText.isEmpty ||
				(($0.value(forKey: "name") as? String)?.localizedCaseInsensitiveContains(_searchText) ?? false)
		}
	}
	
	private var _filteredSignedApps: [Signed] {
		filteredAndSortedApps(from: _signedApps)
	}
	
	private var _filteredImportedApps: [Imported] {
		filteredAndSortedApps(from: _importedApps)
	}
	
	// MARK: Fetch
	@FetchRequest(
		entity: Signed.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \Signed.date, ascending: false)],
		animation: .snappy
	) private var _signedApps: FetchedResults<Signed>
	
	@FetchRequest(
		entity: Imported.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \Imported.date, ascending: false)],
		animation: .snappy
	) private var _importedApps: FetchedResults<Imported>
	
	@FetchRequest(
		entity: AltSource.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \AltSource.name, ascending: true)],
		animation: .snappy
	) private var _sources: FetchedResults<AltSource>
	
	// MARK: Body
	var body: some View {
		NBNavigationView("Ứng dụng") {
			NBListAdaptable {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Kho ứng dụng").font(.title2.weight(.bold))
                                Text("Quản lý IPA của bạn").font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "square.grid.2x2.fill")
                                .font(.title2.weight(.semibold))
                                .foregroundStyle(KoraTheme.amber)
                        }
                        HStack(spacing: 12) {
                            _summary("Chưa ký", count: _importedApps.count, symbol: "doc.zipper")
                            _summary("Đã ký", count: _signedApps.count, symbol: "checkmark.seal")
                        }
                        Picker("Trạng thái ứng dụng", selection: $_selectedScope) {
                            ForEach(Scope.allCases, id: \.self) { scope in
                                Text(scope.displayName).tag(scope)
                            }
                        }
                        .pickerStyle(.segmented)
                        HStack(spacing: 12) {
                            Button { KoraDocumentPicker.shared.present(multiple: false, asCopy: true) } label: {
                                Label("Nhập tệp", systemImage: "folder.fill").frame(maxWidth: .infinity)
                            }.buttonStyle(.borderedProminent)
                            Button { _isDownloadingPresenting = true } label: {
                                Label("Nhập URL", systemImage: "link").frame(maxWidth: .infinity)
                            }.buttonStyle(.bordered)
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
                if let status = downloadManager.lastLocalImportStatus {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Trạng thái nhập IPA").font(.headline)
                            Text(status).font(.footnote).textSelection(.enabled)
                            ForEach(downloadManager.manualDownloads.filter { $0.onlyArchiving }) { download in
                                DownloadItemView(download: download)
                            }
                        }
                        Button("Xóa thông báo") { downloadManager.lastLocalImportStatus = nil }
                    }
                }
				if
					!_filteredSignedApps.isEmpty,
					_selectedScope == .all || _selectedScope == .signed
				{
					NBSection(
						.localized("Signed"),
						secondary: _filteredSignedApps.count.description
					) {
						ForEach(_filteredSignedApps, id: \.uuid) { app in
							LibraryCellView(
								app: app,
								selectedInfoAppPresenting: $_selectedInfoAppPresenting,
								selectedSigningAppPresenting: $_selectedSigningAppPresenting,
								selectedInstallAppPresenting: $_selectedInstallAppPresenting,
								selectedAppUUIDs: $_selectedAppUUIDs
							)
							.compatMatchedTransitionSource(id: app.uuid ?? "", ns: _namespace)
						}
					}
				}
				
				if
					!_filteredImportedApps.isEmpty,
					_selectedScope == .all || _selectedScope == .imported
				{
					NBSection(
						"Chưa ký",
						secondary: _filteredImportedApps.count.description
					) {
						ForEach(_filteredImportedApps, id: \.uuid) { app in
							LibraryCellView(
								app: app,
								selectedInfoAppPresenting: $_selectedInfoAppPresenting,
								selectedSigningAppPresenting: $_selectedSigningAppPresenting,
								selectedInstallAppPresenting: $_selectedInstallAppPresenting,
								selectedAppUUIDs: $_selectedAppUUIDs
							)
							.compatMatchedTransitionSource(id: app.uuid ?? "", ns: _namespace)
						}
					}
				}
                if (_selectedScope == .signed && _filteredSignedApps.isEmpty) ||
                    (_selectedScope == .imported && _filteredImportedApps.isEmpty) ||
                    (_selectedScope == .all && _filteredSignedApps.isEmpty && _filteredImportedApps.isEmpty) {
                    Section {
                        VStack(spacing: 10) {
                            Image(systemName: "tray")
                                .font(.system(size: 34, weight: .light))
                                .foregroundStyle(.secondary)
                            Text(_searchText.isEmpty ? "Chưa có ứng dụng" : "Không tìm thấy ứng dụng")
                                .font(.headline)
                            Text(_searchText.isEmpty ? "Nhập IPA để bắt đầu." : "Thử từ khóa khác hoặc đổi bộ lọc.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 26)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }
                }
			}
			.searchable(text: $_searchText, placement: .platform(), prompt: "Tìm tên ứng dụng")
			.scrollDismissesKeyboard(.interactively)
			.onChange(of: _selectedScope) { _ in
				_selectedAppUUIDs.removeAll()
			}
			.toolbar {
				ToolbarItem(placement: .topBarLeading) {
					EditButton()
				}
				
				if _editMode.isEditing {
					NBToolbarButton(
						.localized("Delete"),
						systemImage: "trash",
						isDisabled: _selectedAppUUIDs.isEmpty
					) {
						_confirmBulkDelete = true
					}
				} else {
					ToolbarItem(placement: .topBarTrailing) {
						Button {
							Task {
								await _checkForUpdates()
							}
						} label: {
							Image(systemName: _isUpdateCheckCompleteVisible ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath")
								.rotationEffect(.degrees(_updateCheckRotation))
								.animation(
									updateManager.isChecking
										? .linear(duration: 0.8).repeatForever(autoreverses: false)
										: .default,
									value: _updateCheckRotation
								)
						}
						.disabled(updateManager.isChecking)
						.accessibilityLabel(.localized("Check for Updates"))
					}
					
					NBToolbarMenu(
						systemImage: "plus",
						style: .icon,
						placement: .topBarTrailing
					) {
						_importActions()
					}
				}
			}
			.confirmationDialog("Xóa ứng dụng đã chọn?", isPresented: $_confirmBulkDelete, titleVisibility: .visible) {
				Button("Xóa", role: .destructive) { _bulkDeleteSelectedApps() }
				Button("Hủy", role: .cancel) { }
			}
			.environment(\.editMode, $_editMode)
			.sheet(item: $_selectedInfoAppPresenting) { app in
				LibraryInfoView(app: app.base)
			}
			.sheet(item: $_selectedInstallAppPresenting) { app in
				InstallPreviewView(app: app.base, isSharing: app.archive)
					.presentationDetents([.height(200)])
					.presentationDragIndicator(.visible)
			}
			.fullScreenCover(item: $_selectedSigningAppPresenting) { app in
				SigningView(app: app.base)
					.compatNavigationTransition(id: app.base.uuid ?? "", ns: _namespace)
			}
			.alert(.localized("Import from URL"), isPresented: $_isDownloadingPresenting) {
				TextField(.localized("URL"), text: $_alertDownloadString)
					.textInputAutocapitalization(.never)
				Button(.localized("Cancel"), role: .cancel) {
					_alertDownloadString = ""
				}
				Button(.localized("OK")) {
					if let url = URL(string: _alertDownloadString) {
						_ = downloadManager.startDownload(from: url, id: "FeatherManualDownload_\(UUID().uuidString)")
					}
				}
			}
			.onReceive(NotificationCenter.default.publisher(for: Notification.Name("Feather.installApp"))) { _ in
				if let latest = _signedApps.first {
					_selectedInstallAppPresenting = AnyApp(base: latest)
				}
			}
			.onChange(of: _editMode) { mode in
				if mode == .inactive {
					_selectedAppUUIDs.removeAll()
				}
			}
			.onChange(of: updateManager.isChecking) { isChecking in
				_handleUpdateCheckStateChange(isChecking)
			}
		}
	}
}

// MARK: - Extension: View
extension LibraryView {
    private func _summary(_ title: String, count: Int, symbol: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: symbol).foregroundStyle(KoraTheme.amber)
            VStack(alignment: .leading, spacing: 3) {
                Text(count.formatted()).font(.title3.weight(.bold)).monospacedDigit()
                Text(title).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

	@ViewBuilder
	private func _importActions() -> some View {
		Button(.localized("Import from Files"), systemImage: "folder") {
            KoraDocumentPicker.shared.present(multiple: false, asCopy: true)
        }
        Button("Nhập nhiều IPA", systemImage: "folder.badge.plus") {
            KoraDocumentPicker.shared.present(multiple: true, asCopy: true)
        }
        Button("Nhập IPA lớn (đọc trực tiếp)", systemImage: "externaldrive") {
            KoraDocumentPicker.shared.present(multiple: false, asCopy: false)
        }
		Button(.localized("Import from URL"), systemImage: "globe") {
			_isDownloadingPresenting = true
		}
	}
}

// MARK: - Extension: Bulk Delete
extension LibraryView {
	private func _bulkDeleteSelectedApps() {
		let selectedApps = _getAllApps().filter { app in
			guard let uuid = app.uuid else { return false }
			return _selectedAppUUIDs.contains(uuid)
		}
		
		for app in selectedApps {
			Storage.shared.deleteApp(for: app)
		}
		
		_selectedAppUUIDs.removeAll()
		
		// _editMode = .inactive
	}
	
	private func _getAllApps() -> [AppInfoPresentable] {
		var allApps: [AppInfoPresentable] = []
		
		if _selectedScope == .all || _selectedScope == .signed {
			allApps.append(contentsOf: _filteredSignedApps)
		}
		
		if _selectedScope == .all || _selectedScope == .imported {
			allApps.append(contentsOf: _filteredImportedApps)
		}
		
		return allApps
	}
	
	private func _checkForUpdates() async {
		let localApps = _signedApps.map { $0 as AppInfoPresentable } + _importedApps.map { $0 as AppInfoPresentable }
		await updateManager.checkForUpdates(
			sources: Array(_sources),
			localApps: localApps
		)
	}
	
	private func _handleUpdateCheckStateChange(_ isChecking: Bool) {
		if isChecking {
			_isUpdateCheckCompleteVisible = false
			_updateCheckRotation = 0
			withAnimation(.linear(duration: 0.8).repeatForever(autoreverses: false)) {
				_updateCheckRotation = 360
			}
		} else {
			withAnimation(.none) {
				_updateCheckRotation = 0
			}
			
			_isUpdateCheckCompleteVisible = true
			Task { @MainActor in
				try? await Task.sleep(nanoseconds: 900_000_000)
				if !updateManager.isChecking {
					_isUpdateCheckCompleteVisible = false
				}
			}
		}
	}
}

// MARK: - Extension: View (Sort)
extension LibraryView {
	enum Scope: CaseIterable, Hashable {
		case all
		case signed
		case imported
		
		var displayName: String {
			switch self {
			case .all: return .localized("All")
			case .signed: return .localized("Signed")
			case .imported: return "Chưa ký"
			}
		}
	}
}

// Keep the UIDocumentPicker delegate alive independently of SwiftUI list updates.
// The delegate starts security-scoped access before the system dismisses the picker.
@MainActor
private final class KoraDocumentPicker: NSObject, UIDocumentPickerDelegate {
    static let shared = KoraDocumentPicker()
    private weak var activePicker: UIDocumentPickerViewController?

    func present(multiple: Bool, asCopy: Bool) {
        guard activePicker == nil else { return }
        let manager = DownloadManager.shared
        let root = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
            .flatMap { $0.windows }
            .first(where: { $0.isKeyWindow })?.rootViewController
        guard let presenter = UIApplication.topViewController(controller: root) else {
            manager.lastLocalImportStatus = "Không thể mở trình chọn tệp: chưa có cửa sổ đang hoạt động."
            return
        }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.ipa, .tipa], asCopy: asCopy)
        picker.allowsMultipleSelection = multiple
        picker.delegate = self
        activePicker = picker
        manager.lastLocalImportStatus = asCopy ? "Đang chọn tệp (chế độ tương thích)." : "Đang chọn tệp (đọc trực tiếp)."
        presenter.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let manager = DownloadManager.shared
        if urls.isEmpty {
            manager.lastLocalImportStatus = "Trình chọn không trả về tệp nào."
        } else {
            manager.lastLocalImportStatus = "Đã nhận \(urls.count) tệp từ iOS. Đang xử lý."
            manager.enqueueLocalImports(urls)
        }
        activePicker = nil
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        DownloadManager.shared.lastLocalImportStatus = "Đã hủy chọn tệp."
        activePicker = nil
    }
}
