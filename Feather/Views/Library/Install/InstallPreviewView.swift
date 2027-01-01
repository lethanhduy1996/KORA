//
//  InstallPreview.swift
//  Feather
//
//  Created by samara on 22.04.2025.
//

import SwiftUI
import NimbleViews
import IDeviceSwift
import OSLog

// MARK: - View
struct InstallPreviewView: View {
	@Environment(\.dismiss) var dismiss

	@AppStorage("Feather.useShareSheetForArchiving") private var _useShareSheet: Bool = false
	@AppStorage("Feather.installationMethod") private var _installationMethod: Int = 0
	@AppStorage("Feather.serverMethod") private var _serverMethod: Int = 1
	@State private var visible = false
    @State private var started = false
    @State private var waiting = false
    @State private var package: URL?
    @State private var note = ""
    @State private var watchdog: Task<Void, Never>?
    @State private var requestID = UUID()
    @State private var attempts = 0
	@State private var progressTask: Task<Void, Never>?
	
	var app: AppInfoPresentable
	@StateObject var viewModel: InstallerStatusViewModel
	@StateObject var installer: ServerInstaller
	
	@State var isSharing: Bool
	
	init(app: AppInfoPresentable, isSharing: Bool = false) {
		self.app = app
		self.isSharing = isSharing
		let viewModel = InstallerStatusViewModel(isIdevice: UserDefaults.standard.integer(forKey: "Feather.installationMethod") == 1)
		self._viewModel = StateObject(wrappedValue: viewModel)
		self._installer = StateObject(wrappedValue: ServerInstaller(app: app, viewModel: viewModel))
	}
	

    private var stage: Int {
        switch viewModel.status {
        case .none: return 0
        case .ready, .sendingManifest: return 1
        case .sendingPayload: return 2
        case .installing: return 3
        case .completed: return 4
        case .broken: return 1
        }
    }

