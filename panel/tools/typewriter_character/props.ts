// What the typewriter is seen with. At rest a prop has no size, so it grows into view and shrinks out of
// it together with everything that hangs from it, which fading would not do. A prop that stands on the
// ground or floats hangs from the root; what it wears hangs from its body.
import { body, glyph, HUES, lean, line, page, root, WELL, WRITTEN } from './typewriter';
import { across, curves, ellipse, fill, layer, lin, poly, rad, rect, seenThrough, shape, stroke } from '../lottie/writer';

const away = { scale: [0, 0] };
const AMBER = (from: number, to: number) => lin(from, to, [0, '#FFD68A'], [0.5, '#FFB84D'], [1, '#E88A1A']);
const PAPER = (from: number, to: number) => lin(from, to, [0, '#FFFFFF'], [1, '#D3E0F3']);
const STEEL = (from: number, to: number) => lin(from, to, [0, '#F1F6FD'], [0.5, '#B4C2D9'], [1, '#7C8DAA']);
const NAVY = (from: number, to: number) => lin(from, to, [0, '#40547C'], [1, '#16233F']);
const onGround = (width: number, y = 6) => shape(ellipse(width, 15, 0, y), fill(rad(0, y, width / 2, [0, '#020A1C', 0.5], [0.7, '#020A1C', 0.28], [1, '#020A1C', 0])));
const EDGE = '#A9BBD6', DARK = '#16233F';

const sparkle = (r: number) => poly(Array.from({ length: 8 }, (_, i) => { const a = (i * Math.PI) / 4, d = i % 2 ? r * 0.36 : r; return [Math.cos(a) * d, Math.sin(a) * d, i % 2 ? 0 : 3]; }));

// ---------- floats around its head ----------
// what it thinks is on a screen like that of its face
const puffy = (d: number) => [ellipse(84 + d, 74 + d, -46, 4), ellipse(100 + d, 92 + d, 6, -12), ellipse(78 + d, 68 + d, 56, 6), rect(180 + d, 46 + d, 23 + d / 2, 4, 18)];
const RIM = lin(-60, 44, [0, '#0A5DB4'], [1, '#8ADBFF']), SCREEN = lin(-56, 40, [0, '#050D20'], [0.6, '#0C1D40'], [1, '#16356B']);
const drop = (r: number, x: number, y: number) => [shape(ellipse(r + 8, r + 8, x, y), fill(lin(y - r / 2, y + r / 2, [0, '#0A5DB4'], [1, '#8ADBFF']))), shape(ellipse(r, r, x, y), fill('#0C1D40'))];
const bubble = layer('bubble', root, { at: [214, -430], ...away },
  shape(puffy(8), fill(RIM)), shape(puffy(0), fill(SCREEN)),
  shape(curves([['moveTo', [[-36, -26]]], ['curveTo', [[-28, -46], [-6, -53], [12, -50]]]]), stroke({ hex: '#FFFFFF', alpha: 0.24 }, 7)),
  ...drop(20, -72, 64), ...drop(10, -92, 90));
export const DOTS = ['dot 0', 'dot 1', 'dot 2'];
DOTS.forEach((name, i) => layer(name, bubble, { at: [-34 + i * 38, 6] }, shape(ellipse(44), fill(rad(0, 0, 22, [0, '#50C8FF', 0.42], [1, '#3AB0FF', 0]))), shape(ellipse(20), fill(lin(-10, 10, [0, '#FFFFFF'], [1, '#9BE4FF'])))));
export const SNORES = ['snore 0', 'snore 1', 'snore 2'];
SNORES.forEach((name, i) => layer(name, root, { at: [128, -318], ...away }, glyph('Z', 62, stroke('#EAF6FF', 7), fill(HUES[0]))));
/** Marks that pop up beside its head: large, and two small ones to go with the question. */
layer('exclamation', root, { at: [186, -396], ...away }, glyph('!', 150, stroke('#B56A12', 9), fill(AMBER(-60, 60))));
[[186, -400, 130], [-196, -418, 88], [262, -306, 66]].forEach(([x, y, size], i) =>
  layer(`question ${i}`, root, { at: [x, y], ...away }, glyph('?', size, stroke(['#0A4FA8', '#5B35B5', '#0A7A6A'][i], 7), fill([HUES[0], HUES[3], HUES[1]][i]))));
