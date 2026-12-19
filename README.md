# Facebook PV

Bản Facebook thuần Việt cho iOS (Facebook 590.1.0): chặn quảng cáo, tải video/ảnh/Reels/tin
chất lượng cao, xem tin ẩn danh, ẩn Meta AI, gợi ý và Reels khỏi bảng tin, chế độ tối OLED,
xác nhận trước khi thích/bình luận/chia sẻ, thông báo có nội dung thật trên bản cài ngoài…

- Giao diện cài đặt: **Tiếng Việt** (mặc định) và English.
- Mở cài đặt: nhấn giữ chữ "facebook", nhấn giữ một tab, hoặc mục **Facebook PV** trong menu ☰.
- Đã gỡ tính năng mở khoá gói trả phí của Meta.

## Build

Trên Linux/macOS có Theos:

```
python3 build.py --rootless --ipa     # cần test/com.facebook.Facebook.ipa (IPA đã giải mã, sạch)
```

Hoặc GitHub Actions → **Build Facebook PV (.ipa)** với link IPA Facebook đã giải mã.

## Giấy phép

GPLv3. Facebook PV dựa trên [Facebook Plus](https://github.com/shajon-dev/Facebook-Plus)
của S. SHAJON. Toàn bộ thay đổi của iOSVN cũng theo GPLv3. Tài liệu gốc: [README.upstream.md](README.upstream.md).
