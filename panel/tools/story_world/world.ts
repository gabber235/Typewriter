// Draws the small Minecraft world of the sign in page and writes it as one Lottie file.
//
//   bun panel/tools/story_world/world.ts panel/assets/story_world.json
//
// `blocks.ts` has the one shape everything is built of, `village.ts` draws what there is, and this file
// moves it. Every scene starts where the one before it ends, in the order of `Scene` in
// panel/lib/features/auth/presentation/story/story.dart, which decides when each of them plays.
//
// Like the character it only moves whole layers, so the panel can ease from any scene into any other.
import { at } from './blocks';
import { H, LAMPS, LANTERNS, SMOKE, STARS, W } from './village';
import { act, file, Key, mark, mix, Motion, Track } from '../lottie/writer';

type Keys<V = number> = Key<V>[];
const each = (names: readonly string[], track: (i: number) => Track): Motion => Object.fromEntries(names.map((n, i) => [n, track(i)]));
const from = (by: number, keys: Keys<any>): Keys<any> => keys.map(([t, v, e]) => [t + by, v, e]);

// ---------- what goes on all the time, in a loop of four seconds ----------
const LOOP = 240;
const breathe = (name: string, late: number, by: number): Motion => ({ [name]: { scale: [[0, [100, 100]], [late, [100, 100]], [late + 55, [100 - by / 2, 100 + by]], [late + 115, [100, 100]], [LOOP, [100, 100]]] } });
const flicker = (name: string): Motion => ({ [name]: { scale: [[0, [100, 100]], [30, [94, 109]], [62, [103, 96]], [98, [96, 107]], [140, [102, 98]], [176, [95, 110]], [210, [103, 97]], [LOOP, [100, 100]]] } });
const alive: Motion = mix(breathe('tobin body', 10, 1.6), breathe('hero body', 70, 1.6), flicker('hero torch fire'), flicker('tobin torch fire'),
  each(['tobin eyes', 'hero eyes'], (i) => ({ scale: from(90 + i * 74, [[0, [100, 100], 'in'], [4, [100, 8], 'out'], [12, [100, 100]]]) })),
  each(SMOKE, (i) => {
    const s = i * 60;
    return { fade: [[0, 0], [s, 0], [s + 20, 70], [s + 110, 0], [LOOP, 0]], move: [[0, [0, 0], 'hold'], [s, [0, 0], 'lin'], [s + 110, [22, -58], 'hold'], [LOOP, [0, 0]]], scale: [[0, [50, 50], 'hold'], [s, [50, 50], 'out'], [s + 110, [130, 130], 'hold'], [LOOP, [50, 50]]] };
  }));

// ---------- how the world is between two scenes ----------
const hidden = { scale: [0, 0] }, shown = { scale: [100, 100] };
const walked = (x: number) => at([x, 0, 0]);
const close = { camera: { move: [-14, 6], scale: [124, 124] } };
const evening: Motion = mix(close, { 'hero torch': hidden, 'torch given': hidden });
const ready: Motion = mix(close, { 'tobin torch': hidden, 'torch given': hidden });
const STOPS = [1.35, 3.1, 4.6], LIT = [104, 212, 306];
const lit = (n: number) => mix(...LAMPS.slice(0, n).map(([name]): Motion => ({ [`${name} light`]: { fade: 100 }, [`${name} pool`]: { scale: [100, 50] } })));
const done: Motion = mix(ready, lit(3), { camera: { move: [-34, -6], scale: [108, 108] }, hero: { move: walked(STOPS[2]) }, 'shade of night': { fade: 30 } });
const night: Motion = mix(done, {
  camera: { move: [0, 14], scale: [100, 100] }, 'shade of night': { fade: 100 }, night: { fade: 100 }, sun: { move: [0, 150], fade: 0 }, moon: { move: [0, -190], fade: 100 },
  'windows lit': { fade: 100 }, 'windows light': { fade: 100 }, 'bar above': { move: [0, 62] }, 'bar below': { move: [0, -62] },
}, each(['cloud far', 'cloud near'], () => ({ fade: 14 })), each([...STARS, ...LANTERNS], () => ({ fade: 100 })));

