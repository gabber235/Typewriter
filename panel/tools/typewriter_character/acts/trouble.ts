// When something needs attention, or went wrong.
import { DROPS, SPARKS } from '../props';
import { again, blink, both, brows, cheeks, each, eyes, eyesFor, gather, holding, jolt, later, look, mix, mouth, mouthFor, pageAt, pop, popFor, ripple } from '../moves';
import { act, Key, Motion, settle } from '../../lottie/writer';

act('surprised', {
  once: [130, ripple(10), blink(86, 100), mouthFor('oh', 5, 92, 125), popFor(8, 90, 'exclamation'),
    { body: {
        move: [[0, [0, 0], 'hold'], [6, [0, 0], 'out'], [16, [0, -46], 'in'], [28, [0, 0], 'hold']], turn: [[6, 0, 'out'], [16, -7], [30, -4], [84, -4], [104, 0]],
        scale: [[0, [100, 100], 'out'], [6, [108, 85], 'out'], [14, [92, 113]], [28, [105, 92], 'out'], [36, [97, 105]], [84, [98, 103]], [104, [100, 100]]],
      },
      shadow: { scale: [[6, [100, 100], 'out'], [16, [82, 82], 'in'], [28, [104, 104]], [40, [100, 100]]] },
      eyes: { scale: [[4, [100, 100], 'over'], [14, [128, 128]], [84, [122, 122]], [102, [100, 100]]] },
      ...Object.fromEntries(['brow left', 'brow right'].map((b, i) => [b, { fade: [[4, 0, 'lin'], [9, 100, 'hold'], [88, 100], [98, 0]], turn: [[0, i ? 8 : -8, 'hold'], [105, 0, 'hold']], move: [[4, [0, 0], 'over'], [16, [0, -3]], [88, [0, -3]], [100, [0, 0]]] }])),
      exclamation: { turn: [[8, -20, 'over'], [28, 8], [90, 8, 'hold'], [129, 0]] },
      page: { move: [[4, [0, 0], 'over'], [18, [0, -74]], [84, [0, -66]], [110, [0, 0]]] },
      lever: { turn: [[4, 0, 'over'], [16, 44], [84, 40], [104, 0]] } }],
  still: 40,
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
  loop: [180, holding('warning'), pageAt(74), mouth('frown'), brows(20, 0), cheeks(20), look([0, [0, 0]], [30, [-13, 3]], [84, [13, 3]], [138, [0, 0]]), blink(80, 134),
    { body: { move: tremble, scale: [[0, [100, 100]], [90, [101, 98]], [180, [100, 100]]] },
      warning: { scale: again(3, 60, [[0, [100, 100], 'out'], [10, [116, 116]], [30, [100, 100]]]), turn: again(3, 60, [[4, 0], [10, -6], [18, 6], [26, 0]]) },
      sweat: { fade: [[0, 0, 'hold'], [44, 0], [54, 100, 'hold'], [100, 100], [116, 0, 'hold']], move: [[0, [0, 0], 'hold'], [54, [0, 0], 'in'], [116, [4, 50], 'hold'], [179, [0, 0]]] },
      lever: { turn: [[0, -18], [90, -12], [180, -18]] } }],
  still: 66,
});

