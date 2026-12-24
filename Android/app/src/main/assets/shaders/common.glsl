#version 300 es
precision highp float;
precision highp int;

// Shared by every program of the stage. Ported from BreachShaders.metal; the iPhone file
// explains the parts, this one keeps the same names and order.

uniform vec4 uRes;      // width, height (points), time, slow motion 0...1
uniform vec4 uCA, uCB, uCC, uCBG;
uniform vec4 uCoreTint, uWallTint;   // uCoreTint.w: the core's light on the beat, 1 at rest
uniform vec4 uCore;     // centre x, y, light radius, camera zoom toward it
uniform vec4 uBoard;    // centre x, y, half width, half height
uniform vec4 uMotion;   // time, camera z, warp, fever
uniform vec4 uState;    // danger, layer, shake x, shake y
uniform vec4 uWaves[4]; // x, y, radius, strength
uniform vec4 uFx;       // aberration, flash, time, desaturation
uniform vec4 uFlash;    // rgb

const float PI = 3.14159265;

float sat(float x) { return clamp(x, 0., 1.); }
vec2 sat(vec2 x) { return clamp(x, 0., 1.); }
vec3 sat(vec3 x) { return clamp(x, 0., 1.); }

/// smoothstep that is also defined when a > b.
float ss(float a, float b, float x) { float t = sat((x - a) / (b - a)); return t * t * (3. - 2. * t); }
vec2 ss(vec2 a, vec2 b, vec2 x) { vec2 t = sat((x - a) / (b - a)); return t * t * (3. - 2. * t); }

float h11(float p) { p = fract(p * .1031); p *= p + 33.33; p *= p + p; return fract(p); }
float h21(vec2 p) { vec3 q = fract(p.xyx * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
vec3 h33(vec3 p) {
    p = fract(p * vec3(.1031, .1030, .0973));
    p += dot(p, p.yxz + 33.33);
    return fract((p.xxy + p.yxx) * p.zyx);
}
float n11(float x) { float i = floor(x), f = fract(x); f = f * f * (3. - 2. * f); return mix(h11(i), h11(i + 1.), f); }

mat3 rotation(vec3 a) {
    vec3 s = sin(a), c = cos(a);
    return mat3(vec3(c.y * c.z, c.y * s.z, -s.y),
                    vec3(s.x * s.y * c.z - c.x * s.z, s.x * s.y * s.z + c.x * c.z, s.x * c.y),
                    vec3(c.x * s.y * c.z + s.x * s.z, c.x * s.y * s.z - s.x * c.z, c.x * c.y));
}
