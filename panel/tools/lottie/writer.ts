// A small Lottie writer: named layers with parents, shapes in painter's order, and a timeline of named
// parts that move those layers. A property that a part leaves out holds its resting value there, so no
// part leaves a trace in the next one.
export type Ease = 'io' | 'out' | 'in' | 'over' | 'lin' | 'hold';
export type Key<V = number> = [frame: number, value: V, ease?: Ease];
type P = [number, number];
type Num = number | number[];
type Held<V> = V | Key<V>[];
/** How one layer moves in a part. A `move` is counted from where the layer rests. */
export type Track = { move?: Held<number[]>; turn?: Held<number>; scale?: Held<number[]>; fade?: Held<number> };
/** How the layers move in a part, by name. */
export type Motion = Record<string, Track>;
type Property = keyof Track;
type Part = { name: string; from: number; frames: number; motion: Motion };

const EASE: Record<Exclude<Ease, 'hold'>, [number, number, number, number]> = {
  io: [0.45, 0, 0.3, 1], out: [0.15, 0.8, 0.3, 1], in: [0.6, 0, 0.9, 0.4], over: [0.25, 1.5, 0.45, 1], lin: [0.3, 0.3, 0.7, 0.7],
};
const same = (a: Num, b: Num) => [a].flat().every((v, i) => Math.abs(v - [b].flat()[i]) < 0.01);
const keysOf = <V extends Num>(held: Held<V>): Key<V>[] => {
  if (!Array.isArray(held) || !Array.isArray(held[0])) return [[0, held as V, 'hold']];
  return [...new Map((held as Key<V>[]).map((k) => [k[0], k])).values()].sort((a, b) => a[0] - b[0]);
};

/** Puts motions together. Where two of them move the same thing, their keys follow each other. */
export const mix = (...motions: Motion[]): Motion => {
  const out: Motion = {};
  for (const motion of motions) for (const [name, track] of Object.entries(motion)) {
    const into: any = (out[name] ??= {});
    for (const [property, held] of Object.entries(track)) {
      const moves = (h: any) => Array.isArray(h) && Array.isArray(h[0]);
      into[property] = moves(into[property]) && moves(held) ? [...into[property], ...(held as any[])] : held;
    }
  }
  return out;
};

const parts: Part[] = [], markers: { cm: string; tm: number; dr: number }[] = [];
const part = (name: string, frames: number, motion: Motion): Part => {
  const last = parts.at(-1), from = last ? last.from + last.frames : 0;
  for (const n of Object.keys(motion)) if (!layers.some((l) => l.name === n)) throw new Error(`${name} moves ${n}, which is not drawn`);
  const made = { name, from, frames, motion };
  parts.push(made); markers.push({ cm: name, tm: from, dr: frames });
  return made;
};
type Scene = [frames: number, ...motions: Motion[]];
/**
 * Something the character can do. It plays `once`, then goes on with `loop` for as long as it takes, or
 * with what the panel does otherwise. `still` is the frame that tells the most when nothing may move.
 *
 * `once` holds everything it does not mention where `loop` starts: the panel eases into that from
 * whatever was there. What it does mention has to end there, and a loop has to end where it starts.
 */
export const act = (name: string, { once, loop, still }: { once?: Scene; loop?: Scene; still: number }) => {
  const looped = loop && mix(...loop.slice(1) as Motion[]);
  const start: Motion = {}, rests = (n: string, p: Property) => layers.find((l) => l.name === n)!.rest[p];
  for (const [n, track] of Object.entries(looped ?? {})) for (const [p, held] of Object.entries(track) as [Property, any][]) {
    const keys = keysOf<Num>(held);
    (start[n] ??= {})[p] = keys[0][1] as any;
    if (!same(keys[0][1], keys.at(-1)![1])) throw new Error(`${name} does not come back to where ${n} starts to ${p}`);
  }
  if (once) {
    const moves = mix(...once.slice(1) as Motion[]);
    for (const [n, track] of Object.entries(moves)) for (const [p, held] of Object.entries(track) as [Property, any][]) {
      const end = keysOf<Num>(held).at(-1)![1], next = (start[n]?.[p] ?? rests(n, p)) as Num;
      if (!same(end, next)) throw new Error(`${name} ends with ${n} at ${p} ${end} and goes on at ${next}`);
    }
    part(name, once[0], mix(start, moves));
  }
  const last = looped ? part(`${name} on`, loop![0], looped) : parts.at(-1)!;
  markers.push({ cm: `${name} still`, tm: last.from + still, dr: 0 });
};
/** What it does on top of anything else, counted from how it rests. */
export const extra = (name: string, frames: number, ...motions: Motion[]) => part(name, frames, mix(...motions));

/** Names a frame of a part that plays once, for what has to happen at that moment. */
export const mark = (name: string, during: string, frame: number) => { markers.push({ cm: name, tm: parts.find((p) => p.name === during)!.from + frame, dr: 0 }); };

