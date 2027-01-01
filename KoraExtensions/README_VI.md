# KORA · Share Extension và Widget (cần Xcode)

Hai phần này **không thể tạo từ trong app**, vì mỗi phần là một *target* riêng
trong Xcode project. Mã nguồn đã viết sẵn ở đây, chỉ cần thêm target rồi trỏ
vào file có sẵn.

Thư mục:

```
KoraExtensions/            (nằm ngoài thư mục Feather nên KHÔNG bị biên dịch vào app chính)
├── ShareExtension/ShareViewController.swift   → target "KoraShare"
├── Widget/KoraWidget.swift                    → target "KoraWidget"
└── README_VI.md                               (file này)
```

## 1. Share Extension (chia sẻ .ipa từ Safari / Files / Telegram vào KORA)

1. Mở `KORA.xcworkspace` (hoặc `Feather.xcodeproj`) trong Xcode.
2. **File → New → Target… → Share Extension**, tên `KoraShare`.
   - Nếu Xcode hỏi "Activate scheme": chọn **Cancel** (chỉ cần app chính).
3. Xoá `ShareViewController.swift` mẫu Xcode vừa tạo, rồi **Add Files** file
   `KoraExtensions/ShareExtension/ShareViewController.swift` vào target `KoraShare`.
4. Chọn target `KoraShare` → **Signing & Capabilities → + Capability → App Groups**
   → thêm `group.com.duyle.vietsign`. Làm y như vậy cho target `KORA`.
5. Sửa `Info.plist` của `KoraShare`:

```xml
<key>NSExtension</key>
<dict>
  <key>NSExtensionPointIdentifier</key>
  <string>com.apple.share-services</string>
  <key>NSExtensionPrincipalClass</key>
  <string>$(PRODUCT_MODULE_NAME).ShareViewController</string>
  <key>NSExtensionAttributes</key>
  <dict>
    <key>NSExtensionActivationRule</key>
    <dict>
      <key>NSExtensionActivationSupportsFileWithMaxCount</key>
      <integer>1</integer>
    </dict>
  </dict>
</dict>
```

6. Chạy app → mở Files/Safari, bấm Chia sẻ một tệp `.ipa` → chọn **KORA** →
   KORA mở lên và tệp vào hàng đợi nhập.

Phía app đã có sẵn chỗ nhận: `feather://import-shared` trong `FeatherApp._handleURL`,
dùng `KoraWidgetBridge.drainSharedFiles()` và `KoraImportQueue.shared`.

## 2. Widget (chứng chỉ còn N ngày + số app đã ký)

1. **File → New → Target… → Widget Extension**, tên `KoraWidget`.
   - Bỏ tick "Include Configuration App Intent" (mã dùng `StaticConfiguration`).
   - Nếu Xcode hỏi "Activate scheme": **Cancel**.
2. Xoá file mẫu (`KoraWidget.swift` do Xcode tạo), thêm file
   `KoraExtensions/Widget/KoraWidget.swift` vào target `KoraWidget`.
3. Target `KoraWidget` → **Signing & Capabilities → + App Groups** →
   `group.com.duyle.vietsign` (giống app chính).
4. Chạy app một lần (app ghi dữ liệu vào App Group qua `KoraWidgetBridge.publish()`),
   sau đó thêm widget ra màn hình chính.

## Nếu không muốn làm 2 bước trên

Không sao — phần còn lại (tự ký lại, kiểm tra trước khi ký, preset, khoá Face ID,
thông báo, sao lưu mã hoá, nhật ký, kệ nguồn) chạy được ngay trong app mà
không cần target nào. Chỉ 2 tính năng trên cần thêm target.
