// When something needs attention, or went wrong.
import { DROPS, SHUT, SPARKS } from '../props';
import { CABLE } from '../typewriter';
import { again, blink, both, brows, cheeks, each, eyes, eyesFor, gather, holding, jolt, later, look, mix, mouth, mouthFor, pageAt, pop, popFor, ripple } from '../moves';
import { act, Key, Motion, settle } from '../../lottie/writer';

// its eyes are wide, so its whole face is higher to leave room for the open mouth
const stares = mix(holding('exclamation'), mouth('oh'), brows(8, -4), pageAt(66), {
  eyes: { scale: [124, 124], move: [0, -4] }, mouths: { move: [0, -5] }, exclamation: { turn: 8 }, lever: { turn: 38 },
});
act('surprised', {
  once: [70, ripple(10), pop(8, 'exclamation'),
    { body: {
        move: [[0, [0, 0], 'hold'], [6, [0, 0], 'out'], [16, [0, -46], 'in'], [28, [0, 0], 'hold']], turn: [[6, 0, 'out'], [16, -7], [30, -4]],
        scale: [[0, [100, 100], 'out'], [6, [108, 85], 'out'], [14, [92, 113]], [28, [105, 92], 'out'], [36, [97, 105]], [60, [98, 103]]],
      },
      shadow: { scale: [[6, [100, 100], 'out'], [16, [82, 82], 'in'], [28, [104, 104]], [40, [100, 100]]] },
      eyes: { scale: [[4, [100, 100], 'over'], [14, [130, 130]], [40, [124, 124]]], move: [[4, [0, 0], 'over'], [14, [0, -4]]] },
      smile: { scale: [[0, [100, 100]], [5, [0, 0], 'hold']] }, oh: { scale: [[0, [0, 0], 'hold'], [5, [0, 0], 'over'], [17, [118, 118]], [44, [100, 100]]] },
      exclamation: { turn: [[8, -20, 'over'], [28, 8]] },
      page: { move: [[4, [0, 0], 'over'], [18, [0, -76]], [56, [0, -66]]] },
      lever: { turn: [[4, 0, 'over'], [16, 46], [56, 38]] } }],
  loop: [220, stares, blink(70, 84, 176), look([0, [0, -4]], [96, [9, -4]], [150, [-7, -4]], [196, [0, -4]]),
    { body: { turn: [[0, -4], [110, -2.6], [220, -4]], scale: [[0, [98, 103]], [55, [99.4, 101]], [110, [98, 103]], [165, [99.4, 101]], [220, [98, 103]]] },
      oh: { scale: [[0, [100, 100]], [55, [84, 80]], [110, [100, 100]], [165, [84, 80]], [220, [100, 100]]] },
      // it calls for attention once more
      exclamation: { move: [[0, [0, 0]], [116, [0, 0], 'out'], [126, [0, -16], 'in'], [137, [0, 0], 'out'], [143, [0, -4], 'in'], [149, [0, 0]]], scale: [[108, [100, 100]], [116, [108, 90], 'out'], [126, [95, 107]], [138, [106, 93]], [152, [100, 100]]] } }],
  still: 20,
});

const QUESTIONS = ['question 0', 'question 1', 'question 2'];
const lost = mix(holding(...QUESTIONS), mouth('frown'), brows(-4, 6, -14, -1), cheeks(40));
act('confused', {
  once: [44, gather(), pop(6, ...QUESTIONS)],
  loop: [240, lost, look([0, [11, -3]], [116, [-11, 1]], [226, [11, -3]]), blink(112, 222),
    { body: { turn: [[0, 5], [100, 6], [128, -5], [212, -6], [240, 5]] },
      'eye left': { scale: [[0, [86, 72], 'hold'], [112, [86, 72], 'in'], [116, [86, 8], 'out'], [125, [86, 72]], [222, [86, 72], 'in'], [226, [86, 8], 'out'], [235, [86, 72]]] },
      'eye right': { scale: [[0, [114, 114], 'hold'], [112, [114, 114], 'in'], [116, [114, 8], 'out'], [125, [114, 114]], [222, [114, 114], 'in'], [226, [114, 8], 'out'], [235, [114, 114]]] },
      page: { turn: [[0, -3], [120, 4], [240, -3]] }, lever: { turn: [[0, -14], [100, -14], [128, 16], [212, 16], [240, -14]] } },
    each(QUESTIONS, (i) => ({ turn: [[0, 8 - i * 6], [120, -10 + i * 8], [240, 8 - i * 6]], move: [[0, [0, 0]], [80 + i * 30, [0, -13]], [240, [0, 0]]] }))],
  still: 60,
});

