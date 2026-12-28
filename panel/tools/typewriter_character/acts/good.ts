// When something went well.
import { CONFETTI, SPARKLES } from '../props';
import { BURST } from '../typewriter';
import { again, cheeks, each, eyes, gather, holding, hop, look, mix, mouth, mouthFor, eyesFor, pageAt, pop, popFor, ripple, written } from '../moves';
import { act, Motion } from '../../lottie/writer';

/** Letters fly out of its page and fall. */
const burst = (at: number): Motion => each(BURST.map((c) => `burst ${c}`), (i) => {
  const a = ((-168 + (i * 156) / 9) * Math.PI) / 180, R = 225 + (i % 3) * 38, dx = Math.cos(a) * R * 1.12, dy = Math.sin(a) * R * 0.62, s = at + (i % 4) * 2;
  return {
    fade: [[0, 0, 'hold'], [s, 0, 'lin'], [s + 4, 100, 'hold'], [s + 52, 100], [s + 84, 0, 'hold']],
    move: [[0, [0, 0], 'hold'], [s, [dx * 0.2, 10], 'out'], [s + 38, [dx * 0.92, dy], 'in'], [s + 96, [dx * 1.04, dy + 64], 'hold'], [s + 97, [0, 0]]],
    turn: [[0, 0, 'hold'], [s, 0, 'out'], [s + 84, Math.sign(dx) * (40 + (i % 3) * 22), 'hold'], [s + 97, 0]],
  };
});

act('succeeded', {
  once: [200, burst(20), ripple(48),
    { shadow: { scale: [[10, [100, 100], 'out'], [25, [74, 74], 'in'], [39, [105, 105]], [54, [100, 100]]] },
      body: {
        move: [[0, [0, 0], 'hold'], [10, [0, 0], 'out'], [25, [0, -66], 'in'], [39, [0, 0], 'hold']], turn: [[10, 0, 'out'], [25, -2.6, 'in'], [39, 0]],
        scale: [[0, [100, 100]], [10, [109, 84], 'out'], [18, [94, 110]], [30, [99, 103]], [40, [108, 88], 'out'], [48, [98, 104]], [58, [100, 100]]],
      },
      page: { move: [[0, [0, 0]], [10, [0, 18], 'over'], [34, [0, -84], 'hold'], [160, [0, -84]], [198, [0, 0]]] },
      done: { scale: [[0, [100, 100], 'hold'], [160, [100, 100], 'in'], [172, [0, 0], 'hold'], [199, [100, 100]]] },
      'tick down': { fade: [[0, 0, 'hold'], [32, 100, 'hold'], [172, 0, 'hold']], scale: [[0, [0, 100], 'hold'], [32, [0, 100], 'out'], [40, [100, 100], 'hold'], [199, [0, 100]]] },
      'tick up': { fade: [[0, 0, 'hold'], [40, 100, 'hold'], [172, 0, 'hold']], scale: [[0, [0, 100], 'hold'], [40, [0, 100], 'out'], [54, [100, 100], 'hold'], [199, [0, 100]]] },
      lever: { turn: [[8, 0, 'out'], [16, -20, 'over'], [30, 40], [44, 6], [58, 34], [72, 0]] },
      eyes: { move: [[0, [0, 0]], [10, [0, 5]], [24, [0, -8]], [44, [0, 0]]] },
      smile: { scale: [[0, [100, 100]], [10, [0, 0], 'hold'], [168, [0, 0]], [178, [100, 100]]] },
      grin: { scale: [[0, [0, 0], 'hold'], [10, [0, 0], 'over'], [24, [100, 100], 'hold'], [160, [100, 100]], [170, [0, 0], 'hold']] },
      cheeks: { fade: [[8, 55], [30, 100, 'hold'], [168, 100], [190, 55]] } },
    eyesFor('happy eye', 2, 168)],
  still: 130,
});