const RESTS: Record<string, any> = { fade: 100, turn: 0, move: [0, 0], scale: [100, 100] };
/** What rests differently from that in the drawing. */
const ASLEEP: Record<string, any> = Object.fromEntries([...STARS, ...LANTERNS, 'night', 'moon', 'shade of night', 'windows lit', 'windows light', ...LAMPS.map(([n]) => `${n} light`)].map((n) => [`${n} fade`, 0]));
for (const [n] of LAMPS) ASLEEP[`${n} pool scale`] = [0, 0];
const value = (state: Motion, name: string, property: string) => (state[name] as any)?.[property] ?? ASLEEP[`${name} ${property}`] ?? RESTS[property];
/** Goes from one state to another between these frames; `except` has moves of its own. */
const change = (a: Motion, b: Motion, start: number, end: number, except: Motion = {}): Motion => {
  const out: Motion = {};
  for (const name of new Set([...Object.keys(a), ...Object.keys(b)])) for (const property of new Set([...Object.keys(a[name] ?? {}), ...Object.keys(b[name] ?? {})])) {
    if ((except[name] as any)?.[property]) continue;
    ((out[name] ??= {}) as any)[property] = [[0, value(a, name, property), 'hold'], [start, value(a, name, property)], [end, value(b, name, property)]];
  }
  return mix(out, except);
};
const scene = (name: string, still: number, loop: Motion[], once?: [number, ...Motion[]]) => act(name, { once, loop: [LOOP, ...loop], still });

