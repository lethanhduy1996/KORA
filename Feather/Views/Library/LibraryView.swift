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

	@State private var _updateCheckRotation = 0.0
	@State private var _isUpdateCheckCompleteVisible = false
	
	// MARK: Selection State
	@State private var _selectedAppUUIDs: Set<String> = []
	@State private var _editMode: EditMode = .inactive
	@State private var _confirmBulkDelete = false
    @State private var batch = false
	
	@State private var _searchText = ""
	var projects = false
    var openFiles: () -> Void = {}
    var receiveFiles: (KoraFileSelection) -> Void = { _ in }
    @AppStorage("Kora.projectSort") private var sort = 0
    @AppStorage("Kora.projectOrder") private var order = ""
    init(projects: Bool = false, receiveFiles: @escaping (KoraFileSelection) -> Void = { _ in }, openFiles: @escaping () -> Void = {}) {
        self.projects = projects
        self.openFiles = openFiles
        self.receiveFiles = receiveFiles
    }
	
	
	
	// horror
	private func filteredAndSortedApps<T>(from apps: FetchedResults<T>) -> [T] where T: NSManagedObject & AppInfoPresentable {
		if _searchText.isEmpty { return Array(apps) }
        return apps.filter {
				($0.name?.localizedCaseInsensitiveContains(_searchText) ?? false) || ($0.identifier?.localizedCaseInsensitiveContains(_searchText) ?? false)
		}
	}
	
	private var _filteredSignedApps: [Signed] {
		filteredAndSortedApps(from: _signedApps)
	}
	
	private var _filteredImportedApps: [Imported] {
		let rows = filteredAndSortedApps(from: _importedApps)
        if sort == 1 { return rows.sorted { ($0.name ?? "").localizedStandardCompare($1.name ?? "") == .orderedAscending } }
        if sort == 2 { return Array(rows.reversed()) }
        if sort == 3 {
            let ranks = Dictionary(order.split(separator: ",").enumerated().map { (String($0.element), $0.offset) }, uniquingKeysWith: { min($0, $1) })
            return rows.sorted { (ranks[$0.uuid ?? ""] ?? -1) < (ranks[$1.uuid ?? ""] ?? -1) }
        }
        return rows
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
		let signedRows: [Signed] = projects ? [] : _filteredSignedApps
        let projectRows: [Imported] = projects ? _filteredImportedApps : []
        return NBNavigationView(projects ? "Dự án" : "Ứng dụng") {
			NBListAdaptable {
                if projects, let status = downloadManager.lastLocalImportStatus {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(status).font(.footnote).textSelection(.enabled)
                            ForEach(downloadManager.manualDownloads.filter { $0.onlyArchiving }) { download in
                                DownloadItemView(download: download)
                            }
                        }
                        if downloadManager.manualDownloads.filter({ $0.onlyArchiving }).isEmpty {
                            Button("Đóng") { downloadManager.lastLocalImportStatus = nil }
                        }
                    }
                }
				if !projects, !signedRows.isEmpty {
					NBSection(
						.localized("Signed"),
						secondary: signedRows.count.description
					) {
						ForEach(signedRows, id: \.uuid) { app in
							LibraryCellView(
								app: app,
								selectedInfoAppPresenting: $_selectedInfoAppPresenting,
								selectedSigningAppPresenting: $_selectedSigningAppPresenting,
								selectedInstallAppPresenting: $_selectedInstallAppPresenting,
								selectedAppUUIDs: $_selectedAppUUIDs
							)
						}
					}
				}
				
				if projects, !projectRows.isEmpty {
					Section {
						ForEach(projectRows, id: \.uuid) { app in
							LibraryCellView(
								app: app,
								selectedInfoAppPresenting: $_selectedInfoAppPresenting,
								selectedSigningAppPresenting: $_selectedSigningAppPresenting,
								selectedInstallAppPresenting: $_selectedInstallAppPresenting,
								selectedAppUUIDs: $_selectedAppUUIDs
							)
						}
                        .onMove(perform: moveProject)
                        .moveDisabled(!_searchText.isEmpty)
                        .listRowBackground(Color(uiColor: .secondarySystemGroupedBackground))
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 6, leading: 14, bottom: 6, trailing: 14))
					}
				}
                if (projects ? projectRows.isEmpty : signedRows.isEmpty) {
                    Section {
                        VStack(spacing: 10) {
                            Image(systemName: projects ? "shippingbox" : "tray")
                                .font(.system(size: 34, weight: .light))
                                .foregroundStyle(.secondary)
                            Text(_searchText.isEmpty ? (projects ? "Chưa có dự án" : "Chưa có ứng dụng đã ký") : "Không có kết quả")
                                .font(.headline)
                            Text(_searchText.isEmpty ? (projects ? "Nhấn + để nhập tệp từ máy." : "Ký một dự án để xem kết quả ở đây.") : "Thử tên hoặc mã ứng dụng khác.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }
                }
			}
			.searchable(text: $_searchText, placement: .platform(), prompt: projects ? "Tìm dự án" : "Tìm ứng dụng")
			.scrollDismissesKeyboard(.interactively)
            .onAppear {
                if projects && downloadManager.manualDownloads.contains(where: { $0.onlyArchiving }) {

                    _searchText = ""
                    _editMode = .inactive
                }
            }
            .onReceive(downloadManager.$downloads) { items in
                if projects && items.contains(where: { $0.onlyArchiving && downloadManager.isManualDownload($0.id) }) {
                    _searchText = ""

                    _editMode = .inactive
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
				ToolbarItem(placement: .topBarLeading) {
					if projects && !_editMode.isEditing {
                        Menu {
                            Button("Chọn", systemImage: "checkmark.circle") { _editMode = .active }
                            Button("Sắp xếp lại", systemImage: "arrow.up.arrow.down") {
                                _searchText = ""
                                sort = 3
                                _editMode = .active
                            }
                            Picker("Sắp xếp", selection: $sort) {
                                Text("Mới nhất").tag(0)
                                Text("Tên A–Z").tag(1)
                                Text("Cũ nhất").tag(2)
                                Text("Thủ công").tag(3)
                            }.pickerStyle(.menu)
                            Button("Xóa tất cả dự án", systemImage: "trash", role: .destructive) {
                                _searchText = ""
                                _selectedAppUUIDs = Set(_importedApps.compactMap { $0.uuid })
                                _confirmBulkDelete = true
                            }.disabled(_importedApps.isEmpty)
                        } label: { Label("Quản lý dự án", systemImage: "list.bullet") }
                    } else { EditButton() }
				}
				
				if _editMode.isEditing {
                    if projects {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button { batch = true } label: { Label("Ký nhiều dự án", systemImage: "signature") }
                                .disabled(_selectedAppUUIDs.isEmpty)
                        }
                    }
					NBToolbarButton(
						.localized("Delete"),
						systemImage: "trash",
						isDisabled: _selectedAppUUIDs.isEmpty
					) {
						_confirmBulkDelete = true
					}
				} else if projects {
                    NBToolbarMenu(systemImage: "plus", style: .icon, placement: .topBarTrailing) {
                        _importActions()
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
					
				}
			}
			.confirmationDialog(projects ? "Xóa \(_selectedAppUUIDs.count) dự án? Các bản đã ký vẫn được giữ." : "Xóa ứng dụng đã chọn?", isPresented: $_confirmBulkDelete, titleVisibility: .visible) {
				Button("Xóa", role: .destructive) { _bulkDeleteSelectedApps() }
				Button("Hủy", role: .cancel) { if !_editMode.isEditing { _selectedAppUUIDs.removeAll() } }
			}
			.environment(\.editMode, $_editMode)
			.sheet(item: $_selectedInfoAppPresenting) { app in
				LibraryInfoView(app: app.base)
			}
			.sheet(item: $_selectedInstallAppPresenting) { app in
				InstallPreviewView(app: app.base, isSharing: app.archive)
					.presentationDetents([.height(330), .large])
					.presentationDragIndicator(.visible)
			}
			.fullScreenCover(item: $_selectedSigningAppPresenting) { app in
				SigningView(app: app.base)
			}
            .sheet(isPresented: $batch) {
                KoraBatchView(projects: _filteredImportedApps.filter { _selectedAppUUIDs.contains($0.uuid ?? "") })
                    .environment(\.editMode, .constant(.inactive))
            }
            .sheet(isPresented: $_isDownloadingPresenting) {
                KoraLinkSheet(folder: URL.documentsDirectory.appendingPathComponent("KORA Files", isDirectory: true), autoImport: true) { saved, auto in
                    if auto {

                        _searchText = ""
                        downloadManager.enqueueLocalImports([saved])
                    } else {
                        downloadManager.lastLocalImportStatus = nil
                    }
                }
            }
			.onReceive(NotificationCenter.default.publisher(for: Notification.Name("Feather.installApp"))) { notification in
                if projects, let id = notification.object as? String, let latest = _signedApps.first(where: { $0.uuid == id }) {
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
    private func moveProject(from offsets: IndexSet, to destination: Int) {
        guard _searchText.isEmpty else { return }
        var rows = _filteredImportedApps
        rows.move(fromOffsets: offsets, toOffset: destination)
        order = rows.compactMap { $0.uuid }.joined(separator: ",")
        sort = 3
    }

    @ViewBuilder
    private func _importActions() -> some View {
        Button("Tệp hệ thống · Mọi định dạng", systemImage: "doc.badge.plus") {
            KoraDocumentPicker.shared.present(multiple: true, asCopy: true, receiveFiles: receiveFiles)
        }
        Button("Chọn từ Tệp KORA", systemImage: "folder") { openFiles() }
        Button("Nhập liên kết", systemImage: "link") { _isDownloadingPresenting = true }
        Divider()
        Button("Nhập tệp lớn", systemImage: "externaldrive") {
            KoraDocumentPicker.shared.present(multiple: false, asCopy: false, receiveFiles: receiveFiles)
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
		
		Storage.shared.deleteApps(selectedApps)
        if projects && !order.isEmpty {
            order = order.split(separator: ",").filter { !_selectedAppUUIDs.contains(String($0)) }.joined(separator: ",")
        }
		
		_selectedAppUUIDs.removeAll()
		
		_editMode = .inactive
	}
	
	private func _getAllApps() -> [AppInfoPresentable] {
		var allApps: [AppInfoPresentable] = []
		
		if !projects {
			allApps.append(contentsOf: _filteredSignedApps)
		}
		
		if projects {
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
// Keep the UIDocumentPicker delegate alive independently of SwiftUI list updates.
// The delegate starts security-scoped access before the system dismisses the picker.
@MainActor
private final class KoraDocumentPicker: NSObject, UIDocumentPickerDelegate {
    static let shared = KoraDocumentPicker()
    private weak var activePicker: UIDocumentPickerViewController?

    private var receiveFiles: ((KoraFileSelection) -> Void)?

    func present(multiple: Bool, asCopy: Bool, receiveFiles: @escaping (KoraFileSelection) -> Void) {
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
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item, .data, .zip, .ipa, .tipa], asCopy: asCopy)
        picker.allowsMultipleSelection = multiple
        picker.delegate = self
        activePicker = picker
        self.receiveFiles = receiveFiles
        manager.lastLocalImportStatus = asCopy ? "Đang chọn tệp (chế độ tương thích)." : "Đang chọn tệp (đọc trực tiếp)."
        presenter.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let manager = DownloadManager.shared
        let packages = urls.filter { ["ipa", "tipa"].contains($0.pathExtension.lowercased()) }
        let others = urls.filter { !["ipa", "tipa"].contains($0.pathExtension.lowercased()) }
        let deliver = receiveFiles
        receiveFiles = nil
        activePicker = nil
        manager.lastLocalImportStatus = nil
        if !packages.isEmpty {
            manager.lastLocalImportStatus = "Đã nhận \(packages.count) ứng dụng. Đang xử lý."
            manager.enqueueLocalImports(packages)
        }
        if !others.isEmpty {
            let batch = KoraFileSelection(others)
            if let transition = controller.transitionCoordinator,
               transition.animate(alongsideTransition: nil, completion: { _ in deliver?(batch) }) { return }
            DispatchQueue.main.async { deliver?(batch) }
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        receiveFiles = nil
        DownloadManager.shared.lastLocalImportStatus = nil
        activePicker = nil
    }
}
