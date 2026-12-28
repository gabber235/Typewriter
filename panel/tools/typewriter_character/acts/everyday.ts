// When nothing is going on, and when somebody comes or goes.
import { NOTES, SNORES } from '../props';
import { again, blink, breathe, cheeks, each, eyes, eyesFor, gather, gaze, holding, hop, look, mix, mouth, mouthFor, pageAt, pop, ripple, wave } from '../moves';
import { SIDES } from '../typewriter';
import { act, Key, Motion } from '../../lottie/writer';

// it starts at rest, because that is where an act that plays once leaves it
act('idle', {
  loop: [290, breathe(290), blink(96, 222, 231), { page: { turn: [[0, 0], [72, 0.9], [217, -0.7], [290, 0]] } }],
  still: 0,
});

act('greeting', {
  once: [170, hop(0, 34, 3), wave(16, 4), eyesFor('happy eye', 12, 132), mouthFor('grin', 14, 134),
    { body: { turn: [[34, 0], [48, 4], [120, 4], [146, 0]] }, cheeks: { fade: [[8, 55], [24, 100, 'hold'], [126, 100], [150, 55]] }, page: { move: [[10, [0, 0], 'over'], [30, [0, -30]], [130, [0, -30]], [156, [0, 0]]] } }],
  still: 54,
});

const packed = mix(holding('suitcase'), pageAt(-14));
act('sayingGoodbye', {
  once: [50, gather(), pop(8, 'suitcase'), look([0, [0, 0]], [6, [15, 6]], [38, [0, 0]])],
  loop: [230, packed, wave(6, 3), eyesFor('happy eye', 10, 104), look([0, [0, 0]], [136, [15, 7]], [186, [0, 0]]), blink(130, 200), cheeks(85),
    { body: { turn: [[0, 0], [16, 4], [92, 4], [120, 0]], scale: [[118, [100, 100]], [128, [102, 96]], [142, [99, 102]], [156, [100, 100]]] },
      suitcase: { turn: [[140, 0], [148, -5], [158, 3], [168, 0]] } }],
  still: 44,
});

const nap = 240;
const asleep = mix(eyes('closed eye'), pageAt(-24, 5), cheeks(80), { dark: { fade: 34 }, lever: { turn: -34 } });
act('sleeping', {
  loop: [nap, asleep, mouth('oh'),
    { body: { scale: [[0, [102, 95]], [105, [99, 102]], [135, [99, 102]], [nap, [102, 95]]], turn: [[0, -1], [120, 0.6], [nap, -1]] },
      page: { turn: [[0, 5], [120, 3.4], [nap, 5]] },
      oh: { scale: [[0, [50, 45]], [105, [82, 92]], [135, [82, 92]], [nap, [50, 45]]] } },
    each(SNORES, (i) => {
      const s = i * 46, end = s + 146;
      return {
        fade: [[0, 0, 'hold'], [s, 0, 'out'], [s + 16, 100, 'hold'], [s + 104, 100], [end, 0, 'hold']],
        move: [[0, [0, 0], 'hold'], [s, [0, 0], 'lin'], [end, [92, -206], 'hold'], [nap - 1, [92, -206], 'hold'], [nap, [0, 0]]],
        scale: [[0, [38, 38], 'hold'], [s, [38, 38], 'lin'], [end, [124, 124], 'hold'], [nap - 1, [124, 124], 'hold'], [nap, [38, 38]]],
        turn: [[0, -12, 'hold'], [s, -12], [s + 70, 10], [end, -6, 'hold'], [nap - 1, -6, 'hold'], [nap, -12]],
      };
    })],
  still: 118,
});

const wakes = Object.fromEntries(SIDES.flatMap((s) => [
  [`eye ${s}`, { fade: [[0, 0, 'hold'], [96, 0, 'lin'], [101, 100, 'hold']] }], [`closed eye ${s}`, { fade: [[0, 100, 'hold'], [96, 100, 'lin'], [101, 0, 'hold']] }]])) as Motion;