export const DROPS = ['rain 0', 'rain 1', 'rain 2', 'rain 3', 'rain 4'];
DROPS.forEach((name, i) => layer(name, root, { at: [-84 + i * 42, -452], fade: 0 }, shape(line([[0, -12], [0, 12]]), stroke('#52BDF7', 9))));
const puffs = [ellipse(96, 76, -58, 4), ellipse(116, 104, 2, -14), ellipse(88, 72, 62, 6), rect(204, 46, 23, 2, 22)];
layer('cloud', root, { at: [0, -486], ...away }, shape(puffs, stroke('#40547C', 5)), shape(puffs, fill(lin(-66, 45, [0, '#A9B8D2'], [1, '#5C6F92']))));
const moth = layer('moth', root, { at: [0, -420], ...away });
[-1, 1].forEach((s) => layer(s < 0 ? 'wing left' : 'wing right', moth, {}, shape([ellipse(38, 42, s * 21, -9), ellipse(25, 27, s * 16, 15)], fill(lin(-24, 22, [0, '#C9B8F5'], [1, '#9166EC'])))));
layer('moth body', moth, {}, shape(line([[0, -14], [0, 14]]), stroke('#4A2E94', 8)), shape(line([[0, -14], [-9, -26]]), stroke('#4A2E94', 2.5)), shape(line([[0, -14], [9, -26]]), stroke('#4A2E94', 2.5)));

// ---------- on its page ----------
const warning = [[0, -46, 12], [52, 42, 12], [-52, 42, 12]] as [number, number, number][];
layer('warning', page, { at: [0, -44], ...away }, shape(poly(warning), fill(AMBER(-46, 42)), stroke('#C9720F', 5)), shape(line([[0, -14], [0, 12]]), stroke(DARK, 11)), shape(ellipse(12, 12, 0, 29), fill(DARK)));
const teeth = Array.from({ length: 32 }, (_, i) => { const a = ((i + 0.5) * Math.PI) / 16, r = i % 4 < 2 ? 46 : 34; return [Math.cos(a) * r, Math.sin(a) * r, 3] as [number, number, number]; });
// it goes on from a turn that looks the same, so its light may not come from one side
layer('gear', page, { at: [0, -44], ...away }, shape(poly(teeth), fill(rad(0, 0, 46, [0, '#3DB2FF'], [0.6, '#1C95EE'], [1, '#0A6FCB']))), shape(ellipse(32), fill('#F4F8FE')));
const fivePoints = Array.from({ length: 10 }, (_, i) => { const a = (i * Math.PI) / 5 - Math.PI / 2, r = i % 2 ? 22 : 50; return [Math.cos(a) * r, Math.sin(a) * r, i % 2 ? 2 : 6] as [number, number, number]; });
layer('star', page, { at: [0, -42], ...away }, shape(poly(fivePoints), fill(AMBER(-50, 42)), stroke('#E88A1A', 4)));

// ---------- worn ----------
layer('hat', lean, { at: [104, -282], turn: 16, ...away },
  shape(poly([[-40, 4, 8], [0, -98, 6], [40, 4, 8]]), fill(lin(-98, 4, [0, '#FF9DB3'], [1, '#F0587D']))),
  shape(line([[-24, -34], [28, -24]]), stroke('#FFD68A', 9)), shape(line([[-11, -68], [15, -62]]), stroke('#FFD68A', 8)),
  shape(line([[-38, 3], [38, 3]]), stroke('#FFFFFF', 10)), shape(ellipse(27, 27, 0, -98), fill(rad(-5, -103, 18, [0, '#FFFFFF'], [1, '#BFD7F5']))));
const lens = (x: number) => rect(82, 50, 22, x, 0);
const shades = layer('shades', layer('lookShades', lean), { at: [0, -206], ...away },
  shape(line([[-14, -8], [14, -8]]), stroke('#C9720F', 12)), shape(line([[-104, -10], [-84, -8]]), stroke('#C9720F', 10)), shape(line([[84, -8], [104, -10]]), stroke('#C9720F', 10)),
  ...[-48, 48].flatMap((x) => [shape(lens(x), fill(lin(-26, 30, [0, '#25123F'], [0.55, '#8A2F6B'], [1, '#FF8A5C'])), stroke(AMBER(-26, 30), 8)), shape(poly([[x - 24, -16, 4], [x - 6, -16, 3], [x - 20, 18, 3], [x - 33, 6, 6]]), fill({ hex: '#FFFFFF', alpha: 0.4 }))]));
