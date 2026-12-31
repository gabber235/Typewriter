#version 460 core
#include <flutter/runtime_effect.glsl>
precision highp float;

// Shows the page as an X-ray while a wave passes over it. What differs a little
// from the ground is soft tissue, such as a card, and what differs a lot is
// bone, such as a letter or an icon.

uniform vec2 uSize;
// Left, top, right and bottom of the card the wave comes from.
uniform vec4 uCard;
uniform float uCorner;
// How far the front of the wave is, and its back, from 0 in the card to 1 past
// the panel.
uniform float uFront;
uniform float uBack;
// How much of the effect shows, and how much of the light of its front.
uniform float uShows;
uniform float uSpark;
// How hard the card draws the page in before the wave leaves it.
uniform float uPull;
// Runs along, for all that flickers.
uniform float uTime;
uniform float uDark;
uniform vec3 uGlow;
uniform vec3 uGround;
// The other ground a page can stand on: a canvas that is a film already.
uniform vec3 uFilm;
uniform sampler2D uPage;

out vec4 color;

const int RAYS = 8;

// How far a place is outside of a rounded box, negative inside.
float outside(vec2 place, vec4 box, float corner) {
  vec2 half_ = (box.zw - box.xy) / 2.0;
  vec2 q = abs(place - (box.xy + box.zw) / 2.0) - half_ + corner;
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - corner;
}

vec3 page(vec2 place) {
  return texture(uPage, clamp(place / uSize, 0.0, 1.0)).rgb;
}

// How much there is in a place, from nothing to a letter.
float density(vec2 place) {
  vec3 seen = page(place);
  float off = min(length(seen - uGround), length(seen - uFilm));
  return clamp(off * 0.9, 0.0, 1.0);
}

float hash(vec2 p) {
  vec3 q = fract(vec3(p.xyx) * 0.1031);
  q += dot(q, q.yzx + 33.33);
  return fract((q.x + q.y) * q.z);
}

float noise(vec2 p) {
  vec2 cell = floor(p), f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(cell), hash(cell + vec2(1.0, 0.0)), f.x),
      mix(hash(cell + vec2(0.0, 1.0)), hash(cell + vec2(1.0, 1.0)), f.x), f.y);
}

// A bolt of lightning that runs along the front, a little before or behind it.
// It has one place in each direction, so it never curls.
float bolt(vec2 outward, float past, float seed) {
  float jumps = floor(uTime * 24.0) * 3.7 + seed;
  float at = (noise(outward * 7.0 + jumps) - 0.5) * 90.0 +
      (noise(outward * 26.0 + jumps) - 0.5) * 34.0 +
      (noise(outward * 80.0 + jumps) - 0.5) * 12.0;
  float strikes = smoothstep(0.42, 0.62, noise(outward * 4.0 - jumps));
  float off = abs(past - at);
  return (exp(-off / 1.6) + 0.35 * exp(-off / 8.0)) * strikes;
}

// The rim of whatever stands here.
float rim(vec2 place, float reach) {
  float across = density(place + vec2(reach, 0.0)) - density(place - vec2(reach, 0.0));
  float along = density(place + vec2(0.0, reach)) - density(place - vec2(0.0, reach));
  return length(vec2(across, along));
}

