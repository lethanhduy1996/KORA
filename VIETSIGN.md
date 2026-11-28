# VietSign 1.0.0

Bản phát triển độc lập từ Feather 2.9.0 (GPL-3.0). Giữ nguyên ghi công tác giả, giấy phép và mã nguồn nền. Không phải FlashSign.

- Tên hiển thị: VietSign; Bundle ID: com.duyle.vietsign.
- Tiếng Việt mặc định tại giao diện SwiftUI và trình dịch NSLocalizedString của NimbleKit.
- Hoàn tất 280/280 khóa hiện có trong String Catalog; chưa xác minh mọi chuỗi động, lỗi hệ thống hay màn hình thực tế.
- iOS 16.0 trở lên.
- Không đóng gói chứng chỉ Apple Developer, khóa riêng hoặc mật khẩu của người dùng. Nhập chứng chỉ được cấp hợp lệ từ giao diện gốc. Không triển khai máy chủ cấp chứng chỉ trong bản này.

## Build

Mở Actions > VietSign IPA > Run workflow. Workflow tạo gói IPA ad-hoc/chưa có chữ ký phân phối hợp lệ, tải ở Artifacts. Cần ký lại bằng chứng chỉ và hồ sơ cấp phép hợp lệ trước khi cài. Không tự động phát hành công khai. Giữ nguyên tên target Feather và URL scheme gốc để tránh làm hỏng tương thích nội bộ. Không cài đồng thời hai app cùng URL scheme nếu sử dụng deep link.

Mã nguồn gốc: https://github.com/claration/Feather
