// A small Lottie writer: named layers with parents, shapes in painter's order, and motion given per
// named part of the timeline. A property that a part leaves out holds its resting value there, so no
// part leaves a trace in the next one.
export type Ease = 'io' | 'out' | 'in' | 'over' | 'lin' | 'hold';
export type Key<V = number> = [frame: number, value: V, ease?: Ease];
type Num = number | number[];
type Motion<V> = Record<string, Key<V>[] | V>;

const EASE: Record<Exclude<Ease, 'hold'>, [number, number, number, number]> = {
  io: [0.45, 0, 0.3, 1], out: [0.15, 0.8, 0.3, 1], in: [0.6, 0, 0.9, 0.4], over: [0.25, 1.5, 0.45, 1], lin: [0.3, 0.3, 0.7, 0.7],
};
export const parts: { name: string; from: number; frames: number }[] = [];
export const part = (name: string, frames: number) => {
  const last = parts.at(-1);
  parts.push({ name, from: last ? last.from + last.frames : 0, frames });
};
const list = (v: Num) => (Array.isArray(v) ? v : [v]);

/** An animatable value: a resting value, plus keys for the parts that move it. */
export const value = <V extends Num>(rest: V, motion: Motion<V> = {}) => {
  const names = Object.keys(motion);
  for (const n of names) if (!parts.some((p) => p.name === n)) throw new Error(`unknown part ${n}`);
  if (!names.length) return { a: 0, k: rest };
  const k: any[] = [];
  for (const p of parts) {
    const m = motion[p.name];
    const isKeys = Array.isArray(m) && Array.isArray(m[0]);
    const keys: Key<V>[] = m === undefined ? [[0, rest, 'hold']] : isKeys ? [...(m as Key<V>[])] : [[0, m as V, 'hold']];
    const byFrame = new Map(keys.map((x) => [x[0], x]));
    const sorted = [...byFrame.values()].sort((a, b) => a[0] - b[0]);
    if (sorted[0][0] > 0) sorted.unshift([0, sorted[0][1], 'hold']);
    sorted.forEach(([f, v, e = 'io'], i) => {
      if (f >= p.frames) return; // the next part owns that frame; its value is reached just before
      const next = sorted[i + 1];
      const t = p.from + f;
      if (!next || e === 'hold') k.push({ t, s: list(v), h: 1 });
      else {
        const [x1, y1, x2, y2] = EASE[e];
        k.push({ t, s: list(v), o: { x: x1, y: y1 }, i: { x: x2, y: y2 } });
        // a move that ends at the edge of its part lands one frame early
        if (next[0] >= p.frames) k.push({ t: p.from + p.frames - 1, s: list(next[1]), h: 1 });
      }
    });
  }
  const clean = [...new Map(k.map((x) => [x.t, x])).values()].sort((a, b) => a.t - b.t);
  return { a: 1, k: clean };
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
type P = [number, number];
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

type Move = { at?: P; move?: Motion<number[]>; turn?: Motion<number>; scale?: Motion<number[]>; fade?: Motion<number>; rest?: { scale?: number[]; fade?: number; turn?: number } };
const layers: any[] = [];
let ind = 1;
/**
 * Adds a layer above the earlier ones. Without shapes it is only a joint for its children.
 *
 * What moves hangs from a joint of its own, `carry` and its name. The player does not ask the panel
 * where a layer goes while that layer holds still, but it always asks for a joint that never moves by
 * itself. So that is where the panel takes up the distance when another part cuts in.
 */
export const layer = (name: string, parent: any, m: Move = {}, ...shapes: any[]) => {
  if (m.move && Object.keys(m.move).length) parent = layer(`carry ${name}`, parent);
  const l: any = {
    ddd: 0, ind: ind++, ty: shapes.length ? 4 : 3, nm: name, parent: parent?.ind, sr: 1, ip: 0, st: 0, bm: 0,
    ks: {
      p: value<number[]>(m.at ?? [0, 0], m.move), a: { a: 0, k: [0, 0] }, r: value<number>(m.rest?.turn ?? 0, m.turn),
      s: value<number[]>(m.rest?.scale ?? [100, 100], m.scale), o: value<number>(m.rest?.fade ?? 100, m.fade),
    },
  };
  if (shapes.length) l.shapes = [...shapes].reverse();
  layers.push(l);
  return l;
};
export const file = (name: string, w: number, h: number) => {
  const op = parts.at(-1)!.from + parts.at(-1)!.frames;
  layers.forEach((l) => (l.op = op));
  return { v: '5.9.0', nm: name, fr: 60, ip: 0, op, w, h, ddd: 0, assets: [], layers: [...layers].reverse(), markers: parts.map((p) => ({ cm: p.name, tm: p.from, dr: p.frames })) };
};
