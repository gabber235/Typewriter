// Draws the typewriter character of the panel and writes it as one Lottie file.
//
//   bun panel/tools/typewriter_character/character.ts panel/assets/typewriter_character.json
//
// The parts on the timeline and the joints that look at the pointer are what
// panel/lib/shared/ui/components/typewriter_character/character_play.dart plays by name. The panel
// eases every moving layer from one part into the next. It can only do that for how a layer moves,
// turns, scales and fades, so nothing inside a shape may move. Every layer needs a name of its own.
import { readFileSync } from 'node:fs';
import { across, curves, ellipse, file, fill, Key, layer, lin, part, poly, rad, rect, settle, shape, stroke } from './writer';

const G = JSON.parse(readFileSync(new URL('./glyphs.json', import.meta.url), 'utf8'));
const line = (pts: [number, number, number?][]) => poly(pts, false);
const both = (keys: Key[], f: (v: number) => number[]): Key<number[]>[] => keys.map(([t, v, e]) => [t, f(v), e]);

const SAD = 170, LINE = 64, TYPING = 312;
part('idle', 290); part('typing', TYPING); part('success', 200); part('fail', 62); part('sad', SAD); part('poke', 62);

// ---------- timing of a typed line, shared by the carriage, keys, ink and eyes ----------
const letters = 'DKESYAUFQGWJTSRKAEFYDUGQ';
const carriage: Key<number[]>[] = [], jolt: Key[] = [], gaze: Key<number[]>[] = [], feed: Key[] = [], pull: Key[] = [];
const press: Record<string, Key[]> = {}, ink: Key[][] = [[], [], [], []];
for (let l = 0; l < 4; l++) {
  const s = l * LINE;
  for (let k = 0; k < 6; k++) {
    const f = s + k * 8, x = 50 - k * 17;
    carriage.push([f, [x, 0], 'out'], [f + 5, [x - 17, 0], 'hold']);
    jolt.push([f, 0, 'out'], [f + 2, 2.4, 'io'], [f + 7, 0, 'hold']);
    gaze.push([f, [10 - k * 3.4, 6], 'out']);
    (press[letters[l * 6 + k]] ??= [[0, 0, 'hold']]).push([Math.max(1, f - 3), 0, 'in'], [f + 1, 5.5, 'over'], [f + 11, 0, 'hold']);
    ink[l].push([f + 1, (k / 6) * 100, 'out'], [f + 5, ((k + 1) / 6) * 100, 'hold']);
  }
  carriage.push([s + 49, [-52, 0], 'in'], [s + 62, [50, 0], 'hold']);
  pull.push([s + 45, 0, 'io'], [s + 51, 32, 'over'], [s + 63, 0, 'hold']);
  if (l < 3) feed.push([s + 48, -l * 24, 'over'], [s + 60, -(l + 1) * 24, 'hold']);
}
feed.unshift([0, 0, 'hold']);
feed.push([256, -72, 'io'], [262, -60, 'in'], [280, -330, 'hold'], [281, 130, 'out'], [TYPING, 0]);
gaze.push([254, [0, 6], 'io'], [264, [0, -10], 'hold'], [284, [0, -10]], [302, [10, 6]]);

const shake: Key[] = [[0, 0, 'out'], [4, -13], [9, 12], [14, -9], [19, 6], [24, -3], [29, 0, 'hold']];

