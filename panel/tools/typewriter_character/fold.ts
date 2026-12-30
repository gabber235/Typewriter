// Its written page once more, in pieces that fold into a paper plane. A piece turns over along a fold
// as it narrows to nothing and grows again on the other side, where its back shows.
//
// First both top corners go to the middle, then both sides do. The wings that makes hang from the crease
// between them, so tilting them and the whole gives a plane in flight.
import { INK, PLACED, root } from './typewriter';
import { fill, Key, layer, lin, Motion, Paint, poly, shape, stroke } from '../lottie/writer';

type P = [number, number];
const HALF = 88, TOP = -116, BOTTOM = 94, TIP: P = [0, TOP];
// a side folds along the line from the tip to its bottom corner, halfway the angle of a folded corner
const SLANT = TOP + HALF, CUT = TOP + HALF * Math.tan(Math.PI / 8);

/** What of `region` lies within `window`. Both are convex. */
const within = (region: P[], window: P[]) => window.reduce((left, a, n) => {
  const b = window[(n + 1) % window.length], middle = window.reduce((s, p) => [s[0] + p[0] / window.length, s[1] + p[1] / window.length], [0, 0]);
  const side = ([x, y]: P | number[]) => (b[0] - a[0]) * (y - a[1]) - (b[1] - a[1]) * (x - a[0]), inside = Math.sign(side(middle));
  return left.flatMap((p, i): P[] => {
    const q = left[(i + 1) % left.length], sp = side(p) * inside, sq = side(q) * inside, k = sp / (sp - sq);
    const cross: P[] = sp * sq < 0 ? [[p[0] + (q[0] - p[0]) * k, p[1] + (q[1] - p[1]) * k]] : [];
    return sp >= 0 ? [p, ...cross] : cross;
  });
}, region);
const box = (x: number, y: number, w: number, h: number): P[] => [[x, y], [x + w, y], [x + w, y + h], [x, y + h]];

/** Leaves the corner of the page round. */
const rounded = (p: P, [x, y]: P): [number, number, number] => [...p, Math.abs(x) === HALF && y === TOP ? 10 : 0];
/** The front of the page in this region, which is its paper with the words that are there. */
const front = (region: P[], at: (p: P) => P, inked = region) => {
  const paper: Paint = { from: at([0, TOP]), to: at([0, 110]), stops: [[0, '#FFFFFF'], [0.75, '#EAF1FB'], [1, '#B9C8DF']] };
  const part = (window: P[], color: string) => { const p = within(inked, window); return p.length > 2 ? [shape(poly(p.map(at)), fill(color))] : []; };
  /** An edge ends where a round corner starts. */
  const short = (p: P, to: P): P => (rounded(p, p)[2] ? [p[0] + Math.sign(to[0] - p[0]) * 10, p[1] + Math.sign(to[1] - p[1]) * 10] : p);
  const edges = region.map((p, i) => [p, region[(i + 1) % region.length]]).filter(([a, b]) => (a[1] === b[1] && [TOP, BOTTOM].includes(a[1])) || (a[0] === b[0] && Math.abs(a[0]) === HALF));
  return [shape(poly(region.map((p) => rounded(at(p), p))), fill(paper)), ...part(box(-85, -115, 170, 14), '#D3E0F3'),
    ...PLACED.flatMap(({ x, y, w, line }) => part(box(x - 3, y - 3, w + 6, 6), line ? '#8D99AE' : INK)),
    ...edges.map(([a, b]) => shape(poly([short(a, b), short(b, a)].map(at), false), stroke('#C3D1E6', 2)))];
};
const back = (color: string) => (region: P[], at: (p: P) => P) => [shape(poly(region.map((p) => rounded(at(p), p))), fill(color))];

