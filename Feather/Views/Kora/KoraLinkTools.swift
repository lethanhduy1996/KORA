import SwiftUI
import PhotosUI
import CoreImage
import UIKit

struct KoraLinkTools: View {
    @Binding var text: String
    @State private var photo: PhotosPickerItem?
    @State private var problem = ""
    @State private var presentQR = false
    @AppStorage("Kora.saved.links") private var saved = Data()
    private var links: [String] { (try? JSONDecoder().decode([String].self, from: saved)) ?? [] }
    private var url: URL? { KoraLinkFile.parse(text) }

    var body: some View {
        HStack {
            PhotosPicker(selection: $photo, matching: .images) {
                Label("Đọc QR", systemImage: "qrcode.viewfinder")
            }
            Spacer()
            Menu {
                if let url {
                    Button("Hiện mã QR", systemImage: "qrcode") { presentQR = true }
                    ShareLink(item: url) { Label("Chia sẻ", systemImage: "square.and.arrow.up") }
                    if links.contains(url.absoluteString) {
                        Button("Bỏ dấu trang", systemImage: "bookmark.slash") { setLinks(links.filter { $0 != url.absoluteString }) }
                    } else {
                        Button("Lưu dấu trang", systemImage: "bookmark") {
                            guard url.query == nil && url.absoluteString.utf8.count <= 2048 else {
                                problem = "Không lưu link có tham số hoặc quá dài. Mã truy cập trong link cần được giữ riêng."
                                return
                            }
                            setLinks([url.absoluteString] + links)
                        }
                    }
                }
                if !links.isEmpty {
                    Section("Dấu trang") {
                        ForEach(links, id: \.self) { item in
                            Button(item) { text = item }
                        }
                    }
                } else if url == nil { Text("Chưa có dấu trang") }
            } label: { Label("Link đã lưu", systemImage: "bookmark") }
        }
        .buttonStyle(.borderless)
        .task(id: photo) {
            guard let photo else { return }
            defer { self.photo = nil }
            do {
                guard let data = try await photo.loadTransferable(type: Data.self) else { throw KoraToolError("Không đọc được ảnh đã chọn.") }
                let strings = await Task.detached(priority: .userInitiated) {
                    guard let image = CIImage(data: data, options: [.applyOrientationProperty: true]),
                          let reader = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy:CIDetectorAccuracyHigh]) else { return [String]() }
                    return reader.features(in: image).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
                }.value
                let urls = Set(strings.compactMap { KoraLinkFile.parse($0) })
                guard urls.count == 1, let first = urls.first else { throw KoraToolError("Cần ảnh chứa một mã QR có đường dẫn tải hợp lệ.") }
                text = first.absoluteString
            } catch { if !Task.isCancelled { problem = error.localizedDescription } }
        }
        .alert("Đường dẫn", isPresented: Binding(get: { !problem.isEmpty }, set: { if !$0 { problem = "" } })) {
            Button("Đóng", role: .cancel) {}
        } message: { Text(problem) }
        .sheet(isPresented: $presentQR) {
            if let url {
                NavigationStack {
                    VStack(spacing: 18) {
                        if let qr = Self.image(for: url) {
                            Image(uiImage: qr).interpolation(.none).resizable().scaledToFit().padding(22).background(.white)
                            ShareLink(item: Image(uiImage: qr), preview: SharePreview("Mã QR", image: Image(uiImage: qr))) {
                                Label("Chia sẻ QR", systemImage: "square.and.arrow.up")
                            }
                        } else { Text("Đường dẫn quá dài để tạo QR.") }
                        Text(url.host ?? "").foregroundStyle(.secondary)
                        Text("Ai quét mã cũng có thể đọc toàn bộ đường dẫn.").font(.footnote)
                    }.padding().navigationTitle("Mã QR").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Đóng") { presentQR = false } } }
                }
            }
        }
    }

    private func setLinks(_ urls: [String]) {
        if let data = try? JSONEncoder().encode(Array(urls.prefix(40))) { saved = data }
    }

    static func image(for url: URL) -> UIImage? {
        guard url.absoluteString.utf8.count <= 2048, let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(url.absoluteString.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)),
              let pixels = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: pixels)
    }
}