const tremble = both(again(18, 10, [[0, 0, 'lin'], [2, 1.8, 'lin'], [6, -1.8, 'lin'], [9, 0, 'hold']] as Key[]), (v) => [v, 0]);
act('worried', {
  once: [40, gather(), pop(8, 'warning')],
  loop: [180, holding('warning'), pageAt(74), mouth('frown'), brows(20, 5), cheeks(20), look([0, [0, 0]], [30, [-13, 3]], [84, [13, 3]], [138, [0, 0]]), blink(80, 134),
    { body: { move: tremble, scale: [[0, [100, 100]], [90, [101, 98]], [180, [100, 100]]] },
      warning: { scale: again(3, 60, [[0, [100, 100], 'out'], [10, [116, 116]], [30, [100, 100]]]), turn: again(3, 60, [[4, 0], [10, -6], [18, 6], [26, 0]]) },
      sweat: { fade: [[0, 0, 'hold'], [44, 0], [54, 100, 'hold'], [100, 100], [116, 0, 'hold']], move: [[0, [0, 0], 'hold'], [54, [0, 0], 'in'], [116, [4, 50], 'hold'], [179, [0, 0]]] },
      lever: { turn: [[0, -18], [90, -12], [180, -18]] } }],
  still: 66,
});

const shut = mix(holding('lock', 'shutter box'), { shutter: { move: [0, SHUT] } }, mouth('flat mouth'), brows(-14, 6), cheeks(20), pageAt(-10));
const refuse: Key[] = [[0, 0, 'out'], [7, -11], [17, 11], [27, -9], [37, 7], [48, 0]];
act('locked', {
  once: [62, gather(), look([0, [0, 0]], [8, [0, 9]], [46, [0, 0]]),
    { 'shutter box': { scale: [[0, [100, 0], 'out'], [10, [100, 100]]] }, shutter: { move: [[0, [0, 0], 'hold'], [10, [0, 0], 'in'], [30, [0, SHUT], 'out'], [35, [0, SHUT - 9], 'in'], [40, [0, SHUT]]] },
      lock: { scale: [[36, [0, 0], 'over'], [52, [100, 100]]] }, shackle: { move: [[36, [0, -9], 'hold'], [50, [0, -9], 'in'], [55, [0, 0]]] } }, jolt(30, [0, 4])],
  loop: [210, shut, blink(24, 150), look([0, [0, 0]], [108, [0, 9]], [170, [0, 0]]),
    { body: { move: both(later(34, refuse), (v) => [v, 0]), turn: later(34, refuse).map(([t, v, e]) => [t, v * 0.22, e] as Key), scale: [[100, [100, 100]], [150, [99.4, 101.6]], [210, [100, 100]]] },
      // something below would like to get out
      shutter: { move: again(2, 14, later(120, [[0, [0, SHUT], 'out'], [4, [0, SHUT - 4], 'in'], [10, [0, SHUT], 'hold']])) },
      lock: { turn: [...later(36, [[0, 0], [8, 12], [18, -12], [28, 8], [38, -5], [52, 0]] as Key[]), ...later(120, [[0, 0], [7, -5], [17, 6], [28, -3], [40, 0]] as Key[])] } },
    eyesFor('flat eye', 32, 84)],
  still: 8,
});

const nothing = mix(holding('glass', 'moth'), pageAt(52), mouth('flat mouth'), { glass: { move: [96, 62], turn: 18 } });
act('nothingFound', {
  once: [50, gather(4), pop(18, 'moth'), { glass: { scale: [[0, [100, 100]]], move: [[0, [-113, -37], 'in'], [26, [96, 70], 'out'], [36, [96, 56]], [46, [96, 62]]], turn: [[0, 0], [26, 26], [44, 18]] } }],
  loop: [260, nothing, brows(10, -2), look([0, [-9, -7]], [56, [9, -8]], [120, [0, -7]], [156, [0, 5]], [226, [-9, -7]]), blink(152, 164, 222),
    { moth: { move: [[0, [-78, 8]], [40, [-40, -44]], [80, [48, -30]], [112, [84, -64]], [150, [20, -84]], [200, [-60, -56]], [260, [-78, 8]]], turn: [[0, -10], [50, 16], [112, 24], [170, -20], [260, -10]] },
      ...Object.fromEntries(['wing left', 'wing right'].map((w) => [w, { scale: again(26, 10, [[0, [100, 100], 'lin'], [5, [32, 100], 'lin'], [10, [100, 100]]]) }])),
      // it shrugs
      body: { scale: [[150, [100, 100]], [162, [97, 106]], [182, [97, 106], 'in'], [194, [104, 94]], [212, [100, 100]]], turn: [[150, 0], [164, 4], [182, 4], [196, 0]] },
      lever: { turn: [[150, 0], [164, 32], [182, 32], [200, 0]] } }],
  still: 78,
});