// ---------- joints ----------
const root = layer('root', null, { at: [350, 580] });
const squash = layer('ground', root, { at: [0, 2], rest: { scale: [100, 11] } });
layer('shadow', squash, {
  scale: { success: [[10, [100, 100], 'out'], [25, [74, 74], 'in'], [39, [105, 105]], [54, [100, 100]]], poke: [[5, [100, 100], 'out'], [15, [90, 90], 'in'], [25, [101, 101]], [34, [100, 100]]] },
}, shape(ellipse(480), fill(rad(0, 0, 240, [0, '#020A1C', 0.55], [0.6, '#020A1C', 0.34], [0.82, '#020A1C', 0.1], [1, '#020A1C', 0]))));
const act = layer('act', root, {
  move: {
    typing: both(jolt, (v) => [0, v]), success: [[0, [0, 0], 'hold'], [10, [0, 0], 'out'], [25, [0, -66], 'in'], [39, [0, 0], 'hold']],
    fail: both(shake, (v) => [v, 0]), poke: [[0, [0, 0], 'hold'], [5, [0, 0], 'out'], [15, [0, -24], 'in'], [25, [0, 0]]],
  },
  turn: { success: [[10, 0, 'out'], [25, -2.6, 'in'], [39, 0]], fail: shake.map(([f, v, e]) => [f, v * 0.14, e] as Key), poke: [[5, 0, 'out'], [15, 2], [27, -0.7], [40, 0]] },
  scale: {
    idle: [[0, [100, 100]], [72, [99.4, 101.6]], [145, [100, 100]], [217, [99.4, 101.6]], [290, [100, 100]]],
    success: [[0, [100, 100]], [10, [109, 84], 'out'], [18, [94, 110]], [30, [99, 103]], [40, [108, 88], 'out'], [48, [98, 104]], [58, [100, 100]]],
    fail: [[0, [100, 100], 'out'], [5, [97, 105]], [24, [99, 102]], [46, [101.2, 96.5]]],
    sad: [[0, [101.2, 96.5]], [85, [100.8, 97.4]], [SAD, [101.2, 96.5]]],
    poke: [[0, [100, 100], 'out'], [5, [108, 86], 'out'], [15, [96, 107]], [27, [102.5, 96]], [38, [99.5, 101.2]], [50, [100, 100]]],
  },
});
// the app moves these four joints with the pointer; each depth moves by its own amount
const lean = layer('lookLean', act);
const carriageLook = layer('lookCarriage', lean);
const flying = layer('flying', root, { at: [0, -330] });

// ---------- letters that jump off the page while typing (behind the paper) ----------
const HUES = ['#0A9BFF', '#00B8A0', '#FFB03B', '#9166EC', '#FF7D9C'];
const glyph = (c: string, size: number, i: number) => shape(curves(G[c], size), fill(HUES[i % 5]));
[...'ae?g&!'].forEach((c, i) => {
  const s = 18 + i * 42, dx = [-150, 140, -178, 168, -138, 158][i], up = -78 - (i % 3) * 18;
  layer(`typed ${c}`, flying, {
    rest: { fade: 0 }, at: [0, 0],
    fade: { typing: [[0, 0, 'hold'], [s, 0, 'out'], [s + 6, 100, 'hold'], [s + 34, 100], [s + 58, 0, 'hold']] },
    move: { typing: [[0, [0, 30], 'hold'], [s, [dx * 0.4, 30], 'out'], [s + 58, [dx, up], 'hold']] },
    turn: { typing: [[s, 0, 'out'], [s + 58, Math.sign(dx) * 28]] },
  }, glyph(c, 38, i));
});

// ---------- letters that burst out on success ----------
const burst = layer('bursting', root, { at: [0, -330] });
[...'T{a!&e}?gR'].forEach((c, i) => {
  const a = ((-168 + (i * 156) / 9) * Math.PI) / 180, R = 225 + (i % 3) * 38, dx = Math.cos(a) * R * 1.12, dy = Math.sin(a) * R * 0.62, s = 20 + (i % 4) * 2;
  layer(`burst ${c}`, burst, {
    rest: { fade: 0 }, fade: { success: [[0, 0, 'hold'], [s, 0, 'lin'], [s + 4, 100, 'hold'], [s + 52, 100], [s + 84, 0, 'hold']] },
    move: { success: [[0, [0, 0], 'hold'], [s, [dx * 0.2, 10], 'out'], [s + 38, [dx * 0.92, dy], 'in'], [s + 96, [dx * 1.04, dy + 64], 'hold']] }, turn: { success: [[s, 0, 'out'], [s + 84, Math.sign(dx) * (40 + (i % 3) * 22)]] },
  }, glyph(c, 46, i));
});

