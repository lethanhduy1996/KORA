//
//  SigningView.swift
//  KORA
//
//  Màn hình ký ứng dụng: thông tin gói, chứng chỉ, tùy chỉnh, tùy chọn nâng cao
//  và thanh hành động cố định ở cuối.
//

import SwiftUI
import PhotosUI
import Foundation
import NimbleViews

// MARK: - Kết quả ký

private struct KoraSignResult: Identifiable {
    let id = UUID()
    let signedID: String
    let duration: TimeInterval
    let finishedAt: Date
    let certificate: String?
}

private struct KoraSignResultSheet: View {
    @Environment(\.dismiss) private var dismiss

    let app: AppInfoPresentable
    let result: KoraSignResult
    let installable: Bool
    let onPrimary: () -> Void
    let onSecondary: (() -> Void)?

    var body: some View {
        VStack(spacing: 13) {
            ZStack {
                Circle()
                    .fill(Color.green.opacity(0.14))
                    .frame(width: 54, height: 54)
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.green)
            }
            .padding(.top, 16)

            VStack(spacing: 3) {
                Text(.localized("Signing completed"))
                    .font(.system(size: 16, weight: .semibold))
                Text(app.name ?? String.localized("Unknown"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            KoraCardBox(padding: 11) {
                HStack {
                    Text(.localized("Duration"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "%.1f s", result.duration))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
                KoraSeparator()
                HStack {
                    Text(.localized("Finished at"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(KoraFormat.date(result.finishedAt))
                        .font(.system(size: 12, weight: .medium))
                }
                if let certificate = result.certificate {
                    KoraSeparator()
                    HStack {
                        Text(.localized("Certificate"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(certificate)
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 13)

            Spacer(minLength: 0)

            VStack(spacing: 6) {
                KoraPrimaryButton(
                    title: installable ? String.localized("Install now") : String.localized("Done"),
                    symbol: installable ? "arrow.down.circle" : "checkmark"
                ) {
                    dismiss()
                    let action = onPrimary
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { action() }
                }
                if let onSecondary {
                    Button {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { onSecondary() }
                    } label: {
                        Text(.localized("Done"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 13)
            .padding(.bottom, 12)
        }
        .background(KoraPalette.canvas)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - View

struct SigningView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var _optionsManager = OptionsManager.shared

    @State private var _temporaryOptions: Options = OptionsManager.shared.options
    @State private var _temporaryCertificate: Int
    @State private var showEntitlementsPicker = false
    @State private var _isAltPickerPresenting = false
    @State private var _isFilePickerPresenting = false
    @State private var _isImagePickerPresenting = false
    @State private var _isSigning = false
    @State private var signingStarted = Date()
    @State private var profileChoices: KoraProfileChoices?
    @State private var pendingChoice: KoraProfileChoice?
    @State private var signingResult: KoraSignResult?
    @State private var errorTitle = ""
    @State private var errorMessage: String?
    @State private var _selectedPhoto: PhotosPickerItem? = nil
    @State var appIcon: UIImage?

    // MARK: Fetch
    @FetchRequest(
        entity: CertificatePair.entity(),
        sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)],
        animation: .snappy
    ) private var certificates: FetchedResults<CertificatePair>

    private func _selectedCert() -> CertificatePair? {
        guard certificates.indices.contains(_temporaryCertificate) else { return certificates.count == 1 ? certificates.first : nil }
        return certificates[_temporaryCertificate]
    }

    var app: AppInfoPresentable

    init(app: AppInfoPresentable) {
        self.app = app
        let storedCert = UserDefaults.standard.integer(forKey: "feather.selectedCert")
        __temporaryCertificate = State(initialValue: storedCert)
    }

    // MARK: Body
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: KoraMetrics.blockSpacing) {
                    appCard
                    certificateCard
                    customizationCard
                    advancedCard
                    Text(.localized("The signed IPA is saved to your library."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 2)
                }
                .padding(.horizontal, KoraMetrics.gutter)
                .padding(.top, 4)
                .padding(.bottom, 12)
                .disabled(_isSigning)
                .opacity(_isSigning ? 0.65 : 1)
                .animation(.easeInOut(duration: 0.2), value: _isSigning)
            }
            .background(KoraPalette.canvas)
            .navigationTitle(.localized("Sign"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary)
                    }
                    .disabled(_isSigning)
                    .accessibilityLabel(Text(.localized("Dismiss")))
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        _reset()
                    } label: {
                        Text(.localized("Reset"))
                            .font(.system(size: 14, weight: .medium))
                    }
                    .disabled(_isSigning)
                }
            }
            .safeAreaInset(edge: .bottom) {
                footer
            }
            .sheet(isPresented: $_isAltPickerPresenting) {
                SigningAlternativeIconView(app: app, appIcon: $appIcon, isModifing: .constant(true))
            }
            .sheet(isPresented: $_isFilePickerPresenting) {
                FileImporterRepresentableView(
                    allowedContentTypes: [.image],
                    onDocumentsPicked: { urls in
                        guard let selectedFileURL = urls.first else { return }
                        self.appIcon = UIImage.fromFile(selectedFileURL)?.resizeToSquare()
                    }
                )
                .ignoresSafeArea()
            }
            .sheet(item: $profileChoices, onDismiss: _finishChoice) { review in
                KoraProfilePicker(review: review) { selected in
                    pendingChoice = selected
                    profileChoices = nil
                }
            }
            .sheet(item: $signingResult) { result in
                KoraSignResultSheet(
                    app: app,
                    result: result,
                    installable: !app.isSigned,
                    onPrimary: {
                        if app.isSigned {
                            dismiss()
                        } else {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                NotificationCenter.default.post(name: Notification.Name("Feather.installApp"), object: result.signedID)
                            }
                        }
                    },
                    onSecondary: app.isSigned ? nil : { dismiss() }
                )
            }
            .photosPicker(isPresented: $_isImagePickerPresenting, selection: $_selectedPhoto)
            .onChange(of: _selectedPhoto) { newValue in
                guard let newValue else { return }

                Task {
                    if let data = try? await newValue.loadTransferable(type: Data.self),
                       let image = UIImage(data: data)?.resizeToSquare() {
                        appIcon = image
                    }
                }
            }
            .alert(
                errorTitle,
                isPresented: Binding(
                    get: { errorMessage != nil },
                    set: { if !$0 { errorMessage = nil } }
                )
            ) {
                Button(.localized("Dismiss"), role: .cancel) {
                    errorMessage = nil
                }
            } message: {
                Text(errorMessage ?? "")
            }
            .interactiveDismissDisabled(_isSigning)
        }
        .onAppear {
            // ppq protection
            if
                _optionsManager.options.ppqProtection,
                let identifier = app.identifier,
                let cert = _selectedCert(),
                cert.ppQCheck
            {
                _temporaryOptions.appIdentifier = "\(identifier).\(_optionsManager.options.ppqString)"
            }

            if
                let currentBundleId = app.identifier,
                let newBundleId = _temporaryOptions.identifiers[currentBundleId]
            {
                _temporaryOptions.appIdentifier = newBundleId
            }

            if
                let currentName = app.name,
                let newName = _temporaryOptions.displayNames[currentName]
            {
                _temporaryOptions.appName = newName
            }
        }
    }
}

// MARK: - Các khối giao diện

extension SigningView {

    // MARK: Thông tin gói

    private var appCard: some View {
        KoraCardBox(padding: 12) {
            HStack(spacing: 10) {
                iconPreview(size: 50)
                VStack(alignment: .leading, spacing: 3) {
                    Text(app.name ?? String.localized("Unknown"))
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                    Text(app.identifier ?? String.localized("Unknown"))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    HStack(spacing: 5) {
                        if let version = app.version {
                            KoraPill(text: "v\(version)", tint: KoraPalette.accent)
                        }
                        KoraPill(
                            text: app.isSigned ? String.localized("Signed") : String.localized("Imported"),
                            tint: app.isSigned ? .green : .blue
                        )
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder
    private func iconPreview(size: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.235, style: .continuous)
        if let icon = appIcon {
            Image(uiImage: icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
                .clipShape(shape)
                .overlay(shape.strokeBorder(KoraPalette.hairline, lineWidth: 0.7))
        } else {
            FRAppIconView(app: app, size: size)
        }
    }

    // MARK: Chứng chỉ

    private var certificateCard: some View {
        KoraCardBox {
            KoraCardTitle(
                title: .localized("Signing certificate"),
                subtitle: .localized("The certificate used to sign your apps."),
                symbol: "person.text.rectangle"
            )

            NavigationLink {
                CertificatesView(selectedCert: $_temporaryCertificate)
            } label: {
                HStack(spacing: 9) {
                    if let cert = _selectedCert() {
                        let info = cert.expiration?.expirationInfo()
                        KoraIconBadge(
                            symbol: info?.icon ?? "checkmark.seal",
                            tint: info?.color ?? KoraPalette.accent,
                            size: 27
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            Text(cert.nickname ?? (cert.uuid.map { String($0.prefix(8)) } ?? String.localized("Unknown")))
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(info?.formatted ?? String.localized("Unknown"))
                                .font(.system(size: 11))
                                .foregroundStyle(info?.color ?? Color.secondary)
                                .lineLimit(1)
                        }
                    } else {
                        KoraIconBadge(symbol: "exclamationmark.triangle", tint: .orange, size: 27)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(.localized("No Certificate"))
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(.primary)
                            Text(.localized("Add a certificate to start signing apps."))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    Spacer(minLength: 6)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color(uiColor: .tertiaryLabel))
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Tùy chỉnh

    private var customizationCard: some View {
        KoraCardBox {
            KoraCardTitle(
                title: .localized("Customization"),
                subtitle: .localized("Change how the app appears after signing."),
                symbol: "paintbrush"
            )

            Menu {
                Button {
                    _isAltPickerPresenting = true
                } label: {
                    Label(String.localized("Select Alternative Icon"), systemImage: "app.dashed")
                }
                Button {
                    _isFilePickerPresenting = true
                } label: {
                    Label(String.localized("Choose from Files"), systemImage: "folder")
                }
                Button {
                    _isImagePickerPresenting = true
                } label: {
                    Label(String.localized("Choose from Photos"), systemImage: "photo")
                }
            } label: {
                HStack(spacing: 9) {
                    iconPreview(size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(.localized("App Icon"))
                            .font(.system(size: 13.5))
                            .foregroundStyle(.primary)
                        Text(.localized("Custom icon for the signed app"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color(uiColor: .tertiaryLabel))
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }

            KoraSeparator()

            _infoRow(
                title: .localized("Name"),
                value: _temporaryOptions.appName ?? app.name
            ) {
                SigningPropertiesView(
                    title: .localized("Name"),
                    initialValue: _temporaryOptions.appName ?? (app.name ?? ""),
                    bindingValue: $_temporaryOptions.appName
                )
            }

            KoraSeparator()

            _infoRow(
                title: .localized("Identifier"),
                value: _temporaryOptions.appIdentifier ?? app.identifier
            ) {
                SigningPropertiesView(
                    title: .localized("Identifier"),
                    initialValue: _temporaryOptions.appIdentifier ?? (app.identifier ?? ""),
                    bindingValue: $_temporaryOptions.appIdentifier
                )
            }

            KoraSeparator()

            _infoRow(
                title: .localized("Version"),
                value: _temporaryOptions.appVersion ?? app.version
            ) {
                SigningPropertiesView(
                    title: .localized("Version"),
                    initialValue: _temporaryOptions.appVersion ?? (app.version ?? ""),
                    bindingValue: $_temporaryOptions.appVersion
                )
            }
        }
    }

    // MARK: Nâng cao

    private var advancedCard: some View {
        KoraCardBox {
            KoraCardTitle(
                title: .localized("Advanced"),
                subtitle: .localized("Options for advanced users."),
                symbol: "slider.horizontal.3"
            )

            NavigationLink {
                KoraReviewView(app: app, certificate: _selectedCert(), options: _temporaryOptions)
            } label: {
                KoraRowLabel(title: "Kiểm tra trước khi ký", symbol: "checklist", tint: .teal)
            }.buttonStyle(.plain)
            KoraSeparator()

            NavigationLink {
                Form {
                    SigningOptionsView(
                        isEntitlementsPickerPresented: $showEntitlementsPicker,
                        options: $_temporaryOptions,
                        temporaryOptions: _optionsManager.options
                    )
                }
                .modifier(KoraEntitlementsImporter(
                    isPresented: $showEntitlementsPicker,
                    selection: $_temporaryOptions.appEntitlementsFile
                ))
                .navigationTitle(.localized("Properties"))
            } label: {
                KoraRowLabel(title: .localized("Properties"), symbol: "doc.text", tint: .gray)
            }
            .buttonStyle(.plain)

            KoraSeparator()

            NavigationLink {
                SigningDylibView(app: app, options: $_temporaryOptions.optional())
            } label: {
                KoraRowLabel(title: .localized("Existing Dylibs"), symbol: "shippingbox", tint: .indigo)
            }
            .buttonStyle(.plain)

            KoraSeparator()

            NavigationLink {
                SigningFrameworksView(app: app, options: $_temporaryOptions.optional())
            } label: {
                KoraRowLabel(title: .localized("Frameworks & PlugIns"), symbol: "square.stack.3d.up", tint: .teal)
            }
            .buttonStyle(.plain)

            KoraSeparator()

            NavigationLink {
                SigningEntitlementsView(bindingValue: $_temporaryOptions.appEntitlementsFile)
            } label: {
                KoraRowLabel(
                    title: .localized("Entitlements"),
                    value: _temporaryOptions.appEntitlementsFile?.lastPathComponent ?? "Chưa chọn",
                    symbol: "key.horizontal",
                    tint: .orange
                )
            }
            .buttonStyle(.plain)

            KoraSeparator()

            NavigationLink {
                SigningTweaksView(options: $_temporaryOptions)
            } label: {
                KoraRowLabel(title: .localized("Tweaks"), symbol: "wrench.adjustable", tint: .pink)
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Thanh hành động

    private var footer: some View {
        VStack(spacing: 7) {
            if _isSigning {
                TimelineView(.periodic(from: signingStarted, by: 0.5)) { context in
                    HStack(spacing: 8) {
                        ProgressView()
                            .progressViewStyle(.circular)
                        Text(.localized("Signing in progress"))
                            .font(.system(size: 12, weight: .medium))
                        Spacer(minLength: 0)
                        Text(String(format: "%.1f s", max(0, context.date.timeIntervalSince(signingStarted))))
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
                .transition(.opacity)
            }

            KoraPrimaryButton(
                title: .localized("Start Signing"),
                symbol: "signature",
                loading: _isSigning
            ) {
                _start()
            }
        }
        .padding(.horizontal, KoraMetrics.gutter)
        .padding(.top, 8)
        .padding(.bottom, 5)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(KoraPalette.hairline)
                .frame(height: 0.7)
        }
    }

    // MARK: Dòng thông tin

    @ViewBuilder
    private func _infoRow<V: View>(
        title: String,
        value: String?,
        @ViewBuilder destination: () -> V
    ) -> some View {
        NavigationLink {
            destination()
        } label: {
            KoraRowLabel(title: title, value: value ?? String.localized("Unknown"))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Hành động

extension SigningView {

    private func _reset() {
        _temporaryOptions = OptionsManager.shared.options
        appIcon = nil
    }

    private func _start() {
        guard !_isSigning, signingResult == nil else { return }
        guard
            _selectedCert() != nil || _temporaryOptions.signingOption != .default
        else {
            errorTitle = .localized("No Certificate")
            errorMessage = .localized("Please go to settings and import a valid certificate")
            return
        }

        let cert = _selectedCert()
        if _temporaryOptions.signingOption == .default, let cert {
            do {
                guard let folder = Storage.shared.getAppDirectory(for: app) else {
                    throw SigningFileHandlerError.appNotFound
                }
                if let choices = try KoraProfileChoices.review(app: folder, options: _temporaryOptions,
                                                               active: cert, all: Array(certificates)) {
                    profileChoices = choices
                    return
                }
            } catch {
                errorTitle = .localized("Signing failed")
                errorMessage = error.localizedDescription
                return
            }
        }
        _commit(_temporaryOptions, cert: cert)
    }

    private func _finishChoice() {
        guard let choice = pendingChoice else { return }
        pendingChoice = nil
        guard let cert = certificates.first(where: { $0.uuid == choice.certificateID }) else {
            errorTitle = .localized("Signing failed")
            errorMessage = "Chứng chỉ đã thay đổi. Vui lòng chọn lại."
            return
        }
        // Choices only belong to the working copy for this run.
        var run = _temporaryOptions
        run.appIdentifier = choice.bundle
        run.removeFiles.append(contentsOf: choice.omit)
        run.post_deleteAppAfterSigned = false
        _commit(run, cert: cert)
    }

    private func _commit(_ run: Options, cert: CertificatePair?) {
        guard !_isSigning, signingResult == nil else { return }
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
        signingStarted = Date()
        _isSigning = true

        FR.signPackageFile(
            app,
            using: run,
            icon: appIcon,
            certificate: cert
        ) { signedID, error in
            if let error {
                DispatchQueue.main.async {
                    _isSigning = false
                    errorTitle = .localized("Signing failed")
                    errorMessage = error.localizedDescription
                }
            } else {
                if
                    run.post_deleteAppAfterSigned,
                    !app.isSigned
                {
                    Storage.shared.deleteApp(for: app)
                }

                DispatchQueue.main.async {
                    let elapsed = max(0, Date().timeIntervalSince(signingStarted))
                    let certName = cert?.nickname
                    _isSigning = false
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    signingResult = KoraSignResult(
                        signedID: signedID ?? "",
                        duration: elapsed,
                        finishedAt: Date(),
                        certificate: certName
                    )
                }
            }
        }
    }
}