    private var heading: String {
        if isSharing { return "Đang xuất IPA" }
        if _installationMethod != 0 { return viewModel.statusLabel }
        if !note.isEmpty { return "Kiểm tra cài đặt" }
        switch stage {
        case 0: return "Đang đóng gói"
        case 1: return "Chờ iOS xác nhận"
        case 2: return "Đang chuyển IPA"
        case 3: return "iOS đang cài đặt"
        default: return viewModel.statusLabel
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    FRAppIconView(app: app, size: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(app.name ?? "Ứng dụng").font(.headline).lineLimit(1)
                        Text(app.version ?? "").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                    }.accessibilityLabel("Đóng")
                }
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(heading).font(.headline)
                        Spacer()
                        if stage == 0 {
                            Text("\(Int(min(1, max(0, viewModel.packageProgress)) * 100))%").monospacedDigit()
                        }
                    }
                    if _installationMethod != 0 && !isSharing {
                        ProgressView(value: viewModel.overallProgress)
                    } else if isSharing {
                        ProgressView(value: min(1, max(0, viewModel.packageProgress)))
                    } else {
                        HStack(spacing: 6) {
                            step(0, "Đóng gói")
                            step(1, "Xác nhận")
                            step(2, "Chuyển tệp")
                            step(3, "Cài đặt")
                        }
                    }
                    Text(!note.isEmpty ? note : (stage == 1 ? "Chọn Cài đặt khi iOS hỏi. Nếu chưa thấy, hãy giữ KORA mở." : "Giữ KORA mở cho đến khi chuyển tệp xong."))
                        .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18))
                if viewModel.isCompleted {
                    Button("Mở ứng dụng") { UIApplication.openApp(with: app.identifier ?? "") }
                        .buttonStyle(.borderedProminent)
                } else if let package {
                    HStack(spacing: 10) {
                        ShareLink(item: package) {
                            Label("Lưu IPA", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 32)
                        }.buttonStyle(.bordered)
                        if !waiting {
                            Button {
                                sendRequest()
                            } label: {
                                Label("Thử lại", systemImage: "arrow.clockwise").frame(maxWidth: .infinity, minHeight: 32)
                            }.buttonStyle(.borderedProminent)
                        }
                    }
                }
            }.padding(.horizontal, 20).padding(.vertical, 22)
        }
        .onReceive(viewModel.$status) { status in
            guard _installationMethod == 0, !isSharing, visible else { return }
            switch status {
            case .sendingManifest:
                waiting = true
                note = ""
                watch(seconds: 30, message: "iOS chưa yêu cầu IPA. Kiểm tra hộp thoại cài đặt rồi thử lại.")
            case .sendingPayload:
                waiting = true
                note = ""
                progressTask?.cancel()
                progressTask = nil
                watch(seconds: 300, message: "Chưa chuyển xong IPA. Kiểm tra màn hình chính trước khi thử lại.")
            case .installing:
                stopWatch()
                note = ""
                waiting = true
                if progressTask == nil, let identifier = app.identifier {
                    progressTask = startInstallProgressPolling(bundleID: identifier, viewModel: viewModel)
                } else if app.identifier == nil {
                    failed("Thiếu mã ứng dụng. Kiểm tra màn hình chính.")
                }
            case .broken:
                failed("Không chuyển được IPA. Bạn có thể thử lại mà không cần ký lại.")
            case .completed:
                stopWatch()
                progressTask?.cancel()
                progressTask = nil
                note = ""
                waiting = false
                #if !targetEnvironment(macCatalyst)
                BackgroundAudioManager.shared.stop()
                #endif
            default: break
            }
        }
        .onAppear {
            visible = true
            guard !started else { return }
            started = true
            #if !targetEnvironment(macCatalyst)
            BackgroundAudioManager.shared.start()
            #endif
            _install()
        }
        .onDisappear {
            visible = false
            stopWatch()
            progressTask?.cancel()
            progressTask = nil
            #if !targetEnvironment(macCatalyst)
            BackgroundAudioManager.shared.stop()
            #endif
        }
    }

    private func step(_ index: Int, _ title: String) -> some View {
        VStack(spacing: 6) {
            Capsule().fill(index <= stage ? Color.accentColor : Color.secondary.opacity(0.2)).frame(height: 5)
            Text(title).font(.caption2).lineLimit(1).minimumScaleFactor(0.75)
                .foregroundColor(index <= stage ? .primary : .secondary)
        }.frame(maxWidth: .infinity)
    }

    private func stopWatch() {
        requestID = UUID()
        watchdog?.cancel()
        watchdog = nil
    }

    private func failed(_ reason: String) {
        stopWatch()
        progressTask?.cancel()
        progressTask = nil
        waiting = false
        note = reason
    }

    private func watch(seconds: UInt64, message: String) {
        stopWatch()
        let id = requestID
        watchdog = Task { @MainActor in
            do { try await Task.sleep(nanoseconds: seconds * 1_000_000_000) } catch { return }
            guard visible, id == requestID else { return }
            failed(message)
        }
    }

    private func sendRequest() {
        guard visible, !waiting, package != nil else { return }
        if attempts > 0 {
            installer.preferLoopback = true
            viewModel.status = .ready
            #if !targetEnvironment(macCatalyst)
            BackgroundAudioManager.shared.start()
            #endif
        }
        attempts += 1
        do { try installer.startIfNeeded() } catch {
            failed("Không mở được máy chủ trên iPhone. Hãy thử lại hoặc lưu IPA.")
            return
        }
        let link = _serverMethod == 0 ? installer.iTunesLink : installer.iTunesLinkExternal
        guard let url = URL(string: link) else { failed("Liên kết cài đặt không hợp lệ."); return }
        waiting = true
        note = ""
        watch(seconds: 25, message: "iOS chưa yêu cầu tệp. Kiểm tra kết nối và quyền dùng dữ liệu di động, rồi thử lại.")
        let id = requestID
        UIApplication.shared.open(url, options: [:]) { accepted in
            guard visible, id == requestID else { return }
            if !accepted { failed("iOS không mở được liên kết cài đặt.") }
        }
    }

	private func _install() {
		guard isSharing || app.identifier != Bundle.main.bundleIdentifier! || _installationMethod == 1 else {
			UIAlertController.showAlertWithOk(
				title: .localized("Install"),
				message: .localized("You cannot update ‘%@‘ with itself, please use an alternative tool to update it.", arguments: Bundle.main.name)
			)
			return
		}
				
		Task.detached(priority: .userInitiated) {
			do {
				let handler = await ArchiveHandler(app: app, viewModel: viewModel)
				try await handler.move()
				
				let installing = await !isSharing
                let packageUrl = try await handler.archive(forInstall: installing)
                let packaged = await handler.metadata
				
				if await !isSharing {
					if await _installationMethod == 0 {
						await MainActor.run {
							guard visible else { return }
                            installer.installInfo = packaged
                            installer.packageUrl = packageUrl
                            package = packageUrl
                            viewModel.status = .ready
                            sendRequest()
						}
                    } else if await _installationMethod == 1 {
						let handler = await InstallationProxy(viewModel: viewModel)
						try await handler.install(at: packageUrl, suspend: app.identifier == Bundle.main.bundleIdentifier!)
					}
				} else {
					let package = try await handler.moveToArchive(packageUrl, shouldOpen: !_useShareSheet)
					
					if await !_useShareSheet {
						await MainActor.run {
							dismiss()
						}
					} else {
						if let package {
							await MainActor.run {
								dismiss()
								UIActivityViewController.show(activityItems: [package])
							}
						}
					}
				}
			} catch {
				await progressTask?.cancel()
				
				await MainActor.run {
					UIAlertController.showAlertWithOk(
						title: .localized("Install"),
						message: error.localizedDescription,
						action: {
							HeartbeatManager.shared.start(true)
							dismiss()
						}
					)
				}
			}
		}
	}
	
	private func startInstallProgressPolling(
		bundleID: String,
		viewModel: InstallerStatusViewModel
	) -> Task<Void, Never> {

		Task.detached(priority: .background) {
			var hasStarted = false
            var lastChange = Date()
            var prior = 0.0

			while !Task.isCancelled {
				let rawProgress = await UIApplication.installProgress(for: bundleID) ?? 0.0

				if Task.isCancelled { return }
                if rawProgress != prior { prior = rawProgress; lastChange = Date() }
                if Date().timeIntervalSince(lastChange) >= 60 {
                    await MainActor.run {
                        guard !Task.isCancelled else { return }
                        note = "Chưa xác nhận được kết quả. Hãy kiểm tra màn hình chính trước khi thử lại."
                        waiting = false
                        progressTask = nil
                    }
                    break
                }
                if rawProgress > 0 {
					hasStarted = true
				}

				if rawProgress >= 1 {
                    await MainActor.run {
                        guard !Task.isCancelled else { return }
                        viewModel.installProgress = 1
                        viewModel.status = .completed(.success(()))
                    }
                    break
                }
                let progress = await hasStarted
					? _normalizeInstallProgress(rawProgress)
					: 0.0


				await MainActor.run {
					guard !Task.isCancelled else { return }
                    viewModel.installProgress = progress
				}

				if hasStarted && rawProgress == 0 {
					await MainActor.run {
						guard !Task.isCancelled else { return }
                        waiting = false
                        progressTask = nil
                        note = "iOS đã dừng báo tiến trình. Kiểm tra ứng dụng trên màn hình chính."
                        #if !targetEnvironment(macCatalyst)
                        BackgroundAudioManager.shared.stop()
                        #endif
					}
					break
				}

				try? await Task.sleep(nanoseconds: 150_000_000) // 150 ms
			}
		}
	}

	private func _normalizeInstallProgress(_ rawProgress: Double) -> Double {
		min(1.0, max(0.0, (rawProgress - 0.6) / 0.3))
	}
}