// ---------- carriage and paper ----------
const car = layer('carriage', carriageLook, { move: { typing: carriage } });
const page = layer('page', car, {
  at: [0, -262],
  move: { success: [[0, [0, -262]], [10, [0, -244], 'over'], [34, [0, -346], 'hold'], [160, [0, -346]], [198, [0, -262]]], fail: [[0, [0, -262], 'out'], [6, [2, -278]], [26, [10, -236]]], sad: [10, -236] },
  turn: { idle: [[0, -0.7], [145, 0.9], [290, -0.7]], fail: [[0, 0, 'over'], [12, 11], [40, 8.6]], sad: [[0, 8.6], [85, 9.4], [SAD, 8.6]] },
});
const sheet = layer('sheet', page, { move: { typing: both(feed, (v) => [0, v]) } },
  shape(poly([[-88, -116, 10], [88, -116, 10], [88, 170, 4], [-88, 170, 4]]), fill(lin(-116, 110, [0, '#FFFFFF'], [0.75, '#EAF1FB'], [1, '#B9C8DF'])), stroke('#C3D1E6', 2)),
  shape(poly([[-85, -115, 6], [85, -115, 6], [80, -101, 7], [-80, -101, 7]]), fill('#D3E0F3')));
// the paper ends behind the roller, wherever the carriage is
const window = layer('paper window', car, {}, shape(rect(420, 700, 0, 0, -612), fill('#FFFFFF')));
window.td = 1; sheet.tt = 1;
[[40, 62], [30, 46, 26], [54, 34], [24, 38, 44]].forEach((words, i) => {
  const width = words.reduce((sum, w) => sum + w, 0);
  const full = i === 0 ? 100 : 0;
  let x = -66, before = 0;
  words.forEach((w, j) => {
    // how much of this word shows when a part of the line is typed
    const from = (before / width) * 100, span = (w / width) * 100;
    const typed = (percent: number) => [100 * Math.min(1, Math.max(0, (percent - from) / span)), 100];
    layer(`word ${i} ${j}`, sheet, {
      at: [x, -36 + i * 24], rest: { scale: typed(full) }, scale: {
        typing: both([[0, 0, 'hold'], ...ink[i], [281, 0, 'hold']], typed),
        success: both([[0, full, 'out'], [10, 0, 'hold'], [180, 0], [198, full]], typed),
        ...(i === 1 ? { fail: typed(62), sad: typed(62) } : {}),
      },
    }, shape(line([[0, 0], [w, 0]]), stroke(i === 0 ? '#0A84E0' : '#8D99AE', i === 0 ? 7 : 5.5)));
    x += w + 13; before += w;
  });
});
const POP: Key[] = [[0, 0, 'hold'], ...settle(0, 30, 0, 100, 40, 2)];
const badge = layer('badge', page, {
  at: [0, -52], rest: { scale: [0, 0] }, scale: { success: [...both(POP, (v) => [v, v]), [160, [100, 100], 'in'], [172, [0, 0], 'hold']] }, turn: { success: [[30, -28, 'over'], [48, -5]] },
}, shape(ellipse(86), fill(lin(-43, 43, [0, '#2FE0BE'], [1, '#00A08C']))));
const tick = (name: string, [x, y]: [number, number], [dx, dy]: [number, number], start: number, end: number) =>
  layer(name, badge, {
    at: [x, y], rest: { turn: (Math.atan2(dy, dx) * 180) / Math.PI }, scale: { success: [[0, [0, 100], 'hold'], [start, [0, 100], 'out'], [end, [100, 100], 'hold']] },
  }, shape(line([[0, 0], [Math.hypot(dx, dy), 0]]), stroke('#FFFFFF', 9)));
tick('tick down', [-18, 2], [13, 13], 40, 45); tick('tick up', [-5, 15], [24, -28], 45, 56);
layer('lever', car, {
  at: [-170, -266],
  turn: { typing: pull, success: [[8, 0, 'out'], [16, -20, 'over'], [30, 40], [44, 6], [58, 34], [72, 0]], fail: [[0, 0, 'out'], [8, 28], [44, -32]], sad: -32, poke: [[4, 0, 'out'], [16, 24], [32, -6], [46, 0]] },
}, shape(line([[0, 0], [-20, -20, 14], [-24, -52]]), stroke('#93A3BC', 8), stroke('#E3EBF7', 3)), shape(ellipse(24, 24, -24, -58), fill(rad(-28, -63, 17, [0, '#FFE0A3'], [0.55, '#FFB84D'], [1, '#E88A1A']))));
layer('platen', car, { at: [0, -266] },
  ...[-164, 164].flatMap((x) => [shape(rect(22, 44, 9, x), fill(lin(-22, 22, [0, '#5C6F92'], [0.35, '#33456A'], [1, '#16233F']))), ...[-12, -4, 4, 12].map((y) => shape(line([[x - 6, y], [x + 6, y]]), stroke({ hex: '#000814', alpha: 0.33 }, 2)))]),
  shape(rect(316, 38, 17), fill(lin(-19, 19, [0, '#56688C'], [0.22, '#6F83AA'], [0.45, '#33446A'], [1, '#101B34']))),
  shape(line([[-122, -24], [122, -24]]), stroke('#7E8FAC', 5), stroke('#DCE6F5', 2)),
  ...[-58, 58].map((x) => shape(rect(22, 13, 6, x, -24), fill(lin(-31, -17, [0, '#40547C'], [1, '#16233F'])))));