const shake: Key[] = [[0, 0, 'out'], [4, -13], [9, 12], [14, -9], [19, 6], [24, -3], [29, 0, 'hold']];
const SAD = 170, down: [number, number] = [10, 26];
// its loose key hangs out over the edge
const out = (v: number) => [52 * v, -58 * v];
act('failed', {
  once: [62, { body: { move: both(shake, (v) => [v, 0]), turn: shake.map(([f, v, e]) => [f, v * 0.14, e] as Key), scale: [[0, [100, 100], 'out'], [5, [97, 105]], [24, [99, 102]], [46, [101.2, 96.5]]] },
    page: { move: [[0, [0, 0], 'out'], [6, [2, -16]], [26, down]], turn: [[0, 0, 'over'], [12, 11], [40, 8.6]] }, lever: { turn: [[0, 0, 'out'], [8, 28], [44, -32]] },
    'spring !': { scale: [[0, [100, 0], 'hold'], [3, [100, 0], 'out'], [9, [100, 100], 'hold']] }, 'key !': { move: both(settle(0, 3, 0, 1, 54), out), turn: settle(0, 3, 0, 34, 54) },
    eyes: { move: [[0, [0, 0]], [8, [0, -5]], [40, [0, 5]]] }, smile: { scale: [[0, [100, 100]], [6, [0, 0], 'hold']] }, frown: { scale: [[0, [0, 0], 'hold'], [8, [0, 0], 'over'], [22, [100, 100], 'hold']] }, cheeks: { fade: [[0, 55], [30, 15]] } },
    Object.fromEntries(['left', 'right'].flatMap((s) => [[`eye ${s}`, { fade: [[0, 100, 'hold'], [22, 100, 'lin'], [27, 0, 'hold']] }], [`sad eye ${s}`, { fade: [[0, 0, 'hold'], [22, 0, 'lin'], [27, 100, 'hold']] }]]))],
  loop: [SAD, eyes('sad eye'), mouth('frown'), cheeks(15), blink(70), {
    body: { scale: [[0, [101.2, 96.5]], [85, [100.8, 97.4]], [SAD, [101.2, 96.5]]] }, page: { move: down, turn: [[0, 8.6], [85, 9.4], [SAD, 8.6]] }, lever: { turn: -32 }, 'spring !': { scale: [100, 100] },
    'key !': { move: [[0, [52, -58]], [85, [57, -53]], [SAD, [52, -58]]], turn: [[0, 34], [85, 44], [SAD, 34]] },
    eyes: { move: [[0, [0, 5]], [40, [0, 5]], [52, [7, 5], 'hold'], [96, [7, 5]], [108, [-5, 5], 'hold'], [150, [-5, 5]], [SAD, [0, 5]]] },
    sweat: { fade: [[0, 0, 'hold'], [14, 0], [24, 100, 'hold'], [70, 100], [86, 0, 'hold']], move: [[0, [0, 0], 'hold'], [24, [0, 0], 'in'], [86, [4, 50], 'hold'], [SAD - 1, [0, 0]]] },
  }],
  still: 50,
});

