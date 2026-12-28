// While it is busy.
import { fold, TRAILS } from '../fold';
import { DOTS } from '../props';
import { KEYS, LINES, TYPED } from '../typewriter';
import { again, blink, both, brows, each, gather, gaze, holding, jolt, later, look, mix, mouth, pageAt, pop, written } from '../moves';
import { act, Key, Motion } from '../../lottie/writer';

// ---------- timing of a typed line, shared by the carriage, keys, ink and eyes ----------
// it waits a moment with a new page before it starts to type
const WAIT = 14, LINE = 64, TYPING = 312 + WAIT, letters = 'DKESYAUFQGWJTSRKAEFYDUGQ';
const carriage: Key<number[]>[] = [[0, [50, 0], 'hold']], struck: Key[] = [[0, 0, 'hold']], glances: Key<number[]>[] = [[0, [10, 6], 'hold']], feed: Key[] = [], pull: Key[] = [];
const press: Record<string, Key[]> = {}, ink: Key[][] = [[], [], [], []];
for (let l = 0; l < 4; l++) {
  const s = WAIT + l * LINE;
  for (let k = 0; k < 6; k++) {
    const f = s + k * 8, x = 50 - k * 17;
    carriage.push([f, [x, 0], 'out'], [f + 5, [x - 17, 0], 'hold']);
    struck.push([f, 0, 'out'], [f + 2, 2.4, 'io'], [f + 7, 0, 'hold']);
    glances.push([f, [10 - k * 3.4, 6], 'out']);
    (press[letters[l * 6 + k]] ??= [[0, 0, 'hold']]).push([Math.max(1, f - 3), 0, 'in'], [f + 1, 5.5, 'over'], [f + 11, 0, 'hold']);
    ink[l].push([f + 1, k / 6, 'out'], [f + 5, (k + 1) / 6, 'hold']);
  }
  carriage.push([s + 49, [-52, 0], 'in'], [s + 62, [50, 0], 'hold']);
  pull.push([s + 45, 0, 'io'], [s + 51, 32, 'over'], [s + 63, 0, 'hold']);
  if (l < 3) feed.push([s + 48, -l * 24, 'over'], [s + 60, -(l + 1) * 24, 'hold']);
}
feed.unshift([0, 0, 'hold']);
const done = WAIT + LINE * 4;
feed.push([done, -72, 'io'], [done + 6, -60, 'in'], [done + 24, -330, 'hold'], [done + 25, 130, 'out'], [TYPING, 0]);
glances.push([done - 2, [0, 6], 'io'], [done + 8, [0, -10], 'hold'], [done + 28, [0, -10]], [TYPING, [10, 6]]);
carriage.push([TYPING, [50, 0]]);

act('loading', {
  loop: [TYPING, blink(126),
    { body: { move: both(struck, (v) => [0, v]) }, carriage: { move: carriage }, sheet: { move: both(feed, (v) => [0, v]) }, lever: { turn: pull } }, gaze(glances),
    Object.fromEntries(KEYS.flatMap(({ name }) => (press[name.slice(4)] ? [[name, { move: both(press[name.slice(4)], (v) => [0, v]) }]] : []))),
    Object.fromEntries(LINES.flatMap((words, i) => words.map((w) => [w.name, {
      // how much of this word shows when a part of the line is typed
      scale: both([[0, 0, 'hold'], ...ink[i], [done + 25, 0, 'hold']], (v) => [100 * Math.min(1, Math.max(0, (v - w.from) / (w.to - w.from))), 100]),
    }]))),
    each(TYPED.map((c) => `typed ${c}`), (i) => {
      const s = WAIT + 18 + i * 42, dx = [-150, 140, -178, 168, -138, 158][i], up = -78 - (i % 3) * 18;
      return {
        fade: [[0, 0, 'hold'], [s, 0, 'out'], [s + 6, 100, 'hold'], [s + 34, 100], [s + 58, 0, 'hold']],
        move: [[0, [0, 30], 'hold'], [s, [dx * 0.4, 30], 'out'], [s + 58, [dx, up], 'hold'], [TYPING, [0, 30]]],
        turn: [[0, 0, 'hold'], [s, 0, 'out'], [s + 58, Math.sign(dx) * 28, 'hold'], [TYPING, 0]],
      };
    })],
  still: 180,
});

