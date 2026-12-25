# Facebook VN

> **Phát triển từ (fork) [Facebook Plus](https://github.com/shajon-dev/Facebook-Plus) của S. SHAJON**, giấy phép GPLv3.
> iOSVN Việt hoá, chỉnh sửa và viết thêm tính năng. Cảm ơn tác giả gốc. Ghi công đầy đủ ở [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Bản Facebook thuần Việt cho iOS (Facebook 591.0.0): chặn quảng cáo, tải video/ảnh/Reels/tin
chất lượng cao, xem tin ẩn danh, ẩn Meta AI, gợi ý và Reels khỏi bảng tin, chế độ tối OLED,
xác nhận trước khi thích/bình luận/chia sẻ, thông báo có nội dung thật trên bản cài ngoài…

- Giao diện cài đặt: **Tiếng Việt** (mặc định) và English.
- Mở cài đặt: nhấn giữ chữ "facebook", nhấn giữ một tab, hoặc mục **Facebook VN** trong menu ☰.
- Đã gỡ tính năng mở khoá gói trả phí của Meta.

## Cài đặt

Tải gói ở mục [Releases](../../releases):

- **Máy đã jailbreak:** tệp `.deb` đúng loại máy, `rootless`, `rootfull` hoặc `roothide`.
- **TrollFools:** `TrollFools.zip`, tiêm vào Facebook có sẵn trên máy.
- **Cài ngoài (sideload):** tự dựng IPA từ bản Facebook của bạn, xem mục [Build](#build). Repo không phát hành tệp IPA.

## Mới nhất: 1.2.67

- **Chặn kỹ hơn quảng cáo và bài gợi ý ở bảng tin.** Mỗi bài được hỏi thêm một lần ngay trước khi hiện, nên bắt được cả quảng cáo nằm trong khung thường, khung nhiều quảng cáo cạnh nhau, và bài lấy từ bộ nhớ đệm.
- **Loại quảng cáo mới chặn được từ xa:** app xem danh sách tên của iOSVN khoảng 12 giờ một lần, chỉ nhận tên có chữ ký.
- **Nói rõ vì sao không đổi được icon app:** khi app được ký bằng cert của bundle khác, iOS từ chối thì trang Icon app nói lý do và chỉ cách chọn icon lúc ký. Trước đây chỉ hiện "Không thể thay đổi biểu tượng".
- **Hỏi đáp ngay trong app:** cách dùng từng tính năng và xử lý sự cố hay gặp, tìm không dấu, có nút mở thẳng mục cần tìm. Nằm ngay đầu trang cài đặt.
- **Báo lỗi cho iOSVN:** chọn lỗi có sẵn rồi bấm gửi, kèm nhật ký và kết quả kiểm tra tính năng. Xem trước được toàn bộ nội dung, chỉ gửi khi bạn bấm.
- **Chạm 2 lần để chép chữ:** chạm hai lần vào chữ của bài viết, bình luận hoặc tin nhắn trong Facebook là chép xong. Bật ở Tiện ích. Ảnh, video và nút vẫn thả tim, phóng to như cũ. Chạm vào tên người bình luận thì chép lời bình luận.
- **Bảng "Bạn đang cảm thấy thế nào?" hết mảng xám dưới hàng tab.** Cả danh sách nằm trong một dòng, và mod phủ lớp "dễ đọc" 60% lên dòng đó. Trong bảng trượt lớp này được bỏ, giống bảng Nhạc.
- **Bảng "Vị trí", "Nhạc", "Cảm xúc" có nền và kính ngay khi bắt đầu trượt lên.** Trước đây đầu bảng và ô tìm kiếm còn xám đặc lúc đang trượt.
- **Mở cài đặt nhẹ hơn:** biểu tượng được vẽ sẵn ít giây sau khi mở app, không đợi đến lúc mở menu.
- **Bảng "Bạn đang cảm thấy thế nào?", "Vị trí", "Nhạc" khi viết bài có hình nền.** Trước đây đầu bảng, dải tay nắm và danh sách mỗi thứ một mảng xám đặc, còn chỗ trống thì chữ của trang dưới lẫn vào. Giờ cả bảng một nền liền, ô tìm kiếm là kính.
- **Bảng trượt thấp là kính mờ,** chữ ở trang dưới không còn xuyên qua.
- **Bớt cảnh xám trước, kính sau.** Trang mới có nền và kính ngay từ lúc trượt vào, không đợi trượt xong. Bài viết và dòng danh sách được thay nền ngay khi Facebook đặt nội dung vào, trước đây phải chờ khoảng một phần ba giây.
- **Trang xin quyền phủ kín màn hình** (như xin quyền vị trí) có hình nền thay cho mảng xám đặc.
- **Bong bóng bình luận thành kính.** Trước đây chúng vẫn là khối xám, ô "Viết bình luận" ở cuối trang cũng nhẹ màu hơn để thấy kính.
- **Nút máy ảnh cạnh "Gửi tin nhắn" ở trang tin** có kính như ô bên cạnh.
- **Trang Nhóm và trang chọn nhạc hiện nền ngay khi mở**, không còn khoảng một giây xám đặc.
- **Trang tìm kiếm có hình nền thật sự khi đang gõ.** Mod nhầm cả trang là ô nhập chữ nên bỏ qua phần kết quả. Bản 1.2.58 chưa sửa đúng chỗ này.
- **Bảng "..." của tin thành kính, hết sọc.** Các dòng nằm trong một khung cuộn mà mod chưa từng nhìn vào. Mỗi khối lựa chọn có viền sáng mảnh khi bật Liquid LS.
- **Kết quả tìm kiếm có nền.** Danh sách gợi ý khi đang gõ từng đè một tấm đen đặc lên hình nền, vì nó hiện ra sau khi mod đã xem xong trang.
- **Bảng "..." của tin** không còn sọc đậm nhạt giữa các dòng, phần đến trễ cũng được bỏ nền đặc để thấy kính.
- **Trang tin và trạng thái của bạn bè có kính:** nút "Tạo trạng thái", hàng cảm xúc nhanh, bong bóng "Sao chép vào trạng thái" và ô "Gửi tin nhắn".
- **Hàng cảm xúc nhanh dùng bộ icon bạn chọn** (khóc, cười ra nước mắt, mắt tim, vỗ tay, ngạc nhiên...). Khi chạm, Facebook vẫn gửi emoji gốc nên người nhận thấy như thường.
- **Nền video ở trang cài đặt hết chớp** khi chuyển qua lại giữa các trang.
- **Kính bớt nháy ở mọi trang:** màu phủ của kính giờ là một lớp riêng đứng yên, giống cách đã chữa tên đoạn chat ở Zalỏ. Trước đây màu nằm trong chính tấm kính của iOS nên có thể chập chờn lúc trang đang trượt.
- **Thanh tab dưới cùng** chỉ nhận kính một lần. Mod từng đặt lại kính mới mỗi lần thanh được xếp lại.
- **Nhật ký theo dõi kính sát hơn:** chỉ tính những lần nháy mắt nhìn thấy được, báo từ 3 lần trong 1,5 giây, và chỉ đánh dấu nút có nền đặc mà thiếu kính (trước đây đếm cả chữ và ảnh đại diện).
- **Nhật ký kín hơn:** bỏ hẳn một dòng có thể chép tên người hoặc chữ trong thông báo, và các câu báo lỗi nguyên văn của app. Giờ chỉ còn tên trường, độ dài và mã lỗi.
- **Vuốt sang phải để về Trang chủ không còn chồng hình.** Trang đang mở, ảnh chụp của nó và bảng tin từng hiện xuyên qua nhau.
- **Icon app giữ đúng cái bạn chọn.** Facebook có tác vụ tự trả về icon mặc định cho người không trả phí, giờ mod chặn lại. Đổi nhanh nhiều lần không còn báo lỗi: mod tự thử lại khi iOS bận.
- **Trang Icon app bỏ khung cam**, icon đang dùng chỉ còn dấu tích.
- **Cài chỉ tệp dylib (TrollFools) vẫn đủ hình bộ cảm xúc**, tuyết rơi và ánh lấp lánh. Hình giờ nằm sẵn trong dylib.
- **Cài chỉ tệp dylib vẫn hiện đủ chữ.** Chữ tiếng Việt và tiếng Anh giờ nằm sẵn trong dylib. Trước đây nếu thiếu thư mục `FacebookPV.bundle` (cài tay hoặc trình ký bỏ sót), cài đặt hiện tên khoá như `cat.extras.title`, `nav.settings`. Logo, biểu tượng Facebook và Telegram cũng đi kèm dylib.
- **Tìm thư mục bundle ở cả Frameworks/** và cạnh dylib, cho trình ký đặt nó ở đó.
- **Mục "Tiện ích" lên đầu trang cài đặt.** Ở 1.2.53 nó nằm tận cuối nên khó thấy.
- **Tiện ích thấy được ngay:** thêm nút thử tuyết rơi, thử chép và dịch, thử màn khoá Face ID. Tuyết không còn biến mất khi vừa chạm lướt, bông to hơn. Câu mẫu có sẵn 4 câu. App nhắc một lần về cử chỉ giữ hai ngón.
- **Trang "Kiểm tra tính năng"** trong Gỡ lỗi: tính năng nào chạy, lỗi vì sao, chưa gặp hay đang tắt. Bảng này nằm ngay đầu nhật ký xuất ra, kèm lần văng app gần nhất.
- **Bảng menu "..." của bài viết** có kính mờ, không còn chữ phía sau xuyên qua, hai khối lựa chọn hết xám đặc.
- **Icon của người xem tin** không còn bay ra ở bảng tin.
- **Mục "Tiện ích" mới** gom tám tính năng dưới đây.
- **Chế độ nhẹ:** tự dừng video nền và hiệu ứng khi pin yếu hoặc đang tiết kiệm pin, máy nóng thì tắt cả kính. Có thể luôn bật hoặc tắt.
- **Giao diện theo mùa:** gần Noel và Tết tự đổi bộ cảm xúc, tuyết hoặc cánh hoa rơi vài giây khi mở app. Bạn chọn bộ khác thì mod theo bạn, hết mùa trở về bộ cũ.
- **Khoá Facebook bằng Face ID** hoặc mật mã máy: ngay khi rời app, sau 1 phút hoặc 5 phút. Màn chuyển app cũng bị che.
- **Hẹn giờ lướt:** xem thời gian dùng 7 ngày và được nhắc khi tới giờ.
- **Giữ hai ngón tay** lên bài viết, bình luận hoặc ảnh: chép chữ, dịch, đọc chữ trong ảnh, lưu bài kèm ảnh vào máy.
- **Bài đã lưu trong máy:** đọc lại được khi không có mạng hoặc bài đã bị xoá.
- **Câu mẫu khi bình luận:** chèn từ menu ở con trỏ, bạn tự bấm gửi.
- **Sổ bình luận:** giữ lại bình luận ở bài của chính bạn, cả khi bị xoá hoặc sửa. Mặc định tắt, chỉ nằm trong máy.
- **Icon không còn tự bay ra khi mở lại app ở tin.** Facebook tự chạy lại hoạt ảnh lúc nạp tin, giờ mod chỉ cho bay khi bạn chạm vào icon.
- **Dấu + ở "Tạo tin"** bỏ lớp kính chồng, màu nhấn rõ hơn, hết nâu đục.
- **Trang Icon app hết viền kính đôi:** bỏ tấm kính thừa dưới mỗi hàng, khung chọn bo góc khớp với ô.
- **Bớt lag khi lướt bảng tin và xem tin:** hiệu ứng ở chữ "facebook" đứng yên lúc lướt và chạy nhẹ hơn nhiều, bộ Kim cương ở tin bớt lớp lấp lánh.
- **Tám icon app mới:** Liquid Glass, Vàng đen, Neon, Cực quang, Hoàng hôn, Kim cương, Tết và Noel. Chọn ở mục Icon app.
- **Hai bộ cảm xúc Tết và Noel** do Long vẽ, là mẫu 12 và 13, có cánh hoa và tuyết rơi.
- **Siêu cảm xúc:** mấy chục icon to nhỏ lẫn lộn văng ra khắp màn hình.
- **Like trả phí của người khác** ở hàng đếm bỏ vòng vàng, chỉ còn ngôi sao nhỏ ở góc.
- **Chữ "facebook" trên đầu:** thêm kiểu "Đổi màu liên tục" và công tắc "Hiệu ứng lấp lánh" (viền phát sáng, vệt sáng quét qua, sao nháy). Kiểu "Màu chạy lan dần" chạy nhanh hơn. Ở trang hình nền và màu sắc.
- **Siêu tim thành Siêu cảm xúc:** cả bảy cảm xúc đều bung bay khắp màn hình, mỗi cái một kiểu. Tim văng tứ phía, like phun lên như pháo, haha lăn lộn, wow lao vào mặt, buồn đổ mưa, phẫn nộ nổ tung, thương thương bay lên. Bấm nhanh nút Thích thì bung nhỏ hơn.
- **Haha của bộ Kim cương hất kính râm** lên trán, cười híp mắt rồi thả kính xuống.
- **Bộ Kim cương vẽ lại và gom còn một bộ dùng chung** cho bài viết, bình luận và tin: thân, mắt, miệng đều là đá quý mài cạnh. Haha đeo kính râm, Phẫn nộ có sừng, Thương thương ôm tim, nút like có cổ tay vàng. Chọn mẫu số 11 ở trang Bộ cảm xúc.
- **Dấu tích và tên nhiều màu trên trang cá nhân hết chập chờn:** Facebook viết lại tên nhiều lần, giờ dấu tích đứng yên và đi theo tên.
- **Quét bạn bè không còn dừng ở 10 người,** nếu vẫn dừng sớm thì tự đọc lại một lần.
- **Bộ cảm xúc bạn chọn hiện cả ở tin (story):** hàng nút dưới tin, hình nhỏ ở danh sách người xem và các hình bay lên khi bấm.
- **Quét tài khoản không còn đọc hết người theo dõi khi có quá nhiều.** Quá 300 người thì mod hỏi Facebook danh sách theo dõi lẫn nhau, rồi tra tên một vài người để kiểm chứng. Danh sách đó không đáng tin thì mod tra tên từng người bạn đang theo dõi.
- **Màn quét có nền kín, chữ to hơn** và không còn nháy kính.
- **Log ghi tiến độ quét** và không còn báo "khựng" nhầm lúc app nằm ở nền.
- **Biểu tượng ứng dụng "Mặc định" trả đúng hình xanh của Facebook.** Trước đây bấm vào lại ra hình cam của Facebook VN. Hình cam giờ là ô "Facebook VN" riêng.
- **Hết văng app khi quét tài khoản.** Trang danh sách của Facebook cần một bộ ghi sự kiện mà mod trước đây để trống, nên lần nào quét cũng văng. Nếu Facebook còn báo lỗi lúc mở trang, mod dừng quét và báo lại.
- **Thông báo khi Facebook ở nền không cần chờ thông báo đẩy.** Mỗi lần iOS cho Facebook chạy nền, mod tải danh sách thông báo và hiện những cái mới kể từ lúc bạn rời app. Nhiều quá thì hiện 5 cái mới nhất và một dòng đếm số còn lại. iOS chọn thời điểm nên có thể trễ, và vuốt tắt app thì ngừng.
- **Trang Thông báo có mục "Làm mới trong nền":** báo iOS có đang tắt nó không và lần kiểm tra gần nhất.
- **Bảng "ai đã thả cảm xúc" và bảng bình luận** có kính ở cả các dòng. Trước đây các dòng nạp sau vẫn xám đặc.
- **Hết cảnh hai nút like giống nhau ở hàng đếm.** Hình thứ nhất là "thích đặc biệt" (trả phí) của người khác, trước đây mod để nguyên nên trông trùng với nút like của bạn. Giờ nó có ngôi sao vàng nhỏ ở góc.
- **Nút Thích đổi sang biểu tượng của bạn ngay lúc bấm.** Trước đây Facebook chạy hiệu ứng của nó khoảng một giây rồi hình của mod mới hiện. Giờ hình của mod đứng ở đó từ đầu, hình cũ bị giấu cho tới khi Facebook đổi xong.
- **Phân tích tài khoản** (mục Tài khoản): ai không theo dõi lại, ai theo dõi bạn, ai không còn là bạn bè từ lần quét thứ hai. Mod chỉ cuộn danh sách của chính Facebook, kết quả nằm trong máy.
- **Trang trí trang cá nhân:** dấu tích sau tên, tên nhiều màu, số người theo dõi tự gõ. Chỉ máy bạn thấy.
- **Ô "Nhạc" ở dãy tin** có kính cả khi kéo ngang mới hiện ra. Trước đây mod chỉ xem các ô có sẵn lúc trang đứng yên.
- **Gõ chữ trong tin:** thanh "Aa" có kính, kiểu chữ đang chọn (Classic) chuyển từ nền trắng sang kính màu nhấn.
- **Bớt khựng:** ghi nhật ký không còn chạy trên luồng chính (từng làm app đứng 0,13 giây), biểu tượng trong cài đặt chỉ tra một lần.
- **Bài của chính bạn** không bao giờ bị ẩn theo từ khoá.
- **Sao lưu và khôi phục cài đặt** (Hệ thống): một tệp gồm mọi công tắc, hình nền, biểu tượng cảm xúc riêng và font đã thêm. Không có tài khoản, tin nhắn hay nhật ký.
- **Ẩn bài theo từ khoá, người, Trang, nhóm:** tìm nguyên từ, có phân biệt dấu, xét cả bài được chia sẻ lại. Danh sách chỉ nằm trong máy.
- **Giữ tốc độ phát Reels:** chọn tốc độ ở một video, các video sau phát cùng tốc độ.
- **Đăng ảnh HD:** ảnh tải lên giữ cạnh dài tới 2048 điểm.
- **Ẩn đang gõ** trong khung chat mở từ Facebook, mặc định tắt.
- **Chặn nhắc cập nhật Facebook.**
- **Nhật ký bắt được kính và nền chập chờn:** tấm nào bị gỡ ra gắn lại, ẩn hiện hay nhảy cỡ 4 lần trong 1,5 giây thì ghi lại tên lớp và màn hình (dòng "nháy:").
- **Nút "Bảng điều khiển", "Bạn bè" và các nút cùng loại có kính.** Khung bọc nút của Facebook là một lớp ảnh rỗng, mod tưởng là ảnh nên không bao giờ nhìn vào bên trong.
- **Tìm kiếm nhạc và thư viện "Tạo tin"** có hình nền và kính như trang khác.
- **Bảng chuyển tài khoản:** thẻ thành kính, bỏ đường viền sáng.
- **Vòng xanh quanh ảnh đại diện** mảnh lại, theo màu nhấn, giữa vòng và ảnh thấy hình nền.
- **Ô "Nhạc" ở dãy tin** thành kính, giữ màu xanh nhạt.
- **Liquid LS thấy khác rõ:** viền sáng mảnh, bớt lớp phủ tối, thanh dưới cũng đổi theo.
- **Nút Thích** đổi sang bộ biểu tượng ngay lúc bấm, không còn hiện hình cũ một nhịp.
- **Bớt khựng khi mở bảng tin và viết bài:** mod hỏi những dữ liệu mà bài viết không có, iOS ném lỗi, mỗi lần khựng 0,1 đến 0,9 giây. Giờ kiểm tra trước nên không còn lỗi nào bị ném.
- **Nhật ký xuất ra ít thông tin hơn:** bỏ đường dẫn thư mục, mã ảnh, giờ bấm nút và mọi ngày cũ hơn hôm qua. Tên người, tin nhắn, UID vốn đã không có.
- **Kính cho nút, đúng gốc lỗi:** nền nút của Facebook có hai bản sáng và tối, mod từng đọc nhầm bản sáng nên bỏ qua. Giờ "Bảng điều khiển", "Tạo", nút bút, "Ẩn bớt", "Xem thêm" đều có kính.
- **Menu:** mọi hàng có đúng một lớp kính, có ngay khi hàng hiện ra; hết ô vuông xám ở "Lối tắt của bạn".
- **Nút Thích đã bấm** hiện hình theo bộ biểu tượng.
- **Vuốt quay lại:** hình nền của trang phủ tới sát mép trên, thanh trên không còn lộ trang phía dưới.
- **Bong bóng trạng thái** ở trang cá nhân đậm hơn, dễ đọc.
- **Màn đăng tin:** kính cho các nút Nhãn dán, Văn bản, Nhạc, Bộ lọc, Nhắc đến, Nhãn AI, "Công khai", "Bật", "Chia sẻ" và thanh công cụ gõ chữ (Classic, Deco, Bubble). Nút "Xong" không còn bị gãy chữ. Những gì nằm trên ảnh của tin giữ nguyên.
- **Công tắc "Liquid LS"** trong Hình nền & Liquid Glass: bật lên thì mọi tấm kính chuyển sang kiểu ZaloLiquidGlass của LSNguyen: trong hơn, viên bo tròn, nút nảy nhẹ khi chạm. Tắt thì về kính của Facebook VN.
- **Nhật ký ghi mọi nút** của từng màn hình: tên lớp, chỗ, cỡ, màu, lệnh, có kính hay chưa và vì sao. Không có chữ hay tên người.

Các bản trước: xem [CHANGELOG.md](CHANGELOG.md).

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
- Sao lưu, khôi phục toàn bộ cài đặt ra một tệp.
- Xem toàn bộ thông báo, mới nhất lên đầu; chỉ đổ chuông ở Messenger; không cắt nhạc đang nghe; mở link bằng Safari; dọn bộ nhớ đệm.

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
