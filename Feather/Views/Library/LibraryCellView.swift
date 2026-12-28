//
//  LibraryAppIconView.swift
//  Feather
//
//  Created by samara on 11.04.2025.
//

import SwiftUI
import NimbleExtensions
import NimbleViews

// MARK: - View
struct LibraryCellView: View {
	@Environment(\.horizontalSizeClass) private var horizontalSizeClass
	@Environment(\.editMode) private var editMode
	@ObservedObject private var updateManager = UpdateManager.shared
	@State private var showRights = false
    @State private var backingUp = false
    @State private var backupNote = ""
    @State private var _signedUpdateConfirmation: AppUpdate?
	@State private var _isSignedUpdateConfirmationPresented = false

	var certInfo: Date.ExpirationInfo? {
		Storage.shared.getCertificate(from: app)?.expiration?.expirationInfo()
	}
	
	var certRevoked: Bool {
		Storage.shared.getCertificate(from: app)?.revoked == true
	}
	
	var app: AppInfoPresentable
	@Binding var selectedInfoAppPresenting: AnyApp?
	@Binding var selectedSigningAppPresenting: AnyApp?
	@Binding var selectedInstallAppPresenting: AnyApp?
	@Binding var selectedAppUUIDs: Set<String>
	
	// MARK: Selections
	private var _isSelected: Bool {
		guard let uuid = app.uuid else { return false }
		return selectedAppUUIDs.contains(uuid)
	}
	
	private func _toggleSelection() {
		guard let uuid = app.uuid else { return }
		if selectedAppUUIDs.contains(uuid) {
			selectedAppUUIDs.remove(uuid)
		} else {
			selectedAppUUIDs.insert(uuid)
		}
	}
	