// ---------- body ----------
const outline: [number, number, number?][] = [[-184, -14, 26], [-184, -74, 34], [-142, -152, 44], [-130, -264, 40], [130, -264, 40], [142, -152, 44], [184, -74, 34], [184, -14, 26]];
layer('body', lean, {},
  ...[-118, 118].map((x) => shape(rect(58, 20, 9, x, -8), fill(lin(-18, 2, [0, '#12305F'], [1, '#2A4A80'])))),
  shape(poly(outline), fill(lin(-264, -14, [0, '#63CCFF'], [0.3, '#1FA4FA'], [0.68, '#0A7BE0'], [1, '#0A4FA8']))),
  shape(poly(outline), fill(across(-184, 184, [0, '#FFFFFF', 0.25], [0.14, '#FFFFFF', 0], [0.8, '#001A44', 0], [1, '#001A44', 0.33]))),
  shape(line([[-124, -216], [-122, -257, 30], [122, -257, 30], [124, -216]]), stroke(across(-124, 124, [0, '#FFFFFF', 0], [0.25, '#FFFFFF', 0.8], [0.7, '#FFFFFF', 0.33], [1, '#FFFFFF', 0]), 4)),
  shape(poly([[-164, -26, 20], [-160, -76, 26], [-126, -144, 20], [126, -144, 20], [160, -76, 26], [164, -26, 20]]), fill(lin(-144, -26, [0, '#06336F'], [1, '#0B4C9C'])), stroke({ hex: '#7FD0FF', alpha: 0.2 }, 3)));

// ---------- keys ----------
const WHITE = lin(-12, 12, [0, '#FFFFFF'], [1, '#DCE8F8']), AMBER = lin(-12, 12, [0, '#FFD68A'], [1, '#FFAE3D']);
const key = (c: string, x: number, y: number, w = 27, amber = false) => {
  const loose = c === '!';
  const top = -58, out = 52;
  if (loose) {
    layer('socket', lean, { at: [x, y], rest: { turn: 42 } }, shape(ellipse(25, 23), fill({ hex: '#04224C', alpha: 0.9 })));
    const coil = line([[0, 4], [10, -5], [-10, -15], [10, -25], [-10, -35], [10, -45], [-10, -55], [0, -66]]);
    layer('spring', lean, {
      at: [x, y], rest: { turn: 42, scale: [100, 0] }, scale: { fail: [[0, [100, 0], 'hold'], [3, [100, 0], 'out'], [9, [100, 100], 'hold']], sad: [100, 100] },
    }, shape(coil, stroke('#5D7196', 8)), shape(coil, stroke('#D5E0F0', 4)));
  }
  const k = layer(`key ${c}`, lean, {
    at: [x, y],
    move: loose ? { fail: both(settle(0, 3, 0, 1, 54), (v) => [x + out * v, y + top * v]), sad: [[0, [x + out, y + top]], [85, [x + out + 5, y + top + 5]], [SAD, [x + out, y + top]]] } : {},
    turn: loose ? { fail: settle(0, 3, 0, 34, 54), sad: [[0, 34], [85, 44], [SAD, 34]] } : {},
  }, shape(rect(w, 25, 12, 0, 5), fill(amber ? '#B56A12' : '#7F9CC4')));
  // a ripple of key strikes answers a poke, and runs along the keys after a success
  const wave = Math.round(6 + ((x + 122) / 244) * 16);
  const hop = (s: number): Key[] => [[0, 0, 'hold'], [s, 0, 'out'], [s + 6, -6], [s + 16, 0, 'hold']];
  layer(`cap ${c}`, k, { move: { ...(press[c] ? { typing: both(press[c], (v) => [0, v]) } : {}), poke: both(hop(wave), (v) => [0, v]), success: both(hop(wave + 48), (v) => [0, v]) } },
    shape(rect(w, 25, 12), fill(amber ? AMBER : WHITE)), ...(G[c] ? [shape(curves(G[c], 15), fill('#1C4B86'))] : []));
};
[...'QWERTYU'].forEach((c, i) => key(c, (i - 3) * 33, -124));
[...'ASDFGHJK'].forEach((c, i) => key(c, (i - 3.5) * 34, -90));
key('Z', -122, -54); key('X', -87, -54); key('space', 0, -54, 132); key('?', 87, -54); key('!', 122, -54, 27, true);

