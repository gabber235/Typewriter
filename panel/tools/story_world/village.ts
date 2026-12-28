// The village, back to front: the sky, the land, who is on it, and the light over all of it.
import { ellipse, fill, layer, lin, poly, rect, shape, stroke } from '../lottie/writer';
import { at, block, blend, darker, light, lighter, onLeft, onRight, tile } from './blocks';

export const W = 960, H = 640;
const DUSK = '#FFB463', GRASS = '#5FA84A', EARTH = '#8A5A3C', STONE = '#9AA0B5', WOOD = '#9C6238', PLASTER = '#E9C79A', ROOF = '#C24E3E', LEAF = '#3F8F58', PATH = '#D9B27A';
/** The place of the middle of the land, which the camera turns around. */
export const camera = layer('camera', null, { at: [W / 2, H / 2] });
const all = (paint: any) => shape(rect(W * 1.4, H * 1.4), fill(paint));

// ---------- sky ----------
const sky = layer('sky', camera);
layer('dusk', sky, {}, all(lin(-H / 2, 130, [0, '#5B5FC7'], [0.45, '#C779B4'], [0.78, '#FF9E7A'], [1, '#FFD08A'])));
layer('night', sky, { fade: 0 }, all(lin(-H / 2, 130, [0, '#0A1036'], [0.55, '#1D2A6B'], [1, '#41509C'])));
const square = (s: number, x: number, y: number, paint: any) => shape(rect(s, s, 0, x, y), fill(paint));
export const STARS = [0, 1, 2].map((group) => {
  const spots = [[-420, -270, 5], [-300, -225, 4], [-215, -285, 6], [-90, -240, 4], [40, -290, 5], [120, -215, 4], [205, -270, 6], [300, -200, 4], [420, -285, 5], [450, -170, 4], [-450, -160, 4], [-350, -130, 5], [-20, -180, 5], [370, -245, 4], [-150, -170, 4]].filter((_, i) => i % 3 === group);
  layer(`stars ${group}`, sky, { fade: 0 }, ...spots.map(([x, y, s]) => square(s, x, y, '#FFF3CF')));
  return `stars ${group}`;
});
layer('sun', sky, { at: [250, -40] }, shape(ellipse(420), fill(light(210, '#FFE3A0', 0.75))), square(74, 0, 0, '#FFF1C4'), square(56, 0, 0, '#FFFBEA'));
layer('moon', sky, { at: [285, 60], fade: 0 }, shape(ellipse(330), fill(light(165, '#BFD0FF', 0.42))), square(62, 0, 0, '#E6ECFF'), square(13, -13, -10, '#C6D0F2'), square(18, 10, 12, '#C6D0F2'), square(9, 14, -16, '#D2DAF7'));
const cloud = (name: string, x: number, y: number, parts: number[][]) => layer(name, sky, { at: [x, y] },
  ...parts.map(([cx, cy, w, h]) => shape(rect(w, h, 0, cx, cy + 9), fill('#D9839F'))), ...parts.map(([cx, cy, w, h]) => shape(rect(w, h, 0, cx, cy), fill('#FFD9C2'))));
cloud('cloud far', -290, -190, [[0, 0, 170, 24], [-22, -18, 92, 22]]);
cloud('cloud near', 60, -235, [[0, 0, 128, 22], [20, -16, 62, 18]]);
// hills made of steps, the far ones paler
const hills = (name: string, y: number, step: number, heights: number[], c: string, top: string) => layer(name, sky, { at: [0, y] }, ...heights.flatMap((h, i) => {
  const x = (i - heights.length / 2 + 0.5) * step;
  return [shape(rect(step + 1, 400, 0, x, 200 - h), fill(lin(-h, 140 - h, [0, c], [1, blend(c, DUSK, 0.35)]))), shape(rect(step + 1, 8, 0, x, 4 - h), fill(top))];
}));
hills('hills far', 44, 48, [20, 44, 68, 92, 92, 68, 44, 58, 82, 106, 130, 106, 82, 58, 34, 20, 44, 68, 92, 116, 92, 68, 44, 44, 68, 44, 20, 20], '#A777B4', '#C391BE');
hills('hills near', 96, 64, [40, 72, 104, 72, 72, 40, 8, 8, 40, 40, 8, 8, 40, 72, 104, 136, 104, 72, 72, 40, 40], '#6F6BA3', '#8C84B5');

