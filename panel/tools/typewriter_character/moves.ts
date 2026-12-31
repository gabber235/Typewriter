// The moves that the acts are put together from. Each gives a motion to `mix`; times are in frames of the
// part it goes in, at 60 a second.
import { EYES, KEYS, LINES, MOUTHS, SIDES } from './typewriter';
import { Key, mix, Motion } from '../lottie/writer';

export { mix };
type Beat<V = number> = Key<V>[];
export const both = (keys: Beat, f: (v: number) => number[]): Beat<number[]> => keys.map(([t, v, e]) => [t, f(v), e]);
export const later = <V>(by: number, keys: Beat<V>): Beat<V> => keys.map(([t, v, e]) => [t + by, v, e]);
/** The same keys over and over, `every` so many frames. */
export const again = <V>(times: number, every: number, keys: Beat<V>): Beat<V> => Array.from({ length: times }, (_, i) => later(i * every, keys)).flat();
const each = (names: readonly string[], track: (i: number) => Motion[string]): Motion => Object.fromEntries(names.map((n, i) => [n, track(i)]));

// ---------- body ----------
/** Stretches and settles `times` in a loop of `frames`, `by` percent deep. */
export const breathe = (frames: number, times = 2, by = 1.6): Motion => ({
  body: { scale: [...again(times, frames / times, [[0, [100, 100]], [frames / times / 2, [100 - by * 0.4, 100 + by]]] as Beat<number[]>), [frames, [100, 100]]] },
});
/** Crouches, goes up by `height`, and lands with its weight. Lasts 46 frames. */
export const hop = (at: number, height: number, turn = 0): Motion => ({
  body: {
    move: later(at, [[0, [0, 0], 'hold'], [8, [0, 0], 'out'], [20, [0, -height], 'in'], [32, [0, 0], 'hold']]),
    scale: later(at, [[0, [100, 100]], [8, [107, 88], 'out'], [16, [95, 108]], [26, [99, 102]], [33, [106, 91], 'out'], [40, [98.5, 102.5]], [46, [100, 100]]]),
    ...(turn ? { turn: later(at, [[8, 0, 'out'], [20, turn, 'in'], [32, 0]]) } : {}),
  },
  shadow: { scale: later(at, [[8, [100, 100], 'out'], [20, [100 - height * 0.4, 100 - height * 0.4], 'in'], [32, [104, 104]], [44, [100, 100]]]) },
});
/** Ducks and comes back up, before something appears. Lasts 26 frames, and ends as it goes on. */
export const gather = (at = 0, end = [100, 100]): Motion => ({ body: { scale: later(at, [[0, [100, 100]], [7, [104, 93], 'out'], [16, [98, 103]], [26, end]]) } });
/** A short strike that settles by itself. */
export const jolt = (at: number, by: [number, number], turn = 0): Motion => ({
  body: { move: later(at, [[0, [0, 0], 'out'], [3, by], [9, [-by[0] * 0.35, 0]], [16, [0, 0]]]), ...(turn ? { turn: later(at, [[0, 0, 'out'], [3, turn], [9, -turn * 0.35], [16, 0]]) } : {}) },
});

// ---------- face ----------
/** Shuts the eye at each of these frames for a moment. */
export const blink = (...at: number[]): Motion => {
  const keys = at.flatMap((t): Beat<number[]> => [[t, [100, 100], 'in'], [t + 4, [100, 8], 'out'], [t + 13, [100, 100], 'hold']]);
  return Object.fromEntries(EYES.filter((e) => e === 'eye' || e === 'sad eye').flatMap((e) => SIDES.map((s) => [`${e} ${s}`, { scale: keys }])));
};
const eyesAre = (shown: (eye: string) => Motion[string]['fade']): Motion => Object.fromEntries(EYES.flatMap((e) => SIDES.map((s) => [`${e} ${s}`, { fade: shown(e) }])));
/** Has eyes of this shape all the time. */
export const eyes = (shape: (typeof EYES)[number]) => eyesAre((e) => (e === shape ? 100 : 0));
/** Has other eyes from one frame to another. */
export const eyesFor = (shape: (typeof EYES)[number], from: number, to: number, rest: (typeof EYES)[number] = 'eye') => eyesAre((e) =>
  e === shape ? [[0, 0, 'hold'], [from, 0, 'lin'], [from + 5, 100, 'hold'], [to, 100, 'lin'], [to + 5, 0, 'hold']]
    : e === rest ? [[0, 100, 'hold'], [from, 100, 'lin'], [from + 5, 0, 'hold'], [to, 0, 'lin'], [to + 5, 100, 'hold']] : 0);