const POUR = 180;
act('sad', {
  once: [44, gather(0, [102, 95]), pop(4, 'cloud')],
  loop: [POUR, holding('cloud'), eyes('sad eye'), mouth('sad mouth'), brows(22, 6), cheeks(20), blink(84), look([0, [0, 7]], [60, [-7, 8]], [120, [0, 7]]),
    { body: { scale: [[0, [102, 95]], [50, [101, 98]], [90, [103, 93]], [POUR, [102, 95]]] }, page: { move: [6, 40], turn: [[0, 6], [90, 7.5], [POUR, 6]] }, lever: { turn: -36 },
      cloud: { move: [[0, [-8, 0]], [90, [8, 3]], [POUR, [-8, 0]]], scale: again(3, 60, [[0, [100, 100]], [30, [103, 97]], [60, [100, 100]]]) } },
    each(DROPS, (i) => {
      const s = 1 + ((i * 17) % 29), falls = (n: number): [Key<number[]>[], Key[]] => [[[s + n, [0, 0], 'in'], [s + n + 29, [0, 126], 'hold'], [s + n + 30, [0, 0], 'hold']], [[s + n, 0, 'lin'], [s + n + 5, 100, 'hold'], [s + n + 23, 100, 'lin'], [s + n + 29, 0, 'hold']]];
      const all = [0, 30, 60, 90, 120].map(falls);
      return { move: all.flatMap((x) => x[0]), fade: all.flatMap((x) => x[1]) };
    })],
  still: 42,
});

const PULLED = 48; // how far the plug hangs from the wall
/** Has the plug this far from the wall, with its cable behind it. */
const plugAt = (keys: Key[]): Motion => ({ plug: { move: both(keys, (v) => [CABLE - v, 0]) }, cable: { scale: both(keys, (v) => [(1 - v / CABLE) * 100, 100]) } });
const wired = mix(holding('plug', 'wall'), plugAt([[0, PULLED]]));
const zap = (at: number): Motion => each(SPARKS, (i) => ({ scale: [[at + i * 2, [0, 0], 'out'], [at + i * 2 + 5, [115, 115], 'hold'], [at + i * 2 + 9, [115, 115], 'in'], [at + i * 2 + 16, [0, 0], 'hold']] }));
const dangling: Key[] = [[0, PULLED], [55, PULLED - 4], [110, PULLED], [165, PULLED + 3], [220, PULLED]];
act('disconnected', {
  once: [70, zap(26), jolt(24, [-6, 0], -3), wired, plugAt([[0, CABLE], [16, 0, 'hold'], [24, 0, 'out'], [38, PULLED + 14], [56, PULLED]]),
    { wall: { scale: [[0, [0, 0], 'over'], [14, [100, 100]]] },
      dark: { fade: [[26, 0, 'hold'], [28, 60, 'hold'], [32, 10, 'hold'], [36, 62, 'hold'], [42, 20], [60, 52]] } }],
  loop: [220, wired, plugAt(dangling), zap(20), zap(136), eyes('flat eye'), mouth('flat mouth'), cheeks(0), pageAt(-22, 4), look([0, [0, 4]], [40, [12, 7]], [150, [0, 4]]),
    { dark: { fade: [[0, 52], [22, 52, 'hold'], [25, 25, 'hold'], [29, 58, 'hold'], [33, 35, 'hold'], [38, 52], [138, 52, 'hold'], [141, 28, 'hold'], [146, 52]] }, lever: { turn: -34 }, 'flat mouth': { scale: [80, 100] },
      body: { scale: [[0, [101.4, 96.5]], [110, [100.6, 98]], [220, [101.4, 96.5]]] } }],
  still: 28,
});

