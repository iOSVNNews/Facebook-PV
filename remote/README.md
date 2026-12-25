# Chặn thêm loại quảng cáo mà không cần dựng lại IPA

App xem `remote/luat.txt` trên nhánh `main` của `iOSVNNews/Facebook-PV` khoảng 12 giờ một lần, khi "Chặn quảng cáo" hoặc "Chặn bài gợi ý" đang bật. Chưa có tệp này thì app chạy theo những gì có sẵn.

1. Người dùng gửi báo lỗi còn quảng cáo. Trong nhật ký tìm các dòng `bảng tin: loại … · FBMem…FeedUnit · thường`.
2. Thêm tên vào `luat.json`: `loai` là chữ sau "loại", `lop` là tên `FBMem…FeedUnit`. Quảng cáo để ở `quang_cao`, bài gợi ý để ở `goi_y`.
3. `node remote/ky.js ky`, rồi đưa `luat.json` và `luat.txt` lên `main`.

Chỉ nhận tên, không nhận mã. Không chặn được bài thường (`ORGANIC`, `FBMemStory`), nên viết nhầm cũng không làm trống bảng tin. Facebook đổi cách hoạt động thì vẫn phải ra IPA mới.