layer('glint', shades, { at: [-80, -24], ...away }, shape(sparkle(27), fill('#FFFFFF')));
// a sleep mask with a band around its head. The band hangs apart, so that it can stretch.
const SILK = lin(-30, 30, [0, '#C9B8F5'], [0.45, '#9166EC'], [1, '#6A3FCB']);
const mask = layer('mask', layer('lookMask', lean), { at: [0, -212], ...away });
layer('mask band', mask, {}, shape(poly([[-137, -9, 3], [137, -9, 3], [139, 9, 3], [-139, 9, 3]]), fill(lin(-9, 9, [0, '#7C52DB'], [1, '#4A2E94']))));
const padded = (d: number) => curves([['moveTo', [[0, -25 - d]]], ['curveTo', [[34, -33 - d], [84 + d, -34 - d], [92 + d, -6]]], ['curveTo', [[98 + d, 24 + d], [66, 34 + d], [42, 32 + d]]],
  ['curveTo', [[20, 30 + d], [16, 13 + d], [0, 13 + d]]], ['curveTo', [[-16, 13 + d], [-20, 30 + d], [-42, 32 + d]]], ['curveTo', [[-66, 34 + d], [-98 - d, 24 + d], [-92 - d, -6]]], ['curveTo', [[-84 - d, -34 - d], [-34, -33 - d], [0, -25 - d]]], ['closePath', []]]);
layer('mask silk', mask, {}, shape(padded(5), fill('#4A2E94')), shape(padded(0), fill(SILK)),
  shape(curves([['moveTo', [[-76, -16]]], ['curveTo', [[-62, -25], [-36, -24], [-20, -20]]]]), stroke({ hex: '#FFFFFF', alpha: 0.45 }, 5)),
  // two shut eyes, sewn on with their lashes
  ...[-1, 1].flatMap((s) => [
    shape(curves([['moveTo', [[s * 25, 0]]], ['curveTo', [[s * 31, 13], [s * 57, 13], [s * 63, 0]]]]), stroke('#FFFFFF', 6)),
    ...[[31, 8, 27, 16], [44, 11, 44, 21], [57, 8, 61, 16]].map(([x, y, a, b]) => shape(line([[s * x, y], [s * a, b]]), stroke('#FFFFFF', 5)))]));
/** What it whistles. */
export const NOTES = ['note 0', 'note 1', 'note 2'];
const single = [ellipse(27, 21, -11, 24), poly([[-3, 24, 2], [-3, -34, 3], [5, -34, 3], [5, 24, 2]]), poly([[0, -34, 2], [27, -18, 7], [25, 6, 3], [18, -8, 5], [0, -14, 2]])];
const double = [ellipse(26, 20, -27, 26), ellipse(26, 20, 17, 18), poly([[-20, 26, 2], [-20, -24, 2], [-13, -24, 2], [-13, 26, 2]]), poly([[24, 18, 2], [24, -32, 2], [31, -32, 2], [31, 18, 2]]), poly([[-20, -24, 3], [31, -34, 3], [31, -18, 3], [-20, -8, 3]])];
NOTES.forEach((name, i) => { const drawn = i === 1 ? double : single; layer(name, root, { at: [150, -196], ...away }, shape(drawn, stroke('#EAF6FF', 9)), shape(drawn, fill([HUES[3], HUES[0], HUES[4]][i]))); });
// the paper that falls over its face
layer('cover', lean, { at: [0, -262], scale: [100, 0] },
  shape(poly([[-104, 0], [104, 0], [104, 82, 8], [-104, 82, 8]]), fill(lin(0, 90, [0, '#B9C8DF'], [0.18, '#EAF1FB'], [0.8, '#FFFFFF'], [1, '#D3E0F3'])), stroke('#C3D1E6', 2)));

// ---------- in front of it ----------
// a roller shutter over its keys: it comes out of a box above them and shows only in their hollow
layer('shutter box', lean, { at: [0, -147], scale: [100, 0] },
  shape(rect(270, 17, 8), fill(lin(-9, 9, [0, '#6F83AA'], [0.45, '#33446A'], [1, '#101B34']))), shape(line([[-122, -4.5], [122, -4.5]]), stroke({ hex: '#FFFFFF', alpha: 0.25 }, 2)));
