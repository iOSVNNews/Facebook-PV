// Run the actual expression literals against representative complete labels.
// This checks parsing, not UIKit gesture handling.
const assert = require("node:assert/strict");
const fs = require("node:fs");
const src = fs.readFileSync("src/Features/Feed/FBPPublicAlias.m", "utf8");
function literal(key) {
  const match = src.match(new RegExp("NSString \\*"+key+' = @(".*");'));
  assert(match, key);
  return JSON.parse(match[1]);
}
const regex = new RegExp(literal("format").replaceAll("%1$@",literal("marker"))
                         .replaceAll("%2$@",literal("name")), "iu");
function parse(s) {
  if (s.length > 128) return null;
  const line = s.normalize().replaceAll("\u00a0"," ");
  const m = line.match(regex);
  if (!m || m[0] !== line) return null;
  if (m[1]) return line;
  return (m.slice(2).find(Boolean) || "").trim();
}
const cases = [
  ["Thành viên ẩn danh", ""],
  ["Anonymous member", ""],
  ["Tác giả ẩn danh (Cá Xanh)", "Cá Xanh"],
  ["Người bình luận ẩn danh · Biệt danh: Lá 12","Lá 12"],
  ["Anonymous participant 345","Anonymous participant 345"],
  ["Anonymous commenter #367","Anonymous commenter #367"],
  ["Anonymous author – Nickname: Blue Sky","Blue Sky"],
  ["Cánh Buồm · Người tham gia ẩn danh".normalize("NFD"),"Cánh Buồm"],
  ["Người đăng ẩn danh\u00a0(Chim Sâu)","Chim Sâu"],
  ["Anonymous poster (User_12)", "User_12"],
  ["Anonymous participant (https://example.com)",null],
  ["Anonymous member (user@example.com)",null],
  ["Thành viên ẩn danh\nNguyễn Văn A",null],
  ["Anonymous participant (Name)\n",null],
  ["Nickname: X",null],
  ["Anonymous member (A\u202eB)",null],
  ["Thành viên ẩn danh bình luận vào bài viết",null],
  ["Tên người dùng",null],
  ["Anonymous member 123456789",null],
  ["Anonymous author (" + "A".repeat(200) + ")",null]
];
for (const [input,expected] of cases) assert.equal(parse(input),expected,input);
console.log(cases.length+" public label checks passed");
