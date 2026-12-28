// While it is busy.
import { DOTS, TRAILS } from '../props';
import { KEYS, LINES, TYPED } from '../typewriter';
import { again, blink, both, brows, each, gather, holding, jolt, later, look, mix, mouth, pageAt, pop, written } from '../moves';
import { act, Key, Motion } from '../../lottie/writer';

// ---------- timing of a typed line, shared by the carriage, keys, ink and eyes ----------
const LINE = 64, TYPING = 312, letters = 'DKESYAUFQGWJTSRKAEFYDUGQ';
const carriage: Key<number[]>[] = [], struck: Key[] = [], gaze: Key<number[]>[] = [], feed: Key[] = [], pull: Key[] = [];
const press: Record<string, Key[]> = {}, ink: Key[][] = [[], [], [], []];
for (let l = 0; l < 4; l++) {
  const s = l * LINE;
  for (let k = 0; k < 6; k++) {
    const f = s + k * 8, x = 50 - k * 17;
    carriage.push([f, [x, 0], 'out'], [f + 5, [x - 17, 0], 'hold']);
    struck.push([f, 0, 'out'], [f + 2, 2.4, 'io'], [f + 7, 0, 'hold']);
    gaze.push([f, [10 - k * 3.4, 6], 'out']);
    (press[letters[l * 6 + k]] ??= [[0, 0, 'hold']]).push([Math.max(1, f - 3), 0, 'in'], [f + 1, 5.5, 'over'], [f + 11, 0, 'hold']);
    ink[l].push([f + 1, k / 6, 'out'], [f + 5, (k + 1) / 6, 'hold']);
  }
  carriage.push([s + 49, [-52, 0], 'in'], [s + 62, [50, 0], 'hold']);
  pull.push([s + 45, 0, 'io'], [s + 51, 32, 'over'], [s + 63, 0, 'hold']);
  if (l < 3) feed.push([s + 48, -l * 24, 'over'], [s + 60, -(l + 1) * 24, 'hold']);
}
feed.unshift([0, 0, 'hold']);
feed.push([256, -72, 'io'], [262, -60, 'in'], [280, -330, 'hold'], [281, 130, 'out'], [TYPING, 0]);
gaze.push([254, [0, 6], 'io'], [264, [0, -10], 'hold'], [284, [0, -10]], [TYPING, [10, 6]]);
carriage.push([TYPING, [50, 0]]);

act('loading', {
  loop: [TYPING, blink(112),
    { body: { move: both(struck, (v) => [0, v]) }, carriage: { move: carriage }, sheet: { move: both(feed, (v) => [0, v]) }, eyes: { move: gaze }, lever: { turn: pull } },
    Object.fromEntries(KEYS.flatMap(({ name }) => (press[name.slice(4)] ? [[name, { move: both(press[name.slice(4)], (v) => [0, v]) }]] : []))),
    Object.fromEntries(LINES.flatMap((words, i) => words.map((w) => [w.name, {
      // how much of this word shows when a part of the line is typed
      scale: both([[0, 0, 'hold'], ...ink[i], [281, 0, 'hold']], (v) => [100 * Math.min(1, Math.max(0, (v - w.from) / (w.to - w.from))), 100]),
    }]))),
    each(TYPED.map((c) => `typed ${c}`), (i) => {
      const s = 18 + i * 42, dx = [-150, 140, -178, 168, -138, 158][i], up = -78 - (i % 3) * 18;
      return {
        fade: [[0, 0, 'hold'], [s, 0, 'out'], [s + 6, 100, 'hold'], [s + 34, 100], [s + 58, 0, 'hold']],
        move: [[0, [0, 30], 'hold'], [s, [dx * 0.4, 30], 'out'], [s + 58, [dx, up], 'hold'], [TYPING, [0, 30]]],
        turn: [[0, 0, 'hold'], [s, 0, 'out'], [s + 58, Math.sign(dx) * 28, 'hold'], [TYPING, 0]],
      };
    })],
  still: 166,
});

// The same strokes without a pause, while the page keeps its place: the panel shows what is on it.
const WRITING = letters.length * 8;
act('writing', {
  loop: [WRITING, blink(100),
    { body: { move: again(letters.length, 8, [[0, [0, 0], 'out'], [2, [0, 2.4]], [7, [0, 0], 'hold']]) }, eyes: { move: [[0, [-7, -9]], [82, [7, -9]], [96, [-7, -9]], [178, [7, -9]], [WRITING, [-7, -9]]] } },
    Object.fromEntries([...new Set(letters)].map((c) => [`cap ${c}`, { move: [...letters].flatMap((l, i): Key<number[]>[] => (l === c ? later(i * 8, [[i ? 0 : 1, [0, 0], 'in'], [3, [0, 5.5], 'over'], [8, [0, 0], 'hold']]) : [])) }]))],
  still: 3,
});