const shut = mix(holding('lock'), mouth('flat mouth'), brows(-14, 6), cheeks(20), pageAt(-10));
const refuse: Key[] = [[0, 0, 'out'], [7, -11], [17, 11], [27, -9], [37, 7], [48, 0]];
act('locked', {
  once: [44, gather(), { lock: { scale: [[4, [0, 0], 'over'], [22, [100, 100]]], move: [[4, [0, -40], 'in'], [16, [0, 0]]] } }],
  loop: [210, shut, blink(24, 150), look([0, [0, 0]], [108, [0, 9]], [170, [0, 0]]),
    { body: { move: both(later(34, refuse), (v) => [v, 0]), turn: later(34, refuse).map(([t, v, e]) => [t, v * 0.22, e] as Key), scale: [[100, [100, 100]], [150, [99.4, 101.6]], [210, [100, 100]]] },
      shackle: { move: again(2, 14, later(104, [[0, [0, 0], 'out'], [4, [0, -9], 'in'], [10, [0, 0], 'hold']])) },
      lock: { turn: later(36, [[0, 0], [8, 7], [18, -7], [28, 5], [38, -3], [52, 0]]) } },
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
    spring: { scale: [[0, [100, 0], 'hold'], [3, [100, 0], 'out'], [9, [100, 100], 'hold']] }, 'key !': { move: both(settle(0, 3, 0, 1, 54), out), turn: settle(0, 3, 0, 34, 54) },
    eyes: { move: [[0, [0, 0]], [8, [0, -5]], [40, [0, 5]]] }, smile: { scale: [[0, [100, 100]], [6, [0, 0], 'hold']] }, frown: { scale: [[0, [0, 0], 'hold'], [8, [0, 0], 'over'], [22, [100, 100], 'hold']] }, cheeks: { fade: [[0, 55], [30, 15]] } },
    Object.fromEntries(['left', 'right'].flatMap((s) => [[`eye ${s}`, { fade: [[0, 100, 'hold'], [22, 100, 'lin'], [27, 0, 'hold']] }], [`sad eye ${s}`, { fade: [[0, 0, 'hold'], [22, 0, 'lin'], [27, 100, 'hold']] }]]))],
  loop: [SAD, eyes('sad eye'), mouth('frown'), cheeks(15), blink(70), {
    body: { scale: [[0, [101.2, 96.5]], [85, [100.8, 97.4]], [SAD, [101.2, 96.5]]] }, page: { move: down, turn: [[0, 8.6], [85, 9.4], [SAD, 8.6]] }, lever: { turn: -32 }, spring: { scale: [100, 100] },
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

const PULLED = 14; // how far the plug hangs from the wall
const wired = mix(holding('cable', 'plug', 'wall'), { cable: { scale: [80, 100] }, plug: { move: [-PULLED, 0] } });
const zap = (at: number): Motion => each(SPARKS, (i) => ({ scale: [[at + i * 2, [0, 0], 'out'], [at + i * 2 + 5, [115, 115], 'hold'], [at + i * 2 + 9, [115, 115], 'in'], [at + i * 2 + 16, [0, 0], 'hold']] }));
act('disconnected', {
  once: [56, zap(8), jolt(6, [-6, 0], -3), wired,
    { plug: { scale: [[0, [0, 0], 'over'], [16, [100, 100]]], move: [[0, [14, 0], 'hold'], [8, [14, 0], 'out'], [20, [-26, 0]], [36, [-PULLED, 0]]] }, wall: { scale: [[0, [0, 0], 'over'], [16, [100, 100]]] }, cable: { scale: [[0, [100, 100], 'hold'], [8, [100, 100], 'out'], [20, [66, 100]], [36, [80, 100]]] },
      dark: { fade: [[8, 0, 'hold'], [10, 60, 'hold'], [14, 10, 'hold'], [18, 62, 'hold'], [24, 20], [40, 52]] } }],
  loop: [220, wired, zap(20), zap(136), eyes('flat eye'), mouth('flat mouth'), cheeks(0), pageAt(-22, 4), look([0, [0, 4]], [40, [12, 7]], [150, [0, 4]]),
    { dark: { fade: [[0, 52], [22, 52, 'hold'], [25, 25, 'hold'], [29, 58, 'hold'], [33, 35, 'hold'], [38, 52], [138, 52, 'hold'], [141, 28, 'hold'], [146, 52]] }, lever: { turn: -34 }, 'flat mouth': { scale: [80, 100] },
      body: { scale: [[0, [101.4, 96.5]], [110, [100.6, 98]], [220, [101.4, 96.5]]] }, plug: { turn: [[0, 0], [22, 0], [28, -8], [38, 5], [48, 0]] } }],
  still: 28,
});

const TRY = 90, reach = (at: number): Key[] => [[at, 0], [at + 14, -0.6, 'in'], [at + 26, 1, 'over'], [at + 40, 1], [at + 52, 0.9, 'in'], [at + 62, -0.35], [at + 78, 0]];
const tries = [...reach(0), ...reach(TRY)];
act('reconnecting', {
  once: [30, gather(), look([0, [0, 0]], [2, [14, 9]])],
  loop: [TRY * 2, wired, zap(26), zap(26 + TRY), brows(-14, 5), mouth('flat mouth'), look([0, [14, 9]], [72, [0, 2]], [88, [14, 9]], [162, [0, 2]], [178, [14, 9]]), blink(70, 160),
    { plug: { move: both(tries, (v) => [-PULLED + v * 32, 0]) }, cable: { scale: both(tries, (v) => [80 + v * 43, 100]) }, wall: { turn: [[25, 0, 'out'], [29, 5], [36, -3], [44, 0], [115, 0, 'out'], [119, 5], [126, -3], [134, 0]] },
      dark: { fade: again(2, TRY, [[0, 30], [25, 30, 'hold'], [27, 0, 'hold'], [52, 0, 'hold'], [54, 30, 'hold'], [57, 5, 'hold'], [60, 30]]) },
      body: { turn: both(tries, (v) => [v]).map(([t, [v], e]) => [t, v * 3.4, e] as Key), move: both(tries, (v) => [v * 7, 0]) } }],
  still: 20,
});