act('wakingUp', {
  once: [200, wakes, blink(128, 142), mouthFor('oh', 40, 98, 135),
    // its face goes up to leave room for the yawn
    gaze([[34, [0, 0]], [50, [0, -11], 'hold'], [92, [0, -11]], [108, [0, 0]]]), { mouths: { move: [[34, [0, 0]], [50, [0, -9], 'hold'], [92, [0, -9]], [108, [0, 0]]] } },
    { 'brow left': { fade: [[0, 0, 'hold'], [98, 0], [106, 100, 'hold'], [140, 100], [150, 0]], move: [[98, [0, 4], 'over'], [114, [0, -4]], [140, [0, 0]]] },
      'brow right': { fade: [[0, 0, 'hold'], [98, 0], [106, 100, 'hold'], [140, 100], [150, 0]], move: [[98, [0, 4], 'over'], [114, [0, -4]], [140, [0, 0]]] },
      dark: { fade: [[0, 34], [50, 34], [100, 0]] },
      body: {
        scale: [[0, [102, 95]], [22, [106, 88]], [54, [92, 114], 'out'], [84, [91, 116], 'in'], [100, [107, 88], 'out'], [112, [97, 105]], [124, [100, 100]]],
        turn: [[22, 0], [54, -3], [70, 3], [84, -2], [100, 0, 'hold'], [146, 0], [152, -4], [160, 4], [168, -2], [178, 0]],
      },
      lever: { turn: [[0, -34], [24, -44], [54, 34], [84, 40, 'in'], [100, -12], [116, 0]], scale: [[24, [100, 100]], [56, [145, 145]], [84, [145, 145]], [106, [100, 100]]] },
      page: { move: [[0, [0, 24]], [24, [0, 34]], [56, [0, -64]], [84, [0, -66], 'in'], [102, [0, 14], 'over'], [124, [0, 0]]], turn: [[0, 5], [54, 0]] } }],
  still: 74,
});

const drain = 262, around = 26, waits = 340;
act('waiting', {
  once: [40, gather(), pop(6, 'timer shade', 'hourglass'), look([0, [0, 0]], [4, [14, 9]])],
  loop: [waits, holding('timer shade', 'hourglass'), mouth('flat mouth'), look([0, [14, 9]], [66, [0, -9]], [122, [-12, 2]], [178, [14, 9]]), blink(64, 176, 300), ripple(76), ripple(100), ripple(214), ripple(238),
    { lever: { turn: again(6, 60, [[0, 0], [6, 10], [16, 0]]) },
      body: { scale: [[120, [100, 100]], [140, [98.5, 103]], [168, [103, 94]], [196, [100, 100]]] },
      hourglass: { turn: [[0, 0, 'hold'], [drain, 0], [drain + around, 180, 'hold'], [drain + around + 1, 0, 'hold']], move: [[drain, [0, 0]], [drain + around / 2, [0, -26]], [drain + around, [0, 0]]] },
      // turned over, it looks the same as standing up with the sand on the other side
      'sand above': { scale: [[0, [92, 90], 'lin'], [drain, [0, 0], 'hold'], [drain + around + 1, [100, 100], 'lin'], [waits, [92, 90]]] },
      'sand below': { scale: [[0, [100, 12], 'lin'], [drain, [100, 100], 'hold'], [drain + around + 1, [100, 0], 'lin'], [waits, [100, 12]]] },
      'sand falling': { fade: [[0, 100, 'hold'], [drain - 4, 100], [drain, 0, 'hold'], [drain + around + 8, 0], [drain + around + 12, 100]] } }],
  still: 120,
});

/** Points with an arrow at `at` that turns this way, and looks and leans along. */
const pointing = (name: string, turn: number, at: [number, number], eyes: [number, number], { lean, lever, page = 0 }: { lean: number; lever: number; page?: number }) => {
  const a = (turn * Math.PI) / 180, along = (v: number) => [at[0] + Math.cos(a) * v, at[1] + Math.sin(a) * v];
  const nod = (rest: number, by: number): Key[] => [[0, rest], [20, rest + by], [40, rest], [60, rest + by], [80, rest], [150, rest]];
  act(name, {
    once: [40, gather(), pop(8, 'arrow'), look([0, [0, 0]], [4, eyes])],
    loop: [150, holding('arrow'), look([0, eyes], [92, [0, 0]], [124, eyes]), blink(88), mouth('grin'), cheeks(80), pageAt(page),
      { body: { turn: nod(lean, Math.sign(lean) * 2) }, lever: { turn: nod(lever, Math.sign(lever) * 12) },
        arrow: { turn, move: again(2, 40, [[0, along(0), 'in'], [14, along(24), 'out'], [40, along(0)]]), scale: again(2, 40, [[0, [100, 100]], [12, [108, 92]], [26, [96, 104]], [40, [100, 100]]]) } }],
    still: 14,
  });
};
pointing('pointingRight', 0, [0, 0], [18, 2], { lean: 5, lever: 26 });
pointing('pointingLeft', 180, [-490, 0], [-18, 2], { lean: -5, lever: 22 });
pointing('pointingUp', -90, [-238, -256], [0, -10], { lean: 0, lever: 26, page: -60 });
pointing('pointingDown', 90, [0, 96], [13, 8], { lean: 3, lever: -20 });