/** The value of one property over all parts. */
const value = (layer: Drawn, property: Property) => {
  const rest = layer.rest[property], at = (v: Num) => (property === 'move' ? [v].flat().map((x, i) => x + layer.at[i]) : [v].flat());
  if (!parts.some((p) => p.motion[layer.name]?.[property] !== undefined)) return { a: 0, k: property === 'move' ? at(rest) : rest };
  const k: any[] = [];
  const hold = (t: number, v: Num) => {
    const last = k.at(-1);
    if (!last?.h || !same(last.s, at(v))) k.push({ t, s: at(v), h: 1 });
  };
  for (const p of parts) {
    const keys = keysOf<Num>((p.motion[layer.name]?.[property] ?? rest) as Held<Num>);
    if (keys[0][0] > 0) keys.unshift([0, keys[0][1], 'hold']);
    keys.forEach(([f, v, e = 'io'], i) => {
      if (f >= p.frames) return; // the next part owns that frame; its value is reached just before
      const next = keys[i + 1], t = p.from + f;
      if (!next || e === 'hold' || same(v, next[1])) return hold(t, v);
      const [x1, y1, x2, y2] = EASE[e];
      k.push({ t, s: at(v), o: { x: x1, y: y1 }, i: { x: x2, y: y2 } });
      // a move that ends at the edge of its part lands one frame early
      if (next[0] >= p.frames) k.push({ t: p.from + p.frames - 1, s: at(next[1]), h: 1 });
    });
  }
  // of two keys on one frame the later one counts
  return { a: 1, k: [...new Map(k.map((x) => [x.t, x])).values()].sort((a, b) => a.t - b.t) };
};

/** A settling wobble as plain keys, because Lottie has no spring easing. */
export const settle = (from: number, start: number, a: number, b: number, frames: number, swings = 3): Key[] => {
  const out: Key[] = [[from, a, 'out']];
  for (let i = 0; i < swings * 2; i++) {
    const u = (i + 1) / (swings * 2 + 1);
    out.push([Math.round(from + frames * u), b + (b - a) * 0.42 * Math.exp(-2.6 * u) * (i % 2 ? -1 : 1), 'io']);
  }
  out.push([from + frames, b]);
  return out.map(([f, v, e]) => [f + start, v, e]);
};

export const color = (hex: string) => [1, 3, 5].map((i) => +(parseInt(hex.slice(i, i + 2), 16) / 255).toFixed(4));
export type Stop = [at: number, hex: string, alpha?: number];
const stops = (s: Stop[]) => ({
  p: s.length,
  k: { a: 0, k: [...s.flatMap(([o, c]) => [o, ...color(c)]), ...(s.some((x) => x[2] !== undefined) ? s.flatMap(([o, , a = 1]) => [o, a]) : [])] },
});
export type Paint = { hex: string; alpha?: number } | { from: [number, number]; to: [number, number]; stops: Stop[]; round?: boolean };
export const lin = (y0: number, y1: number, ...s: Stop[]): Paint => ({ from: [0, y0], to: [0, y1], stops: s });
export const across = (x0: number, x1: number, ...s: Stop[]): Paint => ({ from: [x0, 0], to: [x1, 0], stops: s });
export const rad = (x: number, y: number, r: number, ...s: Stop[]): Paint => ({ from: [x, y], to: [x + r, y], stops: s, round: true });
const paint = (p: Paint) => ('hex' in p ? { c: { a: 0, k: [...color(p.hex), 1] }, o: { a: 0, k: (p.alpha ?? 1) * 100 } } : { s: { a: 0, k: p.from }, e: { a: 0, k: p.to }, t: p.round ? 2 : 1, g: stops(p.stops), o: { a: 0, k: 100 } });
export const fill = (p: Paint | string) => { const q = typeof p === 'string' ? { hex: p } : p; return { ty: 'hex' in q ? 'fl' : 'gf', r: 1, ...paint(q) }; };
export const stroke = (p: Paint | string, w: number) => { const q = typeof p === 'string' ? { hex: p } : p; return { ty: 'hex' in q ? 'st' : 'gs', w: { a: 0, k: w }, lc: 2, lj: 2, ...paint(q) }; };

