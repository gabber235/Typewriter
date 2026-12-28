#version 460 core
#include <flutter/runtime_effect.glsl>
precision highp float;

// The light of the X-ray over the whole panel. It is painted in three layers
// over the live page, each with its own blend mode, since the web cannot run a
// shader that reads the page.

uniform vec2 uSize;
// Left, top, right and bottom of the card it comes from.
uniform vec4 uCard;
uniform float uCorner;
// From 0 to 1.
uniform float uWay;
// 1 when it turns on, 0 when it turns off.
uniform float uOn;
uniform float uDark;
// 0 is the film, 1 its tint and 2 the light.
uniform float uLayer;
uniform vec3 uGlow;

out vec4 color;

// How far a place is outside of a rounded box, negative inside.
float outside(vec2 place, vec4 box, float corner) {
  vec2 half_ = (box.zw - box.xy) / 2.0;
  vec2 q = abs(place - (box.xy + box.zw) / 2.0) - half_ + corner;
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - corner;
}

float settle(float x, float power) {
  return 1.0 - pow(1.0 - clamp(x, 0.0, 1.0), power);
}

// A ring of light leaves the card and takes the film with it. A second, quieter
// edge follows and leaves the page as it was.
void turnOn(vec2 place, out float film, out float edge, out float gone) {
  vec2 center = (uCard.xy + uCard.zw) / 2.0;
  float far = length(max(center, uSize - center)) + 40.0;
  float away = max(outside(place, uCard, uCorner), 0.0);
  float lead = far * settle(uWay / 0.86, 2.0) - 8.0;
  float tail = far * smoothstep(0.24, 1.0, uWay) - 8.0;
  film = smoothstep(lead, lead - 10.0, away) *
      (tail < 0.0 ? 1.0 : smoothstep(tail - 10.0, tail, away));
  float starts = smoothstep(0.0, 0.08, uWay);
  float front = away < lead ? exp((away - lead) / 44.0) : exp((lead - away) / 5.0);
  float back = exp(-abs(away - tail) / 12.0) * smoothstep(0.24, 0.34, uWay);
  edge = max(front * starts, back * 0.4) * (1.0 - smoothstep(0.8, 1.0, uWay));
  film *= starts;
  gone = 0.0;
}

// What is lit falls to the height of the card, then runs into it from the side,
// the way the picture of an old television does. The rest is dark for a moment.
void turnOff(vec2 place, out float film, out float edge, out float gone) {
  float starts = smoothstep(0.0, 0.14, uWay);
  float ends = 1.0 - smoothstep(0.8, 1.0, uWay);
  float fall = settle(uWay / 0.56, 2.4);
  float run = settle((uWay - 0.34) / 0.46, 2.4);
  vec4 page = vec4(-40.0, -40.0, uSize + 40.0);
  vec4 lit = vec4(mix(page.x, uCard.x, run), mix(page.y, uCard.y, fall),
                  mix(page.z, uCard.z, run), mix(page.w, uCard.w, fall));
  float away = outside(place, lit, uCorner);
  float inside = smoothstep(2.0, -2.0, away);
  film = inside * starts * ends * 0.6;
  edge = (away < 0.0 ? exp(away / 26.0) : exp(-away / 6.0)) * starts * ends;
  gone = (1.0 - inside) * starts * (1.0 - smoothstep(0.58, 1.0, uWay));
}

void main() {
  vec2 place = FlutterFragCoord().xy;
  float film, edge, gone;
  if (uOn > 0.5) {
    turnOn(place, film, edge, gone);
  } else {
    turnOff(place, film, edge, gone);
  }
  if (uLayer < 0.5) {
    // Dark pages glow from below. Light pages turn into a negative, which has
    // no way back without a grey moment, so only a ring may do that.
    color = uDark > 0.5
        ? vec4(film * vec3(0.3, 0.42, 0.5), 1.0)
        : vec4(film * uOn * vec3(0.94, 0.9, 0.84), 1.0);
  } else if (uLayer < 1.5) {
    float tint = film * (uDark > 0.5 ? 0.6 : uOn * 0.9);
    color = vec4(uGlow * tint, tint);
  } else {
    float lines = 0.8 + 0.2 * sin(place.y * 2.1);
    float light = max(edge * (uDark > 0.5 ? 0.72 : 0.6), film * 0.09 * lines);
    float dark = gone * (uDark > 0.5 ? 0.5 : 0.14);
    vec3 night = uDark > 0.5 ? vec3(0.0) : vec3(0.05, 0.13, 0.25);
    color = vec4(uGlow * light + night * dark * (1.0 - light),
                 1.0 - (1.0 - light) * (1.0 - dark));
  }
}
