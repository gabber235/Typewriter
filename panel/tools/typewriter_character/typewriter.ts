// The typewriter itself, back to front: what it is made of, where that hangs and how it rests. The
// joints whose name starts with `look` follow the pointer; each depth moves by its own amount.
import { readFileSync } from 'node:fs';
import { across, curves, ellipse, fill, layer, lin, poly, rad, rect, seenThrough, shape, stroke } from '../lottie/writer';

const G = JSON.parse(readFileSync(new URL('./glyphs.json', import.meta.url), 'utf8'));
export const line = (pts: [number, number, number?][]) => poly(pts, false);
export const glyph = (c: string, size: number, ...paints: any[]) => shape(curves(G[c], size), ...paints);
export const INK = '#0A84E0', AMBER_BALL = [[0, '#FFE0A3'], [0.55, '#FFB84D'], [1, '#E88A1A']] as [number, string][];
export const HUES = ['#0A9BFF', '#00B8A0', '#FFB03B', '#9166EC', '#FF7D9C'];

export const root = layer('root', null, { at: [350, 580] });
layer('shadow', layer('ground', root, { at: [0, 2], scale: [100, 11] }), {},
  shape(ellipse(480), fill(rad(0, 0, 240, [0, '#020A1C', 0.55], [0.6, '#020A1C', 0.34], [0.82, '#020A1C', 0.1], [1, '#020A1C', 0]))));

// ---------- its cable, which comes out behind it ----------
/** How long the cable is with the plug in the wall. */
export const CABLE = 150;
const hanging = curves([['moveTo', [[0, 0]]], ['lineTo', [[44, 0]]], ['curveTo', [[84, 0], [84, 30], [110, 22]]], ['curveTo', [[130, 16], [130, 0], [CABLE, 0]]]]);
const hidden = { scale: [0, 0] };
layer('cable', root, { at: [104, -42], scale: [0, 100] }, shape(hanging, stroke('#33456A', 14)), shape(hanging, stroke('#7E8FAC', 6)));
// it starts at its tail behind the body, where the cable without any length ends too, so they never part
layer('plug', root, { at: [104, -42], ...hidden },
  ...[-12, 12].map((y) => shape(line([[32, y], [56, y]]), stroke('#7C8DAA', 9), stroke('#EAF1FB', 4))),
  shape(poly([[-2, -11, 6], [16, -25, 9], [38, -25, 7], [38, 25, 7], [16, 25, 9], [-2, 11, 6]]), fill(lin(-25, 25, [0, '#FFD68A'], [0.5, '#FFB84D'], [1, '#E88A1A']))),
  shape(line([[20, -17], [32, -17]]), stroke({ hex: '#FFFFFF', alpha: 0.5 }, 4)));
// the pins go in behind it
layer('wall', root, { at: [318, -42], ...hidden },
  shape(rect(46, 92, 13), fill(lin(-46, 46, [0, '#FFFFFF'], [1, '#C3D1E6']))), shape(rect(12, 62, 5, -16), fill(lin(-31, 31, [0, '#6F83AA'], [1, '#33446A']))),
  ...[-12, 12].map((y) => shape(rect(9, 15, 4, -18, y), fill('#0B1530'))));

export const body = layer('body', root);
export const lean = layer('lookLean', body);
const carriageLook = layer('lookCarriage', lean);

// ---------- letters that jump off the page while typing, and burst out of it (behind the paper) ----------
export const TYPED = [...'ae?g&!'], BURST = [...'T{a!&e}?gR'];
const flying = layer('flying', root, { at: [0, -330] });
TYPED.forEach((c, i) => layer(`typed ${c}`, flying, { fade: 0 }, glyph(c, 38, fill(HUES[i % 5]))));
BURST.forEach((c, i) => layer(`burst ${c}`, flying, { fade: 0 }, glyph(c, 46, fill(HUES[i % 5]))));

// ---------- carriage and paper ----------
const car = layer('carriage', carriageLook);
export const page = layer('page', car, { at: [0, -262] });
/** A page that ends this far down, to draw in more than one place. */
const paper = (bottom: number, corner: number) => [
  shape(poly([[-88, -116, 10], [88, -116, 10], [88, bottom, corner], [-88, bottom, corner]]), fill(lin(-116, 110, [0, '#FFFFFF'], [0.75, '#EAF1FB'], [1, '#B9C8DF'])), stroke('#C3D1E6', 2)),
  shape(poly([[-85, -115, 6], [85, -115, 6], [80, -101, 7], [-80, -101, 7]]), fill('#D3E0F3'))];
