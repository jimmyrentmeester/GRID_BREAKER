#include <metal_stdlib>
using namespace metal;

// Everything on the BREACH stage is drawn by two shaders: an analytic tunnel behind
// the board, and one instanced quad shader that analytically intersects real convex
// solids per pixel (so crystals rotate and refract without a single mesh or texture).
// Struct layouts mirror NeonRenderer.swift: only float4s, so there is no padding to get wrong.

struct Uniforms {
    float4 res;      // width, height (points), time, slow motion 0...1
    float4 cA, cB, cC, cBG;
    float4 coreTint, wallTint;   // coreTint.w: the core's light on the beat, 1 at rest
    float4 core;     // centre x, y, light radius, camera zoom toward it
    float4 board;    // centre x, y, half width, half height
    float4 motion;   // time, camera z, warp, fever
    float4 state;    // danger, layer, shake x, shake y
    float4 waves[4]; // x, y, radius, strength
    float4 fx;       // aberration, flash, time, desaturation
    float4 flash;    // rgb
};

struct Instance {
    float4 a;        // x, y, half width, half height
    float4 k;        // rotation, kind, seed, per-kind extra
    float4 c;        // rgb, alpha
    float4 p;        // per-kind parameters
};

struct ScreenOut { float4 pos [[position]]; float2 uv; };
struct QuadOut {
    float4 pos [[position]];
    float2 uv;
    float2 hs [[flat]];
    float4 k [[flat]];
    float4 c [[flat]];
    float4 p [[flat]];
};

// MARK: Helpers

/// smoothstep that is also defined when a > b.
static float ss(float a, float b, float x) { float t = saturate((x - a) / (b - a)); return t * t * (3 - 2 * t); }
static float2 ss(float2 a, float2 b, float2 x) { float2 t = saturate((x - a) / (b - a)); return t * t * (3 - 2 * t); }