export const ellipse = (w: number, h = w, x = 0, y = 0) => ({ ty: 'el', p: { a: 0, k: [x, y] }, s: { a: 0, k: [w, h] } });
export const rect = (w: number, h: number, r = 0, x = 0, y = 0) => ({ ty: 'rc', p: { a: 0, k: [x, y] }, s: { a: 0, k: [w, h] }, r: { a: 0, k: r } });
const path = (v: P[], i: P[], o: P[], c: boolean) => ({ ty: 'sh', ks: { a: 0, k: { v, i, o, c } } });
/** A polygon with its own corner radius per point. */
export const poly = (pts: [number, number, number?][], closed = true) => {
  const v: P[] = [], i: P[] = [], o: P[] = [], K = 0.5523;
  pts.forEach(([x, y, r = 0], n) => {
    const a = pts[(n - 1 + pts.length) % pts.length], b = pts[(n + 1) % pts.length];
    if (!r || (!closed && (n === 0 || n === pts.length - 1))) { v.push([x, y]); i.push([0, 0]); o.push([0, 0]); return; }
    const la = Math.hypot(a[0] - x, a[1] - y), lb = Math.hypot(b[0] - x, b[1] - y);
    const ua: P = [(a[0] - x) / la, (a[1] - y) / la], ub: P = [(b[0] - x) / lb, (b[1] - y) / lb];
    const d = Math.min(r, la / 2, lb / 2);
    v.push([x + ua[0] * d, y + ua[1] * d], [x + ub[0] * d, y + ub[1] * d]);
    i.push([0, 0], [-ub[0] * d * K, -ub[1] * d * K]); o.push([-ua[0] * d * K, -ua[1] * d * K], [0, 0]);
  });
  return path(v, i, o, closed);
};
/** Contours from moveTo, lineTo and curveTo commands. */
export const curves = (cmds: [string, P[]][], k = 1, dx = 0, dy = 0) => {
  const out: any[] = []; let v: P[] = [], i: P[] = [], o: P[] = [];
  const at = ([x, y]: P): P => [x * k + dx, y * k + dy];
  const end = (closed: boolean) => { if (v.length) out.push(path(v, i, o, closed)); v = []; i = []; o = []; };
  for (const [op, a] of cmds) {
    if (op === 'moveTo') end(false);
    if (op === 'moveTo' || op === 'lineTo') { v.push(at(a[0])); i.push([0, 0]); o.push([0, 0]); }
    else if (op === 'curveTo') {
      const l = v.length - 1, p1 = at(a[0]), p2 = at(a[1]), p = at(a[2]);
      o[l] = [p1[0] - v[l][0], p1[1] - v[l][1]]; v.push(p); i.push([p2[0] - p[0], p2[1] - p[1]]); o.push([0, 0]);
    } else end(true);
  }
  end(false);
  return out;
};
/** Paths with their paints; paints are given back to front. */
export const shape = (paths: any[] | any, ...paints: any[]) => ({ ty: 'gr', it: [...[paths].flat(), ...paints.reverse(), { ty: 'tr', p: { a: 0, k: [0, 0] }, a: { a: 0, k: [0, 0] }, s: { a: 0, k: [100, 100] }, r: { a: 0, k: 0 }, o: { a: 0, k: 100 } }] });

type Drawn = { name: string; parent?: Drawn; at: P; rest: Required<{ [K in Property]: K extends 'move' | 'scale' ? number[] : number }>; shapes: any[]; matte?: Drawn };
const layers: Drawn[] = [];
/** Adds a layer above the earlier ones, at its place in its parent. Without shapes it only moves its children. */
export const layer = (name: string, parent: Drawn | null, { at = [0, 0], turn = 0, scale = [100, 100], fade = 100 }: { at?: P; turn?: number; scale?: number[]; fade?: number } = {}, ...shapes: any[]) => {
  if (layers.some((l) => l.name === name)) throw new Error(`there are two layers named ${name}`);
  const made: Drawn = { name, parent: parent ?? undefined, at, rest: { move: [0, 0], turn, scale, fade }, shapes };
  layers.push(made);
  return made;
};
/** Shows `layer` only where `window` covers it. The window has to be the next layer. */
export const seenThrough = (layer: Drawn, window: Drawn) => { layer.matte = window; };

/**
 * The whole file.
 *
 * What moves hangs from a joint of its own, `carry` and its name. The drawing in the panel stays on the
 * first frame, and the panel moves every layer itself. It is not asked for the place of a layer that
 * has keys, so it moves that joint instead.
 */
export const file = (name: string, w: number, h: number) => {
  const op = parts.at(-1)!.from + parts.at(-1)!.frames, inds = new Map<Drawn, number>(), written: any[] = [];
  const joint = (nm: string, parent: number | undefined, ks: any, shapes?: any[]) => {
    const l: any = { ddd: 0, ind: written.length + 1, ty: shapes ? 4 : 3, nm, parent, sr: 1, ip: 0, op, st: 0, bm: 0, ks: { a: { a: 0, k: [0, 0] }, ...ks } };
    if (shapes) l.shapes = [...shapes].reverse();
    written.push(l);
    return l;
  };
  const windows = new Set(layers.map((l) => l.matte));
  for (const l of layers) {
    const p = value(l, 'move'), still = (k: Num) => ({ a: 0, k });
    let parent = l.parent && inds.get(l.parent);
    if (p.a) parent = joint(`carry ${l.name}`, parent, { p: still([0, 0]), r: still(0), s: still([100, 100]), o: still(100) }).ind;
    const made = joint(l.name, parent, { p, r: value(l, 'turn'), s: value(l, 'scale'), o: value(l, 'fade') }, l.shapes.length ? l.shapes : undefined);
    inds.set(l, made.ind);
    if (windows.has(l)) made.td = 1;
    if (l.matte) made.tt = 1;
  }
  return { v: '5.9.0', nm: name, fr: 60, ip: 0, op, w, h, ddd: 0, assets: [], layers: written.reverse(), markers };
};