const covered = mix(cheeks(100), { cover: { scale: [100, 100] }, smile: { move: [0, 10] }, cheeks: { move: [0, 9] } });
act('hiding', {
  once: [44, covered, { cover: { scale: [[4, [100, 0], 'in'], [18, [100, 108], 'out'], [26, [100, 96]], [34, [100, 100]]] },
    page: { move: [[0, [0, 0], 'out'], [6, [0, -26], 'in'], [20, [0, 44]]] }, body: { scale: [[0, [100, 100], 'out'], [6, [97, 105], 'in'], [20, [105, 93]], [34, [101, 98]]] } }],
  loop: [280, covered, look([0, [0, 0]], [108, [11, 2]], [146, [-11, 2]], [186, [0, 0]]), blink(142), pageAt(-44),
    { cover: { scale: [[96, [100, 100], 'out'], [114, [100, 46], 'hold'], [178, [100, 46], 'in'], [186, [100, 105], 'out'], [198, [100, 100]]] },
      body: { scale: [[0, [101, 98]], [50, [100, 100]], [94, [101, 98]], [114, [99, 102]], [178, [99, 102], 'in'], [188, [104, 94], 'out'], [206, [100, 99]], [280, [101, 98]]], turn: [[104, 0], [120, 2], [144, 2], [158, -2], [178, -2], [190, 0]] } }],
  still: 130,
});

// it puts on a sleep mask and whistles until somebody is done with their secret
const tune = 240, beat = 30;
const masked = mix(holding('mask'), mouth('oh'), cheeks(100), { mouths: { move: [0, 9] }, cheeks: { move: [0, 9] } });
act('coveringEyes', {
  once: [58, cheeks(100),
    // the mask comes up from behind, goes over its head and snaps tight
    { mask: { scale: [[0, [0, 0], 'hold'], [5, [30, 30], 'out'], [17, [112, 128], 'in'], [27, [100, 100]]], move: [[5, [0, -40], 'out'], [17, [0, -98], 'in'], [27, [0, 4], 'out'], [34, [0, -3]], [41, [0, 0]]], turn: [[5, -14], [17, 8, 'in'], [27, 0]] },
      'mask silk': { scale: [[24, [100, 100], 'out'], [30, [108, 86]], [37, [96, 107]], [46, [100, 100]]] },
      body: { scale: [[0, [100, 100], 'out'], [8, [97, 105], 'in'], [25, [100, 100], 'out'], [31, [106, 90]], [40, [98, 103]], [50, [101.5, 97.5]]] },
      page: { move: [[24, [0, 0], 'out'], [30, [0, 12]], [38, [0, -10]], [48, [0, 0]]] },
      lever: { turn: [[2, 0], [17, -40, 'in'], [27, 14], [40, -4], [50, 0]] },
      mouths: { move: [[24, [0, 0]], [34, [0, 9]]] }, cheeks: { move: [[24, [0, 0]], [34, [0, 9]]] },
      smile: { scale: [[38, [100, 100]], [43, [0, 0]]] }, oh: { scale: [[43, [0, 0], 'over'], [55, [100, 100]]] } }],
  loop: [tune, masked,
    { body: { turn: [[0, 0], [beat, -4], [beat * 3, 4], [beat * 5, -4], [beat * 7, 4], [tune, 0]], scale: again(8, beat, [[0, [101.5, 97.5], 'out'], [14, [99, 102]], [beat, [101.5, 97.5]]]) },
      lever: { turn: again(4, beat * 2, [[0, 0, 'out'], [8, -20], [24, 0], [38, -12], [54, 0]]) },
      page: { turn: [[0, 0], [beat * 1.4, 2], [beat * 3.4, -2], [beat * 5.4, 2], [beat * 7.4, -2], [tune, 0]] },
      oh: { scale: again(8, beat, [[0, [100, 100], 'out'], [9, [72, 72]], [22, [100, 100]]]) } },
    ripple(beat * 2), ripple(beat * 6),
    each(NOTES, (i) => {
      const s = 8 + i * 60, end = s + 104, far = [[96, -190], [150, -150], [122, -232]][i];
      return {
        fade: [[0, 0, 'hold'], [s, 0, 'out'], [s + 10, 100, 'hold'], [s + 70, 100], [end, 0, 'hold']],
        move: [[0, [0, 0], 'hold'], [s, [0, 0], 'out'], [end, far, 'hold'], [tune - 1, far, 'hold'], [tune, [0, 0]]],
        scale: [[0, [20, 20], 'hold'], [s, [20, 20], 'over'], [s + 26, [100, 100], 'hold'], [tune - 1, [100, 100], 'hold'], [tune, [20, 20]]],
        turn: [[0, -14, 'hold'], [s, -14], [s + 34, 12], [s + 68, -10], [end, 8, 'hold'], [tune - 1, 8, 'hold'], [tune, -14]],
      };
    })],
  still: 100,
});