const sheet = layer('sheet', page, {}, ...paper(170, 4));
// the paper ends behind the roller, wherever the carriage is
seenThrough(sheet, layer('paper window', car, {}, shape(rect(420, 700, 0, 0, -612), fill('#FFFFFF'))));
layer('marker', sheet, { at: [-72, -12], scale: [0, 100] }, shape(rect(150, 18, 5, 75, 0), fill({ hex: '#FFC45E', alpha: 0.65 })));
const WORDS = [[40, 62], [30, 46, 26], [54, 34], [24, 38, 44]];
const word = (w: number, i: number, x = 0, y = 0) => shape(line([[x, y], [x + w, y]]), stroke(i === 0 ? INK : '#8D99AE', i === 0 ? 7 : 5.5));
/** Where each word starts on the page, how long it is and in which line. */
export const PLACED = WORDS.flatMap((words, line) => words.map((w, j) => ({ x: -66 + words.slice(0, j).reduce((sum, v) => sum + v + 13, 0), y: -36 + line * 24, w, line })));
/** The whole page with all its words, to take over from the real one when that leaves the roller. */
export const WRITTEN = [...paper(94, 3), ...PLACED.map(({ x, y, w, line }) => word(w, line, x, y))];
/** The words of each line, with where they start and end in shares of their line. */
export const LINES = WORDS.map((words, i) => {
  const width = words.reduce((sum, w) => sum + w, 0);
  let x = -66, before = 0;
  return words.map((w, j) => {
    const name = `word ${i} ${j}`;
    layer(name, sheet, { at: [x, -36 + i * 24], scale: [0, 100] }, word(w, i));
    x += w + 13; before += w;
    return { name, from: (before - w) / width, to: before / width };
  });
});
// drawn on the page in the ink of the typed lines, as with a thick pen
const done = layer('done', page, { at: [2, -32] });
for (const [name, [x, y], [dx, dy]] of [['tick down', [-36, 2], [25, 26]], ['tick up', [-11, 28], [50, -58]]] as [string, [number, number], [number, number]][])
  layer(name, done, { at: [x, y], turn: (Math.atan2(dy, dx) * 180) / Math.PI, fade: 0, scale: [0, 100] }, shape(line([[0, 0], [Math.hypot(dx, dy), 0]]), stroke(INK, 15)));

layer('lever', car, { at: [-170, -266] },
  shape(line([[0, 0], [-20, -20, 14], [-24, -52]]), stroke('#93A3BC', 8), stroke('#E3EBF7', 3)), shape(ellipse(24, 24, -24, -58), fill(rad(-28, -63, 17, ...AMBER_BALL))));
layer('platen', car, { at: [0, -266] },
  ...[-164, 164].flatMap((x) => [shape(rect(22, 44, 9, x), fill(lin(-22, 22, [0, '#5C6F92'], [0.35, '#33456A'], [1, '#16233F']))), ...[-12, -4, 4, 12].map((y) => shape(line([[x - 6, y], [x + 6, y]]), stroke({ hex: '#000814', alpha: 0.33 }, 2)))]),
  shape(rect(316, 38, 17), fill(lin(-19, 19, [0, '#56688C'], [0.22, '#6F83AA'], [0.45, '#33446A'], [1, '#101B34']))),
  shape(line([[-122, -24], [122, -24]]), stroke('#7E8FAC', 5), stroke('#DCE6F5', 2)),
  ...[-58, 58].map((x) => shape(rect(22, 13, 6, x, -24), fill(lin(-31, -17, [0, '#40547C'], [1, '#16233F'])))));

// ---------- housing ----------
/** The hollow that the keys lie in. */
export const WELL: [number, number, number][] = [[-164, -26, 20], [-160, -76, 26], [-126, -144, 20], [126, -144, 20], [160, -76, 26], [164, -26, 20]];
const outline: [number, number, number?][] = [[-184, -14, 26], [-184, -74, 34], [-142, -152, 44], [-130, -264, 40], [130, -264, 40], [142, -152, 44], [184, -74, 34], [184, -14, 26]];
layer('housing', lean, {},
  ...[-118, 118].map((x) => shape(rect(58, 20, 9, x, -8), fill(lin(-18, 2, [0, '#12305F'], [1, '#2A4A80'])))),
  shape(poly(outline), fill(lin(-264, -14, [0, '#63CCFF'], [0.3, '#1FA4FA'], [0.68, '#0A7BE0'], [1, '#0A4FA8']))),
  shape(poly(outline), fill(across(-184, 184, [0, '#FFFFFF', 0.25], [0.14, '#FFFFFF', 0], [0.8, '#001A44', 0], [1, '#001A44', 0.33]))),
  shape(line([[-124, -216], [-122, -257, 30], [122, -257, 30], [124, -216]]), stroke(across(-124, 124, [0, '#FFFFFF', 0], [0.25, '#FFFFFF', 0.8], [0.7, '#FFFFFF', 0.33], [1, '#FFFFFF', 0]), 4)),
  shape(poly(WELL), fill(lin(-144, -26, [0, '#06336F'], [1, '#0B4C9C'])), stroke({ hex: '#7FD0FF', alpha: 0.2 }, 3)));

