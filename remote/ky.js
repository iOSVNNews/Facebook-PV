#!/usr/bin/env node
'use strict';
// Kiểm và ký luat.json (quảng cáo, chữ, hỏi đáp) để app tự nhận. Chạy trên máy của bạn, cần Node 18 trở lên.
//   node remote/ky.js ky         sau mỗi lần sửa luat.json
//   node remote/ky.js kiem-tra   chỉ kiểm, không ghi gì
// Dùng chung khoá với Zalỏ: ~/.iosvn/zalo-remote.pem. Khoá này không gửi cho ai, không đưa lên GitHub.
const fs = require('node:fs'), os = require('node:os'), path = require('node:path'), crypto = require('node:crypto');
const SRC = path.join(__dirname, 'luat.json'), OUT = path.join(__dirname, 'luat.txt');
const CODE = path.join(__dirname, '..', 'src', 'Features', 'Feed', 'FBPFeedRules.m');
const WORDS = path.join(__dirname, '..', 'Localizations');
const KEY = process.env.IOSVN_KEY || path.join(os.homedir(), '.iosvn', 'zalo-remote.pem');
const embedded = () => process.env.IOSVN_PUB || (/#define FBP_RULES_KEY @"([0-9a-f]{130})"/.exec(fs.readFileSync(CODE, 'utf8')) || [])[1] || '';

// Chữ sẵn trong app, theo từng ngôn ngữ. "en" nằm ở Base.lproj.
function builtIn(language) {
  const file = path.join(WORDS, `${language === 'en' ? 'Base' : language}.lproj`, 'Localizable.strings');
  if (!/^[A-Za-z-]{2,10}$/.test(language) || !fs.existsSync(file)) return null;
  return new Map([...fs.readFileSync(file, 'utf8').matchAll(/^"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)";/gm)].map((m) => [m[1], m[2]]));
}
// %@, %ld… phải đủ và đúng thứ tự như chữ gốc, lệch là app bỏ qua câu đó.
const holes = (text) => (text.match(/%[^@%A-Za-z]*(?:hh|h|ll|l|q|z|t|j|L)?[@%A-Za-z]?/g) || []).join(' ');
const short = (text, most) => typeof text === 'string' && text.length > 0 && text.length <= most;

function problems(data) {
  const bad = [];
  if (!data || typeof data !== 'object' || Array.isArray(data)) return ['Không phải một đối tượng JSON'];
  for (const key of Object.keys(data)) if (!['app', 'so', 'quang_cao', 'goi_y', 'chu', 'hoi_dap'].includes(key)) bad.push(`Mục lạ "${key}", app không đọc`);
  if (data.app !== 'facebook') bad.push('"app" phải là "facebook"');
  if (!Number.isSafeInteger(data.so) || data.so < 1) bad.push('"so" phải là số nguyên từ 1');
  for (const group of ['quang_cao', 'goi_y']) for (const [key, shape] of [['loai', /^[A-Z][A-Z0-9_]{3,59}$/], ['lop', /^FBMem[A-Za-z0-9_]{4,80}FeedUnit$/]]) {
    const list = data[group]?.[key];
    if (list === undefined) continue;
    if (!Array.isArray(list) || list.length > 60) { bad.push(`${group}.${key} phải là danh sách, nhiều nhất 60 tên`); continue; }
    for (const one of list) if (typeof one !== 'string' || !shape.test(one) || one === 'ORGANIC') bad.push(`${group}.${key}: "${one}" không dùng được${one === 'ORGANIC' ? ', đó là bài thường' : ''}`);
  }
  for (const [language, said] of Object.entries(data.chu || {})) {
    const known = builtIn(language);
    if (!known) { bad.push(`chu.${language}: app không có ngôn ngữ này`); continue; }
    for (const [key, text] of Object.entries(said || {})) {
      if (!known.has(key)) bad.push(`chu.${language}: không có mục "${key}"`);
      else if (!short(text, 900)) bad.push(`chu.${language}.${key}: phải là chữ, nhiều nhất 900 ký tự`);
      else if (holes(text) !== holes(known.get(key))) bad.push(`chu.${language}.${key}: các chỗ %@, %ld phải giữ như gốc: ${known.get(key)}`);
    }
  }
  if (data.hoi_dap !== undefined && !Array.isArray(data.hoi_dap)) bad.push('hoi_dap phải là danh sách');
  else if ((data.hoi_dap || []).length > 80) bad.push('hoi_dap nhiều nhất 80 câu');
  else (data.hoi_dap || []).forEach((one, at) => {
    for (const key of ['nhom', 'hoi', 'dap', 'group', 'ask', 'answer']) if (!short(one?.[key], 1500)) bad.push(`hoi_dap câu ${at + 1}: thiếu "${key}" hoặc dài quá 1500 ký tự`);
    for (const key of ['tu', 'find', 'trang']) if (one?.[key] !== undefined && !short(one[key], 200)) bad.push(`hoi_dap câu ${at + 1}: "${key}" phải là chữ, nhiều nhất 200 ký tự`);
  });
  if (Buffer.byteLength(JSON.stringify(data)) > 60000) bad.push('Nặng quá 60 KB, app không tải. Bớt chữ hoặc câu hỏi đi');
  return bad;
}
const point = (key) => { const jwk = crypto.createPublicKey(key).export({ format: 'jwk' }); return `04${Buffer.from(jwk.x, 'base64url').toString('hex')}${Buffer.from(jwk.y, 'base64url').toString('hex')}`; };
function unseal(file, hex) {
  const at = file.indexOf(10), head = file.subarray(0, at).toString(), json = file.subarray(at + 1), raw = Buffer.from(hex, 'hex');
  if (at < 0 || !head.startsWith('iOSVN1 ') || raw.length !== 65) return null;
  const key = crypto.createPublicKey({ format: 'jwk', key: { kty: 'EC', crv: 'P-256', x: raw.subarray(1, 33).toString('base64url'), y: raw.subarray(33).toString('base64url') } });
  return crypto.verify('sha256', json, key, Buffer.from(head.slice(7), 'base64')) ? JSON.parse(json) : null;
}
const stop = (text) => { console.error(text); process.exit(1); };
function load() {
  let data;
  try { data = JSON.parse(fs.readFileSync(SRC, 'utf8')); } catch (error) { stop(`luat.json viết sai: ${error.message}`); }
  const bad = problems(data);
  if (bad.length) stop(`Chưa ký, cần sửa luat.json:\n${bad.map((one) => `  • ${one}`).join('\n')}`);
  return data;
}
const work = {
  ky() {
    const data = load();
    if (!fs.existsSync(KEY)) stop(`Không thấy khoá ở ${KEY}. Khoá này đã tạo lúc làm Zalỏ, chép lại vào đó.`);
    const key = crypto.createPrivateKey(fs.readFileSync(KEY, 'utf8'));
    if (point(key) !== embedded()) stop('Khoá trên máy này không khớp khoá trong app, app sẽ không nhận. Chưa ký.');
    const old = fs.existsSync(OUT) ? unseal(fs.readFileSync(OUT), embedded()) : null;
    if (old && JSON.stringify({ ...old, so: 0 }) === JSON.stringify({ ...data, so: 0 })) return console.log(`Không có gì mới, vẫn là số ${old.so}.`);
    data.so = Math.max(data.so, old ? old.so + 1 : 1);          // app chỉ nhận số lớn hơn số đang có
    const json = Buffer.from(JSON.stringify(data)), file = Buffer.concat([Buffer.from(`iOSVN1 ${crypto.sign('sha256', json, key).toString('base64')}\n`), json]);
    if (!unseal(file, embedded())) stop('Ký xong kiểm lại không đúng. Chưa ghi gì.');
    fs.writeFileSync(SRC, `${JSON.stringify(data, null, 2)}\n`);
    fs.writeFileSync(OUT, file);
    console.log(`Đã ký số ${data.so}. Đưa remote/luat.txt lên nhánh main, máy người dùng tự nhận trong vòng 12 giờ.`);
  },
  'kiem-tra'() {
    const data = load(), made = fs.existsSync(OUT) ? unseal(fs.readFileSync(OUT), embedded()) : null;
    if (!made) stop('luat.json đúng, nhưng luat.txt chưa có hoặc sai chữ ký.');
    if (JSON.stringify(made) !== JSON.stringify(data)) stop('luat.json đã sửa mà chưa ký lại.');
    console.log(`luat.txt đúng chữ ký, số ${made.so}.`);
  },
};
if (require.main === module) { const run = work[process.argv[2]]; if (!run) stop('Dùng: node remote/ky.js ky | kiem-tra'); run(); }
module.exports = { problems };