/** How far the shutter comes down. */
export const SHUT = 122;
const SLAT = 14.5;
const shutter = layer('shutter', lean, { at: [0, -26 - SHUT] },
  ...Array.from({ length: 8 }, (_, i) => -23 - i * SLAT).map((y) => shape(rect(340, SLAT + 0.5, 0, 0, y), fill(lin(y - SLAT / 2, y + SLAT / 2, [0, '#8FA1C0'], [0.12, '#F4F8FE'], [0.5, '#CBD7EA'], [0.86, '#93A5C4'], [1, '#5D7196'])))),
  shape(rect(340, 17, 0, 0, -8), fill(lin(-16, 0, [0, '#6F83AA'], [0.5, '#33446A'], [1, '#16233F']))));
seenThrough(shutter, layer('shutter window', lean, {}, shape(poly(WELL), fill('#FFFFFF'))));
const SHACKLE = line([[-14, 18], [-14, -4, 14], [14, -4, 14], [14, 18]]);
const lock = layer('lock', lean, { at: [0, -46], ...away });
layer('shackle', lock, {}, shape(SHACKLE, stroke('#5D7196', 11)), shape(SHACKLE, stroke('#EAF1FB', 5)));
layer('padlock', lock, {},
  shape(rect(62, 46, 13, 0, 34), fill(AMBER(11, 57))), shape(line([[-20, 18], [20, 18]]), stroke({ hex: '#FFFFFF', alpha: 0.55 }, 4)),
  shape([ellipse(13, 13, 0, 30), poly([[-3, 30], [3, 30], [5, 45, 2], [-5, 45, 2]])], fill(DARK)));
const glass = layer('glass', root, { at: [150, -170], ...away },
  shape(ellipse(97), fill(lin(-48, 48, [0, '#D9F5FF', 0.3], [1, '#8ADBFF', 0.12]))), shape(ellipse(100), stroke(lin(-56, 56, [0, '#5D7196'], [1, '#33446A']), 15)), shape(ellipse(100), stroke(lin(-54, 54, [0, '#FFFFFF'], [0.5, '#C6D2E6'], [1, '#8FA1C0']), 9)),
  shape(curves([['moveTo', [[-32, -6]]], ['curveTo', [[-30, -22], [-20, -31], [-6, -32]]]]), stroke({ hex: '#FFFFFF', alpha: 0.85 }, 6)));
// steel like the lever, a grip like the roller and a ball at its end
layer('grip', glass, { at: [0, 0], turn: -45 },
  shape(rect(13, 24, 3, 0, 64), fill(across(-7, 7, [0, '#7C8DAA'], [0.35, '#F1F6FD'], [1, '#7C8DAA']))),
  shape(rect(29, 58, 11, 0, 101), fill(across(-14, 14, [0, '#40547C'], [0.3, '#6F83AA'], [0.6, '#33446A'], [1, '#101B34']))), ...[88, 98, 108].map((y) => shape(line([[-9, y], [9, y]]), stroke({ hex: '#000814', alpha: 0.35 }, 3))),
  shape(rect(31, 21, 9, 0, 133), fill(across(-15, 15, [0, '#FFB84D'], [0.3, '#FFE0A3'], [0.65, '#FFB84D'], [1, '#E88A1A']))));
layer('wrench', body, { at: [166, -266], turn: 50, ...away },
  shape(line([[30, 0], [142, 0]]), stroke('#66789A', 26)), shape(line([[30, 0], [142, 0]]), stroke('#C6D2E6', 18)), shape(line([[44, 0], [128, 0]]), stroke('#93A3BC', 6)),
  shape(poly([[34, -22, 8], [6, -38, 10], [-24, -32, 6], [-22, -15, 3], [2, -14, 4], [2, 14, 4], [-22, 15, 3], [-24, 32, 6], [6, 38, 10], [34, 22, 8]]), fill(STEEL(-38, 38)), stroke('#66789A', 4)));
// it can point any way, so its light runs along it
layer('arrow', root, { at: [238, -200], ...away },
  shape(poly([[-46, -20, 8], [10, -20, 4], [10, -48, 8], [66, 0, 8], [10, 48, 8], [10, 20, 4], [-46, 20, 8]]), fill(across(-46, 66, [0, '#FFA62E'], [1, '#FFD68A']))));

// ---------- beside it on the ground ----------
layer('folder', root, { at: [262, -8], ...away }, onGround(180),
  shape(poly([[-68, 0, 8], [-68, -106, 10], [-22, -106, 8], [-8, -90, 6], [68, -90, 10], [68, 0, 8]]), fill(lin(-106, 0, [0, '#E88A1A'], [1, '#C9720F']))));