const folding = layer('folding', root, { at: [0, -388], scale: [0, 0] });
const heading = layer('heading', folding);
export const WINGS = ['wing far', 'wing near'] as const;
export const TRAILS = ['trail 0', 'trail 1', 'trail 2'];
TRAILS.forEach((name, i) => layer(name, heading, { at: [-52 + i * 40, 122 + (i % 2) * 14], scale: [100, 0] }, shape(poly([[0, 0], [0, [84, 128, 72][i]]], false), stroke(INK, 8))));
// what is left of the page below, seen between the wings
layer('keel', heading, { at: TIP, scale: [0, 100] }, shape(poly([[0, 0], [30, 224, 3], [0, 196]]), fill(lin(0, 224, [0, '#A9BFDF'], [1, '#6E8DB8']))));
WINGS.forEach((name, i) => {
  const side = i ? 1 : -1, wing = layer(name, heading);
  /** A piece that hangs from the tip along a fold this many degrees from the middle. */
  const piece = (what: string, fold: number, region: P[], draw: typeof front, shown: 0 | 100, { from = 0, parent = wing, inked = region } = {}) => {
    const mirror = ([x, y]: P): P => [x * side, y];
    const turn = (-side * fold * Math.PI) / 180, c = Math.cos(turn), s = Math.sin(turn);
    const at = ([x, y]: P): P => [x * c + (y - TOP) * s, -x * s + (y - TOP) * c];
    return layer(`${name} ${what}`, parent, { at: parent === wing ? TIP : [0, 0], turn: -side * (fold - from), scale: [shown, 100], fade: shown }, ...draw(region.map(mirror), at, inked.map(mirror)));
  };
  // a little past the middle and the fold, so no light comes through between two pieces
  piece('middle', 0, [[-2, TOP], [2, TOP], [HALF, BOTTOM - 4], [HALF, BOTTOM], [-2, BOTTOM]], front, 100, { inked: [TIP, [HALF, BOTTOM], [0, BOTTOM]] });
  piece('corner', 45, [TIP, [HALF, TOP], [HALF, SLANT + 3], [0, TOP + 3]], front, 100, { inked: [TIP, [HALF, TOP], [HALF, SLANT]] });
  piece('corner inside', 45, [[0, TOP - 1.5], [HALF, TOP - 1.5], [HALF, CUT]], back('#D6E2F2'), 0);
  const flap = piece('flap', 22.5, [TIP, [HALF, SLANT], [HALF, BOTTOM]], front, 100);
  piece('corner outside', 45, [TIP, [HALF, CUT], [HALF, SLANT]], back('#D6E2F2'), 0, { from: 22.5, parent: flap });
  piece('flap inside', 22.5, [TIP, [HALF, SLANT], [HALF, BOTTOM]], back(i ? '#F4F8FE' : '#E3EBF7'), 0);
});

type Turning = { scale: Key<number[]>[]; fade: Key[] };
/** The front of a piece that folds, and its back. What is seen from its edge is gone. */
const over = (at: number, folds: number): [Turning, Turning] => [
  { scale: [[0, [100, 100], 'hold'], [at, [100, 100], 'in'], [at + folds, [0, 100], 'hold']], fade: [[0, 100, 'hold'], [at + folds, 0, 'hold']] },
  { scale: [[0, [0, 100], 'hold'], [at + folds, [0, 100], 'out'], [at + folds * 2, [-100, 100], 'hold']], fade: [[0, 0, 'hold'], [at + folds, 100, 'hold']] },
];
/** Folds one corner after the other from this frame, and then the sides. Lasts 66 frames. */
export const fold = (at: number, last: number): Motion => Object.fromEntries(WINGS.flatMap((name, i) => {
  const [corner, cornerInside] = over(at + i * 9, 9), [flap, flapInside] = over(at + 32 + i * 10, 10);
  // hidden by then, it gets ready for the next page
  const again = <V>(keys: Key<V>[]): Key<V>[] => [...keys, [last - 1, keys.at(-1)![1], 'hold'], [last, keys[0][1]]];
  // what lies on the flap goes with it, but does not fade by itself
  const onFlap = { ...cornerInside, fade: [...cornerInside.fade, ...flap.fade.slice(1)] };
  return Object.entries({ corner, 'corner inside': cornerInside, 'corner outside': onFlap, flap, 'flap inside': flapInside })
    .map(([what, { scale, fade }]) => [`${name} ${what}`, { scale: again(scale), fade: again(fade) }]);
}));
