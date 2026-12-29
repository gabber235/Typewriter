// Puts the pictures of the sign in stories next to each other in one file, so the panel loads one.
//
//   bun panel/tools/story_textures/pack.ts
//
// It takes every picture of the folders next to it as it is, and writes them to
// panel/assets/story_textures/pictures.png. Where each of them is goes into
// panel/lib/features/auth/presentation/story/world/picture_places.dart, under the name of its file.
// README.md tells where the pictures come from and what their license asks for.
import { readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { basename, join } from 'node:path';
import { crc32, deflateSync, inflateSync } from 'node:zlib';

const HERE = import.meta.dir;
const PANEL = join(HERE, '../..');
const WIDE = 256;

type Picture = { name: string; wide: number; high: number; pixels: Uint8Array };

/** Reads a PNG that is not interlaced, with a palette, RGB or RGBA. */
function read(path: string): Picture {
  const file = readFileSync(path);
  const data: Buffer[] = [];
  let [wide, high, bits, kind] = [0, 0, 0, 0];
  let palette: Buffer | undefined;
  let clear: Buffer | undefined;
  for (let at = 8; at < file.length; ) {
    const long = file.readUInt32BE(at);
    const type = file.toString('latin1', at + 4, at + 8);
    const body = file.subarray(at + 8, at + 8 + long);
    if (type === 'IHDR') {
      [wide, high, bits, kind] = [body.readUInt32BE(0), body.readUInt32BE(4), body[8], body[9]];
      if (body[12] !== 0 || (bits !== 8 && kind !== 3)) throw new Error(`${path} is a kind of PNG this does not read`);
    }
    if (type === 'PLTE') palette = body;
    if (type === 'tRNS') clear = body;
    if (type === 'IDAT') data.push(body);
    at += long + 12;
  }
  const parts = { 2: 3, 3: 1, 6: 4 }[kind];
  if (!parts) throw new Error(`${path} has a kind of color this does not read`);
  const raw = inflateSync(Buffer.concat(data));
  const row = Math.ceil((wide * parts * bits) / 8);
  const step = Math.max(1, (parts * bits) / 8);
  const pixels = new Uint8Array(wide * high * 4);
  let above = new Uint8Array(row);
  for (let y = 0; y < high; y++) {
    const from = y * (row + 1);
    const line = Uint8Array.from(raw.subarray(from + 1, from + 1 + row));
    for (let i = 0; i < row; i++) {
      const [a, b, c] = [line[i - step] ?? 0, above[i], above[i - step] ?? 0];
      const p = a + b - c;
      const [pa, pb, pc] = [Math.abs(p - a), Math.abs(p - b), Math.abs(p - c)];
      line[i] += [0, a, b, (a + b) >> 1, pa <= pb && pa <= pc ? a : pb <= pc ? b : c][raw[from]];
    }
    for (let x = 0; x < wide; x++) {
      const to = (y * wide + x) * 4;
      if (palette) {
        const index = (line[(x * bits) >> 3] >> (8 - bits - ((x * bits) & 7))) & ((1 << bits) - 1);
        pixels.set([...palette.subarray(index * 3, index * 3 + 3), clear?.[index] ?? 255], to);
      } else {
        pixels.set([...line.subarray(x * parts, x * parts + 3), parts === 4 ? line[x * 4 + 3] : 255], to);
      }
    }
    above = line;
  }
  return { name: basename(path, '.png'), wide, high, pixels };
}

function write(path: string, wide: number, high: number, pixels: Uint8Array) {
  const chunk = (type: string, body: Uint8Array) => {
    const all = Buffer.concat([Buffer.alloc(4), Buffer.from(type, 'latin1'), body, Buffer.alloc(4)]);
    all.writeUInt32BE(body.length, 0);
    all.writeUInt32BE(crc32(all.subarray(4, -4)), all.length - 4);
    return all;
  };
  const head = Buffer.from([0, 0, 0, 0, 0, 0, 0, 0, 8, 6, 0, 0, 0]);
  head.writeUInt32BE(wide, 0);
  head.writeUInt32BE(high, 4);
  const rows = Array.from({ length: high }, (_, y) => [Buffer.from([0]), pixels.subarray(y * wide * 4, (y + 1) * wide * 4)]);
  const signature = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  const body = deflateSync(Buffer.concat(rows.flat()), { level: 9 });
  writeFileSync(path, Buffer.concat([signature, chunk('IHDR', head), chunk('IDAT', body), chunk('IEND', new Uint8Array())]));
}

const pictures = readdirSync(HERE, { recursive: true, encoding: 'utf8' })
  .filter(path => path.endsWith('.png'))
  .map(path => read(join(HERE, path)))
  .sort((a, b) => b.high - a.high || b.wide - a.wide || (a.name < b.name ? -1 : 1));

const places: string[] = [];
let [x, y, row] = [0, 0, 0];
const spots = pictures.map(({ name, wide, high }) => {
  if (x + wide > WIDE) [x, y, row] = [0, y + row, 0];
  const spot = { x, y };
  places.push(`  "${name}": (${x}, ${y}, ${wide}, ${high}),`);
  x += wide;
  row = Math.max(row, high);
  return spot;
});
const high = y + row;
const sheet = new Uint8Array(WIDE * high * 4);
for (const [i, picture] of pictures.entries()) {
  for (let line = 0; line < picture.high; line++) {
    const from = line * picture.wide * 4;
    sheet.set(picture.pixels.subarray(from, from + picture.wide * 4), ((spots[i].y + line) * WIDE + spots[i].x) * 4);
  }
}
write(join(PANEL, 'assets/story_textures/pictures.png'), WIDE, high, sheet);
writeFileSync(
  join(PANEL, 'lib/features/auth/presentation/story/world/picture_places.dart'),
  `part of "../story.dart";

// Written by panel/tools/story_textures/pack.ts.

/// Where each picture is in the file with all of them, and how wide and high it
/// is.
const _picturePlaces = {
${places.sort().join('\n')}
};
`,
);
console.log(`${pictures.length} pictures in ${WIDE} by ${high}`);