const wonder = mix(holding('bubble'), brows(0, 1, 14, -2), mouth('flat mouth'), { 'flat mouth': { move: [9, 0], turn: -10 } });
act('thinking', {
  once: [40, gather(), pop(8, 'bubble'), look([0, [0, 0]], [2, [12, -6]])],
  loop: [240, wonder, look([0, [12, -6]], [128, [-10, -6]], [196, [12, -6]]), blink(126, 194),
    { body: { turn: [[0, -3], [120, -3], [146, 2.4], [190, 2.4], [216, -3], [240, -3]], scale: again(2, 120, [[0, [100, 100]], [60, [99.2, 102]], [120, [100, 100]]]) },
      bubble: { move: [[0, [0, 0]], [120, [0, -9]], [240, [0, 0]]] } },
    each(DOTS, (i) => ({ move: again(3, 80, later(i * 11, [[0, [0, 0]], [12, [0, -11]], [26, [0, 0]]])), scale: again(3, 80, later(i * 11, [[0, [100, 100]], [12, [118, 118]], [26, [100, 100]]])) }))],
  still: 23,
});

// The glass goes over one eye, over the other and up to the page. What is behind it is large.
const RIGHT: [number, number] = [-113, -37], LEFT: [number, number] = [-187, -37], PAGE: [number, number] = [-150, -154];
act('searching', {
  once: [34, gather(), pop(6, 'glass'), written(1, 2, 3), { glass: { move: [[0, [0, 0]], [30, RIGHT]] }, 'eye right': { scale: [[18, [100, 100]], [34, [146, 146]]] } }],
  loop: [300, holding('glass'), written(1, 2, 3), pageAt(64), mouth('oh'),
    { oh: { scale: [55, 55] },
      glass: { move: [[0, RIGHT], [50, RIGHT], [80, LEFT], [130, LEFT], [160, [-196, -150]], [200, [-108, -150]], [222, [-190, -126]], [256, [-112, -128]], [300, RIGHT]], turn: [[50, 0], [80, 16], [130, 16], [160, -6], [256, 6], [300, 0]] },
      eyes: { move: [[0, [5, 2]], [50, [5, 2]], [80, [-5, 2]], [130, [-5, 2]], [156, [-12, -10]], [200, [10, -10]], [222, [-11, -7]], [256, [10, -7]], [300, [5, 2]]] },
      'eye right': { scale: [[0, [146, 146]], [24, [146, 146], 'in'], [28, [146, 12], 'out'], [37, [146, 146]], [52, [146, 146]], [72, [92, 92]], [278, [92, 92]], [298, [146, 146]]] },
      'eye left': { scale: [[0, [92, 92]], [58, [92, 92]], [78, [146, 146]], [102, [146, 146], 'in'], [106, [146, 12], 'out'], [115, [146, 146]], [132, [146, 146]], [150, [92, 92]]] },
      body: { turn: [[0, 2], [50, 2], [80, -2], [130, -2], [160, -1], [200, 1], [222, -1], [256, 1], [300, 2]], scale: [[130, [100, 100]], [158, [98, 104]], [256, [98, 104]], [290, [100, 100]]] } }],
  still: 14,
});

const STORE = 150, FOLDER = holding('folder', 'folder front');
act('saving', {
  once: [40, gather(), pop(6, 'folder', 'folder front')],
  loop: [STORE, FOLDER, written(0, 1, 2, 3), blink(118),
    look([0, [0, -10]], [44, [15, 0]], [72, [15, 9]], [114, [0, -10]]),
    { page: { move: [[0, [0, 0]], [12, [0, 14], 'out'], [34, [0, -110], 'hold'], [39, [0, 100], 'hold'], [84, [0, 100], 'over'], [116, [0, 0]]] },
      filed: {
        fade: [[0, 0, 'hold'], [34, 0, 'lin'], [38, 100, 'hold'], [88, 100, 'hold'], [92, 0]],
        move: [[0, [0, 0], 'hold'], [38, [0, 0], 'out'], [57, [168, -40], 'in'], [76, [262, 250], 'out'], [88, [262, 312], 'hold'], [149, [262, 312], 'hold'], [STORE, [0, 0]]],
        scale: [[0, [100, 100], 'hold'], [34, [100, 100]], [74, [46, 46], 'hold'], [149, [46, 46], 'hold'], [STORE, [100, 100]]],
        turn: [[0, 0, 'hold'], [36, 0], [56, 16], [76, 0]],
      } },
    ...['folder', 'folder front'].map((n): Motion => ({ [n]: { scale: [[72, [100, 100]], [82, [108, 88], 'out'], [94, [96, 106]], [106, [100, 100]]] } })),
    { body: { scale: [[0, [100, 100]], [12, [105, 92], 'out'], [24, [97, 105]], [34, [100, 100]]] } }],
  still: 64,
});