// ---------- face ----------
const visor = layer('lookVisor', lean);
layer('visor', visor, { at: [0, -204] },
  shape(rect(212, 96, 44), fill(lin(-48, 48, [0, '#0A5DB4'], [1, '#8ADBFF']))), shape(rect(204, 88, 40), fill(lin(-44, 44, [0, '#050D20'], [0.6, '#0C1D40'], [1, '#16356B']))),
  shape(poly([[-84, -34, 14], [-30, -36, 4], [-52, 6, 4], [-92, 8, 14]]), fill(lin(-36, 8, [0, '#FFFFFF', 0.2], [1, '#FFFFFF', 0.02]))));
const face = layer('lookFace', visor), EYE = '#D8F6FF';
const eyes = layer('eyes', face, { at: [0, -207] });
const bow = (h: number) => curves([['moveTo', [[-16, 0]]], ['curveTo', [[-9.6, -h], [9.6, -h], [16, 0]]]], 1, 0, h * 0.35);
const pair: [string, number, number][] = [['left', -37, -1], ['right', 37, 1]];
const light = lin(-18, 18, [0, '#FFFFFF'], [1, '#9BE4FF']);
/** The shapes an eye can have. Only `eye` shows at rest. */
export const EYES = ['eye', 'happy eye', 'sad eye', 'closed eye', 'flat eye'] as const;
export const SIDES = ['left', 'right'] as const;
for (const [side, x, s] of pair) {
  layer(`glow ${side}`, eyes, { at: [x, 0] }, shape(ellipse(88, 92), fill(rad(0, 0, 46, [0, '#50C8FF', 0.42], [0.45, '#3AB0FF', 0.17], [1, '#3AB0FF', 0]))));
  layer(`eye ${side}`, eyes, { at: [x, 0] }, shape(rect(25, 37, 12.5), fill(light)));
  layer(`happy eye ${side}`, eyes, { at: [x, 0], fade: 0 }, shape(bow(20), stroke({ hex: '#50C8FF', alpha: 0.27 }, 20), stroke(EYE, 8.5)));
  // half an eye under a heavy lid
  layer(`sad eye ${side}`, eyes, { at: [x, 0], fade: 0 },
    shape(poly([[-12, s > 0 ? -9 : 1, 5], [12, s > 0 ? 1 : -9, 5], [12, 16, 11], [-12, 16, 11]]), fill(lin(-9, 16, [0, '#FFFFFF'], [1, '#9BE4FF']))));
  layer(`closed eye ${side}`, eyes, { at: [x, 4], fade: 0 }, shape(bow(-15), stroke(EYE, 7)));
  layer(`flat eye ${side}`, eyes, { at: [x, 4], fade: 0 }, shape(line([[-13, 0], [13, 0]]), stroke(EYE, 8)));
  layer(`brow ${side}`, eyes, { at: [x, -28], fade: 0 }, shape(line([[-12, 0], [12, 0]]), stroke(EYE, 5.5)));
}
/** The shapes its mouth can have. Only `smile` shows at rest. */
export const MOUTHS = ['smile', 'grin', 'frown', 'oh', 'flat mouth', 'sad mouth'] as const;
const small = [0, 0], mouths = layer('mouths', face);
layer('smile', mouths, { at: [0, -186] }, shape(curves([['moveTo', [[-9, 0]]], ['curveTo', [[-5, 7], [5, 7], [9, 0]]]]), stroke(EYE, 4.5)));
layer('grin', mouths, { at: [0, -188], scale: small }, shape(curves([['moveTo', [[-13, 0]]], ['curveTo', [[-11, 17], [11, 17], [13, 0]]], ['closePath', []]]), fill('#FF8FA3'), stroke(EYE, 4)));
layer('frown', mouths, { at: [0, -178], scale: small }, shape(curves([['moveTo', [[-11, 0]]], ['curveTo', [[-7, -8], [-2, 3], [2, -3]]], ['curveTo', [[5, -8], [8, -4], [11, 0]]]]), stroke(EYE, 4.5)));
layer('oh', mouths, { at: [0, -178], scale: small }, shape(ellipse(15, 17), fill('#FF8FA3'), stroke(EYE, 4)));
layer('flat mouth', mouths, { at: [0, -181], scale: small }, shape(line([[-9, 0], [9, 0]]), stroke(EYE, 4.5)));
layer('sad mouth', mouths, { at: [0, -177], scale: small }, shape(curves([['moveTo', [[-10, 0]]], ['curveTo', [[-5, -8], [5, -8], [10, 0]]]]), stroke(EYE, 4.5)));
layer('cheeks', face, { at: [0, -184], fade: 55 },
  ...[-70, 70].map((x) => shape(ellipse(30, 18, x), fill(rad(x, 0, 15, [0, '#FF7D9C', 0.8], [1, '#FF7D9C', 0])))));