// ---------- land ----------
/** The far corner of the ground, so that the middle of it is under the camera. */
export const land = layer('land', camera, { at: [0, -62] });
const SIDE = 9;
/** Deterministic, so the same file comes out every time. */
const odd = (x: number, y: number) => ((x * 73 + y * 151 + x * y * 37) % 97) / 97;
const onPath = (x: number, y: number) => (y === 5 && x >= 2) || (x === 2 && y >= 3 && y <= 5);
const ground: any[] = [...block([0, 0, -2.3], [SIDE, SIDE, 1.95], EARTH), ...block([0, 0, -0.35], [SIDE, SIDE, 0.35], GRASS)];
for (let i = 0; i < SIDE; i++) for (let k = 0; k < 3; k++) {
  // grass that hangs over the edge, and stones in the earth
  const l = odd(i, k + 3), r = odd(i + 11, k);
  if (k === 0) { ground.push(onLeft([i, SIDE, -0.35 - l * 0.4], 0.5, l * 0.4, darker(GRASS, 0.12)), onRight([SIDE, i + 0.5, -0.35 - r * 0.4], 0.5, r * 0.4, darker(GRASS, 0.42))); continue; }
  if (l > 0.5) ground.push(onLeft([i + 0.2, SIDE, -0.8 - k * 0.5], 0.4, 0.22, { hex: '#C99B6E', alpha: 0.4 }));
  if (r > 0.5) ground.push(onRight([SIDE, i + 0.3, -0.8 - k * 0.5], 0.4, 0.22, { hex: '#1B1747', alpha: 0.22 }));
}
for (let x = 0; x < SIDE; x++) for (let y = 0; y < SIDE; y++) {
  const o = odd(x, y);
  if (onPath(x, y)) ground.push(tile([x, y, 0], 1, 1, blend(PATH, o > 0.5 ? '#B98B58' : '#F0CF98', 0.28 * o)), tile([x + 0.15 + o * 0.3, y + 0.2, 0], 0.35, 0.28, { hex: '#A67A4B', alpha: 0.3 }));
  else {
    ground.push(tile([x, y, 0], 1, 1, { hex: o > 0.5 ? '#BFE07A' : '#2F7F4E', alpha: 0.05 + 0.2 * Math.abs(o - 0.5) }));
    if (o > 0.55) ground.push(...block([x + 0.35, y + 0.3, 0], [0.1, 0.1, 0.2 + o * 0.1], '#76BE58'), ...block([x + 0.55, y + 0.45, 0], [0.1, 0.1, 0.16], '#5FA84A'));
  }
}
const flower = (x: number, y: number, c: string) => [...block([x, y, 0], [0.08, 0.08, 0.26], '#3F8F58'), ...block([x - 0.07, y - 0.07, 0.26], [0.22, 0.22, 0.17], c)];
layer('ground', land, {}, ...ground);
/** A soft shade under something that stands on the ground. */
const shade = (x: number, y: number, w: number) => { const [sx, sy] = at([x, y, 0]); return shape(ellipse(w, w * 0.46, sx + w * 0.1, sy + 2), fill({ hex: '#1B1747', alpha: 0.2 })); };
const tree = (x: number, y: number, tall: number, c = LEAF) => [shade(x + 0.5, y + 0.5, 84), ...block([x + 0.33, y + 0.33, 0], [0.34, 0.34, tall], WOOD),
  ...block([x - 0.35, y - 0.35, tall], [1.7, 1.7, 0.8], c), ...block([x, y, tall + 0.8], [1, 1, 0.65], lighter(c, 0.08))];

