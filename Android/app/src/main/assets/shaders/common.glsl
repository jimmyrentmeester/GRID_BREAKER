#version 300 es
precision highp float;
precision highp int;

// Shared by every program of the stage. Ported from BreachShaders.metal; the iPhone file
// explains the parts, this one keeps the same names and order.

// One array for all of them: seventeen separate uniforms arrived mixed up in one graphics driver.
uniform vec4 uAll[17];
#define uRes uAll[0]        // width, height (points), time, slow motion 0...1
#define uCA uAll[1]
#define uCB uAll[2]
#define uCC uAll[3]
#define uCBG uAll[4]
#define uCoreTint uAll[5]
#define uWallTint uAll[6]
#define uCore uAll[7]       // centre x, y, light radius, camera zoom toward it
#define uBoard uAll[8]      // centre x, y, half width, half height
#define uMotion uAll[9]     // time, camera z, warp, fever
#define uState uAll[10]     // danger, layer, shake x, shake y
#define uWave(i) uAll[11 + (i)] // four of them: x, y, radius, strength
#define uFx uAll[15]        // aberration, flash, time, desaturation
#define uFlash uAll[16]     // rgb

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
