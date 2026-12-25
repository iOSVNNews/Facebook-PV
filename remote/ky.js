#!/usr/bin/env node
'use strict';
// Kiểm và ký luat.json để app tự nhận. Chạy trên máy của bạn, cần Node 18 trở lên.
//   node remote/ky.js ky         sau mỗi lần sửa luat.json
//   node remote/ky.js kiem-tra   chỉ kiểm, không ghi gì
// Dùng chung khoá với Zalỏ: ~/.iosvn/zalo-remote.pem. Khoá này không gửi cho ai, không đưa lên GitHub.
const fs = require('node:fs'), os = require('node:os'), path = require('node:path'), crypto = require('node:crypto');
const SRC = path.join(__dirname, 'luat.json'), OUT = path.join(__dirname, 'luat.txt');
const CODE = path.join(__dirname, '..', 'src', 'Features', 'Feed', 'FBPFeedRules.m');
const KEY = process.env.IOSVN_KEY || path.join(os.homedir(), '.iosvn', 'zalo-remote.pem');
const embedded = () => process.env.IOSVN_PUB || (/#define FBP_RULES_KEY @"([0-9a-f]{130})"/.exec(fs.readFileSync(CODE, 'utf8')) || [])[1] || '';

function problems(data) {
  const bad = [];
  if (!data || typeof data !== 'object' || Array.isArray(data)) return ['Không phải một đối tượng JSON'];
  for (const key of Object.keys(data)) if (!['app', 'so', 'quang_cao', 'goi_y'].includes(key)) bad.push(`Mục lạ "${key}", app không đọc`);
  if (data.app !== 'facebook') bad.push('"app" phải là "facebook"');
  if (!Number.isSafeInteger(data.so) || data.so < 1) bad.push('"so" phải là số nguyên từ 1');
  for (const group of ['quang_cao', 'goi_y']) for (const [key, shape] of [['loai', /^[A-Z][A-Z0-9_]{3,59}$/], ['lop', /^FBMem[A-Za-z0-9_]{4,80}FeedUnit$/]]) {
    const list = data[group]?.[key];
    if (list === undefined) continue;
    if (!Array.isArray(list) || list.length > 60) { bad.push(`${group}.${key} phải là danh sách, nhiều nhất 60 tên`); continue; }
    for (const one of list) if (typeof one !== 'string' || !shape.test(one) || one === 'ORGANIC') bad.push(`${group}.${key}: "${one}" không dùng được${one === 'ORGANIC' ? ', đó là bài thường' : ''}`);
  }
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
