// Blocks seen from above one corner, with the light coming from the left: the one shape that the whole
// world is built of.
import { across, color, fill, lin, Paint, poly, rad, shape, stroke } from '../lottie/writer';

type Place = [x: number, y: number, z: number];
/** Half the width, half the depth and the height of one block on the screen. */
const WIDE = 40, DEEP = 20, HIGH = 44;
/** Where a place in the world is drawn. `x` goes to the right and down, `y` to the left and down. */
export const at = ([x, y, z]: Place): [number, number] => [(x - y) * WIDE, (x + y) * DEEP - z * HIGH];

const hex = (c: number[]) => '#' + c.map((v) => Math.round(Math.min(1, Math.max(0, v)) * 255).toString(16).padStart(2, '0')).join('');
/** A color with this much of another one in it. */
export const blend = (a: string, b: string, by: number) => { const [p, q] = [color(a), color(b)]; return hex(p.map((v, i) => v + (q[i] - v) * by)); };
export const lighter = (c: string, by: number) => blend(c, '#FFF0C8', by);
export const darker = (c: string, by: number) => blend(c, '#1B1747', by);

const face = (corners: Place[], paint: Paint | string, ...more: any[]) => shape(poly(corners.map(at)), fill(paint), ...more);
/** A block from its far corner, with its top in the light and its right side in the shade. */
export const block = ([x, y, z]: Place, [w, d, h]: Place, c: string, top = lighter(c, 0.24)) => {
  const X = x + w, Y = y + d, Z = z + h, span = (a: Place, b: Place): [number, number] => [at(a)[1], at(b)[1]];
  const [lt, lb] = span([x, Y, Z], [X, Y, z]), [rt, rb] = span([X, y, Z], [X, Y, z]);
  return [
    face([[x, Y, Z], [X, Y, Z], [X, Y, z], [x, Y, z]], lin(lt, lb, [0, c], [1, darker(c, 0.2)])),
    face([[X, y, Z], [X, Y, Z], [X, Y, z], [X, y, z]], lin(rt, rb, [0, darker(c, 0.3)], [1, darker(c, 0.5)])),
    face([[x, y, Z], [X, y, Z], [X, Y, Z], [x, Y, Z]], across(at([x, Y, Z])[0], at([X, y, Z])[0], [0, lighter(top, 0.16)], [1, top])),
    shape(poly([[x, Y, Z], [X, Y, Z], [X, y, Z]].map((p) => at(p as Place)), false), stroke({ hex: lighter(top, 0.55), alpha: 0.5 }, 1.6)),
  ];
};
/** Something flat on top of what is `z` high. */
export const tile = ([x, y, z]: Place, w: number, d: number, paint: Paint | string) => face([[x, y, z], [x + w, y, z], [x + w, y + d, z], [x, y + d, z]], paint);
/** Something flat on the left side of a block, counted from its far bottom corner. */
export const onLeft = ([x, y, z]: Place, w: number, h: number, paint: Paint | string) => face([[x, y, z + h], [x + w, y, z + h], [x + w, y, z], [x, y, z]], paint);
/** Something flat on the right side of a block. */
export const onRight = ([x, y, z]: Place, d: number, h: number, paint: Paint | string) => face([[x, y, z + h], [x, y + d, z + h], [x, y + d, z], [x, y, z]], paint);
export const light = (r: number, hue: string, strength: number) => rad(0, 0, r, [0, hue, strength], [0.35, hue, strength * 0.45], [1, hue, 0]);
