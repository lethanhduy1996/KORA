<div align="center">
  <img src=".github/kora-logo.png" width="120" alt="KORA logo" />
  <h1>KORA</h1>
  <p><strong>Quản lý, ký và cài đặt IPA ngay trên iPhone.</strong></p>
  <p>Phiên bản 2.0.5 · iOS 16+ · Mã nguồn mở GPL-3.0</p>
  <p><a href="https://github.com/lethanhduy1996/VietSign/actions/workflows/vietsign-ipa.yml">Build IPA</a> · <a href="https://github.com/lethanhduy1996/VietSign/actions/runs/46108852206">Bản build ổn định 2.0.5</a> · <a href="https://t.me/lethanhduyy">Telegram @lethanhduyy</a></p>
  <img src=".github/kora-banner.svg" width="760" alt="KORA — minh họa các chức năng chính" />
</div>

## Giới thiệu

KORA là bản phát triển từ Feather, với giao diện tiếng Việt, thương hiệu riêng và máy chủ cài đặt KORA Edge. Dự án được duy trì tại tài khoản GitHub `lethanhduy1996`.

- Quản lý IPA đã nhập, ứng dụng đã ký và nguồn ứng dụng.
- Ký IPA bằng chứng chỉ và hồ sơ cấp phép mà người dùng có quyền sử dụng.
- Khi ký, ứng dụng nhận đầy đủ quyền (entitlements) từ hồ sơ cấp phép: điền dấu sao theo Bundle ID, chuẩn hoá Team ID, gộp quyền binary gốc và quyền tự nạp.
- Nhập tệp theo chế độ tương thích hoặc đọc trực tiếp cho IPA lớn; tiến trình và thông báo lỗi.
- Mục tiêu hỗ trợ IPA tới 5 GiB; chưa xác nhận mọi kích thước trên thiết bị thật.
- Nhận chứng chỉ từ web qua mã dùng một lần với xác nhận của người dùng, khi có dịch vụ cấp mã tương thích.
- KORA Edge: máy chủ HTTPS tạo manifest cài đặt. R2 phía máy chủ đã có API multipart; ứng dụng iOS chưa tích hợp upload trực tiếp.

## Tải và build

Mở [GitHub Actions — KORA IPA](https://github.com/lethanhduy1996/VietSign/actions/workflows/vietsign-ipa.yml), chọn lần chạy thành công và tải artifact `KORA-iOS`. Artifact có IPA và SHA-256, cần ký hợp lệ trước khi cài. Chưa có GitHub Release IPA công khai cố định.

```bash
git clone --recurse-submodules https://github.com/lethanhduy1996/VietSign.git KORA
cd KORA
open Feather.xcworkspace
make iphoneos
```

Yêu cầu macOS, Xcode tương thích với workflow, Python 3, jq và kết nối mạng để lấy thư viện. Tên target và Bundle ID cũ (`com.duyle.vietsign`) được giữ nhằm tương thích dữ liệu và build. Tên gói nội bộ Makefile là `packages/Feather.ipa`; CI xuất `KORA.ipa`.

## Cấu trúc

| Đường dẫn | Nội dung |
| --- | --- |
| `Feather/` | Ứng dụng Swift/SwiftUI |
| `NimbleKit/`, `AltSourceKit/` | Thư viện |
| `Zsign/`, `IDeviceKitten/` | Git submodules |
| `server/kora-install/` | Cloudflare Worker / R2 |
| `scripts/generate_kora_icons.py` | Tạo bộ icon KORA |
| `.github/workflows/` | CI build và triển khai |
| `docs/` | Hướng dẫn kỹ thuật |

## Tài liệu

- [KORA Edge](docs/kora-install-engine.md)
- [Nhập IPA lớn](docs/large-ipa-import.md)
- [Nhận chứng chỉ từ web](docs/web-certificate-claim.md)

## Tác giả và giấy phép

Nhận diện KORA và liên hệ dự án: Duy Lê Thành — [@lethanhduyy](https://t.me/lethanhduyy).

KORA phát triển từ [Feather](https://github.com/claration/Feather) của Samara/claration và các cộng tác viên, gồm Asami, Lakhan Lothiyi. Các phần mã nguồn gốc, ghi công, lịch sử Git và giấy phép được giữ nguyên. Cảm ơn các dự án idevice, Zsign, Vapor, Nuke, Asspp, LiveContainer, backloop.dev và plistworker. Xem [LICENSE](LICENSE) (GPL-3.0) cùng giấy phép riêng của các thư viện. KORA không phải bản phát hành chính thức của Feather.

Không đưa chứng chỉ cá nhân, khóa riêng, mật khẩu hay API Token lên GitHub.