	// MARK: Body
	var body: some View {
		let isRegular = horizontalSizeClass != .compact
		let isEditing = editMode?.wrappedValue == .active
		
		HStack(spacing: 12) {
			if isEditing {
				Button {
					_toggleSelection()
				} label: {
					Image(systemName: _isSelected ? "checkmark.circle.fill" : "circle")
						.foregroundColor(_isSelected ? .accentColor : .secondary)
						.font(.title2)
				}
				.buttonStyle(.borderless)
			}
			
			_appIcon(for: app)
			
			VStack(alignment: .leading, spacing: 4) {
                Text(app.name ?? .localized("Unknown"))
                    .font(.headline)
                    .lineLimit(2)
                Text(app.isSigned ? _desc : (app.identifier ?? "Chưa có mã ứng dụng"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if !app.isSigned { Text(app.version ?? "—").font(.caption2).foregroundStyle(.secondary) }
                if let signed = app as? Signed, let date = signed.date {
                    Text("Ký lúc " + date.formatted(date: .numeric, time: .shortened))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
			
			if !isEditing {
                if app.isSigned { _buttonActions(for: app) }
                else { Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary) }
			}
		}
		.padding(.vertical, isRegular ? 9 : 4)
		.padding(.horizontal, isRegular ? 12 : 0)
		.background(
			isRegular
				? RoundedRectangle(cornerRadius: 18, style: .continuous)
				.fill(_isSelected && isEditing ? Color.accentColor.opacity(0.1) : Color(.quaternarySystemFill))
				: nil
		)
		.contentShape(Rectangle())
		.onTapGesture {
			if isEditing {
                _toggleSelection()
            } else if !app.isSigned {
                selectedSigningAppPresenting = AnyApp(base: app)
            }
		}
		.accessibilityHint(app.isSigned ? "" : "Chạm để mở màn hình ký")
        .swipeActions {
			if !isEditing {
				_actions(for: app)
			}
		}
		.overlay(alignment: .trailing) { if backingUp { ProgressView().padding(6).background(.regularMaterial, in: Circle()) } }
        .alert("Sao lưu dự án", isPresented: Binding(get: { !backupNote.isEmpty }, set: { if !$0 { backupNote = "" } })) {
            Button("Đóng") { backupNote = "" }
        } message: { Text(backupNote) }
        .sheet(isPresented: $showRights) {
            KoraRightsReview(root: Storage.shared.getAppDirectory(for: app), signed: app.isSigned)
        }
        .contextMenu {
			if !isEditing {
				_contextActions(for: app)
				Divider()
				_contextActionsExtra(for: app)
				Divider()
				_actions(for: app)
			}
		}
		.confirmationDialog(
			.localized("Update Available"),
			isPresented: $_isSignedUpdateConfirmationPresented,
			titleVisibility: .visible
		) {
			Button(.localized("Install Current Version"), systemImage: "square.and.arrow.down") {
				selectedInstallAppPresenting = AnyApp(base: app)
			}
			if let update = _signedUpdateConfirmation {
				Button(.localized("Download Update"), systemImage: "arrow.down.circle") {
					_startUpdateDownload(update)
				}
			}
			Button(.localized("Cancel"), role: .cancel) {}
		} message: {
			if let update = _signedUpdateConfirmation {
				Text(verbatim: "\(update.appName) \(update.remoteVersion)")
			}
		}
	}
	
	private var _desc: String {
		if let version = app.version, let id = app.identifier {
			return "\(version) • \(id)"
		} else {
			return .localized("Unknown")
		}
	}
}


// MARK: - Extension: View
extension LibraryCellView {
	private func backupProject() {
        guard !backingUp, let root = Storage.shared.getAppDirectory(for: app) else { return }
        backingUp = true
        Task {
            defer { backingUp = false }
            do {
                let output = try await Task.detached(priority: .userInitiated) {
                    let folder = URL.documentsDirectory.appendingPathComponent("KORA Files", isDirectory: true)
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    return try KoraDisk.compress([root], into: folder, project: true)
                }.value
                backupNote = "Đã lưu \(output.lastPathComponent) vào Tệp KORA. Chọn Nhập trên tệp IPA để khôi phục ứng dụng. Cài đặt ký và chứng chỉ riêng không được sao lưu."
            } catch { backupNote = error.localizedDescription }
        }
    }

    private func _appIcon(for app: AppInfoPresentable) -> some View {
		FRAppIconView(app: app, size: 44)
			.overlay(alignment: .topTrailing) {
				if updateManager.update(for: app) != nil {
					Image(systemName: "arrow.down.circle.fill")
						.font(.system(size: 18, weight: .semibold))
						.symbolRenderingMode(.palette)
						.foregroundStyle(.white, Color.accentColor)
						.background(
							Circle()
								.fill(Color(.systemBackground))
								.frame(width: 20, height: 20)
						)
						.offset(x: 5, y: -5)
						.accessibilityLabel(.localized("Update Available"))
				}
			}
	}
	
	@ViewBuilder
	private func _actions(for app: AppInfoPresentable) -> some View {
		Button(.localized("Delete"), systemImage: "trash", role: .destructive) {
			Storage.shared.deleteApp(for: app)
		}
	}
	
	@ViewBuilder
	private func _contextActions(for app: AppInfoPresentable) -> some View {
		if !app.isSigned {
            Button("Sao lưu thành IPA", systemImage: "archivebox") { backupProject() }.disabled(backingUp)
        }
        Button(app.isSigned ? "Đối chiếu quyền" : "Quyền ứng dụng gốc", systemImage: "checklist") { showRights = true }
        Button(.localized("Get Info"), systemImage: "info.circle") {
			selectedInfoAppPresenting = AnyApp(base: app)
		}
	}
	
	@ViewBuilder
	private func _contextActionsExtra(for app: AppInfoPresentable) -> some View {
		if let update = updateManager.update(for: app) {
			Button(.localized("Update"), systemImage: "arrow.down.circle") {
				if app.isSigned {
					_signedUpdateConfirmation = update
					_isSignedUpdateConfirmationPresented = true
				} else {
					_startUpdateDownload(update)
				}
			}
		}
		
		if app.isSigned {
			if let id = app.identifier {
				Button(.localized("Open"), systemImage: "app.badge.checkmark") {
					UIApplication.openApp(with: id)
				}
			}
			Button(.localized("Install"), systemImage: "square.and.arrow.down") {
				selectedInstallAppPresenting = AnyApp(base: app)
			}
			Button(.localized("Re-sign"), systemImage: "signature") {
				selectedSigningAppPresenting = AnyApp(base: app)
			}
			Button(.localized("Export"), systemImage: "square.and.arrow.up") {
				selectedInstallAppPresenting = AnyApp(base: app, archive: true)
			}
		} else {
			Button(.localized("Install"), systemImage: "square.and.arrow.down") {
				selectedInstallAppPresenting = AnyApp(base: app)
			}
			Button(.localized("Sign"), systemImage: "signature") {
				selectedSigningAppPresenting = AnyApp(base: app)
			}
		}
	}
	
	@ViewBuilder
	private func _buttonActions(for app: AppInfoPresentable) -> some View {
		Group {
			if let update = updateManager.update(for: app) {
				if app.isSigned {
					Button {
						_signedUpdateConfirmation = update
						_isSignedUpdateConfirmationPresented = true
					} label: {
						FRExpirationPillView(
							title: .localized("Install"),
							revoked: certRevoked,
							expiration: certInfo
						)
					}
				} else {
					Button {
						_startUpdateDownload(update)
					} label: {
						FRExpirationPillView(
							title: .localized("Update"),
							revoked: false,
							expiration: nil
						)
					}
				}
			} else if app.isSigned {
				Button {
					selectedInstallAppPresenting = AnyApp(base: app)
				} label: {
					FRExpirationPillView(
						title: .localized("Install"),
						revoked: certRevoked,
						expiration: certInfo
					)
				}
			} else {
				Button {
					selectedSigningAppPresenting = AnyApp(base: app)
				} label: {
					FRExpirationPillView(
						title: "Ký",
						revoked: false,
						expiration: nil
					)
				}
			}
		}
		.buttonStyle(.borderless)
	}
	
	private func _startUpdateDownload(_ update: AppUpdate) {
		_ = DownloadManager.shared.startDownload(
			from: update.downloadURL,
			id: "FeatherManualDownload_Update_\(update.localUUID)",
			sourceProvenance: update.sourceProvenance
		)
	}
}

private struct KoraRightsReview: View {
    let root: URL?
    let signed: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var snapshot: KoraRightsSnapshot?
    @State private var loaded = false
    @State private var query = ""
    var body: some View {
        NavigationStack {
            List {
                if let report = snapshot {
                    rightsSection(report)
                } else if loaded { Text("Không đọc được quyền từ chữ ký ứng dụng.") }
                else { ProgressView("Đang đọc…") }
            }
            .navigationTitle("Quyền ứng dụng").navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "Tìm quyền")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { dismiss() } } }
            .task {
                defer { loaded = true }
                guard let root else { return }
                let flag = signed
                snapshot = await Task.detached { KoraRightsSnapshot.load(root, signed: flag) }.value
            }
        }
    }
    private func rightsSection(_ report: KoraRightsSnapshot) -> some View {
        var keys = Set<String>(report.after.keys)
        if let before = report.before { keys.formUnion(before.keys) }
        let visible: [String] = keys.filter { match($0) }.sorted()
        let title: String = report.before == nil ? "Chỉ có dữ liệu hiện tại của ứng dụng chính." : "Ứng dụng chính · Bản gốc → Sau ký"
        return Section {
            Text(title).font(.footnote)
            if keys.isEmpty { Text("Không có quyền nào được khai báo.") }
            ForEach(visible, id: \.self) { key in
                rightsRow(key, report: report)
            }
        }
    }

    private func rightsRow(_ key: String, report: KoraRightsSnapshot) -> some View {
        let name: String? = KoraProfileRights.catalog[key]?.0
        let color: Color = report.after[key] == nil ? Color.orange : Color.secondary
        return VStack(alignment: .leading, spacing: 5) {
            Text(name ?? key).font(.subheadline.weight(.medium))
            if name != nil { Text(key).font(.caption).foregroundStyle(.secondary) }
            if let before = report.before {
                let old = before[key] ?? "Không có"
                let newValue = report.after[key] ?? "Không có"
                let suffix = report.changed.contains(key) ? " · Đã đổi" : ""
                Text(verbatim: "\(old) → \(newValue)\(suffix)").font(.caption).foregroundColor(color)
            } else {
                Text(report.after[key] ?? "").font(.caption)
            }
        }
    }

    private func match(_ key: String) -> Bool {
        query.isEmpty || key.localizedCaseInsensitiveContains(query) || (KoraProfileRights.catalog[key]?.0.localizedCaseInsensitiveContains(query) ?? false)
    }
}