static float h11(float p) { p = fract(p * .1031); p *= p + 33.33; p *= p + p; return fract(p); }
static float h21(float2 p) { float3 q = fract(p.xyx * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
static float3 h33(float3 p) {
    p = fract(p * float3(.1031, .1030, .0973));
    p += dot(p, p.yxz + 33.33);
    return fract((p.xxy + p.yxx) * p.zyx);
}
static float n11(float x) { float i = floor(x), f = fract(x); f = f * f * (3 - 2 * f); return mix(h11(i), h11(i + 1), f); }

static float3x3 rotation(float3 a) {
    float3 s = sin(a), c = cos(a);
    return float3x3(float3(c.y * c.z, c.y * s.z, -s.y),
                    float3(s.x * s.y * c.z - c.x * s.z, s.x * s.y * s.z + c.x * c.z, s.x * c.y),
                    float3(c.x * s.y * c.z + s.x * s.z, c.x * s.y * s.z - s.x * c.z, c.x * c.y));
}

// MARK: Full screen

vertex ScreenOut breachScreenVertex(uint id [[vertex_id]]) {
    float2 uv = float2((id << 1) & 2, id & 2);
    ScreenOut out;
    out.uv = uv;
    out.pos = float4(uv.x * 2 - 1, 1 - uv.y * 2, 0, 1);
    return out;
}

/// The corridor: a box you fly through, ending in the light of the core.
fragment float4 breachTunnel(ScreenOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
    float2 res = u.res.xy;
    float2 px = u.core.xy + (in.uv * res - u.core.xy) / (1 + u.core.w);
    float time = u.motion.x, cam = u.motion.y, warp = u.motion.z, fever = u.motion.w;
    float seed = u.state.y;

    float2 d = (px - u.core.xy) / res.y;
    float a = warp * .55 * length(d) + .06 * sin(time * .13);
    d = float2x2(float2(cos(a), -sin(a)), float2(sin(a), cos(a))) * d;
    float3 rd = float3(d * 1.2, 1);
    float2 q = float2(.52, .86) / max(abs(rd.xy), 1e-4);
    bool side = q.x < q.y;
    float dist = min(q.x, q.y);
    float3 p = rd * dist;
    float z = dist + cam;
    float along = (side ? p.y : p.x) / .172;
    float wall = side ? (rd.x > 0 ? 0. : 1.) : (rd.y > 0 ? 2. : 3.);

    float2 g = float2(along + .5, z * 1.6);
    float2 id = floor(g), f = fract(g) - .5;
    float2 w = float2(fwidth(along), (fwidth(dist) + abs(warp) * .03) * 1.6);
    float2 line = ss(w * 1.4 + .012, float2(0), .5 - abs(f)) / (1 + w * 7);
    float fade = exp(-dist * .17) * smoothstep(.55, 2.2, dist);
    float r = h21(id + wall * 57 + seed * 13);

    float3 col = u.cBG.rgb * .55;
    float3 tint = mix(u.wallTint.rgb, u.coreTint.rgb, .5 + .5 * sin(z * .22 + wall * 1.7 + seed));
    tint = mix(tint, u.cC.rgb, fever * .75);
    col += tint * (line.x * .20 + line.y * .26) * fade;

    // Lit server panels.
    float panel = ss(.5, .36, max(abs(f.x), abs(f.y)));
    float on = step(.80, r) * (.5 + .5 * sin(time * (1 + r * 5) + r * 60));
    float bars = step(.45, fract(f.y * (4 + floor(r * 5)) + .2)) * step(h21(id + floor(f.y * 6)), .7);
    col += mix(tint, u.coreTint.rgb, r) * panel * on * bars * .55 * fade;

    // Packets racing down the lanes toward the core.
    float lane = floor(g.x * 2), lr = h21(float2(lane, wall + 3));
    float phase = fract(z * .09 - time * (.10 + .22 * lr) + lr * 7);
    float packet = pow(phase, 22.) * ss(.34, 0, abs(fract(g.x * 2) - .5)) * step(.5, lr);
    col += mix(u.coreTint.rgb, u.cC.rgb, step(.86, lr)) * packet * 2.6 * fade;

    // The light at the end.
    float r0 = length((px - u.core.xy) / u.core.z);
    col += mix(u.coreTint.rgb, mix(u.wallTint.rgb, u.cC.rgb, fever), .35)
         * (.07 * exp(-r0 * 1.2) + .10 * exp(-r0 * r0 * 1.1)) * (1 + warp * 1.5) * u.coreTint.w;
    col *= 1 + warp * 1.3;

    // Slow motion drains the world of colour and lets rings of light hang in the air.
    float slow = u.res.w;
    col = mix(col, dot(col, float3(.3, .6, .1)) * float3(.55, .78, 1.1), slow * .65) * (1 - .30 * slow);
    float echo = pow(.5 + .5 * sin(length(px - u.board.xy) * .040 + time * 5), 22.);
    col += mix(u.cA.rgb, float3(1), .4) * echo * slow * .16;

    // A quiet stage behind the board, so nodes always read first.
    float2 bd = abs(px - u.board.xy) - u.board.zw;
    float outside = length(max(bd, 0)) + min(max(bd.x, bd.y), 0.);
    col *= mix(.20, 1., smoothstep(-30, 40, outside));
    col += float3(1, .06, .10) * u.state.x * .30 * pow(length((in.uv - .5) * float2(1.5, 1.1)), 2.2);
    return float4(col, 1);
}

// MARK: Convex solids

constant float S3 = .57735;
constant float3 kTetra[4]  = { float3(S3, S3, S3), float3(S3, -S3, -S3), float3(-S3, S3, -S3), float3(-S3, -S3, S3) };
constant float3 kCube[3]   = { float3(1, 0, 0), float3(0, 1, 0), float3(0, 0, 1) };
constant float3 kDodeca[6] = { float3(0, .5257, .8507), float3(0, .5257, -.8507), float3(.5257, .8507, 0),
                               float3(.5257, -.8507, 0), float3(.8507, 0, .5257), float3(.8507, 0, -.5257) };
constant float3 kIcosa[10] = { float3(S3, S3, S3), float3(S3, -S3, -S3), float3(-S3, S3, -S3), float3(-S3, -S3, S3),
                               float3(0, .3568, .9342), float3(0, .3568, -.9342), float3(.3568, .9342, 0),
                               float3(.3568, -.9342, 0), float3(.9342, 0, .3568), float3(.9342, 0, -.3568) };

/// 0 octahedron, 1 cube, 2 dodecahedron, 3 icosahedron: each is a set of paired slabs.
static constant float3 *slabs(int s) { return s == 1 ? kCube : s == 0 ? kTetra : s == 2 ? kDodeca : kIcosa; }
static int slabCount(int s) { return s == 1 ? 3 : s == 0 ? 4 : s == 2 ? 6 : 10; }

struct Hit { bool ok; float a, b; float3 n; };

static Hit hitSolid(int s, float h, float3 ro, float3 rd) {
    Hit r = { true, -1e3, 1e3, float3(0, 0, -1) };
    constant float3 *normals = slabs(s);
    int count = slabCount(s);
    for (int i = 0; i < count; i++) {
        float3 n = normals[i];
        float d = dot(n, rd), q = dot(n, ro);
        if (abs(d) < 1e-4) { if (abs(q) > h) { r.ok = false; return r; } continue; }
        float t1 = (-h - q) / d, t2 = (h - q) / d;
        if (t1 > t2) { float m = t1; t1 = t2; t2 = m; }
        if (t1 > r.a) { r.a = t1; r.n = d > 0 ? -n : n; }
        r.b = min(r.b, t2);
    }
    r.ok = r.b > r.a;
    return r;
}

/// Distance from a surface point to the nearest edge of the solid.
static float edgeSolid(int s, float h, float3 p) {
    constant float3 *normals = slabs(s);
    int count = slabCount(s);
    float m1 = 0, m2 = 0;
    for (int i = 0; i < count; i++) {
        float d = abs(dot(normals[i], p));
        if (d > m1) { m2 = m1; m1 = d; } else { m2 = max(m2, d); }
    }
    return h - m2;
}

static Hit hitTetra(float sg, float h, float3 ro, float3 rd) {
    Hit r = { true, -1e3, 1e3, float3(0, 0, -1) };
    for (int i = 0; i < 4; i++) {
        float3 n = kTetra[i] * sg;
        float d = dot(n, rd), q = h - dot(n, ro);
        if (abs(d) < 1e-4) { if (q < 0) { r.ok = false; return r; } continue; }
        float t = q / d;
        if (d < 0) { if (t > r.a) { r.a = t; r.n = n; } } else { r.b = min(r.b, t); }
    }
    r.ok = r.b > r.a;
    return r;
}

static float edgeTetra(float sg, float h, float3 p) {
    float m1 = -9, m2 = -9;
    for (int i = 0; i < 4; i++) {
        float d = dot(kTetra[i] * sg, p);
        if (d > m1) { m2 = m1; m1 = d; } else { m2 = max(m2, d); }
    }
    return h - m2;
}

/// Two crossed tetrahedra: the spiked star of a firewall and of the Warden.
static Hit hitStar(float h, float3 ro, float3 rd, thread float &sg) {
    Hit up = hitTetra(1, h, ro, rd), down = hitTetra(-1, h, ro, rd);
    bool useDown = down.ok && (!up.ok || down.a < up.a);
    sg = useDown ? -1 : 1;
    return useDown ? down : up;
}

static float3 environment(float3 r, float3 c, constant Uniforms &u) {
    float3 e = mix(u.cB.rgb, u.cA.rgb, .5 + .5 * r.y) * .35;
    e += float3(1) * ss(.06, 0, abs(r.y + .35)) * .55;
    return e + c * smoothstep(.5, 1., -r.z) * .3;
}

constant float3 kLight = float3(-.5505, -.8257, -.4954) * .9;

/// A glass crystal with glowing edges, back edges shining through, and a hot heart.
static float4 crystal(int s, float h, float3x3 R, float2 p, float3 c, float lw, float heat, constant Uniforms &u) {
    float3 ro = float3(p, -3), rd = normalize(float3(p * .10, 1));
    float3 l = ro * R, d = rd * R;
    Hit hit = hitSolid(s, h, l, d);
    if (!hit.ok) return float4(0);
    float3 pa = l + d * hit.a, pb = l + d * hit.b;
    float3 N = R * hit.n;
    float fr = pow(max(0., 1 - abs(N.z)), 2.5);
    float front = ss(lw, lw * .25, edgeSolid(s, h, pa)), back = ss(lw * 1.3, 0, edgeSolid(s, h, pb));
    float li = max(0., dot(N, kLight));
    float3 q = environment(reflect(rd, N), c, u) * (.10 + .7 * fr);
    q += c * (.04 + .34 * li * li + .16 * fr);
    q += c * exp(-dot(pa + pb, pa + pb) * 2.25) * (.30 + heat * .7);
    q += c * back * .30 + c * front * 1.7 + float3(1) * front * front * .45;
    return float4(q, .86 + .14 * front);
}

static float dialArc(float2 p, float r, float w, float fraction) {
    float an = atan2(p.x, -p.y) / 6.28318;
    an = an < 0 ? an + 1 : an;
    return ss(w, w * .3, abs(length(p) - r)) * step(an, fraction);
}

// MARK: The kinds

static float4 drawSocket(float2 uv, float2 px, float2 hs, float3 c, float4 p, float T) {
    // p: occupied, linked, pulse, forbidden
    float2 hb = hs - 3;
    float r = hb.x * .22;
    float2 e = abs(px) - hb + r;
    float d = length(max(e, 0)) + min(max(e.x, e.y), 0.) - r;
    float line = ss(1.3, .2, abs(d + 1));
    float corner = smoothstep(hb.x * .42, hb.x * .72, min(abs(px.x), abs(px.y)));
    float in = ss(1, -1, d);
    float3 q = c * line * (.13 + .75 * corner + p.y * .9);
    q += c * in * (.022 + .07 * p.x + .13 * p.y) * (1 + .8 * uv.y);
    q += c * in * p.z * .9 * exp(-d * d * .004);
    // Hazard stripes under a firewall: the one cell your line must never enter.
    q += c * in * p.w * step(.5, fract((px.x + px.y) / 18 - T * .3))
         * (.05 + .20 * ss(.2, .95, max(abs(uv.x), abs(uv.y))));
    q += c * ss(1.8, .6, length(px)) * (1 - p.x) * .5;
    return float4(q, in * .55);
}

/// A smooth bead. Worms are the only round things on the grid.
static float3 ball(float2 p, float r, float3 c, thread float &alpha) {
    float d = length(p) / r;
    alpha = ss(1, .9, d);
    if (d > 1) return float3(0);
    float z = sqrt(1 - d * d);
    float li = max(0., dot(float3(p / r, -z), kLight));
    return (c * (.10 + .75 * li + .55 * (1 - z) * (1 - z)) + float3(1) * pow(li, 18.) * .8) * alpha;
}

/// Opaque plates with a keyhole on every face. `open` lights the seams.
static float4 vault(float2 p, float3 c, float open, float seed, float T) {
    const float h = .47;
    float3x3 R = rotation(float3(.62, .78 + .22 * sin(T * .7 + seed), 0));
    float3 l = float3(p, -3) * R, d = float3(0, 0, 1) * R;
    Hit hit = hitSolid(1, h, l, d);
    if (!hit.ok) return float4(0);
    float3 at = l + d * hit.a, pa = at / h, an = abs(hit.n);
    float2 f = an.x > .5 ? pa.yz : an.y > .5 ? pa.zx : pa.xy, e = abs(f);
    float m = max(e.x, e.y);
    float li = max(0., dot(R * hit.n, kLight));
    float3 q = mix(float3(.50, .56, .68), c, .30) * (.08 + .70 * li);
    q *= 1 + .9 * ss(.70, .76, m) * ss(.98, .90, m);                       // raised rim
    q = mix(q, c * (.5 + 2 * open), ss(.10, .02, abs(m - .68)));           // seam
    q += float3(.8) * ss(.09, .05, length(e - .84)) * (.25 + li);          // rivets
    float slot = step(e.x, .16) * step(e.y, .40) * step(f.y, .1);
    q = mix(q, c * (1.1 + 1.8 * open), max(slot, ss(.24, .18, length(f - float2(0, .18)))));
    q += c * ss(.05, 0, edgeSolid(1, h, at)) * (.5 + open);
    return float4(q, 1);
}

#include "LoadoutShapes.h"

/// Every kind has its own silhouette and its own way of moving, so it reads without colour:
/// a spinning crystal, a clamped vault, a gem that throws rays, a star on hazard stripes, a crawler.
static float4 drawNode(float2 uv, float2 hs, float seed, float3 c, float4 prm, float extra, texture2d<float> signs,
                       constant Uniforms &u) {
    // prm: shape + 100 x set, life, linked, appear
    // extra: armored, how far your line has opened it; worm, how close it is to hopping
    float T = u.res.z;
    int look = int(prm.x + .5), shape = look % 100, set = look / 100;
    float life = prm.y, linked = prm.z, appear = prm.w;
    float2 p = uv * 1.10 / max(appear * (1 + .12 * linked), .02);
    float r = length(p);
    float spin = .7 + linked * 3.2;
    float3 A = float3(.5 + .25 * sin(T * .9 + seed), T * spin + seed * 3, .35 * sin(T * .6 + seed));
    float3 cc = c * (1 + linked * .35);
    float4 q = float4(0);

    if (set > 0) {
        q = drawDressed(set, shape, p, cc, seed, linked, extra, uv.y * hs.y, signs, T);
    } else if (shape == 0) {       // daemon
        q = crystal(0, .50, rotation(A), p, cc, .075, linked, u);
    } else if (shape == 1) {       // armored: two clamps, one for each link your line needs
        float open = max(extra, linked);
        q = vault(p, cc, open, seed, T);
        clamps(q, p, c, extra, linked);
    } else if (shape == 2) {       // cache
        q = crystal(2, .60, rotation(A * float3(1, 1.5, 1)), p, cc, .06, .7 + .3 * sin(T * 9), u);
        float an = atan2(p.y, p.x);
        float ray = pow(abs(cos(an * 3 + T * .7 + seed)), 26.) + .6 * pow(abs(cos(an * 3 - T * .45 + 1)), 40.);
        q.rgb += c * ray * exp(-r * 1.9) * 2.1 * ss(1.05, .75, r) * (1 - q.a * .85);
        float turn = floor(T * 1.3) * 2.4 + seed;
        float2 g = abs(p - .40 * float2(cos(turn), sin(turn)));
        q.rgb += float3(1.4) * sin(fract(T * 1.3) * M_PI_F) * (exp(-g.x * 34 - g.y * 7) + exp(-g.y * 34 - g.x * 7));
    } else if (shape == 3) {       // firewall
        float pump = 1 + .09 * pow(.5 + .5 * sin(T * 7 + seed), 3.);
        float3x3 R = rotation(float3(T * .8 + seed, T * 1.1, T * .5));
        float3 l = float3(p / pump, -3) * R, d = float3(0, 0, 1) * R;
        float sg;
        Hit hit = hitStar(.34, l, d, sg);
        if (hit.ok) {
            float3 pa = l + d * hit.a;
            float E = ss(.085, .02, edgeTetra(sg, .34, pa));
            float3 N = R * hit.n;
            float fr = 1 - abs(N.z);
            q = float4(c * (.04 + .30 * fr * fr) + c * E * 2.3 + float3(1, .6, .5) * E * E * .5
                       + c * 1.1 * exp(-dot(pa, pa) * 9), .96);
        }
    } else {                       // worm: chases its tail, and coils up before it hops
        float radius = .50 - .16 * extra, w = T * 2.4 + seed + extra * .8;
        for (int i = 5; i >= 0; i--) {
            float f = float(i), t = w - f * .62 * (1 + .25 * extra), alpha;
            float2 at = radius * float2(cos(t), sin(t)) * (1 + .10 * sin(f * 2.1 - T * 9));
            float3 bead = ball(p - at, i == 0 ? .27 : .235 - .026 * f, cc * (i == 0 ? 1.25 : 1 - .08 * f), alpha);
            q.rgb = q.rgb * (1 - alpha) + bead;
            q.a = max(q.a, alpha);
            if (i > 0) continue;
            float2 dir = float2(-sin(t), cos(t)), across = float2(-dir.y, dir.x), e = p - at - dir * .10;
            float2 pupil = e - dir * .025;
            q.rgb = mix(q.rgb, float3(2.2), ss(.088, .065, min(length(e - across * .105), length(e + across * .105))));
            q.rgb = mix(q.rgb, float3(0), ss(.052, .030, min(length(pupil - across * .105), length(pupil + across * .105))));
        }
    }

    // Life ring: it drains, turns red and starts to flicker. Quieter on a firewall, whose end is good news.
    float ring = abs(length(uv * 1.5) - 1.36);
    float3 ringTint = mix(float3(1, .13, .2), c, smoothstep(.12, .45, life));
    float blink = life < .3 ? .6 + .4 * sin(T * 26) : 1;
    if (linked < .5) {
        q.rgb += c * ss(.035, 0, ring) * .10 * appear;
        q.rgb += ringTint * dialArc(uv * 1.5, 1.36, .05, life) * blink * appear * (shape == 3 ? .45 : 1);
    } else {
        q.rgb += mix(c, float3(1), .5) * ss(.06, 0, ring) * 1.2;
    }
    q.rgb += c * exp(-dot(uv, uv) * 3.2) * (.08 + .10 * linked) * appear * ss(1, .75, length(uv));
    return q * smoothstep(0, .1, appear);
}

static float3 drawWire(float2 uv, float2 px, float2 hs, float seed, float3 c, float alpha, float4 p, float T) {
    // p: width, arc strength
    float x = px.x + seed * 37, y = px.y, w = p.x;
    float loose = smoothstep(0, .12, 1 - abs(uv.x)) * p.y;
    float s1 = (n11(x * .09 + T * 17) + n11(x * .23 - T * 26) * .5 - .75) * 7 * loose;
    float s2 = (n11(x * .07 - T * 13 + 9) + n11(x * .31 + T * 31) * .4 - .7) * 12 * loose;
    float3 q = c * (exp(-abs(y) / (w * 2.6)) * .55 + ss(w, 0, abs(y - s1)) * 1.6);
    q += float3(1) * ss(w * .45, 0, abs(y - s1 * .6)) * 1.5;
    q += c * ss(1.4, 0, abs(y - s2)) * .9;
    float flow = pow(max(0., sin((px.x / 42 - T * 5) * M_PI_F)), 24.);
    q += float3(1) * flow * ss(w * 1.8, 0, abs(y)) * 1.2;
    return q * alpha * ss(1, .98, abs(uv.x)) * ss(1, .6, abs(uv.y));
}

static float4 drawCore(float2 uv, float3 c, float alpha, float4 prm, constant Uniforms &u) {
    // prm: shape, damage, hit flash, boss
    float T = u.res.z;
    int s = int(prm.x + .5);
    float damage = prm.y, flash = prm.z;
    bool boss = prm.w > .5;
    float2 p = uv * 2.1 * (1 - flash * .05);
    float3x3 R = rotation(float3(.45 + .2 * sin(T * .4), T * (.28 + damage * .8), .12));
    float3 rd = normalize(float3(p * .12, 1));
    float3 l = float3(p, -4) * R, d = rd * R;
    float h = s < 2 ? .80 : s == 2 ? 1.06 : 1.10;

    float sg = 1;
    Hit hit = boss ? hitStar(.50, l, d, sg) : hitSolid(s, h, l, d);
    float4 q = float4(0);
    if (hit.ok) {
        float3 pa = l + d * hit.a, pb = l + d * hit.b;
        float front = boss ? edgeTetra(sg, .50, pa) : edgeSolid(s, h, pa);
        float back = boss ? edgeTetra(sg, .50, pb) : edgeSolid(s, h, pb);
        float3 N = R * hit.n;
        float fr = pow(max(0., 1 - abs(N.z)), 2.);

        // Voronoi fractures open up as the core takes damage.
        float crack = 0;
        if (damage > .001) {
            float3 g = pa * 2.7, ip = floor(g), fp = fract(g);
            float m1 = 9, m2 = 9;
            for (int zz = -1; zz <= 1; zz++) for (int yy = -1; yy <= 1; yy++) for (int xx = -1; xx <= 1; xx++) {
                float3 o = float3(xx, yy, zz);
                float3 r = o + h33(ip + o + 7) - fp;
                float dd = dot(r, r);
                if (dd < m1) { m2 = m1; m1 = dd; } else { m2 = min(m2, dd); }
            }
            float width = .02 + damage * .17;
            crack = ss(width, width * .2, sqrt(m2) - sqrt(m1)) * smoothstep(0, .12, damage);
        }

        float li = max(0., dot(N, kLight));
        q.rgb = environment(reflect(rd, N), c, u) * (.14 + .9 * fr) + c * (.03 + .30 * li * li + .2 * fr);
        float2 circuit = abs(fract(float2(dot(pa, float3(1.7, .9, 0)), dot(pa, float3(0, 1.1, 1.9))) * 3) - .5);
        q.rgb += c * ss(.05, 0, min(circuit.x, circuit.y)) * .22 * step(.4, h33(floor(pa * 3)).x);
        q.rgb += mix(c, u.cC.rgb, .55) * crack * (2.2 + 1.2 * sin(T * 6 + pa.x * 5));
        q.rgb += c * ss(.075, .015, front) * 2.4 + float3(1) * ss(.04, 0, front) * .9;
        q.rgb += c * ss(.09, 0, back) * .25;
        q.rgb += mix(c, float3(1), .35) * flash * .45;
        q.a = .96;
    }

    // Two orbit rings that pass behind and in front of the solid.
    for (int i = 0; i < 2; i++) {
        float f = float(i);
        float3x3 Q = rotation(float3(1.18 + .18 * sin(T * .5 + f), .5 * f + .2 * sin(T * .3), 0));
        float3 n = Q[1];
        if (abs(n.z) < .02) continue;
        float t2 = -dot(n, float3(p, -4)) / n.z;
        float3 at = float3(p, -4 + t2);
        float3 lq = at * Q;
        float an = atan2(lq.z, lq.x);
        float band = ss(.030, .008, abs(length(at) - (1.52 + .24 * f)));
        float seg = step(.18, fract(an * (f < .5 ? 1.9099 : 3.8197) + T * (f < .5 ? .35 : -.22)));
        q.rgb += mix(c, u.cB.rgb, f * .7) * band * seg * 1.15 * (hit.ok && t2 > 4 ? 0. : 1.);
    }
    float lg = length(p);
    q.rgb += c * exp(-lg * lg * 1.1) * (.07 + .32 * flash + .16 * damage) * (hit.ok ? .25 : 1.);
    q.rgb *= ss(2.1, 1.9, lg);
    return q * alpha;
}

static float3 drawSweep(float2 uv, float2 px, float4 p, float T) {
    // p: warning progress, fired, afterglow
    float w = p.x, fired = p.y, y = abs(uv.y);
    float3 red = float3(1, .13, .22);
    float hazard = step(.5, fract((px.x + px.y) * .035 - T * 1.4));
    float border = ss(.14, 0, abs(y - .90));
    float3 q = red * (1 - fired) * ((.05 + .16 * w) * hazard * step(y, .9)
             + border * (.35 + .9 * w) * (.6 + .4 * sin(T * (10 + w * 30))));
    q += red * (1 - fired) * ss(.03, 0, abs(abs(uv.x) - (1 - w))) * 1.4 * step(y, .92);
    q += (mix(red, float3(1), .65) * exp(-y * 3.5) * 4 + red * 2 * exp(-y * 1.4)) * fired * p.z;
    return q * ss(1, .97, abs(uv.x));
}

static float3 drawDial(float2 px, float2 hs, float3 c, float4 p, constant Uniforms &u) {
    // p: integrity, pending damage of the line you hold
    float r = length(px), R = hs.x - 8;
    float an = atan2(px.x, -px.y) / 6.28318;
    an = an < 0 ? an + 1 : an;
    float line = ss(3.2, 2, abs(r - R)) * step(.16, fract(an * 60));
    float on = step(an, p.x), pending = step(p.x - p.y, an) * on;
    float3 q = c * line * (.10 + on * .95);
    q += mix(u.cC.rgb, float3(1), .3) * line * pending * (.9 + .6 * sin(u.res.z * 18)) * 1.4;
    return q + c * ss(1, 0, abs(r - R - 5.5)) * .18;
}

#include "TakedownShapes.h"

vertex QuadOut breachQuadVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                                constant Instance *instances [[buffer(1)]],
                                constant Uniforms &u [[buffer(0)]]) {
    Instance i = instances[iid];
    float2 corner = float2(vid & 1, (vid >> 1) & 1) * 2 - 1;
    float2 q = corner * i.a.zw;
    float s = sin(i.k.x), c = cos(i.k.x);
    q = float2(q.x * c - q.y * s, q.x * s + q.y * c) + i.a.xy + u.state.zw;
    q = u.core.xy + (q - u.core.xy) * (1 + u.core.w);
    QuadOut out;
    out.pos = float4(q.x / u.res.x * 2 - 1, 1 - q.y / u.res.y * 2, 0, 1);
    out.uv = corner;
    out.hs = i.a.zw;
    out.k = i.k;
    out.c = i.c;
    out.p = i.p;
    return out;
}

/// Output is premultiplied: glow adds light (alpha 0), solids cover what is behind them.
fragment float4 breachQuad(QuadOut in [[stage_in]], constant Uniforms &u [[buffer(0)]],
                           texture2d<float> signs [[texture(0)]]) {
    int kind = int(in.k.y + .5);
    float2 uv = in.uv, px = uv * in.hs;
    float3 c = in.c.rgb;
    float T = u.res.z;
    float4 q = float4(0);
    switch (kind) {
    case 0: q = drawSocket(uv, px, in.hs, c, in.p, T) * in.c.a; break;
    case 1: {                                                                               // a node, or a campaign piece
        int shape = int(in.p.x + .5);
        q = (shape > 7 && shape < 100 ? drawPiece(shape, uv, in.k.z, c, in.p, u) : drawNode(uv, in.hs, in.k.z, c, in.p, in.k.w, signs, u)) * in.c.a;
        break;
    }
    case 2: q.rgb = c * in.c.a * pow(max(0., 1 - length(uv)), 2.2); break;                 // glow
    case 3: {                                                                               // spark
        float x = 1 - abs(uv.x);
        q.rgb = c * in.c.a * (ss(1, 0, abs(uv.y)) * x * x * 1.6 + pow(max(0., 1 - length(uv)), 6.) * 2);
        break;
    }
    case 4: {                                                                               // ring
        float d = abs(length(uv) - in.p.x);
        q.rgb = c * in.c.a * (ss(in.p.y, 0, d) * 1.3 + ss(in.p.y * 5, 0, d) * .25) * ss(1, .96, length(uv));
        break;
    }
    case 5: {                                                                               // the line, in one of its styles
        int style = int(in.p.z + .5);
        if (style == 0) q.rgb = drawWire(uv, px, in.hs, in.k.z, c, in.c.a, in.p, T);
        else q = drawStyledWire(style, uv, px, in.hs, in.k.z, c, in.p, T, u.cB.rgb) * in.c.a;
        break;
    }
    case 6: q = drawCore(uv, c, in.c.a, in.p, u); break;
    case 7: q.rgb = drawSweep(uv, px, in.p, T); break;
    case 8: q.rgb = drawDial(px, in.hs, c, in.p, u); break;
    case 10: q = drawEye(uv, in.k.z, c, in.p, u) * in.c.a; break;
    case 11: q.rgb = drawLight(uv, c, in.p, T) * in.c.a; break;
    case 12: q.rgb = drawPort(uv, c, in.p, T) * in.c.a; break;
    case 13: q = drawHeart(uv, c, in.p, u) * in.c.a; break;
    case 14: q = drawDoor(uv, c, in.p, u) * in.c.a; break;
    case 15: q = drawStar(uv, c, in.p, u) * in.c.a; break;
    case 16: q = drawFrost(uv, c, in.p) * in.c.a; break;
    case 17: q = drawSingularity(uv, c, in.p, u) * in.c.a; break;
    default: q = crystal(0, .50, rotation(in.p.xyz), uv * .9, c, .09, .4, u) * in.c.a; break;   // shard
    }
    return float4(max(q.rgb, 0), saturate(q.a));
}

// MARK: Bloom and finish

constexpr sampler linearClamp(filter::linear, address::clamp_to_edge);

fragment float4 breachDown(ScreenOut in [[stage_in]], texture2d<float> src [[texture(0)]],
                           constant float4 &p [[buffer(0)]]) {
    float2 e = p.xy;
    float3 m = src.sample(linearClamp, in.uv + e * float2(-1, -1)).rgb
             + src.sample(linearClamp, in.uv + e * float2(1, -1)).rgb
             + src.sample(linearClamp, in.uv + e * float2(-1, 1)).rgb
             + src.sample(linearClamp, in.uv + e).rgb;
    m *= .25;
    if (p.z > 0) {   // first step only: keep what is bright enough to bloom
        m = min(m * smoothstep(.38, 1.2, max(m.r, max(m.g, m.b))), 7.);
    }
    return float4(m, 1);
}

fragment float4 breachUp(ScreenOut in [[stage_in]], texture2d<float> src [[texture(0)]],
                         constant float4 &p [[buffer(0)]]) {
    float2 e = p.xy, v = in.uv;
    float3 m = src.sample(linearClamp, v).rgb * 4;
    m += (src.sample(linearClamp, v + float2(e.x, 0)).rgb + src.sample(linearClamp, v - float2(e.x, 0)).rgb
        + src.sample(linearClamp, v + float2(0, e.y)).rgb + src.sample(linearClamp, v - float2(0, e.y)).rgb) * 2;
    m += src.sample(linearClamp, v + e).rgb + src.sample(linearClamp, v - e).rgb
       + src.sample(linearClamp, v + float2(e.x, -e.y)).rgb + src.sample(linearClamp, v + float2(-e.x, e.y)).rgb;
    return float4(m / 16 * p.z, 1);
}

static float3 aces(float3 x) {
    x *= .92;
    return saturate((x * (2.51 * x + .03)) / (x * (2.43 * x + .59) + .14));
}

fragment float4 breachFinish(ScreenOut in [[stage_in]], constant Uniforms &u [[buffer(0)]],
                             texture2d<float> scene [[texture(0)]], texture2d<float> bloom [[texture(1)]]) {
    float2 px = in.uv * u.res.xy, off = float2(0);
    float slow = u.res.w;
    float ca = u.fx.x + slow * .7;
    for (int i = 0; i < 4; i++) {     // shockwaves bend the picture
        if (u.waves[i].w <= 0) continue;
        float2 d = px - u.waves[i].xy;
        float r = length(d), k = (r - u.waves[i].z) / 34;
        float f = exp(-k * k) * u.waves[i].w;
        off -= d / max(r, 1.) * f * 15;
        ca += f * 1.2;
    }
    float2 q = (px + off) / u.res.xy, c = q - .5;
    float2 e = c * (.0016 + .007 * ca) * (.4 + dot(c, c) * 3);
    float3 col = float3(scene.sample(linearClamp, q + e).r, scene.sample(linearClamp, q).g,
                        scene.sample(linearClamp, q - e).b);
    col += .60 * float3(bloom.sample(linearClamp, q + e * 1.5).r, bloom.sample(linearClamp, q).g,
                        bloom.sample(linearClamp, q - e * 1.5).b);
    float luma = dot(col, float3(.3, .6, .1));
    col = mix(col, luma * float3(1, .55, .6), u.fx.w);
    col *= 1 - (.55 + .35 * slow) * smoothstep(.35 - .12 * slow, .95, length(c * float2(.95, 1.05)));
    col = aces(col + u.flash.rgb * u.fx.y);
    col += (h21(px + fract(u.fx.z) * 91) - .5) * .022;
    return float4(pow(saturate(col), .94), 1);
}