layer('filed', root, { at: [0, -388], fade: 0 }, ...WRITTEN);
layer('folder front', root, { at: [262, -8], ...away },
  shape(poly([[-68, 0, 10], [-74, -70, 10], [74, -70, 10], [68, 0, 10]]), fill(AMBER(-70, 0))), shape(line([[-62, -62], [62, -62]]), stroke({ hex: '#FFFFFF', alpha: 0.45 }, 4)));
layer('suitcase', root, { at: [262, -6], ...away }, onGround(180),
  shape(line([[-20, -84], [-20, -108, 10], [20, -108, 10], [20, -84]]), stroke('#7A3E12', 11)), shape(rect(140, 88, 16, 0, -44), fill(lin(-88, 0, [0, '#D98A4B'], [1, '#A85A22']))),
  ...[-42, 42].map((x) => shape(rect(15, 88, 2, x, -44), fill('#7A3E12'))), ...[-42, 42].map((x) => shape(rect(21, 15, 4, x, -58), fill(AMBER(-66, -50)))), shape(line([[-60, -81], [60, -81]]), stroke({ hex: '#FFFFFF', alpha: 0.3 }, 4)));
// it is turned over and goes on as if it stood up all the time, so each half is the other one upside down
layer('timer shade', root, { at: [262, -2], ...away }, onGround(130, 0));
const timer = layer('hourglass', root, { at: [262, -76], ...away });
const glassy: [number, number, number?][] = [[-36, -60, 12], [36, -60, 12], [36, -32, 18], [7, 0, 6], [36, 32, 18], [36, 60, 12], [-36, 60, 12], [-36, 32, 18], [-7, 0, 6], [-36, -32, 18]];
layer('timer glass', timer, {}, shape(poly(glassy), fill({ hex: '#BFE4FF', alpha: 0.45 }), stroke('#8FB2DA', 4)));
const sand = (down: number) => shape(poly([[-30, down * 55, 6], [30, down * 55, 6], [29, down * 33, 14], [3, 0, 2], [-3, 0, 2], [-29, down * 33, 14]]), fill(across(-30, 30, [0, '#F2A02E'], [0.5, '#FFD07A'], [1, '#F2A02E'])));
layer('sand above', timer, { at: [0, -2] }, sand(-1));
layer('sand below', timer, { at: [0, 57], scale: [100, 0] }, shape(poly([[-30, 0, 6], [30, 0, 6], [29, -22, 14], [3, -55, 2], [-3, -55, 2], [-29, -22, 14]]), fill(across(-30, 30, [0, '#F2A02E'], [0.5, '#FFD07A'], [1, '#F2A02E']))));
layer('sand falling', timer, { fade: 0 }, shape(line([[0, 0], [0, 52]]), stroke('#FFC863', 5)));
layer('timer ends', timer, {}, ...[-63, 63].map((y) => shape(rect(92, 17, 8, 0, y), fill(lin(y - 9, y + 9, [0, '#22335A'], [0.5, '#56688C'], [1, '#22335A'])))));

// ---------- sparks between its plug and the wall ----------
export const SPARKS = ['spark 0', 'spark 1', 'spark 2'];
[-72, -34, 4].forEach((turn, i) => layer(SPARKS[i], root, { at: [294, -42], turn: turn - 60, ...away }, shape(poly([[20, -5, 1], [40, -8, 1], [36, -1, 1], [58, 2, 1], [32, 8, 1], [37, 1, 1]]), fill('#FFC94D'), stroke('#FF9E2C', 3))));

// ---------- in front of everything ----------
export const SPARKLES = ['sparkle 0', 'sparkle 1', 'sparkle 2'];
[[-140, -392, 30], [142, -424, 38], [196, -322, 22]].forEach(([x, y, r], i) => layer(SPARKLES[i], root, { at: [x, y], ...away }, shape(sparkle(r), fill(AMBER(-r, r)))));

export const CONFETTI = Array.from({ length: 16 }, (_, i) => `confetti ${i}`);
CONFETTI.forEach((name, i) => layer(name, root, { at: [-300 + ((i * 223) % 600), -590], fade: 0 }, shape(i % 3 ? rect(15, 24, 4) : ellipse(18), fill(HUES[i % 5]))));
