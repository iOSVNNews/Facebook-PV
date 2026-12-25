# Sửa từ xa, không cần dựng lại IPA

Từ bản 1.2.68, app xem `remote/luat.txt` trên nhánh `main` của `iOSVNNews/Facebook-PV` khoảng 12 giờ một lần. Chưa có tệp này thì app chạy theo những gì có sẵn. Bản 1.2.67 chỉ nhận phần quảng cáo.

Sửa `luat.json`, chạy `node remote/ky.js ky`, rồi đưa `luat.json` và `luat.txt` lên `main`. Công cụ ký báo ngay câu nào sai.

## Chặn thêm loại quảng cáo

1. Người dùng gửi báo lỗi còn quảng cáo. Trong nhật ký tìm các dòng `bảng tin: loại … · FBMem…FeedUnit · thường`.
2. Thêm tên: `loai` là chữ sau "loại", `lop` là tên `FBMem…FeedUnit`. Quảng cáo để ở `quang_cao`, bài gợi ý để ở `goi_y`.

Chỉ nhận tên, không nhận mã. Không chặn được bài thường (`ORGANIC`, `FBMemStory`), nên viết nhầm cũng không làm trống bảng tin.

## Sửa chữ của một ngôn ngữ

```json
"chu": {
  "ja": { "menu.help": "ヘルプ" },
  "en": { "menu.help": "Help" }
}
```

Tên mục lấy trong `Localizations/`. Mã ngôn ngữ: `vi`, `en`, `zh-Hans`, `zh-Hant`, `ja`, `ko`, `id`, `fr`, `de`, `es`. Giữ nguyên các chỗ `%@`, `%ld`.

## Thêm hoặc sửa câu hỏi đáp

```json
"hoi_dap": [
  { "nhom": "Lỗi", "hoi": "…", "dap": "…", "tu": "từ khoá tìm", "group": "Problems", "ask": "…", "answer": "…", "find": "keywords" }
]
```

Trùng chữ ở `hoi` với câu có sẵn thì thay câu đó, không trùng thì thêm mới.

Thêm ngôn ngữ mới hoặc tính năng mới thì vẫn phải ra IPA mới.
