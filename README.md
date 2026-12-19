# Facebook PV

Bản Facebook thuần Việt cho iOS (Facebook 590.1.0): chặn quảng cáo, tải video/ảnh/Reels/tin
chất lượng cao, xem tin ẩn danh, ẩn Meta AI, gợi ý và Reels khỏi bảng tin, chế độ tối OLED,
xác nhận trước khi thích/bình luận/chia sẻ, thông báo có nội dung thật trên bản cài ngoài…

- Giao diện cài đặt: **Tiếng Việt** (mặc định) và English.
- Mở cài đặt: nhấn giữ chữ "facebook", nhấn giữ một tab, hoặc mục **Facebook PV** trong menu ☰.
- Đã gỡ tính năng mở khoá gói trả phí của Meta.

## Biệt danh công khai

Trong **Facebook PV → Quảng cáo & Bảng tin**, bật **Biệt danh công khai**. Chạm đồng thời hai ngón tay vào nhãn ẩn danh của bài viết hoặc bình luận. Tính năng chỉ đọc lại biệt danh hoặc số đã hiện ngay trong nhãn tiếng Việt hoặc tiếng Anh. Nếu nhãn chỉ ghi “Thành viên ẩn danh”, không có tên nào khác để hiển thị. Không tra cứu danh tính, lưu lịch sử hay gửi dữ liệu đi. Một số bố cục vẽ chữ trực tiếp có thể không hỗ trợ thao tác này.

## Build

Trên Linux/macOS có Theos:

```
python3 build.py --rootless --ipa     # cần test/com.facebook.Facebook.ipa (IPA đã giải mã, sạch)
```

Hoặc GitHub Actions → **Build Facebook PV (.ipa)** với link IPA Facebook đã giải mã.

## Giấy phép

GPLv3. Xem [giấy phép](LICENSE) và [ghi công](THIRD_PARTY_NOTICES.md).
