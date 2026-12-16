// Precompress the Godot web build in dist/ (wasm ~39 MB → ~9 MB brotli) so static hosts that
// serve .br/.gz siblings (nginx gzip_static/brotli_static, Netlify, Caddy, Express static-gzip)
// never compress it on the fly. Runs after `vite build`.
import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';

const dir = path.resolve(import.meta.dirname, '../dist/aquarium');
if (!fs.existsSync(dir)) {
  console.log('compress-aquarium: no dist/aquarium, skipped');
  process.exit(0);
}
for (const name of fs.readdirSync(dir)) {
  if (!/\.(wasm|pck|js|html)$/.test(name)) continue;
  const file = path.join(dir, name);
  const data = fs.readFileSync(file);
  const br = zlib.brotliCompressSync(data, { params: {
    [zlib.constants.BROTLI_PARAM_QUALITY]: 9, [zlib.constants.BROTLI_PARAM_SIZE_HINT]: data.length } });
  const gz = zlib.gzipSync(data, { level: 9 });
  fs.writeFileSync(`${file}.br`, br);
  fs.writeFileSync(`${file}.gz`, gz);
  // Self-check: the brotli copy must round-trip.
  if (!zlib.brotliDecompressSync(br).equals(data)) throw new Error(`brotli mismatch: ${name}`);
  const mb = (n) => (n / 1048576).toFixed(1);
  console.log(`${name}: ${mb(data.length)} MB → br ${mb(br.length)} MB, gz ${mb(gz.length)} MB`);
}