act('found', {
  once: [190, hop(6, 40, -2), written(1, 2, 3), popFor(24, 146, ...SPARKLES), ripple(40), eyesFor('happy eye', 40, 156), mouthFor('grin', 16, 160), look([0, [0, 0]], [2, [0, -11]], [36, [0, 0]]),
    { 'eye left': { scale: [[0, [100, 100], 'over'], [14, [128, 128]], [44, [100, 100]]] }, 'eye right': { scale: [[0, [100, 100], 'over'], [14, [128, 128]], [44, [100, 100]]] },
      page: { move: [[4, [0, 0]], [14, [0, 16], 'over'], [36, [0, -90], 'hold'], [156, [0, -90]], [186, [0, 0]]] },
      marker: { scale: [[34, [0, 100], 'io'], [58, [100, 100], 'hold'], [156, [100, 100]], [172, [0, 100]]] },
      cheeks: { fade: [[14, 55], [34, 100, 'hold'], [156, 100], [180, 55]] },
      lever: { turn: [[10, 0, 'out'], [18, -20, 'over'], [36, 34], [60, 0]] } },
    // the lines go with the page
    Object.fromEntries(['word 1 0', 'word 1 1', 'word 1 2', 'word 2 0', 'word 2 1', 'word 3 0', 'word 3 1', 'word 3 2'].map((w) => [w, { scale: [[0, [100, 100], 'hold'], [164, [100, 100]], [184, [0, 100]]] }])),
    Object.fromEntries(SPARKLES.map((s, i) => [s, { turn: [[24, -40, 'out'], [90, 10], [150, 30, 'hold'], [189, 0]], move: [[24, [0, 20], 'out'], [60, [0, 0]], [146, [0, -6 - i * 3], 'hold'], [189, [0, 0]]] }]))],
  still: 74,
});

const partying = mix(holding('hat'), eyes('happy eye'), mouth('grin'), cheeks(100), pageAt(20));
const PARTY = 240;
const rain: Motion = each(CONFETTI, (i) => {
  const s = 1 + ((i * 53) % 134), sway = i % 2 ? 26 : -26;
  return {
    fade: [[0, 0, 'hold'], [s, 100, 'hold'], [s + 84, 100], [s + 104, 0, 'hold']],
    move: [[0, [0, 0], 'hold'], [s, [0, 0], 'lin'], [s + 26, [sway, 150], 'lin'], [s + 52, [0, 300], 'lin'], [s + 78, [sway, 450], 'lin'], [s + 104, [0, 590], 'hold'], [PARTY - 1, [0, 590], 'hold'], [PARTY, [0, 0]]],
    turn: [[0, 0, 'hold'], [s, 0, 'lin'], [s + 104, sway * 16, 'hold'], [PARTY - 1, sway * 16, 'hold'], [PARTY, 0]],
  };
});
act('celebrating', {
  once: [100, hop(0, 80, -4), hop(46, 58, 4), burst(14), pop(12, 'hat'), ripple(30)],
  loop: [PARTY, partying, rain, hop(0, 44, 3), hop(60, 44, -3), ripple(26), ripple(86),
    { hat: { turn: [[0, 0], [20, 6], [34, -8], [48, 3], [60, 0], [80, 6], [94, -8], [108, 3], [120, 0]], move: again(2, 60, [[8, [0, 0], 'out'], [24, [0, -12], 'in'], [36, [0, 0]]]) },
      page: { turn: [[0, 0], [20, -4], [40, 3], [60, 0], [80, 4], [100, -3], [120, 0]] },
      body: { turn: [[120, 0], [142, 4], [172, -4], [202, 4], [230, 0]] },
      lever: { turn: again(4, 60, [[0, 0, 'out'], [16, 38], [34, -14], [52, 0]]) } }],
  still: 100,
});

const cool = mix(holding('shades', 'star'), pageAt(80), mouth('grin'), cheeks(85), { grin: { move: [0, 11] } });
act('proud', {
  once: [70, gather(), pop(28, 'star'),
    { shades: { scale: [100, 100], move: [[0, [0, -300], 'in'], [26, [0, 6], 'out'], [36, [0, -5]], [46, [0, 0]]], turn: [[0, -30], [26, 0]] },
      body: { turn: [[24, 0], [32, 2], [54, -5]] } }],
  loop: [240, cool, popFor(60, 104, 'glint'),
    { body: { turn: [[0, -5], [120, -5], [134, 2], [148, -7], [166, -5], [240, -5]], scale: again(2, 120, [[0, [100, 100]], [60, [102.5, 103]], [120, [100, 100]]]) },
      star: { turn: [[0, -6], [120, 6], [240, -6]] },
      glint: { turn: [[60, -40], [122, 70, 'hold'], [239, -40]] },
      lever: { turn: [[0, 0], [120, 0], [134, 24], [160, 0]] } }],
  still: 100,
});