// The same strokes without a pause, while the page keeps its place: the panel shows what is on it.
const WRITING = letters.length * 8;
act('writing', {
  loop: [WRITING, blink(100),
    { body: { move: again(letters.length, 8, [[0, [0, 0], 'out'], [2, [0, 2.4]], [7, [0, 0], 'hold']]) } },
    gaze([[0, [-7, -9]], [82, [7, -9]], [96, [-7, -9]], [178, [7, -9]], [WRITING, [-7, -9]]]),
    Object.fromEntries([...new Set(letters)].map((c) => [`cap ${c}`, { move: [...letters].flatMap((l, i): Key<number[]>[] => (l === c ? later(i * 8, [[i ? 0 : 1, [0, 0], 'in'], [3, [0, 5.5], 'over'], [8, [0, 0], 'hold']]) : [])) }]))],
  still: 3,
});

const wonder = mix(holding('bubble'), brows(0, 4, 12, 3), mouth('flat mouth'), { 'flat mouth': { move: [9, 0], turn: -10 } });
act('thinking', {
  once: [40, gather(), pop(8, 'bubble'), look([0, [0, 0]], [2, [12, -2]])],
  loop: [240, wonder, look([0, [12, -2]], [128, [-10, -2]], [196, [12, -2]]), blink(126, 194),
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
    { // its mouth keeps out of the way of the glass
      oh: { scale: [55, 55], move: [[0, [-30, 0]], [50, [-30, 0]], [80, [30, 0]], [130, [30, 0]], [160, [0, 0]], [270, [0, 0]], [300, [-30, 0]]] },
      glass: { move: [[0, RIGHT], [50, RIGHT], [80, LEFT], [130, LEFT], [160, [-196, -150]], [200, [-108, -150]], [222, [-190, -126]], [256, [-112, -128]], [300, RIGHT]], turn: [[50, 0], [80, 16], [130, 16], [160, -6], [256, 6], [300, 0]] },
      eyes: { move: [[0, [5, 2]], [50, [5, 2]], [80, [-5, 2]], [130, [-5, 2]], [156, [-12, -10]], [200, [10, -10]], [222, [-11, -7]], [256, [10, -7]], [300, [5, 2]]] },
      'eye right': { scale: [[0, [146, 146]], [24, [146, 146], 'in'], [28, [146, 12], 'out'], [37, [146, 146]], [52, [146, 146]], [72, [92, 92]], [278, [92, 92]], [298, [146, 146]]] },
      'eye left': { scale: [[0, [92, 92]], [58, [92, 92]], [78, [146, 146]], [102, [146, 146], 'in'], [106, [146, 12], 'out'], [115, [146, 146]], [132, [146, 146]], [150, [92, 92]]] },
      body: { turn: [[0, 2], [50, 2], [80, -2], [130, -2], [160, -1], [200, 1], [222, -1], [256, 1], [300, 2]], scale: [[130, [100, 100]], [158, [98, 104]], [256, [98, 104]], [290, [100, 100]]] } }],
  still: 14,
});

const STORE = 150, FOLDER = holding('folder', 'folder front');
act('saving', {
  once: [40, gather(), pop(6, 'folder'), pop(6, 'folder front')],
  loop: [STORE, FOLDER, written(0, 1, 2, 3), blink(118),
    look([0, [0, -10]], [44, [15, 0]], [72, [15, 9]], [114, [0, -10]]),
    { page: { move: [[0, [0, 0]], [12, [0, 14], 'out'], [34, [0, -126], 'hold'], [39, [0, 100], 'hold'], [84, [0, 100], 'over'], [116, [0, 0]]] },
      filed: {
        fade: [[0, 0, 'hold'], [34, 0, 'lin'], [38, 100, 'hold'], [88, 100, 'hold'], [92, 0]],
        move: [[0, [0, 0], 'hold'], [38, [0, 0], 'out'], [57, [168, -30], 'in'], [76, [262, 266], 'out'], [88, [262, 328], 'hold'], [149, [262, 328], 'hold'], [STORE, [0, 0]]],
        scale: [[0, [100, 100], 'hold'], [34, [100, 100]], [74, [46, 46], 'hold'], [149, [46, 46], 'hold'], [STORE, [100, 100]]],
        turn: [[0, 0, 'hold'], [36, 0], [56, 16], [76, 0]],
      } },
    ...['folder', 'folder front'].map((n): Motion => ({ [n]: { scale: [[72, [100, 100]], [82, [108, 88], 'out'], [94, [96, 106]], [106, [100, 100]]] } })),
    { body: { scale: [[0, [100, 100]], [12, [105, 92], 'out'], [24, [97, 105]], [34, [100, 100]]] } }],
  still: 64,
});