/** Turns its eyes like this. Its mouth goes along a little, so they never meet. */
export const gaze = (keys: Beat<number[]>): Motion => ({ eyes: { move: keys }, mouths: { move: keys.map(([t, [x, y], e]) => [t, [x * 0.55, y * 0.4], e]) } });
/** Looks at one place after the other. The eyes get there fast and stay a while. */
export const look = (...stops: [at: number, to: [number, number]][]): Motion =>
  gaze(stops.flatMap(([t, to], i): Beat<number[]> => (i ? [[t, stops[i - 1][1]], [t + 11, to, 'hold']] : [[t, to, 'hold']])));
export const mouth = (shape: (typeof MOUTHS)[number]): Motion => Object.fromEntries(MOUTHS.map((m) => [m, { scale: m === shape ? [100, 100] : [0, 0] }]));
/** Has another mouth than its smile from one frame to another. */
export const mouthFor = (shape: (typeof MOUTHS)[number], from: number, to: number, size = 100): Motion => ({
  smile: { scale: [[from - 5, [100, 100]], [from, [0, 0], 'hold'], [to, [0, 0]], [to + 8, [100, 100]]] },
  [shape]: { scale: [[from, [0, 0], 'over'], [from + 12, [size, size], 'hold'], [to - 8, [size, size]], [to, [0, 0]]] },
});
/** Shows its brows, tilted so that a positive turn worries and a negative one frowns. */
export const brows = (turn: number, y = 0, right = -turn, rightY = y): Motion => ({
  'brow left': { fade: 100, turn: -turn, move: [0, y] }, 'brow right': { fade: 100, turn: -right, move: [0, rightY] },
});
export const cheeks = (fade: number): Motion => ({ cheeks: { fade } });

// ---------- paper, lever and keys ----------
/** Holds its page this much higher, tilted by `turn`. */
export const pageAt = (up: number, turn = 0): Motion => ({ page: { move: [0, -up], turn } });
/** Has these lines on its page. */
export const written = (...lines: number[]): Motion => Object.fromEntries(lines.flatMap((l) => LINES[l].map((w) => [w.name, { scale: [100, 100] }])));
/** Sticks out its lever and swings it. */
export const wave = (at: number, swings: number): Motion => {
  const end = at + 14 + swings * 26;
  return { lever: {
    scale: [[at, [100, 100], 'over'], [at + 14, [165, 165], 'hold'], [end, [165, 165]], [end + 14, [100, 100]]],
    turn: [[at, 0, 'out'], [at + 12, -46], ...again(swings, 26, [[at + 25, 16], [at + 38, -46]]), [end + 16, 0]],
  } };
};
/** Strikes the keys from the left to the right. */
export const ripple = (at: number): Motion => each(KEYS.map((k) => k.name), (i) => {
  const s = Math.round(at + 6 + ((KEYS[i].x + 122) / 244) * 16);
  return { move: [[0, [0, 0], 'hold'], [s, [0, 0], 'out'], [s + 6, [0, -6]], [s + 16, [0, 0], 'hold']] };
});

// ---------- props ----------
/** Has these with it all the time. */
export const holding = (...props: string[]) => each(props, () => ({ scale: [100, 100] }));
/** Lets these spring into view one after the other. They stay when the loop is `holding` them. */
export const pop = (at: number, ...props: string[]) => each(props, (i) => ({ scale: [[at + i * 6, [0, 0], 'over'], [at + i * 6 + 20, [100, 100]]] }));
/** Shows these for a while. */
export const popFor = (from: number, to: number, ...props: string[]) => each(props, (i) => ({
  scale: [[0, [0, 0], 'hold'], [from + i * 7, [0, 0], 'over'], [from + i * 7 + 18, [100, 100], 'hold'], [to + i * 4, [100, 100], 'in'], [to + i * 4 + 12, [0, 0], 'hold']],
}));
export { each };