// where the plug is: how far along its cable, how high, and how it is turned. The wall starts at 135.
type Swing = [at: number, along: number, up: number, turn: number, ease?: Key[2]];
/** Swings the plug at the end of its cable. */
const swung = (keys: Swing[]): Motion => ({
  plug: { move: keys.map(([t, x, y, , e]) => [t, [x, y], e] as Key<number[]>), turn: keys.map(([t, , , r, e]) => [t, r, e] as Key) },
  cable: { scale: keys.map(([t, x, y, , e]) => [t, [(Math.hypot(x, y) / CABLE) * 100, 100], e] as Key<number[]>), turn: keys.map(([t, x, y, , e]) => [t, (Math.atan2(y, x) * 180) / Math.PI, e] as Key) },
});
const LOOSE = CABLE - PULLED, TRY = 130, HIT = 28;
// it aims, and strikes the plate above the holes and then below them. Each time the plug tumbles back.
const tries: Swing[] = [
  [0, LOOSE, 0, 0], [10, 90, 5, 5], [19, 84, -4, -6, 'in'], [HIT, 135, -27, -4, 'out'],
  [HIT + 7, 108, -66, -52], [HIT + 19, 86, 8, 26], [HIT + 32, 98, -13, -15], [HIT + 45, 102, 5, 6], [HIT + 58, LOOSE, 0, 0, 'hold'],
  [TRY, LOOSE, 0, 0], [TRY + 10, 86, -5, -6], [TRY + 19, 80, 5, 6, 'in'], [TRY + HIT, 135, 25, 4, 'out'],
  [TRY + HIT + 6, 104, 22, 44], [TRY + HIT + 17, 88, -40, -34], [TRY + HIT + 30, 98, 14, 18], [TRY + HIT + 44, 102, -5, -6], [TRY + HIT + 58, LOOSE, 0, 0, 'hold'], [TRY * 2, LOOSE, 0, 0],
];
/** A blink of light where it strikes the plate. */
const dink = (hits: [at: number, y: number][]): Motion => ({ 'sparkle 2': {
  move: hits.flatMap(([t, y]): Key<number[]>[] => [[t - 1, [96, 280 + y], 'hold'], [t + 14, [96, 280 + y], 'hold']]).concat([[TRY * 2, [96, 280 + hits[0][1]]]]),
  scale: hits.flatMap(([t]): Key<number[]>[] => [[t - 1, [0, 0], 'out'], [t + 4, [120, 120], 'in'], [t + 13, [0, 0], 'hold']]),
  turn: hits.flatMap(([t]): Key[] => [[t - 1, 0], [t + 13, 50, 'hold']]).concat([[TRY * 2, 0]]),
} });
const twice = (first: Key[], second: Key[]): Key[] => [...later(HIT, first), ...later(TRY + HIT, second)];
act('reconnecting', {
  once: [30, gather(), look([0, [0, 0]], [2, [14, 9]])],
  loop: [TRY * 2, wired, swung(tries), dink([[HIT, -34], [TRY + HIT, 32]]), brows(-14, 5), cheeks(80), { dark: { fade: 14 } },
    look([0, [14, 9]], [HIT + 2, [13, -2]], [HIT + 16, [14, 9]], [HIT + 60, [0, -3]], [TRY - 14, [14, 9]], [TRY + HIT + 2, [13, 12]], [TRY + HIT + 14, [14, 1]], [TRY + HIT + 26, [14, 9]], [TRY + HIT + 60, [0, -3]], [TRY * 2 - 14, [14, 9]]),
    blink(HIT, HIT + 72, TRY + HIT, TRY + HIT + 72),
    { 'flat mouth': { scale: twice([[-1, [100, 100]], [2, [0, 0], 'hold'], [28, [0, 0]], [36, [100, 100], 'hold']] as any, [[-1, [100, 100]], [2, [0, 0], 'hold'], [28, [0, 0]], [36, [100, 100], 'hold']] as any) as any },
      smile: { scale: [0, 0] }, oh: { scale: twice([[1, [0, 0], 'over'], [8, [84, 84], 'hold'], [24, [84, 84]], [31, [0, 0], 'hold']] as any, [[1, [0, 0], 'over'], [8, [84, 84], 'hold'], [24, [84, 84]], [31, [0, 0], 'hold']] as any) as any },
      wall: { turn: twice([[0, 0, 'out'], [4, 7], [12, -4], [21, 2], [30, 0, 'hold']], [[0, 0, 'out'], [4, -7], [12, 4], [21, -2], [30, 0, 'hold']]) },
      body: {
        turn: [0, TRY].flatMap((t): Key[] => [[t, 0], [t + 19, -3, 'in'], [t + HIT, 5, 'out'], [t + HIT + 8, -5], [t + HIT + 22, 1.5], [t + HIT + 36, 0, 'hold']]).concat([[TRY * 2, 0]]),
        move: [0, TRY].flatMap((t): Key<number[]>[] => [[t, [0, 0]], [t + 19, [-9, 0], 'in'], [t + HIT, [9, 0], 'out'], [t + HIT + 8, [-10, 0]], [t + HIT + 26, [0, 0], 'hold']]).concat([[TRY * 2, [0, 0]]]),
        scale: [0, TRY].flatMap((t): Key<number[]>[] => [[t, [100, 100]], [t + 19, [103, 96], 'in'], [t + HIT, [97, 104], 'out'], [t + HIT + 9, [104, 95]], [t + HIT + 24, [99, 101]], [t + HIT + 38, [100, 100], 'hold']]).concat([[TRY * 2, [100, 100]]]),
      },
      lever: { turn: twice([[-9, 0, 'in'], [0, 16, 'out'], [8, -24], [24, 8], [38, 0, 'hold']], [[-9, 0, 'in'], [0, 16, 'out'], [8, -24], [24, 8], [38, 0, 'hold']]) } }],
  still: 24,
});