// it lifts its page out, folds it into a plane and lets that go
const FLIGHT = 260, FOLDS = 48, FLIES = 142;
act('publishing', {
  loop: [FLIGHT, written(0, 1, 2, 3), fold(FOLDS, FLIGHT), look([0, [0, -8]], [36, [-4, -12]], [57, [4, -12]], [82, [-4, -12]], [104, [0, -12]], [FLIES + 4, [16, -12]], [204, [0, -8]]), blink(190, 236),
    { page: { move: [[0, [0, 0]], [14, [0, 18], 'out'], [38, [0, -126], 'hold'], [43, [0, 100], 'hold'], [190, [0, 100], 'over'], [230, [0, 0]]] },
      filed: { fade: [[0, 0, 'hold'], [38, 100, 'hold'], [44, 0, 'hold']] },
      folding: {
        scale: [[0, [0, 0], 'hold'], [40, [100, 100], 'hold'], [112, [100, 100]], [134, [92, 62], 'hold'], [FLIES + 8, [92, 62], 'lin'], [FLIES + 42, [40, 27], 'in'], [FLIES + 50, [0, 0], 'hold']],
        move: [[0, [0, 0], 'hold'], [44, [0, 0]], [66, [0, -8]], [112, [0, -8]], [FLIES, [-44, 4], 'in'], [FLIES + 48, [300, -150], 'hold'], [FLIGHT - 1, [300, -150], 'hold'], [FLIGHT, [0, 0]]],
      },
      heading: { turn: [[0, 0, 'hold'], [110, 0], [136, 62, 'hold'], [FLIES + 6, 62], [FLIES + 48, 52, 'hold'], [FLIGHT - 1, 52, 'hold'], [FLIGHT, 0]] },
      'wing far': { scale: [[0, [100, 100], 'hold'], [112, [100, 100]], [132, [88, 100], 'hold'], [FLIGHT - 1, [88, 100], 'hold'], [FLIGHT, [100, 100]]] },
      'wing near': { scale: [[0, [100, 100], 'hold'], [112, [100, 100]], [132, [66, 100], 'hold'], [FLIGHT - 1, [66, 100], 'hold'], [FLIGHT, [100, 100]]] },
      keel: { scale: [[0, [0, 100], 'hold'], [114, [0, 100]], [134, [100, 100], 'hold'], [FLIGHT - 1, [100, 100], 'hold'], [FLIGHT, [0, 100]]] },
      body: { scale: [[0, [100, 100]], [14, [106, 91], 'out'], [27, [96, 106]], [38, [100, 100]], [FLIES - 8, [100, 100]], [FLIES + 4, [104, 94], 'out'], [FLIES + 18, [98, 103]], [FLIES + 32, [100, 100]]],
        turn: [[116, 0], [FLIES, -4, 'in'], [FLIES + 14, 4], [FLIES + 44, 0]] },
      cheeks: { fade: [[100, 55], [134, 100], [200, 100], [230, 55]] } },
    each(TRAILS, (i) => ({ scale: [[0, [100, 0], 'hold'], [FLIES + 8 + i * 2, [100, 0], 'out'], [FLIES + 26 + i * 2, [100, 100], 'hold'], [FLIGHT - 1, [100, 100], 'hold'], [FLIGHT, [100, 0]]], fade: [[0, 80, 'hold'], [FLIES + 24, 80, 'lin'], [FLIES + 46, 0, 'hold'], [FLIGHT, 80]] }))],
  still: 136,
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