const FLIGHT = 210;
act('publishing', {
  loop: [FLIGHT, written(0, 1, 2, 3), look([0, [0, -8]], [40, [-3, -12]], [86, [16, -12]], [140, [0, -8]]), blink(134, 190),
    { page: { move: [[0, [0, 0]], [14, [0, 18], 'out'], [38, [0, -110], 'hold'], [43, [0, 100], 'hold'], [142, [0, 100], 'over'], [180, [0, 0]]] },
      filed: { fade: [[0, 0, 'hold'], [38, 0, 'lin'], [42, 100, 'hold'], [62, 100, 'lin'], [66, 0, 'hold']], move: [[0, [0, 0], 'hold'], [44, [0, 0]], [66, [0, -46], 'hold'], [209, [0, -46], 'hold'], [FLIGHT, [0, 0]]], scale: [[0, [100, 100], 'hold'], [44, [100, 100]], [66, [44, 14], 'hold'], [209, [44, 14], 'hold'], [FLIGHT, [100, 100]]] },
      plane: {
        scale: [[0, [0, 0], 'hold'], [54, [0, 0], 'over'], [72, [118, 118], 'hold'], [100, [118, 118], 'lin'], [130, [64, 64], 'lin'], [139, [0, 0], 'hold']],
        move: [[0, [0, 45], 'hold'], [58, [0, 45]], [76, [-4, 34]], [94, [-52, 62], 'in'], [132, [290, -92], 'hold'], [209, [290, -92], 'hold'], [FLIGHT, [0, 45]]],
        turn: [[0, 0, 'hold'], [60, 0], [76, -10], [94, -26], [132, -30, 'hold'], [209, -30, 'hold'], [FLIGHT, 0]],
      },
      body: { scale: [[0, [100, 100]], [14, [106, 91], 'out'], [27, [96, 106]], [38, [100, 100]], [92, [100, 100]], [104, [104, 94], 'out'], [118, [98, 103]], [132, [100, 100]]], turn: [[80, 0], [96, -4, 'in'], [110, 4], [140, 0]] },
      cheeks: { fade: [[60, 55], [90, 100], [150, 100], [180, 55]] } },
    each(TRAILS, (i) => ({ fade: [[0, 0, 'hold'], [116 + i * 2, 70, 'hold'], [128 + i * 2, 70], [146 + i * 2, 0, 'hold']], scale: [[0, [0, 100], 'hold'], [116 + i * 2, [0, 100], 'out'], [130 + i * 2, [100, 100], 'hold'], [209, [100, 100], 'hold'], [FLIGHT, [0, 100]]], move: [[0, [0, 0], 'hold'], [118 + i * 2, [0, 0]], [146 + i * 2, [96, -43], 'hold'], [209, [96, -43], 'hold'], [FLIGHT, [0, 0]]] }))],
  still: 84,
});

const crank = (at: number) => mix(jolt(at + 14, [-3, 2], 1.6), {
  wrench: { turn: [[at, 22, 'in'], [at + 15, 66, 'over'], [at + 27, 62], [at + 50, 22]] },
  gear: { turn: [[at, (at / 60) * 45], [at + 15, (at / 60) * 45, 'over'], [at + 34, (at / 60 + 1) * 45]] },
});
act('updating', {
  once: [40, gather(), pop(6, 'wrench'), pop(12, 'gear'), look([0, [0, 0]], [4, [15, -6]])],
  loop: [240, holding('wrench', 'gear'), pageAt(62), crank(0), crank(60), crank(120), mouth('flat mouth'), brows(-8, 5), look([0, [15, -6]], [178, [0, -8]], [226, [15, -6]]), blink(174, 222),
    { wrench: { turn: [[238, 22]] }, gear: { turn: [[180, 135], [236, 180, 'hold'], [239, 180, 'hold'], [240, 0]] }, 'flat mouth': { turn: [[0, 0], [14, -14], [30, 0], [60, 0], [74, -14], [90, 0], [120, 0], [134, -14], [150, 0]] } }],
  still: 14,
});