layer('trees behind', land, {}, ...tree(7, 0.4, 1.3), ...tree(5, 0.1, 0.9, '#4C9C55'), ...tree(0.1, 5.4, 1.1, '#4C9C55'));
// the house of the old villager, with its roof in steps
const house: any[] = [...block([0.6, 0.6, 0], [3, 2.4, 0.3], STONE), ...block([0.7, 0.7, 0.3], [2.8, 2.2, 1.75], PLASTER)];
for (const x of [0.7, 2, 3.22]) house.push(...block([x, 2.88, 0.3], [0.28, 0.1, 1.75], WOOD));
house.push(...block([3.48, 0.7, 0.3], [0.1, 0.26, 1.75], WOOD), ...block([3.48, 2.64, 0.3], [0.1, 0.26, 1.75], WOOD));
house.push(onLeft([2.36, 2.98, 0.3], 0.78, 1.36, darker(WOOD, 0.25)), onLeft([2.44, 2.98, 0.34], 0.62, 1.24, '#7A4526'), onLeft([2.88, 2.98, 0.86], 0.1, 0.12, '#FFD27A'));
for (let i = 0; i < 4; i++) house.push(...block([0.35 + i * 0.08, 0.35 + i * 0.36, 2.05 + i * 0.36], [3.5 - i * 0.16, 2.9 - i * 0.72, 0.36], i % 2 ? blend(ROOF, '#E4775A', 0.25) : ROOF));
house.push(...block([0.9, 1.1, 2.6], [0.5, 0.5, 1.15], STONE));
layer('house', land, {}, ...house);
const pane = (dark: string) => [onLeft([1.12, 2.98, 0.92], 0.74, 0.68, darker(WOOD, 0.2)), onLeft([1.2, 2.98, 0.99], 0.26, 0.54, dark), onLeft([1.52, 2.98, 0.99], 0.26, 0.54, dark),
  onRight([3.58, 1.36, 0.92], 0.84, 0.68, darker(WOOD, 0.5)), onRight([3.58, 1.44, 0.99], 0.3, 0.54, dark), onRight([3.58, 1.82, 0.99], 0.3, 0.54, dark)];
layer('windows', land, {}, ...pane('#58608F'));
layer('windows lit', land, { fade: 0 }, ...pane('#FFE3A0').filter((_, i) => i % 3 !== 0));
const [smokeX, smokeY] = at([1.15, 1.35, 3.75]);
export const SMOKE = [0, 1, 2].map((i) => { layer(`smoke ${i}`, land, { at: [smokeX, smokeY], fade: 0 }, shape(rect(20, 20), fill({ hex: '#FFE9E0', alpha: 0.75 }))); return `smoke ${i}`; });

// ---------- lamps along the path, unlit ----------
/** Each lamp with its place, from the first one the hero reaches to the last. */
export const LAMPS: [name: string, x: number, y: number][] = [['lamp 1', 5.2, 6.2], ['lamp 2', 7, 4], ['lamp 3', 8.5, 4]];
const lamp = ([name, x, y]: (typeof LAMPS)[number]) => layer(name, land, {}, shade(x + 0.15, y + 0.15, 44), ...block([x - 0.06, y - 0.06, 0], [0.42, 0.42, 0.22], STONE), ...block([x + 0.06, y + 0.06, 0.22], [0.18, 0.18, 1.55], darker(WOOD, 0.18)),
  ...block([x - 0.1, y - 0.1, 1.77], [0.5, 0.5, 0.1], '#4B5170'), ...block([x - 0.04, y - 0.04, 1.87], [0.38, 0.38, 0.42], '#6C7396'), ...block([x - 0.14, y - 0.14, 2.29], [0.58, 0.58, 0.14], '#4B5170'));

// ---------- who is there ----------
type Look = { skin: string; hair: string; top: string; legs: string; hat?: string; beard?: boolean; scarf?: string };
/**
 * Somebody made of blocks, who stands on a joint of their own and turns around the hip and the
 * shoulders. They face the reader with their left side or with their right one.
 */
