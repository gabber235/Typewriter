// What the typewriter is seen with. At rest a prop has no size, so it grows into view and shrinks out of
// it together with everything that hangs from it, which fading would not do. A prop that stands on the
// ground or floats hangs from the root; what it wears hangs from its body.
import { body, glyph, HUES, INK, lean, line, page, root, WRITTEN } from './typewriter';
import { curves, ellipse, fill, layer, lin, poly, rad, rect, shape, stroke } from '../lottie/writer';

const away = { scale: [0, 0] };
const AMBER = (from: number, to: number) => lin(from, to, [0, '#FFD68A'], [0.5, '#FFB84D'], [1, '#E88A1A']);
const PAPER = (from: number, to: number) => lin(from, to, [0, '#FFFFFF'], [1, '#D3E0F3']);
const STEEL = (from: number, to: number) => lin(from, to, [0, '#F1F6FD'], [0.5, '#B4C2D9'], [1, '#7C8DAA']);
const NAVY = (from: number, to: number) => lin(from, to, [0, '#40547C'], [1, '#16233F']);
const onGround = (width: number, y = 6) => shape(ellipse(width, 15, 0, y), fill(rad(0, y, width / 2, [0, '#020A1C', 0.5], [0.7, '#020A1C', 0.28], [1, '#020A1C', 0])));
const EDGE = '#A9BBD6', DARK = '#16233F';

const sparkle = (r: number) => poly(Array.from({ length: 8 }, (_, i) => { const a = (i * Math.PI) / 4, d = i % 2 ? r * 0.36 : r; return [Math.cos(a) * d, Math.sin(a) * d, i % 2 ? 0 : 3]; }));

// ---------- floats around its head ----------
const bubble = layer('bubble', root, { at: [208, -418], ...away },
  shape([ellipse(74, 62, -36, 4), ellipse(84, 78, 4, -8), ellipse(68, 58, 42, 6), rect(120, 40, 20, 2, 16)], stroke(EDGE, 5)),
  shape([ellipse(74, 62, -36, 4), ellipse(84, 78, 4, -8), ellipse(68, 58, 42, 6), rect(120, 40, 20, 2, 16)], fill(PAPER(-46, 40))),
  shape(ellipse(22, 20, -58, 60), fill('#E6EEF9'), stroke(EDGE, 2.5)), shape(ellipse(13, 12, -76, 82), fill('#DCE7F6'), stroke(EDGE, 2.5)));
export const DOTS = ['dot 0', 'dot 1', 'dot 2'];
DOTS.forEach((name, i) => layer(name, bubble, { at: [-28 + i * 32, 6] }, shape(ellipse(19), fill(INK))));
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
layer('gear', page, { at: [0, -44], ...away }, shape(poly(teeth), fill(lin(-46, 46, [0, '#2FA8FF'], [1, '#0A6FCB']))), shape(ellipse(32), fill('#F4F8FE')));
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
// the paper that falls over its face
layer('cover', lean, { at: [0, -262], scale: [100, 0] },
  shape(poly([[-104, 0], [104, 0], [104, 76, 8], [-104, 76, 8]]), fill(lin(0, 84, [0, '#B9C8DF'], [0.18, '#EAF1FB'], [0.8, '#FFFFFF'], [1, '#D3E0F3'])), stroke('#C3D1E6', 2)));

// ---------- in front of it ----------
const HASP = line([[-33, -36], [-33, -84, 32], [33, -84, 32], [33, -36]]);
const lock = layer('lock', lean, { at: [0, -72], ...away });
layer('shackle', lock, {}, shape(HASP, stroke('#5D7196', 20)), shape(HASP, stroke('#D5E0F0', 11)));
layer('padlock', lock, {},
  shape(rect(118, 92, 20, 0, 6), fill(AMBER(-40, 52)), stroke('#B56A12', 4)), shape(line([[-44, -28], [44, -28]]), stroke({ hex: '#FFFFFF', alpha: 0.55 }, 5)),
  shape([ellipse(26, 26, 0, -4), poly([[-6, 0], [6, 0], [10, 28, 3], [-10, 28, 3]])], fill(DARK)));
