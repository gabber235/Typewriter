// Draws the typewriter character of the panel and writes it as one Lottie file.
//
//   bun panel/tools/typewriter_character/character.ts panel/assets/typewriter_character.json
//
// `typewriter.ts` draws it, `props.ts` what it is seen with and `fold.ts` its page that becomes a plane.
// `moves.ts` has the moves they share, and each file of `acts/` puts those together. To add an act, write
// it there and give `TypewriterAct` in
// panel/lib/shared/ui/components/typewriter_character/typewriter_act.dart a value of the same name.
//
// The panel eases every moving layer from any act into any other. It can only do that for how a layer
// moves, turns, scales and fades, so nothing inside a shape may move.
import { EYES, SIDES } from './typewriter';
import './props';
import './fold';
import './acts/everyday';
import './acts/working';
import './acts/good';
import './acts/trouble';
import { ripple } from './moves';
import { extra, file } from '../lottie/writer';

// a press, on top of whatever it does: it hops with its eyes shut
const squeezed = (by: number) => ({ fade: [[0, 0, 'lin'], [4, by, 'hold'], [44, by, 'lin'], [50, 0, 'hold']] as any });
extra('poke', 62, ripple(0), {
  body: {
    move: [[0, [0, 0], 'hold'], [5, [0, 0], 'out'], [15, [0, -24], 'in'], [25, [0, 0]]], turn: [[5, 0, 'out'], [15, 2], [27, -0.7], [40, 0]],
    scale: [[0, [100, 100], 'out'], [5, [108, 86], 'out'], [15, [96, 107]], [27, [102.5, 96]], [38, [99.5, 101.2]], [50, [100, 100]]],
  },
  shadow: { scale: [[5, [100, 100], 'out'], [15, [90, 90], 'in'], [25, [101, 101]], [34, [100, 100]]] },
  lever: { turn: [[4, 0, 'out'], [16, 24], [32, -6], [46, 0]] },
  cheeks: { fade: [[0, 55], [6, 100, 'hold'], [44, 100], [56, 55]] },
}, Object.fromEntries(EYES.flatMap((e) => SIDES.map((s) => [`${e} ${s}`, e === 'eye' ? { fade: [[0, 100, 'lin'], [4, 0, 'hold'], [44, 0, 'lin'], [50, 100, 'hold']] } : squeezed(e === 'happy eye' ? 100 : -100)]))));

const out = JSON.stringify(file('Typewriter', 700, 640), (_, v) => (typeof v === 'number' ? +v.toFixed(3) : v));
await Bun.write(process.argv[2], out);
console.log(process.argv[2], out.length, 'bytes,', Bun.gzipSync(out).length, 'gzipped');