const person = (name: string, [x, y]: [number, number], faces: 'left' | 'right', look: Look) => {
  const left = faces === 'left', root = layer(name, land, { at: at([x, y, 0]), scale: [136, 136] });
  /** Something flat on the front, from the middle, on a body part this deep. */
  const front = (from: number, z: number, w: number, h: number, deep: number, c: any) => (left ? onLeft([from, deep, z], w, h, c) : onRight([deep, -from - w, z], w, h, typeof c === 'string' ? darker(c, 0.16) : c));
  const side = (from: number, z: number, w: number, h: number, deep: number, c: string) => (left ? onRight([deep, from, z], w, h, darker(c, 0.32)) : onLeft([from, deep, z], w, h, darker(c, 0.08)));
  // wider from shoulder to shoulder than from front to back
  const part = (w: number, d: number, z: number, h: number, c: string) => (left ? block([-w / 2, -d / 2, z], [w, d, h], c) : block([-d / 2, -w / 2, z], [d, w, h], c));
  const aside = (by: number, z: number): [number, number] => at(left ? [by, 0, z] : [0, -by, z]);
  layer(`${name} shade`, root, {}, shape(ellipse(62, 28, 5, 2), fill({ hex: '#1B1747', alpha: 0.3 })));
  const body = layer(`${name} body`, root);
  const order = left ? [-1, 1] : [1, -1];
  for (const s of order) layer(`${name} ${s < 0 ? 'left' : 'right'} leg`, body, { at: aside(s * 0.16, 0.62) }, ...part(0.31, 0.34, -0.62, 0.15, darker(look.legs, 0.5)), ...part(0.29, 0.3, -0.47, 0.47, look.legs));
  const arm = (s: number) => layer(`${name} ${s < 0 ? 'left' : 'right'} arm`, body, { at: aside(s * 0.45, 1.26) }, ...part(0.22, 0.26, -0.66, 0.76, look.top), ...part(0.22, 0.26, -0.8, 0.16, look.skin));
  arm(order[0]);
  layer(`${name} torso`, body, { at: at([0, 0, 0.6]) }, ...part(0.68, 0.4, 0, 0.8, look.top),
    ...(look.beard ? [front(-0.34, 0.06, 0.68, 0.13, 0.2, '#5A3A2A'), side(-0.2, 0.06, 0.4, 0.13, 0.34, '#5A3A2A'), front(-0.07, 0.06, 0.14, 0.13, 0.2, '#FFD27A')] : []),
    ...(look.scarf ? [...part(0.72, 0.46, 0.66, 0.16, look.scarf), front(0.1, 0.3, 0.16, 0.38, 0.23, look.scarf)] : []));
  const head = layer(`${name} head`, body, { at: at([0, 0, 1.4]) });
  const F = 0.365, hair = look.hair;
  layer(`${name} face`, head, {}, ...part(0.72, 0.72, 0, 0.72, look.skin),
    ...[-0.29, 0.17].map((from) => front(from, 0.18, 0.12, 0.08, F, { hex: '#FF6F61', alpha: 0.42 })),
    ...(look.beard
      ? [side(-0.12, -0.04, 0.48, 0.34, F, hair), front(-0.365, -0.14, 0.73, 0.3, F, hair), front(-0.2, -0.28, 0.4, 0.16, F, hair), front(-0.22, 0.14, 0.44, 0.08, F, lighter(hair, 0.4)), front(-0.05, 0.2, 0.1, 0.1, F, darker(look.skin, 0.18))]
      : [...part(0.78, 0.78, 0.54, 0.26, hair), front(-0.39, 0.42, 0.24, 0.14, 0.392, hair), front(0.23, 0.42, 0.16, 0.14, 0.392, hair), side(-0.39, 0.16, 0.42, 0.4, 0.392, hair), front(-0.09, 0.12, 0.2, 0.05, F, '#9A4A40')]));
  const EYE = 0.4;
  layer(`${name} eyes`, head, { at: at([0, 0, EYE]) }, ...[-0.24, 0.07].flatMap((from) => [front(from, -0.08, 0.17, 0.17, F, '#FFFFFF'), front(from + 0.05, -0.08, 0.1, 0.17, F, '#2B2A55'), front(from + 0.05, 0.02, 0.045, 0.06, F, '#FFFFFF')]));
  if (look.beard) layer(`${name} brows`, head, {}, front(-0.27, 0.52, 0.22, 0.07, F, hair), front(0.05, 0.52, 0.22, 0.07, F, hair));
  if (look.hat) layer(`${name} hat`, head, { at: at([0, 0, 0.7]) }, ...block([-0.52, -0.52, 0], [1.04, 1.04, 0.08], look.hat), ...block([-0.36, -0.36, 0.09], [0.72, 0.72, 0.3], look.hat), onLeft([-0.36, 0.36, 0.09], 0.72, 0.1, '#A8443B'), onRight([0.36, -0.36, 0.09], 0.72, 0.1, '#7A2F38'));
  return { near: arm(order[1]) };
};
/** A torch in somebody's hand. */
const torch = (name: string, hand: any) => {
  const held = layer(name, hand, { at: at([0.02, 0.1, -0.74]) }, ...block([-0.05, -0.05, 0], [0.1, 0.1, 0.6], WOOD), ...block([-0.08, -0.08, 0.54], [0.16, 0.16, 0.14], '#4B3A3A'));
  layer(`${name} fire`, held, { at: at([0, 0, 0.72]) }, shape(ellipse(120), fill(light(60, '#FFB84D', 0.7))), shape(rect(17, 20, 2, 0, -6), fill('#FF8A3D')), shape(rect(11, 15, 1, 0, -5), fill('#FFC45E')), shape(rect(6, 8, 1, 0, -3), fill('#FFF3CF')));
};
torch('tobin torch', person('tobin', [5.1, 3.5], 'left', { skin: '#E3A77E', hair: '#F1EDE6', top: '#4E7F6B', legs: '#6B4A3C', hat: '#E5BF6A', beard: true }).near);
lamp(LAMPS[1]); lamp(LAMPS[2]);
torch('hero torch', person('hero', [3.2, 5.3], 'right', { skin: '#F0BC92', hair: '#6A3E2B', top: '#2F8FE8', legs: '#39436F', scarf: '#FFB03B' }).near);

