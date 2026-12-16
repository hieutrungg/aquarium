// Chuyển bản vẽ pixel viết tay (.px) thành PNG. Không sinh hình — chỉ tô đúng các pixel được ghi trong file.
//
// Cú pháp file .px:
//   SIZE <w> <h>
//   C <char> #RRGGBB          khai báo màu cho 1 ký tự
//   G <x> <y>                 bắt đầu khối lưới đặc; các dòng tiếp theo là hàng pixel, kết thúc bằng END
//   P <x>,<y>:<pattern> ...   đặt chuỗi pixel theo hàng ngang tại (x,y); '.' = bỏ qua
//   V <x> <y0> <y1> <pattern> lặp pattern trên mỗi hàng y0..y1 (nét dọc)
//   R <x> <y> <w> <h> <c>     hình chữ nhật đặc
//   O <cx> <cy> <rx> <ry> <c> hình elip đặc
//   L <x0> <y0> <x1> <y1> <c> đường thẳng 1px
//   # ...                     chú thích
// Usage: node pixelgrid/index.mjs <in.px> <out.png>
import fs from 'node:fs';
import { PNG } from 'pngjs';

const [, , inPath, outPath] = process.argv;
if (!inPath || !outPath) {
  console.error('Usage: node pixelgrid/index.mjs <in.px> <out.png>');
  process.exit(1);
}

const lines = fs.readFileSync(inPath, 'utf8').split(/\r?\n/);
const colors = new Map();
let png = null;
let grid = null;
const errors = [];

const hex = (h) => [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16));
const put = (x, y, ch, ln, clip = false) => {
  if (ch === '.') return;
  if (clip && (x < 0 || y < 0 || x >= png.width || y >= png.height)) return; // shapes clip to the canvas
  if (!colors.has(ch)) return errors.push(`line ${ln}: unknown color '${ch}'`);
  if (x < 0 || y < 0 || x >= png.width || y >= png.height) return errors.push(`line ${ln}: (${x},${y}) out of bounds`);
  const [r, g, b] = colors.get(ch);
  const i = (y * png.width + x) * 4;
  png.data[i] = r; png.data[i + 1] = g; png.data[i + 2] = b; png.data[i + 3] = 255;
};
const row = (x, y, pattern, ln) => [...pattern].forEach((ch, i) => put(x + i, y, ch, ln));

lines.forEach((raw, idx) => {
  const ln = idx + 1;
  const line = raw.trim();
  if (grid) {
    if (line === 'END') { grid = null; return; }
    row(grid.x, grid.y++, line, ln);
    return;
  }
  if (!line || line.startsWith('#')) return;
  const [cmd, ...args] = line.split(/\s+/);
  if (cmd === 'SIZE') {
    png = new PNG({ width: +args[0], height: +args[1] });
    png.data.fill(0);
  } else if (cmd === 'C') {
    colors.set(args[0], hex(args[1]));
  } else if (cmd === 'G') {
    grid = { x: +args[0], y: +args[1] };
  } else if (cmd === 'P') {
    for (const item of args) {
      const m = item.match(/^(-?\d+),(-?\d+):(.+)$/);
      if (!m) { errors.push(`line ${ln}: bad P item '${item}'`); continue; }
      row(+m[1], +m[2], m[3], ln);
    }
  } else if (cmd === 'V') {
    const [x, y0, y1, pattern] = args;
    for (let y = +y0; y <= +y1; y++) row(+x, y, pattern, ln);
  } else if (cmd === 'R') {
    // Filled rectangle: R x y w h c
    const [x, y, w, h, ch] = args;
    for (let j = 0; j < +h; j++) for (let i = 0; i < +w; i++) put(+x + i, +y + j, ch, ln, true);
  } else if (cmd === 'O') {
    // Filled ellipse: O cx cy rx ry c (pixel centres inside the ellipse)
    const [cx, cy, rx, ry, ch] = args.map((v, i) => (i < 4 ? +v : v));
    for (let y = Math.ceil(cy - ry); y <= Math.floor(cy + ry); y++)
      for (let x = Math.ceil(cx - rx); x <= Math.floor(cx + rx); x++)
        if (((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 <= 1) put(x, y, ch, ln, true);
  } else if (cmd === 'Q') {
    // Filled triangle: Q x0 y0 x1 y1 x2 y2 c (pixel centres inside, edge-function test)
    const [ax, ay, bx, by, cx, cy] = args.slice(0, 6).map(Number);
    const ch = args[6];
    const edge = (px, py, x0, y0, x1, y1) => (x1 - x0) * (py - y0) - (y1 - y0) * (px - x0);
    for (let y = Math.min(ay, by, cy); y <= Math.max(ay, by, cy); y++)
      for (let x = Math.min(ax, bx, cx); x <= Math.max(ax, bx, cx); x++) {
        const e = [edge(x, y, ax, ay, bx, by), edge(x, y, bx, by, cx, cy), edge(x, y, cx, cy, ax, ay)];
        if (e.every((v) => v >= 0) || e.every((v) => v <= 0)) put(x, y, ch, ln, true);
      }
  } else if (cmd === 'T') {
    // Thick shaded line: T x0 y0 x1 y1 width top mid bottom (stacked 1px lines, light on top)
    const [x0, y0, x1, y1, w] = args.slice(0, 5).map(Number);
    const [top, mid, bottom] = args.slice(5);
    for (let k = 0; k < w; k++) drawLine(x0, y0 + k, x1, y1 + k, k === 0 ? top : k === w - 1 ? bottom : mid, ln);
  } else if (cmd === 'L') {
    // 1px line (Bresenham): L x0 y0 x1 y1 c
    const [x0, y0, x1, y1] = args.slice(0, 4).map(Number);
    drawLine(x0, y0, x1, y1, args[4], ln);
  } else {
    errors.push(`line ${ln}: unknown command '${cmd}'`);
  }
});

function drawLine(x0, y0, x1, y1, ch, ln) {
  // Bresenham; hoisted, so the command loop above can use it.
  const dx = Math.abs(x1 - x0), dy = -Math.abs(y1 - y0), sx = x0 < x1 ? 1 : -1, sy = y0 < y1 ? 1 : -1;
  let err = dx + dy;
  for (;;) {
    put(x0, y0, ch, ln, true);
    if (x0 === x1 && y0 === y1) break;
    const e2 = 2 * err;
    if (e2 >= dy) { err += dy; x0 += sx; }
    if (e2 <= dx) { err += dx; y0 += sy; }
  }
}

if (errors.length) {
  console.error(errors.slice(0, 20).join('\n'));
  process.exit(2);
}
fs.writeFileSync(outPath, PNG.sync.write(png));
console.log(`wrote ${outPath} ${png.width}x${png.height}`);