// ---------- face ----------
const visor = layer('lookVisor', lean, {});
layer('visor', visor, { at: [0, -204] },
  shape(rect(212, 96, 44), fill(lin(-48, 48, [0, '#0A5DB4'], [1, '#8ADBFF']))), shape(rect(204, 88, 40), fill(lin(-44, 44, [0, '#050D20'], [0.6, '#0C1D40'], [1, '#16356B']))),
  shape(poly([[-84, -34, 14], [-30, -36, 4], [-52, 6, 4], [-92, 8, 14]]), fill(lin(-36, 8, [0, '#FFFFFF', 0.2], [1, '#FFFFFF', 0.02]))));
const face = layer('lookFace', visor);
const eyes = layer('eyes', face, { at: [0, -207], move: { typing: gaze.map(([f, [x, y], e]) => [f, [x, y - 207], e] as Key<number[]>), success: [[0, [0, -207]], [10, [0, -202]], [24, [0, -215]], [44, [0, -207]]], fail: [[0, [0, -207]], [8, [0, -212]], [40, [0, -202]]], sad: [[0, [0, -202]], [40, [0, -202]], [52, [7, -202], 'hold'], [96, [7, -202]], [108, [-5, -202], 'hold'], [150, [-5, -202]], [SAD, [0, -202]]] } });
const EYE = '#D8F6FF';
const lid = (keys: Key[]) => both(keys, (v) => [100, v]);
const open = { success: [[0, 100, 'lin'], [6, 0, 'hold'], [168, 0, 'lin'], [174, 100, 'hold']] as Key[], fail: [[0, 100, 'hold'], [22, 100, 'lin'], [27, 0, 'hold']] as Key[], sad: 0, poke: [[0, 100, 'lin'], [4, 0, 'hold'], [44, 0, 'lin'], [50, 100, 'hold']] as Key[] };
const happy = { success: [[0, 0, 'hold'], [2, 0, 'lin'], [8, 100, 'hold'], [168, 100, 'lin'], [174, 0, 'hold']] as Key[], poke: [[0, 0, 'lin'], [4, 100, 'hold'], [44, 100, 'lin'], [50, 0, 'hold']] as Key[] };
for (const x of [-37, 37]) {
  const side = x < 0 ? 'left' : 'right';
  layer(`glow ${side}`, eyes, { at: [x, 0] }, shape(ellipse(88, 92), fill(rad(0, 0, 46, [0, '#50C8FF', 0.42], [0.45, '#3AB0FF', 0.17], [1, '#3AB0FF', 0]))));
  layer(`eye ${side}`, eyes, { at: [x, 0], fade: open, scale: { idle: lid([[0, 100, 'hold'], [96, 100, 'in'], [100, 8, 'out'], [109, 100, 'hold'], [222, 100, 'in'], [226, 8], [231, 90, 'in'], [235, 8, 'out'], [244, 100, 'hold']]), typing: lid([[0, 100, 'hold'], [112, 100, 'in'], [116, 8, 'out'], [124, 100, 'hold']]) } },
    shape(rect(25, 37, 12.5), fill(lin(-18, 18, [0, '#FFFFFF'], [1, '#9BE4FF']))));
  const arc = curves([['moveTo', [[-16, 0]]], ['curveTo', [[-9.6, -20], [9.6, -20], [16, 0]]]], 1, 0, 7);
  layer(`happy eye ${side}`, eyes, { at: [x, 0], rest: { fade: 0 }, fade: happy }, shape(arc, stroke({ hex: '#50C8FF', alpha: 0.27 }, 20), stroke(EYE, 8.5)));
  // half an eye under a heavy lid
  const s = Math.sign(x);
  layer(`sad eye ${side}`, eyes, { at: [x, 0], rest: { fade: 0 }, fade: { fail: [[0, 0, 'hold'], [22, 0, 'lin'], [27, 100, 'hold']], sad: 100 }, scale: { sad: lid([[0, 100, 'hold'], [70, 100, 'in'], [74, 10, 'out'], [84, 100, 'hold']]) } },
    shape(poly([[-12, s > 0 ? -9 : 1, 5], [12, s > 0 ? 1 : -9, 5], [12, 16, 11], [-12, 16, 11]]), fill(lin(-9, 16, [0, '#FFFFFF'], [1, '#9BE4FF']))));
}
const gone = { success: [[0, [100, 100]], [10, [0, 0], 'hold'], [168, [0, 0]], [178, [100, 100]]] as Key<number[]>[], fail: [[0, [100, 100]], [6, [0, 0], 'hold']] as Key<number[]>[], sad: [0, 0] };
layer('smile', face, { at: [0, -186], scale: gone }, shape(curves([['moveTo', [[-9, 0]]], ['curveTo', [[-5, 7], [5, 7], [9, 0]]]]), stroke(EYE, 4.5)));
layer('grin', face, { at: [0, -188], rest: { scale: [0, 0] }, scale: { success: [[0, [0, 0], 'hold'], [10, [0, 0], 'over'], [24, [100, 100], 'hold'], [160, [100, 100]], [170, [0, 0], 'hold']] } }, shape(curves([['moveTo', [[-13, 0]]], ['curveTo', [[-11, 17], [11, 17], [13, 0]]], ['closePath', []]]), fill('#FF8FA3'), stroke(EYE, 4)));
layer('frown', face, { at: [0, -178], rest: { scale: [0, 0] }, scale: { fail: [[0, [0, 0], 'hold'], [8, [0, 0], 'over'], [22, [100, 100], 'hold']], sad: [100, 100] } }, shape(curves([['moveTo', [[-11, 0]]], ['curveTo', [[-7, -8], [-2, 3], [2, -3]]], ['curveTo', [[5, -8], [8, -4], [11, 0]]]]), stroke(EYE, 4.5)));
layer('cheeks', face, { at: [0, -184], rest: { fade: 55 }, fade: { success: [[8, 55], [30, 100, 'hold'], [168, 100], [190, 55]], fail: [[0, 55], [30, 15]], sad: 15, poke: [[0, 55], [6, 100, 'hold'], [44, 100], [56, 55]] } },
  ...[-70, 70].map((x) => shape(ellipse(30, 18, x), fill(rad(x, 0, 15, [0, '#FF7D9C', 0.8], [1, '#FF7D9C', 0])))));
layer('sweat', lean, {
  at: [152, -236], rest: { fade: 0 }, fade: { sad: [[0, 0, 'hold'], [14, 0], [24, 100, 'hold'], [70, 100], [86, 0, 'hold']] }, move: { sad: [[0, [152, -236], 'hold'], [24, [152, -236], 'in'], [86, [156, -186], 'hold']] },
}, shape(curves([['moveTo', [[0, -13]]], ['curveTo', [[4, -5], [9, 0], [9, 5]]], ['curveTo', [[9, 16], [-9, 16], [-9, 5]]], ['curveTo', [[-9, 0], [-4, -5], [0, -13]]], ['closePath', []]]), fill(lin(-13, 13, [0, '#D9F5FF'], [1, '#52BDF7']))));

const out = JSON.stringify(file('Typewriter', 700, 640), (_, v) => (typeof v === 'number' ? +v.toFixed(3) : v));
await Bun.write(process.argv[2], out);
console.log(process.argv[2], out.length, 'bytes,', Bun.gzipSync(out).length, 'gzipped');
