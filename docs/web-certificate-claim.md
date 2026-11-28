# VietSign: nhận chứng chỉ từ web

## Cấu hình ứng dụng

Mở Chứng chỉ > biểu tượng đám mây, nhập endpoint HTTPS tin cậy của dịch vụ ký và lưu. Không có máy chủ mặc định, không đóng gói P12 vào IPA.

Sau khi website đã xác thực người dùng và cấp chứng chỉ hợp lệ, hiển thị nút mở liên kết:

`vietsign://claim-certificate?code=ONE_TIME_BASE64URL_CODE`

Code chỉ gồm A-Z, a-z, 0-9, _ và -, dài 32–256 ký tự. Không đưa P12, mật khẩu, UDID hoặc dữ liệu riêng tư vào liên kết. Người dùng xác nhận một lần trong ứng dụng.

## Hợp đồng API cần triển khai trên website

POST endpoint HTTPS đã cấu hình, Content-Type: application/json

```json
{"code":"<opaque-one-time-code>"}
```

HTTP 200, Content-Type: application/json:

```json
{"p12":"<base64 PKCS#12>","mobileprovision":"<base64 profile>","password":"<P12 password>","nickname":"Chứng chỉ của tôi"}
```

Máy chủ phải chỉ cấp mã ngẫu nhiên tối thiểu 256 bit cho phiên người dùng đã xác thực, ràng buộc mã với đúng bộ chứng chỉ được phép nhận, hết hạn ngắn (ví dụ 120 giây), tiêu thụ nguyên tử một lần và giới hạn tần suất. Không ghi mã, khóa riêng hoặc mật khẩu vào access log, analytics, query string hoặc mã nguồn. Trả Cache-Control: no-store. Người dùng phải được phép xuất bộ chứng chỉ. Không triển khai qua dịch vụ không được ủy quyền. Nếu yêu cầu thất bại sau khi mã đã tiêu thụ, cấp mã mới qua phiên xác thực.

Client không chuyển hướng, không lưu cookie/cache, giới hạn phản hồi 4 MiB, kiểm tra hạn hồ sơ và chứng chỉ P12 khớp với DeveloperCertificates của hồ sơ trước khi nhập bằng cơ chế Feather. Việc đọc hồ sơ hiện tại không thay thế xác thực chữ ký CMS, kiểm tra thiết bị được cấp quyền, trạng thái thu hồi hoặc kiểm thử cài đặt của iOS. Kho chứng chỉ sử dụng cơ chế lưu trữ hiện có của Feather; chưa chuyển sang Keychain. Không tự chọn chứng chỉ hay tự ký ứng dụng.

## Trạng thái

Client-side integration only. Cần triển khai API ở website, chạy build iOS và kiểm thử với chứng chỉ thuộc quyền sở hữu của người dùng.