layer('glass', root, { at: [150, -170], ...away },
  shape(line([[36, 36], [84, 84]]), stroke('#B56A12', 24)), shape(line([[42, 42], [84, 84]]), stroke('#FFB84D', 16)), shape(line([[34, 34], [46, 46]]), stroke('#7C8DAA', 14)),
  shape(ellipse(96), fill({ hex: '#BFE8FF', alpha: 0.2 }), stroke('#7C8DAA', 13)), shape(ellipse(96), stroke('#EAF1FB', 6)),
  shape(curves([['moveTo', [[-32, -6]]], ['curveTo', [[-30, -22], [-20, -31], [-6, -32]]]]), stroke({ hex: '#FFFFFF', alpha: 0.85 }, 6)));
layer('wrench', body, { at: [166, -266], turn: 50, ...away },
  shape(line([[30, 0], [142, 0]]), stroke('#66789A', 26)), shape(line([[30, 0], [142, 0]]), stroke('#C6D2E6', 18)), shape(line([[44, 0], [128, 0]]), stroke('#93A3BC', 6)),
  shape(poly([[34, -22, 8], [6, -38, 10], [-24, -32, 6], [-22, -15, 3], [2, -14, 4], [2, 14, 4], [-22, 15, 3], [-24, 32, 6], [6, 38, 10], [34, 22, 8]]), fill(STEEL(-38, 38)), stroke('#66789A', 4)));
layer('arrow', root, { at: [238, -200], ...away },
  shape(poly([[-46, -20, 8], [10, -20, 4], [10, -48, 8], [66, 0, 8], [10, 48, 8], [10, 20, 4], [-46, 20, 8]]), fill(AMBER(-48, 48)), stroke('#C9720F', 5)));

// ---------- beside it on the ground ----------
layer('folder', root, { at: [262, -8], ...away }, onGround(180),
  shape(poly([[-68, 0, 8], [-68, -106, 10], [-22, -106, 8], [-8, -90, 6], [68, -90, 10], [68, 0, 8]]), fill(lin(-106, 0, [0, '#E88A1A'], [1, '#C9720F']))));
layer('filed', root, { at: [0, -372], fade: 0 }, ...WRITTEN);
layer('folder front', root, { at: [262, -8], ...away },
  shape(poly([[-68, 0, 10], [-74, -70, 10], [74, -70, 10], [68, 0, 10]]), fill(AMBER(-70, 0))), shape(line([[-62, -62], [62, -62]]), stroke({ hex: '#FFFFFF', alpha: 0.45 }, 4)));
layer('suitcase', root, { at: [262, -6], ...away }, onGround(180),
  shape(line([[-20, -84], [-20, -108, 10], [20, -108, 10], [20, -84]]), stroke('#7A3E12', 11)), shape(rect(140, 88, 16, 0, -44), fill(lin(-88, 0, [0, '#D98A4B'], [1, '#A85A22']))),
  ...[-42, 42].map((x) => shape(rect(15, 88, 2, x, -44), fill('#7A3E12'))), ...[-42, 42].map((x) => shape(rect(21, 15, 4, x, -58), fill(AMBER(-66, -50)))), shape(line([[-60, -81], [60, -81]]), stroke({ hex: '#FFFFFF', alpha: 0.3 }, 4)));