void main() {
  vec2 place = FlutterFragCoord().xy;
  vec2 center = (uCard.xy + uCard.zw) / 2.0;
  float far = length(max(center, uSize - center)) + 60.0;
  float away = max(outside(place, uCard, uCorner), 0.0);

  vec2 outward = normalize(place - center + 0.001);

  // The front crackles, so it is no perfect circle.
  float wild = noise(outward * 5.0 + uTime * 9.0) - 0.5;
  float lead = far * uFront - 4.0 + wild * 26.0 * min(uFront * 4.0, 1.0);
  float tail = (far + 260.0) * uBack - 260.0;
  float past = lead - away;
  float behind = smoothstep(0.0, 14.0, past);
  float fades = uDark > 0.5 ? 260.0 : 150.0;
  float film = behind * smoothstep(tail, tail + fades, away) * uShows;

  // A shock runs through the page: it is pushed out by the front and rings on
  // behind it like jelly.
  float into = (past - 30.0) / 42.0;
  float swell = exp(-into * into);
  float ring = past > 0.0 ? sin(past / 19.0) * exp(-past / 150.0) : 0.0;
  float push = (swell * 46.0 + ring * 15.0) * uShows * uSpark;
  // Close to the front, strips of it slip out of place.
  float strip = floor(place.y / 9.0);
  float beat = floor(uTime * 30.0);
  float slips = step(0.8, hash(vec2(strip, beat))) * exp(-abs(past - 20.0) / 60.0);
  float slip = (hash(vec2(beat, strip + 7.0)) - 0.5) * 120.0 * slips * uShows * uSpark;
  // Before that, all around leans in to the card.
  float draws = uPull * 58.0 * exp(-away / 240.0) * smoothstep(0.0, 24.0, away);

  vec2 moved = place + outward * draws - vec2(slip, 0.0);
  vec2 seen = moved - outward * push;
  float splits = 0.35 * push + 0.2 * draws + abs(slip) * 0.12;
  vec3 real = page(seen);
  real.r = page(seen - outward * splits).r;
  real.b = page(seen + outward * splits).b;

  float dense = density(seen);
  float tissue = pow(dense, 0.5);
  // Something solid and large, such as a button, lets the light through in its
  // middle. Otherwise nobody could read what is on it.
  float around = (density(seen + vec2(9.0, 5.0)) + density(seen - vec2(9.0, 5.0)) +
      density(seen + vec2(-5.0, 9.0)) + density(seen - vec2(-5.0, 9.0))) / 4.0;
  float solid = smoothstep(0.35, 0.7, around);
  float bone = smoothstep(0.42, 0.85, dense) * (1.0 - solid * 0.8);
  float edge = rim(seen, 1.0);
  float haze = rim(seen, 3.5);

  // Light from the card shines past everything in its way.
  float rays = 0.0;
  float far_ = min(length(place - center), 260.0) / float(RAYS);
  float jitter = hash(place) * far_;
  for (int i = 0; i < RAYS; i++) {
    float back = jitter + float(i) * far_;
    float hit = density(seen - outward * back);
    rays += smoothstep(0.3, 0.8, hit) * (1.0 - float(i) / float(RAYS));
  }
  rays /= float(RAYS) * 0.32;

  // Strongest right behind the front, and calmer the longer ago it passed.
  float fresh = exp(-max(past, 0.0) / 260.0);
  float grain = (hash(place + uTime * 917.0) - 0.5) * 0.07;
  float lines = 0.94 + 0.06 * sin(place.y * 2.2);

  vec3 bright = mix(uGlow, vec3(1.0), 0.72);
  vec3 plate = uGlow * 0.1 + vec3(0.0, 0.008, 0.022);
  vec3 xray = plate;
  xray += uGlow * tissue * (1.0 - bone) * (0.36 - 0.1 * solid);
  xray = mix(xray, bright, bone * 0.9);
  xray += bright * min(edge * 1.5, 1.0) * 0.55;
  xray += uGlow * min(haze, 1.0) * 0.5;
  xray += uGlow * rays * (0.3 + 0.7 * fresh);
  xray += uGlow * fresh * 0.16;
  xray = xray * lines + grain;

  // Halfway between a light page and the night is a dull grey. Blue leaves last
  // and comes back first, so it is a clear blue instead.
  vec3 mixed = uDark > 0.5 ? vec3(film) : pow(vec3(film), vec3(0.4, 0.9, 2.6));
  vec3 shown = mix(real, xray, mixed);

  // What is bone glows on for a moment after the wave has left it.
  float glows = behind * smoothstep(tail - 170.0, tail + 60.0, away) * uShows;
  shown = mix(shown, uDark > 0.5 ? bright : uGlow, bone * glows * (1.0 - film) * 0.85);

  // The front is a wall of light with sparks jumping along it.
  float front = past > 0.0 ? exp(-past / 34.0) : exp(past / 7.0);
  float wall = exp(-abs(past) / 2.4);
  float arcs = bolt(outward, past, 0.0) + bolt(outward, past, 40.0);
  shown += (uGlow * front * 0.8 + bright * (wall * 0.9 + arcs)) * uShows * uSpark;
  // Light gathers at the card before it breaks loose.
  shown = mix(shown, uGlow, uPull * exp(-away / 46.0) * 0.6);
  color = vec4(clamp(shown, 0.0, 1.0), 1.0);
}