// the screen going dark
layer('dark', visor, { at: [0, -204], fade: 0 }, shape(rect(204, 88, 40), fill('#040A18')));
layer('sweat', lean, { at: [152, -236], fade: 0 },
  shape(curves([['moveTo', [[0, -13]]], ['curveTo', [[4, -5], [9, 0], [9, 5]]], ['curveTo', [[9, 16], [-9, 16], [-9, 5]]], ['curveTo', [[-9, 0], [-4, -5], [0, -13]]], ['closePath', []]]), fill(lin(-13, 13, [0, '#D9F5FF'], [1, '#52BDF7']))));

// ---------- keys, in front of the face because two of them can cover its eyes ----------
const WHITE = lin(-12, 12, [0, '#FFFFFF'], [1, '#DCE8F8']), AMBER = lin(-12, 12, [0, '#FFD68A'], [1, '#FFAE3D']);
/** Each key with how far from the left it is. */
export const KEYS: { name: string; x: number }[] = [];
/** Keys that can come off, with how far they get from their place. What they hang on goes along. */
export const LOOSE = { S: [45, -118], H: [-11, -118], '!': [44, -49] } as const;
for (const [c, [x, y]] of [['S', [-85, -90]], ['H', [51, -90]], ['!', [122, -54]]] as [keyof typeof LOOSE, [number, number]][]) {
  const [dx, dy] = LOOSE[c], long = Math.hypot(dx, dy), turn = (Math.atan2(dx, -dy) * 180) / Math.PI;
  layer(`socket ${c}`, lean, { at: [x, y], turn }, shape(ellipse(25, 23), fill({ hex: '#04224C', alpha: 0.9 })));
  // one of them jumps out on a spring, the others are held up by arms like the lever
  const coil = line([[0, 4], [10, -5], [-10, -15], [10, -25], [-10, -35], [10, -45], [-10, -55], [0, -long]]), out = x < 0 ? -26 : 26;
  const arm = curves([['moveTo', [[0, 4]]], ['curveTo', [[out, -long * 0.3], [out, -long * 0.62], [0, -long]]]]);
  layer(`spring ${c}`, lean, { at: [x, y], turn, scale: [100, 0] }, ...(c === '!' ? [shape(coil, stroke('#5D7196', 8)), shape(coil, stroke('#D5E0F0', 4))] : [shape(arm, stroke('#6F83AA', 12)), shape(arm, stroke('#E3EBF7', 5))]));
}
const key = (c: string, x: number, y: number, w = 27, amber = false) => {
  const k = layer(`key ${c}`, lean, { at: [x, y] }, shape(rect(w, 25, 12, 0, 5), fill(amber ? '#B56A12' : '#7F9CC4')));
  layer(`cap ${c}`, k, {}, shape(rect(w, 25, 12), fill(amber ? AMBER : WHITE)), ...(G[c] ? [glyph(c, 15, fill('#1C4B86'))] : []));
  KEYS.push({ name: `cap ${c}`, x });
};
[...'QWERTYU'].forEach((c, i) => key(c, (i - 3) * 33, -124));
[...'ASDFGHJK'].forEach((c, i) => key(c, (i - 3.5) * 34, -90));
key('Z', -122, -54); key('X', -87, -54); key('space', 0, -54, 132); key('?', 87, -54); key('!', 122, -54, 27, true);
