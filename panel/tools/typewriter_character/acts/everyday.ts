// When nothing is going on, and when somebody comes or goes.
import { SNORES } from '../props';
import { again, blink, breathe, cheeks, each, eyes, eyesFor, gather, holding, hop, look, mix, mouth, mouthFor, pageAt, pop, ripple, wave } from '../moves';
import { SIDES } from '../typewriter';
import { act, Motion } from '../../lottie/writer';

act('idle', {
  loop: [290, breathe(290), blink(96, 222, 231), { page: { turn: [[0, -0.7], [145, 0.9], [290, -0.7]] } }],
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
  once: [200, wakes, blink(128, 142), mouthFor('oh', 40, 98, 150),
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
  once: [40, gather(), pop(6, 'hourglass'), look([0, [0, 0]], [4, [14, 9]])],
  loop: [waits, holding('hourglass'), mouth('flat mouth'), look([0, [14, 9]], [66, [0, -9]], [122, [-12, 2]], [178, [14, 9]]), blink(64, 176, 300), ripple(76), ripple(100), ripple(214), ripple(238),
    { lever: { turn: again(6, 60, [[0, 0], [6, 10], [16, 0]]) },
      body: { scale: [[120, [100, 100]], [140, [98.5, 103]], [168, [103, 94]], [196, [100, 100]]] },
      hourglass: { turn: [[0, 0, 'hold'], [drain, 0], [drain + around, 180, 'hold'], [drain + around + 1, 0, 'hold']], move: [[drain, [0, 0]], [drain + around / 2, [0, -26]], [drain + around, [0, 0]]] },
      // turned over, it looks the same as standing up with the sand on the other side
      'sand above': { scale: [[0, [100, 90], 'lin'], [drain, [22, 0], 'hold'], [drain + around + 1, [100, 100], 'lin'], [waits, [100, 90]]] },
      'sand below': { scale: [[0, [100, 12], 'lin'], [drain, [100, 100], 'hold'], [drain + around + 1, [100, 0], 'lin'], [waits, [100, 12]]] },
      'sand falling': { fade: [[0, 100, 'hold'], [drain - 4, 100], [drain, 0, 'hold'], [drain + around + 8, 0], [drain + around + 12, 100]] } }],
  still: 120,
});

act('pointing', {
  once: [40, gather(), pop(8, 'arrow'), look([0, [0, 0]], [4, [18, 2]])],
  loop: [150, holding('arrow'), look([0, [18, 2]], [92, [0, 0]], [124, [18, 2]]), blink(88), mouth('grin'), cheeks(80),
    { body: { turn: [[0, 5], [20, 7], [40, 5], [60, 7], [80, 5], [150, 5]] },
      lever: { turn: [[0, 26], [20, 38], [40, 26], [60, 38], [80, 26], [150, 26]] },
      arrow: { move: again(2, 40, [[0, [0, 0], 'in'], [14, [26, 0], 'out'], [40, [0, 0]]]), scale: again(2, 40, [[0, [100, 100]], [12, [108, 92]], [26, [96, 104]], [40, [100, 100]]]) } }],
  still: 14,
});

const covered = mix(cheeks(100), { cover: { scale: [100, 100] }, smile: { move: [0, 10] }, cheeks: { move: [0, 9] } });
act('hiding', {
  once: [44, covered, { cover: { scale: [[4, [100, 0], 'in'], [18, [100, 108], 'out'], [26, [100, 96]], [34, [100, 100]]] },
    page: { move: [[0, [0, 0], 'out'], [6, [0, -26], 'in'], [20, [0, 44]]] }, body: { scale: [[0, [100, 100], 'out'], [6, [97, 105], 'in'], [20, [105, 93]], [34, [101, 98]]] } }],
  loop: [280, covered, look([0, [0, 0]], [108, [11, 2]], [146, [-11, 2]], [186, [0, 0]]), blink(142), pageAt(-44),
    { cover: { scale: [[96, [100, 100], 'out'], [114, [100, 46], 'hold'], [178, [100, 46], 'in'], [186, [100, 105], 'out'], [198, [100, 100]]] },
      body: { scale: [[0, [101, 98]], [50, [100, 100]], [94, [101, 98]], [114, [99, 102]], [178, [99, 102], 'in'], [188, [104, 94], 'out'], [206, [100, 99]], [280, [101, 98]]], turn: [[104, 0], [120, 2], [144, 2], [158, -2], [178, -2], [190, 0]] } }],
  still: 130,
});
