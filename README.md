# FigDrop

Mở link Figma thẳng trong Figma desktop, không qua trình duyệt. Chạy trên Mac (macOS 13 trở lên, chip Apple và Intel) và Windows 10, 11.

## Cài trên Mac

1. Tải `FigDrop-mac.zip`, bấm đúp để giải nén, kéo FigDrop vào thư mục Applications.
2. Mở FigDrop. macOS sẽ chặn vì app chưa có chữ ký Apple.
3. Vào Cài đặt hệ thống > Quyền riêng tư & Bảo mật, kéo xuống dưới, bấm **Vẫn mở** ở dòng FigDrop.
4. Làm theo 4 bước trong giọt kính.

## Cài trên Windows

1. Tải `FigDrop.exe`, bấm đúp.
2. Nếu hiện "Windows protected your PC": bấm **More info**, rồi **Run anyway**.
3. App tự chép vào đúng chỗ. Làm theo 4 bước trong giọt kính, xong thì xóa file vừa tải cũng được.

## Dùng

- Bấm link Figma ở Lark, Slack, Mail: vào thẳng Figma desktop (cần bật ở bước 2).
- Copy link Figma: giọt kính thả xuống, bấm để mở.
- Kéo link lên mép trên màn hình rồi thả vào ô.
- Lỡ mở file trên web: giọt kính hỏi có chuyển sang app không.
- Link rút gọn (bit.ly, tinyurl, t.co...): app hỏi dịch vụ đó xem dẫn đi đâu, là Figma thì mở trong app.
- Link file Community: mở thẳng trang đó trong Figma desktop, tạo bản sao ngay trong app.
- Đang xem Community trên web mà bấm **Open in Figma**: bản sao tự nhảy thẳng vào app, không hỏi. Trên Mac, tab web của bản sao tự đóng.

App không có máy chủ và không gửi link đi đâu. Nó chỉ hỏi GitHub mỗi ngày một lần xem có bản mới không.

## Cập nhật

Từ bản 2.3, khi có bản mới app sẽ thả ô báo một lần. Bấm vào là app tự tải, kiểm tra file, thay bản cũ rồi mở lại. Muốn xem ngay thì mở menu FigDrop, chọn **Kiểm tra bản mới**. Ai đang dùng 2.2 cần tải và cài tay lên 2.3 một lần.

Sau khi cập nhật, macOS có thể hỏi lại quyền đọc tab trình duyệt.

## Gỡ

Chọn lại trình duyệt mặc định trước. Mac: thoát app rồi xóa khỏi Applications. Windows: bấm icon FigDrop ở khay, chọn Gỡ cài đặt.

## Ra bản mới

Sửa số phiên bản ở `Info.plist` và `windows/version.h` cho giống nhau. Rồi vào tab Actions, chọn **Phát hành**, bấm **Run workflow**. GitHub tự đóng gói và đăng file cho cả hai hệ máy.

`Links.swift` và `windows/links.h` giữ cùng một bộ luật nhận link. Sửa một bên thì sửa cả hai.