const timer = layer('hourglass', root, { at: [262, -76], ...away });
const glassy: [number, number, number?][] = [[-36, -60, 12], [36, -60, 12], [36, -32, 18], [7, 0, 6], [36, 32, 18], [36, 60, 12], [-36, 60, 12], [-36, 32, 18], [-7, 0, 6], [-36, -32, 18]];
layer('timer glass', timer, {}, onGround(130, 74), shape(poly(glassy), fill({ hex: '#BFE4FF', alpha: 0.45 }), stroke('#8FB2DA', 4)));
layer('sand above', timer, { at: [0, -2], scale: [100, 100] }, shape(poly([[-29, -44, 3], [29, -44, 3], [27, -30, 8], [3, 0, 2], [-3, 0, 2], [-27, -30, 8]]), fill(AMBER(-44, 0))));
layer('sand below', timer, { at: [0, 57], scale: [100, 0] }, shape(poly([[-29, 0, 3], [-29, -14, 6], [0, -44, 10], [29, -14, 6], [29, 0, 3]]), fill(AMBER(-44, 0))));
layer('sand falling', timer, { fade: 0 }, shape(line([[0, 0], [0, 50]]), stroke('#FFB84D', 5)));
layer('timer ends', timer, {}, ...[-63, 63].map((y) => shape(rect(92, 17, 8, 0, y), fill(NAVY(y - 9, y + 9)))));

// ---------- its page, folded and on its way out ----------
export const TRAILS = ['trail 0', 'trail 1', 'trail 2'];
TRAILS.forEach((name, i) => layer(name, root, { at: [-44 + i * 24, -406 + i * 21], turn: -24, scale: [0, 100], fade: 0 }, shape(line([[0, 0], [[96, 128, 76][i], 0]]), stroke(HUES[0], 6))));
layer('plane', root, { at: [0, -440], ...away },
  shape(poly([[-62, -30, 3], [84, -8, 3], [-34, 12, 3]]), fill('#FFFFFF'), stroke('#C3D1E6', 2.5)),
  shape(poly([[-34, 12, 2], [84, -8, 3], [-26, 44, 3]]), fill(lin(-8, 44, [0, '#A9BFDF'], [1, '#7F9CC4']))),
  shape(poly([[-22, 14, 2], [84, -8, 3], [22, 42, 4]]), fill(PAPER(-8, 60)), stroke('#C3D1E6', 2.5)));

// ---------- its cable ----------
const plugged = curves([['moveTo', [[0, 0]]], ['curveTo', [[34, 34], [40, -34], [74, 0]]]]);
layer('cable', root, { at: [162, -40], scale: [0, 100] }, shape(plugged, stroke('#16233F', 13)), shape(plugged, stroke('#5C6F92', 6)));
layer('wall', root, { at: [312, -40], ...away },
  shape(rect(48, 86, 13), fill(PAPER(-43, 43)), stroke(EDGE, 4)), ...[-13, 13].map((y) => shape(rect(21, 10, 4, -8, y), fill(DARK))));
layer('plug', root, { at: [236, -40], ...away },
  ...[-13, 13].map((y) => shape(line([[18, y], [41, y]]), stroke('#7C8DAA', 9), stroke('#EAF1FB', 4))), shape(poly([[-14, -12, 6], [0, -26, 8], [22, -26, 7], [22, 26, 7], [0, 26, 8], [-14, 12, 6]]), fill(AMBER(-26, 26)), stroke('#B56A12', 3)));
export const SPARKS = ['spark 0', 'spark 1', 'spark 2'];
[-62, -12, 44].forEach((turn, i) => layer(SPARKS[i], root, { at: [278, -40], turn: turn - 60, ...away }, shape(poly([[20, -5, 1], [40, -8, 1], [36, -1, 1], [58, 2, 1], [32, 8, 1], [37, 1, 1]]), fill('#FFC94D'), stroke('#FF9E2C', 3))));

// ---------- in front of everything ----------
export const SPARKLES = ['sparkle 0', 'sparkle 1', 'sparkle 2'];
[[-140, -392, 30], [142, -424, 38], [196, -322, 22]].forEach(([x, y, r], i) => layer(SPARKLES[i], root, { at: [x, y], ...away }, shape(sparkle(r), fill(AMBER(-r, r)))));

export const CONFETTI = Array.from({ length: 16 }, (_, i) => `confetti ${i}`);
CONFETTI.forEach((name, i) => layer(name, root, { at: [-300 + ((i * 223) % 600), -590], fade: 0 }, shape(i % 3 ? rect(15, 24, 4) : ellipse(18), fill(HUES[i % 5]))));