// the torch on its way from one hand to the other
torch('torch given', layer('torch thrown', land, { at: at([4.1, 4.4, 1.5]), fade: 100 }));

// ---------- in front of everybody ----------
lamp(LAMPS[0]);
layer('trees in front', land, {}, ...tree(0.9, 7.3, 0.8, '#4C9C55'), ...flower(3.1, 7.4, '#FF7D9C'), ...flower(3.6, 7.8, '#FFC45E'), ...flower(2.9, 8.1, '#9166EC'), ...flower(6.2, 7.3, '#FF7D9C'), ...flower(6.7, 7.8, '#FFC45E'), ...flower(7.1, 7.1, '#9166EC'));

// ---------- light over all of it ----------
layer('shade of night', camera, { fade: 0 }, all({ hex: '#0B1145', alpha: 0.5 }));
export const FLAMES = LAMPS.map(([name, x, y]) => {
  const flame = `${name} light`, [fx, fy] = at([x + 0.15, y + 0.15, 2.08]), [gx, gy] = at([x + 0.15, y + 0.15, 0]);
  layer(`${name} pool`, land, { at: [gx, gy], scale: [0, 0] }, shape(ellipse(300), fill(light(150, '#FFB84D', 0.5))));
  layer(flame, land, { at: [fx, fy], fade: 0 }, shape(ellipse(190), fill(light(95, '#FFC45E', 0.75))),
    ...block([-0.19, -0.19, -0.21], [0.38, 0.38, 0.42], '#FFC45E', '#FFE9AE'), square(10, 0, 0, '#FFF9E6'));
  return name;
});
layer('windows light', land, { at: at([1.5, 3, 1.25]), fade: 0 }, shape(ellipse(250), fill(light(125, '#FFB84D', 0.5))));
/** Paper lanterns that go up in the cutscene, in the sky and over the land. */
export const LANTERNS = [[-330, 60, 1], [-190, 10, 0.7], [-60, 50, 0.85], [90, 0, 0.6], [200, 70, 1], [340, 20, 0.75], [410, 90, 0.9], [-420, 110, 0.65]].map(([x, y, s], i) => {
  const name = `lantern ${i}`;
  layer(name, camera, { at: [x, y], fade: 0, scale: [s * 100, s * 100] }, shape(ellipse(130), fill(light(65, '#FFB84D', 0.6))), shape(rect(26, 30, 2), fill(lin(-15, 15, [0, '#FF9A5A'], [1, '#FFE09A']))), shape(rect(18, 5, 1, 0, 15), fill('#B5523C')));
  return name;
});
// the bars of a film, each large enough to close the picture
for (const [name, side] of [['bar above', -1], ['bar below', 1]] as [string, number][]) layer(name, null, { at: [W / 2, H / 2 + side * H] }, shape(rect(W + 8, H), fill('#0B0C14')));
