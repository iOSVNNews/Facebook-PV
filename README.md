# Facebook VN

> **Phát triển từ (fork) [Facebook Plus](https://github.com/shajon-dev/Facebook-Plus) của S. SHAJON**, giấy phép GPLv3.
> iOSVN Việt hoá, chỉnh sửa và viết thêm tính năng. Cảm ơn tác giả gốc. Ghi công đầy đủ ở [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Bản Facebook thuần Việt cho iOS (Facebook 591.0.0): chặn quảng cáo, tải video/ảnh/Reels/tin
chất lượng cao, xem tin ẩn danh, ẩn Meta AI, gợi ý và Reels khỏi bảng tin, chế độ tối OLED,
xác nhận trước khi thích/bình luận/chia sẻ, thông báo có nội dung thật trên bản cài ngoài…

- Giao diện cài đặt: **Tiếng Việt** (mặc định), English, 简体中文, 繁體中文, 日本語, 한국어, Bahasa Indonesia, Français, Deutsch, Español.
- Mở cài đặt: nhấn giữ chữ "facebook", nhấn giữ một tab, hoặc mục **Facebook VN** trong menu ☰.
- Đã gỡ tính năng mở khoá gói trả phí của Meta.

## Cài đặt

Tải gói ở mục [Releases](../../releases):

- **Máy đã jailbreak:** tệp `.deb` đúng loại máy, `rootless`, `rootfull` hoặc `roothide`.
- **TrollFools:** `TrollFools.zip`, tiêm vào Facebook có sẵn trên máy.
- **Tiêm bằng app ký:** `FacebookPV.dylib`, thêm `FBPNotifyBridge.dylib` để có thông báo.
- **Cài ngoài (sideload):** tự dựng IPA từ bản Facebook của bạn, xem mục [Build](#build). Repo không phát hành tệp IPA.

## Mới nhất: 1.2.69

- **13 biểu tượng app mới,** có hai biểu tượng Tết Đinh Mùi.
- **Đào mai rơi** dịp Tết dương và Tết âm, hoặc quanh năm nếu bạn chọn. Bật riêng cánh đào, cánh mai hoặc trộn cả hai.
- **Thêm 8 ngôn ngữ** cho cài đặt mod: Trung giản thể, Trung phồn thể, Nhật, Hàn, Indonesia, Pháp, Đức, Tây Ban Nha.
- **Sửa câu dịch và thêm câu hỏi đáp từ xa,** không cần cài lại.
- **Chặn kỹ hơn quảng cáo và bài gợi ý ở bảng tin.** Mỗi bài được xét thêm một lần ngay trước khi hiện, bắt được cả quảng cáo nằm trong khung thường, khung nhiều quảng cáo cạnh nhau và bài lấy từ bộ nhớ đệm.
- **Chặn được loại quảng cáo mới mà không cần cài lại.** App xem danh sách tên do iOSVN ký, khoảng 12 giờ một lần.
- **Hỏi đáp ngay trong app:** cách dùng từng tính năng và xử lý sự cố hay gặp, tìm không dấu, có nút mở thẳng mục cần tìm.
- **Báo lỗi cho iOSVN:** chọn lỗi rồi bấm gửi, kèm nhật ký. Xem trước được toàn bộ, chỉ gửi khi bạn bấm.
- **Chạm 2 lần để chép chữ** ở bài viết, bình luận, tin nhắn. Bật trong Tiện ích.
- **Bảng trượt, trang tìm kiếm, trang tin và bong bóng bình luận** có hình nền và kính đồng bộ, bớt cảnh xám trước kính sau.

Toàn bộ thay đổi: [CHANGELOG.md](CHANGELOG.md).

## Tính năng

**Giao diện**
- Hình nền ảnh hoặc video động, Liquid Glass cho nút, thẻ, menu, thanh trên và thanh dưới (kính cần iOS 26 trở lên).
- Màu nhấn tự hợp với hình nền hoặc tự chọn.
- Đổi chữ "facebook" trên đầu thành tên riêng: một màu, nhiều màu, màu chạy lan, mỗi chữ một màu.
- 13 bộ biểu tượng cảm xúc có chuyển động, hoặc dùng hình riêng (cả GIF). Chỉ hiện trên máy bạn.
- Nền đen tuyền, đổi icon app, đổi phông chữ, tắt sáng chói HDR.

**Bảng tin**
- Chặn quảng cáo, bài gợi ý, quảng bá Threads, bài tạo bằng AI, khảo sát, gợi ý kết bạn, nhóm và trang.
- Nhớ chỗ đang xem, không tự tải lại, bỏ bài đã lướt qua, mở sẵn mọi bình luận.
- Ẩn bài theo từ khoá, người, Trang hoặc nhóm bạn chọn. Đăng ảnh HD 2048 điểm.

**Tiện ích**
- Chép chữ: chạm 2 lần, hoặc giữ hai ngón để chép, dịch và đọc chữ trong ảnh.
- Lưu bài kèm ảnh vào máy, đọc lại được khi mất mạng hoặc bài đã bị xoá.
- Câu mẫu khi bình luận. Sổ bình luận giữ lại bình luận ở bài của chính bạn (tắt sẵn).
- Khoá Facebook bằng Face ID, hẹn giờ lướt, chế độ nhẹ khi pin yếu hoặc máy nóng.
- Giao diện theo mùa dịp Noel và Tết.

**Reels**
- Tự lướt sang video kế, giữ tốc độ phát đã chọn, cửa sổ nổi và nghe khi khoá máy, tràn màn hình.
- Bỏ thẻ đề xuất, thẻ chen giữa, gợi ý tìm kiếm, nút Theo dõi.

**Tin**
- Xem tin không để lại dấu, dừng ở cuối mỗi tin, cắt video dài thành từng đoạn 60 giây để đăng.

**Lưu về máy**
- Tải Reels, tin, video, ảnh; chọn độ phân giải trước khi tải.

**Riêng tư**
- Không lưu lịch sử tìm kiếm và trang đã xem, bớt theo dõi ngầm, không báo Reels đã xem.
- Ẩn đang gõ trong chat mở từ Facebook.
- Chặn màn ép cập nhật iPhone và nhắc cập nhật Facebook.
- Nhật ký gỡ lỗi che mọi mã, UID, link và email.

**Chống bấm nhầm**
- Hỏi lại trước khi thả tim, bình luận, chia sẻ, đăng bài, kết bạn, theo dõi.

**Tài khoản**
- Phân tích ai không theo dõi lại, ai theo dõi bạn, ai không còn là bạn bè. Kết quả chỉ nằm trong máy.
- Trang trí trang cá nhân cho riêng mình xem: dấu tích, tên nhiều màu, số người theo dõi.

**Khác**
- Hỏi đáp, báo lỗi và bảng kiểm tra tính năng nào đang chạy.
- Sao lưu, khôi phục toàn bộ cài đặt ra một tệp, hoặc đưa hết về mặc định.
- Xem toàn bộ thông báo, mới nhất lên đầu; chỉ đổ chuông ở Messenger; không cắt nhạc đang nghe; mở link bằng Safari; dọn bộ nhớ đệm.

Kính và hình nền bật trong **Facebook VN → Màu sắc & chữ → Hình nền & Liquid Glass**, cần iOS 26 trở lên để có kính của hệ thống.

## Hay gặp

**Không đổi được icon app.** Trên iOS 18, khi app được ký bằng cert mang tên bundle khác `com.facebook.Facebook`, iOS từ chối đổi icon. Hãy chọn sẵn ảnh icon trong app ký, ngay trước khi cài. Trên iOS 27 đã thấy đổi được bình thường.

**Không nhận được thông báo.** Giữ nguyên bundle gốc `com.facebook.Facebook` khi ký, cert phải có quyền thông báo đẩy. Bật thêm Làm mới ứng dụng trong nền cho Facebook.

**Vẫn còn quảng cáo.** Kiểm tra "Chặn quảng cáo" và "Chặn bài gợi ý" đã bật rồi kéo xuống để tải lại bảng tin. Còn lọt thì gửi Báo lỗi ngay lúc đang thấy quảng cáo, nhật ký có ghi loại quảng cáo đó.

## App tự kết nối tới đâu

- **GitHub:** xem có bản mới, tải danh sách loại quảng cáo và câu chữ sửa thêm. Tệp phải có chữ ký của iOSVN, không chứa mã.
- **ipsw.me:** tên các đời iPhone để ghi trong nhật ký. **Google Fonts:** chỉ khi bạn chọn phông chữ.
- **iosvn.com.vn:** chỉ khi bạn bấm gửi ở Báo lỗi.

Không gửi tài khoản, tin nhắn hay nội dung bài viết của bạn.

## Biệt danh công khai

Trong **Facebook VN → Quảng cáo & Bảng tin**, bật **Biệt danh công khai**. Chạm đồng thời hai ngón tay vào nhãn ẩn danh của bài viết hoặc bình luận. Tính năng chỉ đọc lại biệt danh hoặc số đã hiện ngay trong nhãn tiếng Việt hoặc tiếng Anh. Nếu nhãn chỉ ghi “Thành viên ẩn danh”, không có tên nào khác để hiển thị. Không tra cứu danh tính, lưu lịch sử hay gửi dữ liệu đi. Một số bố cục vẽ chữ trực tiếp có thể không hỗ trợ thao tác này.

## Build

Trên Linux/macOS có Theos:

```
python3 build.py --rootless --ipa     # cần test/com.facebook.Facebook.ipa (IPA đã giải mã, sạch)
```

Hoặc GitHub Actions → **Build Facebook VN (.ipa)** với link IPA Facebook đã giải mã.

## Giấy phép

GPLv3. Xem [giấy phép](LICENSE) và [ghi công](THIRD_PARTY_NOTICES.md).
