# Facebook VN

> **Phát triển từ (fork) [Facebook Plus](https://github.com/shajon-dev/Facebook-Plus) của S. SHAJON**, giấy phép GPLv3.
> iOSVN Việt hoá, chỉnh sửa và viết thêm tính năng. Cảm ơn tác giả gốc. Ghi công đầy đủ ở [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Bản Facebook thuần Việt cho iOS (Facebook 591.0.0): chặn quảng cáo, tải video/ảnh/Reels/tin
chất lượng cao, xem tin ẩn danh, ẩn Meta AI, gợi ý và Reels khỏi bảng tin, chế độ tối OLED,
xác nhận trước khi thích/bình luận/chia sẻ, thông báo có nội dung thật trên bản cài ngoài…

- Giao diện cài đặt: **Tiếng Việt** (mặc định) và English.
- Mở cài đặt: nhấn giữ chữ "facebook", nhấn giữ một tab, hoặc mục **Facebook VN** trong menu ☰.
- Đã gỡ tính năng mở khoá gói trả phí của Meta.

## Tính năng

**Giao diện**
- Hình nền ảnh hoặc video động, Liquid Glass cho nút, thẻ, menu, thanh trên và thanh dưới (kính cần iOS 26 trở lên).
- Màu nhấn tự hợp với hình nền hoặc tự chọn.
- Đổi chữ "facebook" trên đầu thành tên riêng: một màu, nhiều màu, màu chạy lan, mỗi chữ một màu.
- 10 bộ biểu tượng cảm xúc có chuyển động, hoặc dùng hình riêng (cả GIF). Chỉ hiện trên máy bạn.
- Nền đen tuyền, đổi icon app, đổi phông chữ, tắt sáng chói HDR.

**Bảng tin**
- Chặn quảng cáo, bài gợi ý, quảng bá Threads, bài tạo bằng AI, khảo sát, gợi ý kết bạn, nhóm và trang.
- Nhớ chỗ đang xem, không tự tải lại, bỏ bài đã lướt qua, mở sẵn mọi bình luận.

**Reels**
- Tự lướt sang video kế, cửa sổ nổi và nghe khi khoá máy, tràn màn hình.
- Bỏ thẻ đề xuất, thẻ chen giữa, gợi ý tìm kiếm, nút Theo dõi.

**Tin**
- Xem tin không để lại dấu, dừng ở cuối mỗi tin, cắt video dài thành từng đoạn 60 giây để đăng.

**Lưu về máy**
- Tải Reels, tin, video, ảnh; chọn độ phân giải trước khi tải.

**Riêng tư**
- Không lưu lịch sử tìm kiếm và trang đã xem, bớt theo dõi ngầm, không báo Reels đã xem.
- Chặn màn ép cập nhật iPhone.

**Chống bấm nhầm**
- Hỏi lại trước khi thả tim, bình luận, chia sẻ, đăng bài, kết bạn, theo dõi.

**Khác**
- Xem toàn bộ thông báo, mới nhất lên đầu; chỉ đổ chuông ở Messenger; không cắt nhạc đang nghe; mở link bằng Safari; dọn bộ nhớ đệm.

## Bản 1.2.29

- **Thẻ "Tạo tin"** và dấu + là kính thật, nhìn xuyên thấy hình nền. Trước đó kính nằm trong một khung bị cắt góc nên hiện thành mảng đen.
- **Ảnh đại diện tròn** trên bảng tin không còn góc vuông xám.

## Bản 1.2.28

- **Nhật ký không còn thông tin cá nhân.** Bản trước ghi mã thông báo đẩy, trong đó có UID của chủ máy. Giờ mọi dãy số dài, mã, link và email đều bị che trước khi ghi, và nhật ký cũ trên máy bị xoá một lần. Nhật ký chưa bao giờ ghi lịch sử xem hay tìm kiếm.
- **Kính cho mọi nút kiểu mới:** "Bảng điều khiển", "Tạo", nút tìm và "..." trên trang cá nhân, "Xác nhận" và "Xoá" trong thông báo, "Đăng".
- **Thanh trên của trang cá nhân** thành kính khi cuộn, hết mảng xám ngang cuối trang và mảng xám vuông trong menu.
- **Ô tìm trong cài đặt** có nền đậm, không lẫn chữ phía sau.

## Bản 1.2.27

- **Ô viết bình luận** có nền kính mờ riêng, chữ bình luận trôi phía sau không còn lẫn vào chữ trong ô.
- **Chặn màn ép cập nhật iPhone** của Facebook, tắt được trong mục Hệ thống. Lần đầu chặn có nhắc một lần: lỗ hổng iOS mà Facebook cảnh báo là có thật, chặn màn này không vá được nó.

## Bản 1.2.26

- **Đổi tên app thành Facebook VN.** Cài đè lên bản cũ, giữ nguyên đăng nhập và cài đặt.

## Bản 1.2.25

- **Bỏ màn chào** lúc mới cài: có máy bị kẹt ở màn này.
- **Thanh dưới dễ nhìn:** kính làm mờ nội dung phía sau và có lớp tối nhẹ, biểu tượng rõ cả khi nằm trên bài viết nền trắng.
- **Thanh dưới kiểu cũ** (gắn đáy, có chữ dưới mỗi biểu tượng) cũng có Liquid Glass.
- **Trang cá nhân:** kính cho "Bảng điều khiển", "Tạo", nút bút, "Dành cho bạn", tìm kiếm, "...", nút máy ảnh và ô ghi chú trên ảnh đại diện; viền đen quanh ảnh đại diện thành viền trong.
- **Thẻ "Tạo tin":** nền kính, bỏ vòng mờ thừa quanh dấu cộng.

## Bản 1.2.24

- **Bớt lag rõ:** phông chữ riêng chỉ dựng một lần cho mỗi cỡ và độ đậm; bộ lọc bảng tin không còn hỏi đi hỏi lại những trường mà bài viết không có. Hai việc này từng chiếm hơn nửa thời gian app bận.
- Trang chọn bộ biểu tượng mở nhanh hơn, tốn ít bộ nhớ hơn; khay cảm xúc có hình ngay từ lần mở đầu.
- Nhật ký không còn tính lúc rời app là app bị khựng.

## Bản 1.2.23

- **Bộ biểu tượng cảm xúc** có 10 mẫu, có hình xem trước: Kẹo bóng, Mochi, Kiểu Facebook, Mèo con, Thỏ con, Gấu con, Ngôi sao, Ma nhỏ, Nhãn dán, Đèn neon.
- **Hình của bạn:** tự chọn hình cho từng cảm xúc, từ Ảnh hoặc Tệp. Ảnh GIF vẫn chuyển động.

## Bản 1.2.22

- **Bớt lag:** trang chủ từng có ba lớp hình nền động chồng lên nhau, giờ chỉ còn một.
- **Vạch tối** ngang màn hình giữa các mục không còn nằm trên hình nền.
- **Bộ biểu tượng cảm xúc** (Giao diện): bốn mẫu có chuyển động để chọn cho khay khi nhấn giữ nút Thích: Kẹo bóng, Mochi, Kiểu Facebook, Mèo con. Chỉ mình bạn thấy, gửi đi vẫn là cảm xúc thường.
- **Ghi nhật ký sâu** (mục Nhật ký): ghi mọi màn hình, bảng và khay đã mở, chỗ thiếu kính kèm lý do, lúc app khựng và đoạn mã gây ra, CPU, RAM, nhiệt. Không ghi chữ hay ảnh.

## Bản 1.2.21

- **Nền xám của nút, ô và nhãn** được đổi ngay trong bảng màu gốc của Facebook, nên hết ở mọi màn hình: các ô ở màn viết bài, "Tiếp", "Tạo", nút mũi tên trong menu.
- **Bớt lag:** video nền được nén nhẹ một lần (tối đa 720p, 30 hình/giây), dừng lại trong lúc cuộn; màu chỉ tính một lần; hàng mới hiện ra được làm kính dần, không dồn vào một khung hình.
- **Cài đặt Facebook VN** có hình nền động và Liquid Glass bo góc đúng.
- **Chữ trên đầu:** chọn một màu, nhiều màu chuyển dần, màu chạy lan dần, mỗi chữ một màu, cầu vồng, hoặc tự chọn màu. Tên đã đổi hiện ngay khi mở app.
- **Xuất nhật ký** có thêm cấu trúc từng màn hình (tên khung, cỡ, màu, có kính hay chưa) và những lúc app bị khựng. Không ghi chữ hay ảnh.

## Bản 1.2.20

- **Liquid Glass ở trang cá nhân:** "Bảng điều khiển" (kính xanh), "Tạo", nút bút, "Thước phim", "Phát trực tiếp", "Quản lý bài viết", các nút trên ảnh bìa, thanh tên trên đầu và hàng "Tất cả · Reels · Ảnh" khi cuộn. Bỏ vệt kính thừa nằm ngang chân ảnh bìa.
- **Màn viết bài:** các ô "Thư viện", "Trực tiếp", "Ảnh GIF", "WhatsApp".
- **Màu nhấn** (Hình nền & Liquid Glass): thay màu xanh của Facebook ở chữ, nút Thích và các nút bằng màu hợp với hình nền, hoặc chọn Tím, Hồng, Đỏ, Cam, Vàng, Xanh lá, Xanh ngọc. Chỉ hiện trên máy bạn.
- **Chữ trên đầu:** thay chữ "facebook" ở đầu bảng tin bằng tên tuỳ chọn.
- Bảng chọn chất lượng tải là kính; nút "Đánh dấu đã xem" không còn sát viền.

## Bản 1.2.19

- **Cuộc gọi bị từ chối khi bấm nghe:** Facebook và Messenger cùng đổ chuông, nghe ở app này thì app kia báo từ chối. Giờ máy có Messenger thì chỉ Messenger đổ chuông (**Hệ thống → Chỉ đổ chuông ở Messenger**, bật sẵn).
- **Chặn quảng cáo chèn giữa video**, trước đây chỉ chặn quảng cáo xen giữa các bài.
- **Ẩn bài gợi ý chuẩn hơn:** dựa đúng dấu mà Facebook dùng cho "Gợi ý cho bạn".
- **Nhớ chỗ đang xem / Không tự tải lại:** rời app rồi quay lại vẫn ở đúng bài hoặc Reels đang xem. Bật sẵn.
- **Reels tràn màn hình** hết dải đen ở đáy, thanh dưới không nháy lại khi chuyển video; ẩn giao diện thì ẩn cả tiêu đề và thanh tua.
- **Âm thanh Reels khi rời app** không còn hiện khung phát nhạc trên Dynamic Island.
- **Tuỳ chọn mới, tắt sẵn:** bỏ bài tạo bằng AI, bỏ bài đã lướt qua, bớt theo dõi ngầm, không báo Reels đã xem.

Phần Reels, bảng tin và chặn theo dõi lấy từ [Facebook Plus 1.1.4](https://github.com/shajon-dev/Facebook-Plus) của S. SHAJON (GPLv3).

## Bản 1.2.18

- **Màn viết bài:** các ô "Thư viện", "Trực tiếp", "Ảnh GIF"... là kính thật. Trước đây kính nằm bên dưới lớp sơn xám nên không thấy gì. Thanh nút trên bàn phím thành một viên kính nổi, bỏ vệt xám ở góc phải dưới.
- **Mượt hơn:** không dò lại cả màn hình trong lúc đang cuộn hoặc đang chuyển màn, giãn nhịp dò khi máy bận, bớt việc lặp lại ở từng nút.

## Bản 1.2.17

- **Mở app là có kính ngay:** ảnh đầu của hình nền được lưu sẵn, và mỗi màn hình được phủ kính trước khi hiện ra, không còn chờ khoảng một giây.
- **Màn viết bài:** bốn ô Thư viện, Trực tiếp, Ảnh GIF, WhatsApp và nút "Tiếp" có kính, bỏ vệt mờ xám ở cuối hàng nhãn.

## Bản 1.2.16

- **Trả lại kính cho các hàng trong menu ☰** (Threads, Instagram, WhatsApp…): bản 1.2.15 bỏ lớp kính thừa nhưng sau đó bỏ luôn lớp còn lại. Giờ một hàng luôn giữ đúng một lớp.
- **"Xem thêm" và "Đăng xuất"** có kính trên chính nút đó, không còn ô xám nằm trong ô kính.
- Kính phủ khít viền của hàng. Dải ở đồng hồ là kính mờ, không còn đen đặc.

## Bản 1.2.15

- **Hết hai lớp kính** ở menu ☰: các hàng được đo ngay trên màn hình, có hai kính lồng nhau thì bỏ lớp ngoài.
- **"Xem thêm", "Đăng xuất", nhãn, ô, thẻ có kính:** từ iOS 26 Facebook bo góc bằng cách mới, mod đọc nhầm là vuông nên bỏ qua. Giờ đọc đúng.
- Dải ở đồng hồ mờ hẳn, chữ của hàng bên dưới không còn chen vào. Bỏ các vạch kẻ giữa hàng.

## Bản 1.2.14

- **Không lưu lịch sử:** hai công tắc mới trong **Facebook VN → Hệ thống**: không lưu lịch sử tìm kiếm, không lưu trang đã xem. Máy chủ Facebook vẫn biết trang nào vừa được tải, mod không chặn được phần đó.
- **Nhẹ hơn:** bộ theo dõi Reels trước đây dò cả ứng dụng ba lần mỗi khung hình, kể cả khi đang ở bảng tin. Giờ không còn dò, và gần như nghỉ khi không xem Reels. Nút và hàng đã có kính ít bị xét lại hơn.
- **Đủ kính hơn:** nhãn và ô ở màn viết bài, "Tiếp", "Xem thêm", "Đăng xuất", ô tìm kiếm, thẻ "Những người bạn có thể biết".
- **Menu ☰:** không còn hai lớp kính lồng nhau dưới "Cũng từ Meta", hàng không chạy xuyên qua đồng hồ.

## Bản 1.2.13

- **Nút trên Reels** (ẩn giao diện, tải, hình trong hình) là đĩa kính tròn, biểu tượng nằm giữa. Nút kính ở mọi nơi khác cũng bo góc đúng.
- **Thêm kính** ở đầu bảng tin, màn "Bài viết mới", "Xem thêm", "Cũng từ Meta" và hàng Facebook VN trong menu.
- **Sửa lệch** ở menu ☰: kính không còn cắt qua biểu tượng, không còn hai lớp chồng nhau.

## Bản 1.2.12

- **Liquid Glass:** không đặt kính chồng lên kính; bảng trượt và hộp thoại giữ kính, chữ dễ đọc; kính trở lại sau khi đóng trình xem ảnh; hàng và nút giữ kính khi cuộn.
- **Cuộn nhẹ hơn:** mỗi loại ô chỉ được xét tên một lần, các hàng đã có kính được kiểm lại từng ít một.
- Chữ mô tả trong cài đặt lớn hơn.

Kính và hình nền bật trong **Facebook VN → Màu sắc & chữ → Hình nền & Liquid Glass**, cần iOS 26 trở lên để có kính của hệ thống.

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