// ---------- the scenes ----------
scene('waiting', 0, [alive, evening]);
const nod = (name: string, ...at: number[]): Motion => ({ [name]: { turn: at.flatMap((t): Keys => [[t, 0], [t + 9, 5], [t + 20, -2.5], [t + 32, 0]]) } });
// Tobin talks with his whole body and points at the dark lamps
scene('asking', 0, [alive, evening, nod('hero head', 150)], [130, evening, nod('tobin head', 0, 40, 84), {
  'tobin left arm': { turn: [[8, 0, 'out'], [24, 62], [44, 50], [62, 64], [88, 52], [116, 0]] }, 'tobin body': { turn: [[0, 0], [24, 1.6], [90, 1.6], [116, 0]] }, 'hero head': { turn: [[70, 0], [86, 4], [112, 0]] },
}]);
const [handX, handY] = [92, 4];
scene('giving', 0, [alive, ready], [100, change(evening, ready, 0, 1, {
  'tobin right arm': { turn: [[0, 0], [12, -24], [26, 40, 'out'], [54, 0]] }, 'hero left arm': { turn: [[14, 0, 'out'], [36, -46], [48, -40], [72, 0]] },
  'tobin torch': { scale: [[0, [100, 100], 'hold'], [22, [0, 0], 'hold']] }, 'hero torch': { scale: [[0, [0, 0], 'hold'], [48, [100, 100], 'hold']] },
  'torch given': { scale: [[0, [0, 0], 'hold'], [22, [136, 136], 'hold'], [48, [0, 0], 'hold']] },
  'torch thrown': { move: [[0, [handX, handY], 'hold'], [22, [handX * 0.9, handY - 8], 'out'], [35, [-10, handY - 74], 'in'], [48, [-handX, handY + 6], 'hold'], [90, [0, 0], 'hold']], turn: [[0, 0, 'hold'], [22, 30, 'lin'], [48, -30, 'hold'], [90, 0, 'hold']] },
  'hero body': { move: [[48, [0, 0], 'out'], [60, [0, -15], 'in'], [72, [0, 0]]], scale: [[48, [100, 100]], [54, [104, 94], 'out'], [62, [97, 104]], [73, [103, 96]], [84, [100, 100]]] },
}), nod('tobin head', 58)]);
// The hero walks from lamp to lamp. One step takes sixteen frames.
const walks: Keys<number[]> = [[0, [0, 0], 'hold']], legs: Keys = [], bob: Keys<number[]> = [], reach: Keys = [];
STOPS.forEach((x, i) => {
  const leave = i ? LIT[i - 1] + 22 : 16, there = LIT[i] - 16, before = i ? STOPS[i - 1] : 0, steps = Math.round((there - leave) / 16), one = (there - leave) / steps;
  walks.push([leave, walked(before), 'lin'], [there, walked(x), 'hold']);
  legs.push([leave, 0]);
  for (let k = 0; k < steps; k++) { legs.push([leave + (k + 0.5) * one, k % 2 ? -24 : 24]); bob.push([leave + k * one, [0, 0], 'out'], [leave + (k + 0.5) * one, [0, -5], 'in']); }
  legs.push([there, 0, 'hold']); bob.push([there, [0, 0], 'hold']);
  reach.push([there - 4, 0, 'out'], [LIT[i], -58], [LIT[i] + 8, -52], [LIT[i] + 24, 0, 'hold']);
});
const around = legs.map(([t, v, e]): Key => [t, -v, e]);
scene('lighting', 0, [alive, done], [360, change(ready, done, 20, 320, {
  hero: { move: walks }, 'hero right leg': { turn: legs }, 'hero left leg': { turn: around }, 'hero right arm': { turn: around }, 'hero body': { move: bob }, 'hero left arm': { turn: reach },
  ...Object.fromEntries(LAMPS.flatMap(([name], i) => [[`${name} light`, { fade: [[0, 0, 'hold'], [LIT[i], 0, 'lin'], [LIT[i] + 7, 100, 'hold']] }], [`${name} pool`, { scale: [[0, [0, 0], 'hold'], [LIT[i], [0, 0], 'over'], [LIT[i] + 30, [100, 50]]] }]])),
}), { 'tobin body': { move: [312, 334].flatMap((t): Keys<number[]> => [[t, [0, 0], 'out'], [t + 10, [0, -14], 'in'], [t + 20, [0, 0], 'hold']]) } }]);
LIT.forEach((frame, i) => mark(`lit ${i + 1}`, 'lighting', frame));
scene('night', 120, [alive, night, each(LANTERNS, (i) => ({ move: [[0, [0, 0]], [120, [i % 2 ? 7 : -7, -12 - (i % 3) * 4]], [LOOP, [0, 0]]] })), each(STARS, (i) => ({ fade: [[0, 100], [60 + i * 40, 45], [150 + i * 20, 100], [LOOP, 100]] }))],
  [330, change(done, night, 50, 230, {
    'bar above': { move: [[0, [0, 0]], [44, [0, 62]]] }, 'bar below': { move: [[0, [0, 0]], [44, [0, -62]]] }, camera: { move: [[10, [-34, -6]], [330, [0, 14]]], scale: [[10, [108, 108]], [330, [100, 100]]] },
    ...each(['windows lit', 'windows light'], () => ({ fade: [[150, 0], [186, 100]] })), ...each(STARS, (i) => ({ fade: [[130 + i * 30, 0], [200 + i * 30, 100]] })),
    ...each(LANTERNS, (i) => ({ fade: [[0, 0, 'hold'], [150 + (i * 37) % 80, 0], [186 + (i * 37) % 80, 100]], move: [[0, [0, 170], 'hold'], [150 + (i * 37) % 80, [0, 170], 'out'], [329, [0, 0]]] })),
  })]);
// the bars close over the night and open again on the next evening
const bars: Motion = {
  'bar above': { move: [[0, [0, 62]], [44, [0, H / 2 + 2], 'hold'], [56, [0, H / 2 + 2]], [109, [0, 0]]] }, 'bar below': { move: [[0, [0, -62]], [44, [0, -H / 2 - 2], 'hold'], [56, [0, -H / 2 - 2]], [109, [0, 0]]] },
};
scene('evening', 0, [alive, evening], [110, change(night, evening, 48, 49, bars)]);

const out = JSON.stringify(file('Story world', W, H), (_, v) => (typeof v === 'number' ? +v.toFixed(2) : v));
await Bun.write(process.argv[2], out);
console.log(process.argv[2], out.length, 'bytes,', Bun.gzipSync(out).length, 'gzipped');
