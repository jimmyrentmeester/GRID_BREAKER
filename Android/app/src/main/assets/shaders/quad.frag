in vec2 vUV;
flat in vec2 vHS;
flat in vec4 vK;
flat in vec4 vC;
flat in vec4 vP;
out vec4 oColor;

// This file makes four programs, because all of it at once is more than a poor driver can take.
// StageRenderer sets PART: 1 draws the daemon sets, 2 the line styles and the singularity, 3 what
// belongs to the campaign, 0 the rest. All of them know the light around things (kinds 2 to 4). Without PART everything is in.
#ifndef PART
#define PLAIN
#define DRESSED
#define STYLED
#define CAMPAIGN
#elif PART == 0
#define PLAIN
#elif PART == 1
#define DRESSED
#elif PART == 2
#define STYLED
#else
#define CAMPAIGN
#endif

// MARK: Convex solids

const float S3 = .57735;
const vec3 kTetra[4] = vec3[4](vec3(S3, S3, S3), vec3(S3, -S3, -S3), vec3(-S3, S3, -S3), vec3(-S3, -S3, S3));
const vec3 kCube[3] = vec3[3](vec3(1., 0., 0.), vec3(0., 1., 0.), vec3(0., 0., 1.));
const vec3 kDodeca[6] = vec3[6](vec3(0., .5257, .8507), vec3(0., .5257, -.8507), vec3(.5257, .8507, 0.),
                               vec3(.5257, -.8507, 0.), vec3(.8507, 0., .5257), vec3(.8507, 0., -.5257));
const vec3 kIcosa[10] = vec3[10](vec3(S3, S3, S3), vec3(S3, -S3, -S3), vec3(-S3, S3, -S3), vec3(-S3, -S3, S3),
                               vec3(0., .3568, .9342), vec3(0., .3568, -.9342), vec3(.3568, .9342, 0.),
                               vec3(.3568, -.9342, 0.), vec3(.9342, 0., .3568), vec3(.9342, 0., -.3568));

/// 0 octahedron, 1 cube, 2 dodecahedron, 3 icosahedron: each is a set of paired slabs.
vec3 slab(int s, int i) { return s == 1 ? kCube[i] : s == 0 ? kTetra[i] : s == 2 ? kDodeca[i] : kIcosa[i]; }
int slabCount(int s) { return s == 1 ? 3 : s == 0 ? 4 : s == 2 ? 6 : 10; }

struct Hit { bool ok; float a, b; vec3 n; };

Hit hitSolid(int s, float h, vec3 ro, vec3 rd) {
    Hit r = Hit(true, -1e3, 1e3, vec3(0., 0., -1.));
    int count = slabCount(s);
    for (int i = 0; i < count; i++) {
        vec3 n = slab(s, i);
        float d = dot(n, rd), q = dot(n, ro);
        if (abs(d) < 1e-4) { if (abs(q) > h) { r.ok = false; return r; } continue; }
        float t1 = (-h - q) / d, t2 = (h - q) / d;
        if (t1 > t2) { float m = t1; t1 = t2; t2 = m; }
        if (t1 > r.a) { r.a = t1; r.n = d > 0. ? -n : n; }
        r.b = min(r.b, t2);
    }
    r.ok = r.b > r.a;
    return r;
}

/// Distance from a surface point to the nearest edge of the solid.
float edgeSolid(int s, float h, vec3 p) {
    int count = slabCount(s);
    float m1 = 0., m2 = 0.;
    for (int i = 0; i < count; i++) {
        float d = abs(dot(slab(s, i), p));
        if (d > m1) { m2 = m1; m1 = d; } else { m2 = max(m2, d); }
    }
    return h - m2;
}

Hit hitTetra(float sg, float h, vec3 ro, vec3 rd) {
    Hit r = Hit(true, -1e3, 1e3, vec3(0., 0., -1.));
    for (int i = 0; i < 4; i++) {
        vec3 n = kTetra[i] * sg;
        float d = dot(n, rd), q = h - dot(n, ro);
        if (abs(d) < 1e-4) { if (q < 0.) { r.ok = false; return r; } continue; }
        float t = q / d;
        if (d < 0.) { if (t > r.a) { r.a = t; r.n = n; } } else { r.b = min(r.b, t); }
    }
    r.ok = r.b > r.a;
    return r;
}

float edgeTetra(float sg, float h, vec3 p) {
    float m1 = -9., m2 = -9.;
    for (int i = 0; i < 4; i++) {
        float d = dot(kTetra[i] * sg, p);
        if (d > m1) { m2 = m1; m1 = d; } else { m2 = max(m2, d); }
    }
    return h - m2;
}

/// Two crossed tetrahedra: the spiked star of a firewall and of the Warden.
Hit hitStar(float h, vec3 ro, vec3 rd, out float sg) {
    Hit up = hitTetra(1., h, ro, rd), down = hitTetra(-1., h, ro, rd);
    bool useDown = down.ok && (!up.ok || down.a < up.a);
    sg = useDown ? -1. : 1.;
    if (useDown) return down;
    return up;
}

vec3 environment(vec3 r, vec3 c) {
    vec3 e = mix(uCB.rgb, uCA.rgb, .5 + .5 * r.y) * .35;
    e += vec3(1.) * ss(.06, 0., abs(r.y + .35)) * .55;
    return e + c * smoothstep(.5, 1., -r.z) * .3;
}

const vec3 kLight = vec3(-.5505, -.8257, -.4954) * .9;

/// A glass crystal with glowing edges, back edges shining through, and a hot heart.
vec4 crystal(int s, float h, mat3 R, vec2 p, vec3 c, float lw, float heat) {
    vec3 ro = vec3(p, -3.), rd = normalize(vec3(p * .10, 1.));
    vec3 l = ro * R, d = rd * R;
    Hit hit = hitSolid(s, h, l, d);
    if (!hit.ok) return vec4(0.);
    vec3 pa = l + d * hit.a, pb = l + d * hit.b;
    vec3 N = R * hit.n;
    float fr = pow(max(0., 1. - abs(N.z)), 2.5);
    float front = ss(lw, lw * .25, edgeSolid(s, h, pa)), back = ss(lw * 1.3, 0., edgeSolid(s, h, pb));
    float li = max(0., dot(N, kLight));
    vec3 q = environment(reflect(rd, N), c) * (.10 + .7 * fr);
    q += c * (.04 + .34 * li * li + .16 * fr);
    q += c * exp(-dot(pa + pb, pa + pb) * 2.25) * (.30 + heat * .7);
    q += c * back * .30 + c * front * 1.7 + vec3(1.) * front * front * .45;
    return vec4(q, .86 + .14 * front);
}

float dialArc(vec2 p, float r, float w, float fraction) {
    float an = atan(p.x, -p.y) / 6.28318;
    an = an < 0. ? an + 1. : an;
    return ss(w, w * .3, abs(length(p) - r)) * step(an, fraction);
}

// MARK: The kinds

vec4 drawSocket(vec2 uv, vec2 px, vec2 hs, vec3 c, vec4 p, float T) {
    // p: occupied, linked, pulse, forbidden
    vec2 hb = hs - 3.;
    float r = hb.x * .22;
    vec2 e = abs(px) - hb + r;
    float d = length(max(e, 0.)) + min(max(e.x, e.y), 0.) - r;
    float line = ss(1.3, .2, abs(d + 1.));
    float corner = smoothstep(hb.x * .42, hb.x * .72, min(abs(px.x), abs(px.y)));
    float ins = ss(1., -1., d);
    vec3 q = c * line * (.13 + .75 * corner + p.y * .9);
    q += c * ins * (.022 + .07 * p.x + .13 * p.y) * (1. + .8 * uv.y);
    q += c * ins * p.z * .9 * exp(-d * d * .004);
    // Hazard stripes under a firewall: the one cell your line must never enter.
    q += c * ins * p.w * step(.5, fract((px.x + px.y) / 18. - T * .3))
         * (.05 + .20 * ss(.2, .95, max(abs(uv.x), abs(uv.y))));
    q += c * ss(1.8, .6, length(px)) * (1. - p.x) * .5;
    return vec4(q, ins * .55);
}

/// A smooth bead. Worms are the only round things on the grid.
vec3 ball(vec2 p, float r, vec3 c, out float alpha) {
    float d = length(p) / r;
    alpha = ss(1., .9, d);
    if (d > 1.) return vec3(0.);
    float z = sqrt(1. - d * d);
    float li = max(0., dot(vec3(p / r, -z), kLight));
    return (c * (.10 + .75 * li + .55 * (1. - z) * (1. - z)) + vec3(1.) * pow(li, 18.) * .8) * alpha;
}

/// Opaque plates with a keyhole on every face. `open` lights the seams.
vec4 vault(vec2 p, vec3 c, float open, float seed, float T) {
    const float h = .47;
    mat3 R = rotation(vec3(.62, .78 + .22 * sin(T * .7 + seed), 0.));
    vec3 l = vec3(p, -3.) * R, d = vec3(0., 0., 1.) * R;
    Hit hit = hitSolid(1, h, l, d);
    if (!hit.ok) return vec4(0.);
    vec3 at = l + d * hit.a, pa = at / h, an = abs(hit.n);
    vec2 f = an.x > .5 ? pa.yz : an.y > .5 ? pa.zx : pa.xy, e = abs(f);
    float m = max(e.x, e.y);
    float li = max(0., dot(R * hit.n, kLight));
    vec3 q = mix(vec3(.50, .56, .68), c, .30) * (.08 + .70 * li);
    q *= 1. + .9 * ss(.70, .76, m) * ss(.98, .90, m);                       // raised rim
    q = mix(q, c * (.5 + 2. * open), ss(.10, .02, abs(m - .68)));           // seam
    q += vec3(.8) * ss(.09, .05, length(e - .84)) * (.25 + li);          // rivets
    float slot = step(e.x, .16) * step(e.y, .40) * step(f.y, .1);
    q = mix(q, c * (1.1 + 1.8 * open), max(slot, ss(.24, .18, length(f - vec2(0., .18)))));
    q += c * ss(.05, 0., edgeSolid(1, h, at)) * (.5 + open);
    return vec4(q, 1.);
}

// MARK: Daemon sets

uniform sampler2D uSigns;

/// One sign from the atlas that signs.png holds: a column per kind, a row per set. `p` runs from -1 to 1.
float glyph(int set, int shape, vec2 p) {
    vec2 at = (vec2(float(shape), float(set - 2)) + .5 + clamp(p, -1., 1.) * .5) / vec2(5., 2.);
    return textureLod(uSigns, at, 0.).r;
}

/// The two clamps around an armored daemon, one for each link your line needs.
void clamps(inout vec4 q, vec2 p, vec3 c, float extra, float linked) {
    float side = p.x < 0. ? 0. : 1.;
    float lit = ss(0., .5, extra - .5 * side);
    float away = .10 * max(ss(.6, 1., extra), linked);
    vec2 pp = p + vec2(side < .5 ? away : -away, 0.);
    float ra = abs(length(pp) - .86);
    float grip = ss(.075, .05, ra) * ss(.62, .70, abs(pp.x) / max(length(pp), .01));
    q.rgb = mix(q.rgb, mix(vec3(.30, .32, .38), c * 2.2, max(lit, linked)) * (.75 + .5 * ss(.05, 0., ra)), grip);
    q.a = max(q.a, grip);
}

/// Sprites on a pixel grid of 11, two frames each.
vec4 lcdSprite(int shape, vec2 p, vec3 c, float seed, float open, float linked, float T) {
    vec2 g = p * 5.64, id = floor(g + .5), f = abs(fract(g + .5) - .5), e = abs(id);
    float far = max(e.x, e.y), near = min(e.x, e.y), sum = e.x + e.y;
    float frame = step(.5, fract(T * 1.6 + seed * .37)), on;
    if (shape == 0) {
        on = max(step(abs(sum - 4.), .1), step(sum, frame));
    } else if (shape == 1) {        // the box opens in the middle of its sides
        on = max(step(abs(far - 4.), .1) * step(open * 2.6 - .5, near), step(sum, 2.1) * step(.1, sum));
    } else if (shape == 2) {
        on = step(far, 4.1) * step(sum, 6.1) * (1. - step(abs(sum - 3.), .1)) * (1. - step(abs(sum - 1.), .1) * frame);
    } else if (shape == 3) {
        on = max(step(abs(far - near), .1) * step(far, 4.1), step(near, .1) * step(far, 3.1 + frame));
    } else {
        float phase = mod(id.x + frame * 2. + 8., 4.), row = phase < 2. ? -1. : 1.;
        on = step(e.x, 5.1) * max(step(abs(id.y - row), .1), step(e.y, 1.1) * step(abs(phase - 1.) * abs(phase - 3.), .1));
    }
    float lamp = ss(.47, .38, max(f.x, f.y));
    vec4 q = vec4((c * (1.35 + linked * .5) + vec3(1.) * .22) * lamp * on, on * .9);
    q.rgb += c * lamp * (1. - on) * step(far, 5.1) * .05;
    return q;
}

/// A street sign: one outline per kind, a scanning tube, and now and then a flicker.
vec4 neonSign(int shape, vec2 p, vec3 c, float seed, float open, float linked, float y, float T) {
    float swing = cos(T * 1.1 + seed) * .22;
    vec2 h = vec2(p.x / (1. - abs(swing) * .6), p.y * (1. + p.x * swing * .5)), e = abs(h);
    float d = shape == 0 ? max(e.x, e.y) - .56
            : shape == 1 ? max(e.x * .866 + e.y * .5, e.y) - .60
            : shape == 2 ? length(h) - .64
            : shape == 3 ? max(e.x * .866 - h.y * .5, h.y) - .42
            : max(e.x - .40, e.y - .70);
    float ins = ss(.02, -.02, d), scan = .72 + .28 * sin(y * 1.9 - T * 9.);
    float flicker = 1. - .35 * step(.965, h11(floor(T * 14.) + floor(seed * 7.)));
    float tube = abs(d + .02);
    vec4 q = vec4(c * ins * (.06 + .11 * scan + .05 * linked) + c * ss(.055, 0., tube) * 2. * flicker
                      + vec3(1.) * ss(.022, 0., tube) * .8 + c * ss(.03, 0., abs(d + .13)) * .5 * scan, ins * .75);
    float size = shape == 3 ? .46 : .60;
    float ink = glyph(3, shape, (h - vec2(0., shape == 3 ? .08 : 0.)) / size);
    q.rgb = mix(q.rgb, mix(c, vec3(1.), .75) * (1.1 + .5 * open + .3 * linked) * flicker, ink);
    q.a = max(q.a, ink);
    return q;
}

/// Carved stone (material 2) or a cage with a light in it (material 4), on the solids of the crystals.
vec4 carved(int material, int s, float h, mat3 R, vec2 p, vec3 c, float lw, float heat, float seed, float T) {
    vec3 ro = vec3(p, -3.), rd = normalize(vec3(p * .10, 1.));
    vec3 l = ro * R, d = rd * R;
    Hit hit = hitSolid(s, h, l, d);
    if (!hit.ok) return vec4(0.);
    vec3 pa = l + d * hit.a, pb = l + d * hit.b;
    float front = ss(lw, lw * .25, edgeSolid(s, h, pa)), back = ss(lw * 1.3, 0., edgeSolid(s, h, pb));
    if (material == 4) {
        vec3 middle = (pa + pb) * .5;
        float m = dot(middle, middle), breath = .75 + .25 * sin(T * 3. + seed);
        return vec4(c * (front * .75 + back * .35 + exp(-m * 9.) * 1.3 * breath * (1. + heat))
                      + vec3(1.) * exp(-m * 70.) * 2.4 * breath, .3 * front + .25);
    }
    vec3 N = R * hit.n;
    float fr = pow(max(0., 1. - abs(N.z)), 2.5), li = max(0., dot(N, kLight));
    float grain = n11(dot(pa, vec3(31., 17., 23.))) * .5 + n11(dot(pa, vec3(-13., 41., 19.))) * .5;
    vec3 stone = mix(vec3(.10, .11, .14), c, .12) * (.35 + 1.9 * li * li + .5 * fr) * (.6 + .6 * grain);
    return vec4(stone + c * front * .55 + c * ss(.05, 0., abs(grain - .5)) * .25 + c * heat * .25, 1.);
}

/// A daemon in one of the sets: 1 Retro LCD, 2 Runes, 3 Neo-Tokyo, 4 Fireflies. `extra` as in drawNode.
vec4 drawDressed(int set, int shape, vec2 p, vec3 c, float seed, float linked, float extra, float y, float T) {
    bool isWorm = shape == 4;
    if (isWorm) p *= 1. + .22 * extra;                       // coils up before it hops
    float open = shape == 1 ? max(extra, linked) : 0.;
    vec4 q = vec4(0.);
    if (set == 1) {
        q = lcdSprite(shape, shape == 1 ? p * 1.18 : p, c, seed, open, linked, T);
    } else if (set == 3) {
        q = neonSign(shape, shape == 1 ? p * 1.10 : p, c, seed, open, linked, y, T);
    } else {
        float spin = (set == 2 ? .25 : .7) + linked * 3.2;
        vec3 A = vec3(.5 + .25 * sin(T * .9 + seed), T * spin + seed * 3., .35 * sin(T * .6 + seed));
        if (shape == 0) {
            q = carved(set, 0, .50, rotation(A), p, c, .075, linked, seed, T);
        } else if (shape == 1) {
            q = carved(set, 1, .45, rotation(vec3(.62, T * .35 + seed, 0.)), p, c, .075, open, seed, T);
        } else if (shape == 2) {
            q = carved(set, 2, .62, rotation(A * vec3(1., 1.5, 1.)), p, c, .06, .7 + .3 * sin(T * 9.), seed, T);
        } else if (shape == 3) {
            mat3 R = rotation(vec3(T * .8 + seed, T * 1.1, T * .5));
            vec3 l = vec3(p / (1. + .07 * sin(T * 8. + seed)), -3.) * R, d = vec3(0., 0., 1.) * R;
            float sg;
            Hit hit = hitStar(.34, l, d, sg);
            if (hit.ok) {
                vec3 pa = l + d * hit.a;
                float E = ss(.085, .02, edgeTetra(sg, .34, pa)), fr = 1. - abs((R * hit.n).z);
                q = set == 2
                    ? vec4(vec3(.16, .05, .05) * (.3 + fr) + c * E * 1.5 + c * .5 * exp(-dot(pa, pa) * 7.), 1.)
                    : vec4(c * E * 1.2 + vec3(1., .6, .5) * E * E * .2 + c * exp(-dot(p, p) * 7.) * 1.1
                             + vec3(1., .7, .6) * exp(-dot(p, p) * 60.) * 2., .35);
            }
        } else {
            for (int i = 0; i < 4; i++) {
                float f = float(i);
                vec2 at = vec2((f - 1.5) * .36, .20 * sin(T * 7. - f * 1.25 + seed));
                vec4 bead = carved(set, 0, .27 - .03 * f, rotation(vec3(T * 2. + f, T * 1.4 + f, 0.)), p - at, c, .055, .4, seed, T);
                q.rgb = q.rgb * (1. - bead.a) + bead.rgb;
                q.a = max(q.a, bead.a);
            }
        }
        if (set == 2) {                                     // the sign stands still in front of the stone
            float size = shape == 3 ? .46 : .60;
            float ink = glyph(2, shape, p / size), around = glyph(2, shape, p / (size * 1.06));
            q.rgb *= 1. - .75 * max(ink, around);
            q.rgb += mix(c, vec3(1.), .40) * ink * (1.5 + .8 * linked + .5 * open);
            q.a = max(q.a, ink);
        }
    }
    if (shape == 1) clamps(q, p, c, extra, linked);
    return q;
}

// MARK: The line

/// p: width, arc strength, style (0 is Comet, drawn by drawWire).
vec4 drawStyledWire(int style, vec2 uv, vec2 px, vec2 hs, float seed, vec3 c, vec4 p, float T, vec3 second) {
    const vec3 W = vec3(1.);
    float x = px.x + hs.x, y = px.y, ay = abs(y), w = p.x, heat = p.y, L = hs.x * 2.;
    float ends = smoothstep(0., 3., x) * smoothstep(0., 3., L - x);
    vec4 q = vec4(0.);
    switch (style) {
    case 1:                                                                                 // Bare
        q.rgb = c * (ss(w * 1.3, w * .5, ay) * 1.3 + exp(-ay / 5.) * .18);
        break;
    case 2: {                                                                               // Pixel Dust
        const float cell = 6.;
        vec2 g = vec2((x - T * 70.) / cell, y / cell + .5), id = floor(g), f = abs(fract(g) - .5);
        float r = abs(id.y), some = h21(id + seed);
        float on = r < .5 ? 1. : step(.45 + .17 * r - heat * .12, some) * step(r, 2.5);
        q.rgb = (c * 1.5 + W * step(.8, some) * .8) * on * ss(.46, .36, max(f.x, f.y)) * (r < .5 ? 1. : .75);
        break;
    }
    case 3: {                                                                               // Spark
        float held = smoothstep(0., 26., x) * smoothstep(0., 26., L - x);
        for (int i = 0; i < 3; i++) {
            float f = float(i), take = floor(T * 22. + f * 7.);
            float way = (n11(x * .045 + take * 13.1 + f * 31.) - .5) * 30. + (n11(x * .21 + take * 7.7) - .5) * 9.;
            float d = abs(y - way * held * (.45 + .4 * f + .3 * heat));
            q.rgb += (c * exp(-d * .55) * .9 + W * ss(1.3, .1, d) * 1.3) * (i == 0 ? 1.3 : .55);
        }
        q.rgb += c * exp(-ay / 7.) * .25;
        break;
    }
    case 4: {                                                                               // Plasma
        float wide = 5.5 + 2.5 * heat;
        for (int i = 0; i < 2; i++) {
            float phase = x * .115 - T * 7. + float(i) * PI;
            float d = abs(y - sin(phase) * wide), front = .55 + .45 * cos(phase);
            q.rgb += mix(c, second, float(i) * .75) * (ss(3.4, 1., d) * 1.5 + exp(-d * .28) * .35) * front
                   + W * ss(1.3, .2, d) * front * .9;
        }
        q.rgb += c * exp(-ay * .16) * .28;
        break;
    }
    case 5:                                                                                 // Laser
        q.rgb = W * ss(1.7, .5, ay) * 2.2 + c * exp(-ay * .42) * 1.5
              + c * ss(1.2, .2, abs(ay - 6.5)) * (.25 + .75 * ss(.12, 0., abs(fract(x / 90. - T * 3.) - .5)));
        break;
    case 6: {                                                                               // Hexbits
        const float cell = 17.;
        float along = (x - T * 26.) / cell, fx = (fract(along) - .5) * cell;
        float d = max(abs(fx) * .866 + ay * .5, ay) - 7.;
        float lit = .55 + .8 * step(.7, h11(floor(along) + seed));
        q.rgb = c * (ss(1.7, .4, abs(d)) * 1.7 * lit + ss(1., -1., d) * .28 * lit + exp(-ay * .2) * .15)
              + W * ss(1.6, .4, length(vec2(fx, y))) * lit * .8;
        break;
    }
    case 7: {                                                                               // Voidstream
        float r = 5.5 + 2.8 * (n11(x * .06 - T * 5.) - .5) + 2. * heat, rim = abs(ay - r);
        float inside = ss(r, r - 1.5, ay);
        q.rgb = c * (exp(-max(ay - r, 0.) * .3) * .9 * step(r, ay) + ss(1.7, .2, rim) * 2.) + W * ss(.9, .1, rim) * .7;
        q.rgb *= 1. - inside * .98;
        q.rgb += W * inside * step(.985, h21(floor(vec2(x - T * 50., y) / 2.))) * .9;
        q.a = inside * .97;
        break;
    }
    case 8: {                                                                               // Chrome
        float r = 5.2 + 1.5 * heat, n = clamp(y / r, -1., 1.), body = ss(r + .6, r - .6, ay);
        float horizon = ss(.10, 0., abs(n + .42)) * 1.6 + ss(.22, 0., abs(n - .12)) * .25;
        float sky = ss(.1, -1., n) * .55 + smoothstep(.2, 1., n) * .28;
        float glint = ss(.16, 0., abs(fract((x + y * 2.) / 130. - T * .9) - .5));
        q.rgb = (vec3(.86, .92, 1.) * (sky + horizon) + W * glint * .9 * (1. - n * n)) * body
              + c * exp(-max(ay - r, 0.) * .3) * .55 * (1. - body);
        q.a = body;
        break;
    }
    case 9: {                                                                               // Daybreak
        float k = fract(x / 190. - T * .35);
        const vec3 dawn = vec3(1., .28, .42), day = vec3(1., .62, .18), noon = vec3(1., .93, .62);
        vec3 sun = k < .4 ? mix(dawn, day, k / .4) : k < .6 ? mix(day, noon, (k - .4) / .2) : mix(noon, dawn, (k - .6) / .4);
        float top = ss(.25, 0., abs(k - .55)), r = 4.5 + 4. * top + 1.5 * heat;
        q.rgb = sun * ss(r, r * .3, ay) * 1.7 + mix(sun, c, .5) * exp(-ay * .13) * .5
              + W * ss(r * .4, 0., ay) * .8 * ss(.3, 0., abs(k - .55));
        break;
    }
    case 11: {                                                                              // Police tape
        float r = 5.4 + 1.6 * heat, body = ss(r + .6, r - .6, ay);
        float wave = sin(x * .05 - T * 3.) * .5 * (1. - abs(uv.y));
        float stripe = abs(fract((x + y * 1.1 - T * 24.) / 22.) - .5) * 2., lit = ss(.42, .52, stripe);
        const vec3 yellow = vec3(1., .86, .10);
        q.rgb = (yellow * lit * (1.25 + wave) + W * ss(.9, .1, abs(ay - r + .8)) * .45) * body
              + mix(yellow, c, .6) * exp(-max(ay - r, 0.) * .26) * .55 * (1. - body);
        q.a = body * .95;
        break;
    }
    default: {                                                                              // Tracer
        float k = fract(x / 46. - T * 4.6), head = smoothstep(0., .55, k) * ss(1., .93, k), r = .8 + 2.6 * head;
        q.rgb = c * exp(-ay * .5) * .22 + (c * ss(r + 1.2, r * .3, ay) * 2. + W * ss(r * .7, 0., ay) * 1.5 * head) * head
              + c * exp(-ay * .16) * head * .4;
        break;
    }
    }
    return q * ends * ss(1., .7, abs(uv.y));
}

/// Every kind has its own silhouette and its own way of moving, so it reads without colour:
/// a spinning crystal, a clamped vault, a gem that throws rays, a star on hazard stripes, a crawler.
vec4 drawNode(vec2 uv, vec2 hs, float seed, vec3 c, vec4 prm, float extra) {
    // prm: shape + 100 x set, life, linked, appear
    // extra: armored, how far your line has opened it; worm, how close it is to hopping
    float T = uRes.z;
    int look = int(prm.x + .5), shape = look % 100, set = look / 100;
    float life = prm.y, linked = prm.z, appear = prm.w;
    vec2 p = uv * 1.10 / max(appear * (1. + .12 * linked), .02);
    float r = length(p);
    float spin = .7 + linked * 3.2;
    vec3 A = vec3(.5 + .25 * sin(T * .9 + seed), T * spin + seed * 3., .35 * sin(T * .6 + seed));
    vec3 cc = c * (1. + linked * .35);
    vec4 q = vec4(0.);

#ifdef DRESSED
    if (set > 0) q = drawDressed(set, shape, p, cc, seed, linked, extra, uv.y * hs.y, T);
#endif
#ifdef PLAIN
    if (set > 0) {
    } else if (shape == 0) {       // daemon
        q = crystal(0, .50, rotation(A), p, cc, .075, linked);
    } else if (shape == 1) {       // armored: two clamps, one for each link your line needs
        float open = max(extra, linked);
        q = vault(p, cc, open, seed, T);
        clamps(q, p, c, extra, linked);
    } else if (shape == 2) {       // cache
        q = crystal(2, .60, rotation(A * vec3(1., 1.5, 1.)), p, cc, .06, .7 + .3 * sin(T * 9.));
        float an = atan(p.y, p.x);
        float ray = pow(abs(cos(an * 3. + T * .7 + seed)), 26.) + .6 * pow(abs(cos(an * 3. - T * .45 + 1.)), 40.);
        q.rgb += c * ray * exp(-r * 1.9) * 2.1 * ss(1.05, .75, r) * (1. - q.a * .85);
        float turn = floor(T * 1.3) * 2.4 + seed;
        vec2 g = abs(p - .40 * vec2(cos(turn), sin(turn)));
        q.rgb += vec3(1.4) * sin(fract(T * 1.3) * PI) * (exp(-g.x * 34. - g.y * 7.) + exp(-g.y * 34. - g.x * 7.));
    } else if (shape == 3) {       // firewall
        float pump = 1. + .09 * pow(.5 + .5 * sin(T * 7. + seed), 3.);
        mat3 R = rotation(vec3(T * .8 + seed, T * 1.1, T * .5));
        vec3 l = vec3(p / pump, -3.) * R, d = vec3(0., 0., 1.) * R;
        float sg;
        Hit hit = hitStar(.34, l, d, sg);
        if (hit.ok) {
            vec3 pa = l + d * hit.a;
            float E = ss(.085, .02, edgeTetra(sg, .34, pa));
            vec3 N = R * hit.n;
            float fr = 1. - abs(N.z);
            q = vec4(c * (.04 + .30 * fr * fr) + c * E * 2.3 + vec3(1., .6, .5) * E * E * .5
                       + c * 1.1 * exp(-dot(pa, pa) * 9.), .96);
        }
    } else {                       // worm: chases its tail, and coils up before it hops
        float radius = .50 - .16 * extra, w = T * 2.4 + seed + extra * .8;
        for (int i = 5; i >= 0; i--) {
            float f = float(i), t = w - f * .62 * (1. + .25 * extra), alpha;
            vec2 at = radius * vec2(cos(t), sin(t)) * (1. + .10 * sin(f * 2.1 - T * 9.));
            vec3 bead = ball(p - at, i == 0 ? .27 : .235 - .026 * f, cc * (i == 0 ? 1.25 : 1. - .08 * f), alpha);
            q.rgb = q.rgb * (1. - alpha) + bead;
            q.a = max(q.a, alpha);
            if (i > 0) continue;
            vec2 dir = vec2(-sin(t), cos(t)), across = vec2(-dir.y, dir.x), e = p - at - dir * .10;
            vec2 pupil = e - dir * .025;
            q.rgb = mix(q.rgb, vec3(2.2), ss(.088, .065, min(length(e - across * .105), length(e + across * .105))));
            q.rgb = mix(q.rgb, vec3(0.), ss(.052, .030, min(length(pupil - across * .105), length(pupil + across * .105))));
        }
    }
#endif

    // Life ring: it drains, turns red and starts to flicker. Quieter on a firewall, whose end is good news.
    float ring = abs(length(uv * 1.5) - 1.36);
    vec3 ringTint = mix(vec3(1., .13, .2), c, smoothstep(.12, .45, life));
    float blink = life < .3 ? .6 + .4 * sin(T * 26.) : 1.;
    if (linked < .5) {
        q.rgb += c * ss(.035, 0., ring) * .10 * appear;
        q.rgb += ringTint * dialArc(uv * 1.5, 1.36, .05, life) * blink * appear * (shape == 3 ? .45 : 1.);
    } else {
        q.rgb += mix(c, vec3(1.), .5) * ss(.06, 0., ring) * 1.2;
    }
    q.rgb += c * exp(-dot(uv, uv) * 3.2) * (.08 + .10 * linked) * appear * ss(1., .75, length(uv));
    return q * smoothstep(0., .1, appear);
}

vec3 drawWire(vec2 uv, vec2 px, vec2 hs, float seed, vec3 c, float alpha, vec4 p, float T) {
    // p: width, arc strength
    float x = px.x + seed * 37., y = px.y, w = p.x;
    float loose = smoothstep(0., .12, 1. - abs(uv.x)) * p.y;
    float s1 = (n11(x * .09 + T * 17.) + n11(x * .23 - T * 26.) * .5 - .75) * 7. * loose;
    float s2 = (n11(x * .07 - T * 13. + 9.) + n11(x * .31 + T * 31.) * .4 - .7) * 12. * loose;
    vec3 q = c * (exp(-abs(y) / (w * 2.6)) * .55 + ss(w, 0., abs(y - s1)) * 1.6);
    q += vec3(1.) * ss(w * .45, 0., abs(y - s1 * .6)) * 1.5;
    q += c * ss(1.4, 0., abs(y - s2)) * .9;
    float flow = pow(max(0., sin((px.x / 42. - T * 5.) * PI)), 24.);
    q += vec3(1.) * flow * ss(w * 1.8, 0., abs(y)) * 1.2;
    return q * alpha * ss(1., .98, abs(uv.x)) * ss(1., .6, abs(uv.y));
}

vec4 drawCore(vec2 uv, vec3 c, float alpha, vec4 prm) {
    // prm: shape, damage, hit flash, boss
    float T = uRes.z;
    int s = int(prm.x + .5);
    float damage = prm.y, flash = prm.z;
    bool boss = prm.w > .5;
    vec2 p = uv * 2.1 * (1. - flash * .05);
    mat3 R = rotation(vec3(.45 + .2 * sin(T * .4), T * (.28 + damage * .8), .12));
    vec3 rd = normalize(vec3(p * .12, 1.));
    vec3 l = vec3(p, -4.) * R, d = rd * R;
    float h = s < 2 ? .80 : s == 2 ? 1.06 : 1.10;

    float sg = 1.;
    Hit hit;
    if (boss) hit = hitStar(.50, l, d, sg); else hit = hitSolid(s, h, l, d);
    vec4 q = vec4(0.);
    if (hit.ok) {
        vec3 pa = l + d * hit.a, pb = l + d * hit.b;
        float front = boss ? edgeTetra(sg, .50, pa) : edgeSolid(s, h, pa);
        float back = boss ? edgeTetra(sg, .50, pb) : edgeSolid(s, h, pb);
        vec3 N = R * hit.n;
        float fr = pow(max(0., 1. - abs(N.z)), 2.);

        // Voronoi fractures open up as the core takes damage.
        float crack = 0.;
        if (damage > .001) {
            vec3 g = pa * 2.7, ip = floor(g), fp = fract(g);
            float m1 = 9., m2 = 9.;
            for (int zz = -1; zz <= 1; zz++) for (int yy = -1; yy <= 1; yy++) for (int xx = -1; xx <= 1; xx++) {
                vec3 o = vec3(xx, yy, zz);
                vec3 r = o + h33(ip + o + 7.) - fp;
                float dd = dot(r, r);
                if (dd < m1) { m2 = m1; m1 = dd; } else { m2 = min(m2, dd); }
            }
            float width = .02 + damage * .17;
            crack = ss(width, width * .2, sqrt(m2) - sqrt(m1)) * smoothstep(0., .12, damage);
        }

        float li = max(0., dot(N, kLight));
        q.rgb = environment(reflect(rd, N), c) * (.14 + .9 * fr) + c * (.03 + .30 * li * li + .2 * fr);
        vec2 circuit = abs(fract(vec2(dot(pa, vec3(1.7, .9, 0.)), dot(pa, vec3(0., 1.1, 1.9))) * 3.) - .5);
        q.rgb += c * ss(.05, 0., min(circuit.x, circuit.y)) * .22 * step(.4, h33(floor(pa * 3.)).x);
        q.rgb += mix(c, uCC.rgb, .55) * crack * (2.2 + 1.2 * sin(T * 6. + pa.x * 5.));
        q.rgb += c * ss(.075, .015, front) * 2.4 + vec3(1.) * ss(.04, 0., front) * .9;
        q.rgb += c * ss(.09, 0., back) * .25;
        q.rgb += mix(c, vec3(1.), .35) * flash * .45;
        q.a = .96;
    }

    // Two orbit rings that pass behind and in front of the solid.
    for (int i = 0; i < 2; i++) {
        float f = float(i);
        mat3 Q = rotation(vec3(1.18 + .18 * sin(T * .5 + f), .5 * f + .2 * sin(T * .3), 0.));
        vec3 n = Q[1];
        if (abs(n.z) < .02) continue;
        float t2 = -dot(n, vec3(p, -4.)) / n.z;
        vec3 at = vec3(p, -4. + t2);
        vec3 lq = at * Q;
        float an = atan(lq.z, lq.x);
        float band = ss(.030, .008, abs(length(at) - (1.52 + .24 * f)));
        float seg = step(.18, fract(an * (f < .5 ? 1.9099 : 3.8197) + T * (f < .5 ? .35 : -.22)));
        q.rgb += mix(c, uCB.rgb, f * .7) * band * seg * 1.15 * (hit.ok && t2 > 4. ? 0. : 1.);
    }
    float lg = length(p);
    q.rgb += c * exp(-lg * lg * 1.1) * (.07 + .32 * flash + .16 * damage) * (hit.ok ? .25 : 1.);
    q.rgb *= ss(2.1, 1.9, lg);
    return q * alpha;
}

/// A black hole, with the light of its disk bent over the top. prm: damage, hit.
vec4 drawSingularity(vec2 uv, vec3 c, vec4 prm) {
    float T = uRes.z, damage = prm.x, flash = prm.y;
    vec2 p = uv * 2.;
    float r = length(p), R = .50 + .05 * flash;
    vec3 hot = mix(uCC.rgb, vec3(1.), .35);
    const float tilt = .30;
    vec2 d = vec2(p.x * cos(tilt) + p.y * sin(tilt), -p.x * sin(tilt) + p.y * cos(tilt));
    vec2 e = vec2(d.x, d.y / (.23 + .03 * sin(T * .5)));
    float er = length(e), ea = atan(e.y, e.x);
    float swirl = n11(ea * 3. + er * 7. - T * 4.4 / max(er, .4) + 9.) * .6 + n11(er * 26. - T * 1.3) * .5;
    float disk = smoothstep(.70, .86, er) * ss(1.72, 1.05, er) * (.35 + swirl);
    float doppler = 1. - .75 * d.x / max(er, .1);            // the side that comes at you is brighter
    vec3 light = mix(c, hot, ss(1.5, .75, er)) * (1.4 + damage * 1.6);
    float hole = ss(R + .012, R - .012, r), an = atan(p.y, p.x);
    float halo = ss(.17, 0., abs(r - R - .09)) * (.55 + .6 * n11(an * 4. - T * 2.5 + 20.)) + ss(.025, 0., abs(r - R - .015)) * 1.7;
    vec4 q = vec4(light * halo * (1. + .4 * doppler) * .8 * (1. - hole), hole);
    float back = step(d.y, 0.), lit = disk * doppler;
    q.rgb += light * lit * back * (1. - hole);
    q.rgb = mix(q.rgb, q.rgb * (1. - .7 * min(1., disk)), 1. - back) + light * lit * (1. - back) * 1.15;
    float crack = ss(.05, 0., abs(n11(an * 3. + n11(r * 8. + T) * 2.) - .5)) * ss(1.3, .5, r) * (1. - hole) * damage;
    q.rgb += mix(c, vec3(1.), .5) * crack * 1.3;
    q.rgb += c * exp(-r * r * 1.2) * (.10 + .35 * flash) * (1. - hole) + mix(c, vec3(1.), .4) * flash * .25 * halo;
    q.rgb *= ss(2., 1.7, r);
    return q;
}

vec3 drawSweep(vec2 uv, vec2 px, vec4 p, float T) {
    // p: warning progress, fired, afterglow
    float w = p.x, fired = p.y, y = abs(uv.y);
    vec3 red = vec3(1., .13, .22);
    float hazard = step(.5, fract((px.x + px.y) * .035 - T * 1.4));
    float border = ss(.14, 0., abs(y - .90));
    vec3 q = red * (1. - fired) * ((.05 + .16 * w) * hazard * step(y, .9)
             + border * (.35 + .9 * w) * (.6 + .4 * sin(T * (10. + w * 30.))));
    q += red * (1. - fired) * ss(.03, 0., abs(abs(uv.x) - (1. - w))) * 1.4 * step(y, .92);
    q += (mix(red, vec3(1.), .65) * exp(-y * 3.5) * 4. + red * 2. * exp(-y * 1.4)) * fired * p.z;
    return q * ss(1., .97, abs(uv.x));
}

vec3 drawDial(vec2 px, vec2 hs, vec3 c, vec4 p) {
    // p: integrity, pending damage of the line you hold
    float r = length(px), R = hs.x - 8.;
    float an = atan(px.x, -px.y) / 6.28318;
    an = an < 0. ? an + 1. : an;
    float line = ss(3.2, 2., abs(r - R)) * step(.16, fract(an * 60.));
    float on = step(an, p.x), pending = step(p.x - p.y, an) * on;
    vec3 q = c * line * (.10 + on * .95);
    q += mix(uCC.rgb, vec3(1.), .3) * line * pending * (.9 + .6 * sin(uRes.z * 18.)) * 1.4;
    return q + c * ss(1., 0., abs(r - R - 5.5)) * .18;
}

float floorMod(float x, float y) { return x - y * floor(x / y); }

// MARK: Pieces on the grid

/// 8 key, 9 gold bar, 10 ice. The same raw values as BreachKind.
vec4 drawPiece(int shape, vec2 uv, float seed, vec3 c, vec4 prm) {
    // prm: shape, state (key: lit, ice: whole), linked, appear
    float T = uRes.z;
    float state = prm.y, linked = prm.z, appear = prm.w;
    vec2 p = uv * 1.10 / max(appear * (1. + .12 * linked), .02);
    vec3 cc = c * (1. + linked * .35);
    vec4 q = vec4(0.);

    if (shape == 8) {
        vec2 e = abs(p);
        float dm = (e.x + e.y) * .7071, lit = max(state, linked), d = dm - .62;
        float ins = ss(.02, -.02, d);
        float hole = min(length(p - vec2(0., -.12)) - .13, max(abs(p.x) - .055 - .05 * p.y, abs(p.y - .12) - .2));
        float shade = .5 + .5 * dot(normalize(p + .001), vec2(-.6, -.8));
        vec3 g = cc * (.10 + .22 * shade * ss(.2, .62, dm) + .55 * lit);
        g += cc * ss(.05, 0., abs(d + .03)) * (1.1 + 1.5 * lit) + cc * ss(.03, 0., abs(d + .14)) * .5
           + vec3(1.) * ss(.03, 0., abs(d + .03)) * lit;
        g = mix(g, cc * .02 + vec3(1.) * lit * .9, ss(.02, -.02, hole));
        q = vec4(g * ins, ins);
    } else if (shape == 9) {
        mat3 R = rotation(vec3(.62 + .08 * sin(T * .9 + seed), .55 + .35 * sin(T * .7 + seed), 0.));
        vec3 squash = vec3(1., 1.9, 1.35);
        vec3 l = (vec3(p, -3.) * R) * squash, d = (vec3(0., 0., 1.) * R) * squash;
        Hit hit = hitSolid(1, .62, l, d);
        if (hit.ok) {
            vec3 pa = l + d * hit.a, N = normalize(R * (hit.n * squash));
            float edge = edgeSolid(1, .62, pa);
            float li = max(0., dot(N, normalize(vec3(-.4, -.8, -.45))));
            float gleam = ss(.10, 0., abs(fract((pa.x + pa.y * .4) * .35 - T * .35 + seed * .1) - .5) * 2.);
            q = vec4(cc * (.12 + .75 * li) + cc * ss(.08, .01, edge) * 1.5 + vec3(1.) * ss(.035, 0., edge) * .6
                       + vec3(1., .9, .6) * gleam * .35, 1.);
        }
    } else {
        vec2 e = abs(p);
        float d = max(max(e.x, e.y), (e.x + e.y) * .76) - .70, ins = ss(.02, -.02, d);
        vec2 g = p * 2.3 + seed, ip = floor(g), fp = fract(g);
        float m1 = 9., m2 = 9., id = 0.;
        for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
            vec2 o = vec2(x, y);
            vec3 h = h33(vec3(ip + o, seed));
            float dd = length(o + h.xy - fp);
            if (dd < m1) { m2 = m1; m1 = dd; id = h.z; } else { m2 = min(m2, dd); }
        }
        float facet = ss(.10, 0., m2 - m1), broken = 1. - state;
        vec3 g3 = cc * (.10 + .30 * id + .22 * max(0., -p.y + .2)) + cc * facet * (.25 + 1.6 * broken)
                  + vec3(1.) * facet * broken * .7;
        g3 += mix(cc, vec3(1.), .5) * ss(.06, 0., abs(d + .035)) * 1.1
            + vec3(1.) * ss(.12, 0., abs(p.x + p.y * .8 + .42)) * .22;
        q = vec4(g3 * ins, ins * .93);
    }
    q.rgb += c * exp(-dot(uv, uv) * 4.) * .12 * appear;
    q.rgb += c * exp(-dot(uv, uv) * 3.2) * (.08 + .10 * linked) * appear * ss(1., .75, length(uv));
    return q * smoothstep(0., .1, appear);
}

// MARK: Things on the board

vec3 drawLight(vec2 uv, vec3 c, vec4 p, float T) {
    // p: how close it is to catching you
    float r = length(uv) * 1.12, ins = ss(1., .93, r);
    vec3 h = mix(c, vec3(1., .2, .25), p.x);
    float dust = n11(uv.x * 9. + T * .7) * n11(uv.y * 11. - T * .9);
    vec3 q = h * (ins * (.16 + .22 * (1. - r) + .16 * dust + .25 * p.x) + ss(.035, 0., abs(r - .95)) * (1.2 + p.x * 2.)
                    + ss(.12, 0., abs(r - .95)) * .25);
    float an = atan(uv.y, uv.x);
    q += h * ss(.02, 0., abs(r - 1.05)) * step(.5, fract(an * 3.8197 + T * .4)) * .8;
    q += h * ss(.04, 0., abs(r - .80)) * step(an / 6.28318 + .5, p.x) * 2.;
    return q * ss(1.12, 1.08, r);
}

vec3 drawPort(vec2 uv, vec3 c, vec4 p, float T) {
    // p: +1 out or -1 in, how awake
    float r = length(uv) * 1.1, an = atan(uv.y, uv.x), w = .02 + .02 * p.y;
    vec3 q = vec3(0.);
    for (int i = 0; i < 3; i++) {
        float f = fract(float(i) / 3. - p.x * T * .55);
        q += c * ss(w, 0., abs(r - mix(.32, .98, f))) * sin(f * PI) * (.5 + 1.3 * p.y);
    }
    q += c * ss(.05, .02, abs(r - .92)) * step(.35, fract(an * .95493 + T * .15 * p.x)) * (.8 + p.y);
    q += c * exp(-r * r * 5.) * (.15 + .5 * p.y);
    return q * ss(1.1, 1.02, r);
}

vec4 drawFrost(vec2 uv, vec3 c, vec4 p) {
    // p: how far it has crept in, frozen
    vec2 e = abs(uv);
    float d = max(e.x, e.y);
    float grain = n11(uv.x * 7. + 3. * n11(uv.y * 9.)) * .5 + n11(uv.y * 13. + 2. * n11(uv.x * 17.)) * .35
                + n11((uv.x - uv.y) * 41.) * .25;
    float edge = .85 - p.x * .62 + grain * .42;
    float f = ss(edge, edge + .22, d);
    float vein = ss(.09, 0., abs(grain - .52)) * ss(edge - .12, edge + .1, d);
    return vec4(c * (f * .26 + vein * .5 + p.y * .10) + vec3(1.) * vein * f * .3, f * .18) * ss(1., .985, d);
}

// MARK: Bosses

/// ARGUS: an eye that follows you, behind two shutters.
vec4 drawEye(vec2 uv, float damage, vec3 c, vec4 prm) {
    // prm: gaze x, gaze y, open, hit flash
    float T = uRes.z, op = prm.z;
    const float R = .86;
    vec2 p = uv * 1.32;
    float r = length(p);
    vec4 q = vec4(0.);
    vec3 D = normalize(vec3(prm.xy * .95, 1.));
    if (r < R) {
        vec3 N = vec3(p, sqrt(R * R - r * r)) / R;
        float an = acos(clamp(dot(N, D), -1., 1.));
        vec3 X = normalize(cross(vec3(0., 1., 0.), D)), Y = cross(D, X);
        float th = atan(dot(N, Y), dot(N, X));
        float fr = pow(max(0., 1. - N.z), 2.), pupil = .17 + .10 * prm.w + .02 * sin(T * 2.3);
        const float ir = .60;
        float fibre = .55 + .45 * n11(th * 14. + 2. * n11(an * 9.)) + .35 * n11(th * 37.);
        float band = ss(ir, ir - .05, an) * ss(pupil - .02, pupil + .05, an);
        vec3 white = c * (.015 + .03 * N.z) + c * fr * .75;
        float vein = ss(.06, 0., abs(n11(th * 5. + an * 3.) - .5)) * ss(.5, 1.3, an);
        white += mix(c, vec3(1., .15, .2), .8) * vein * (.25 + damage);
        vec3 iris = mix(mix(uCC.rgb, vec3(1., .35, .15), damage), c * c, ss(pupil, ir * .8, an))
                    * (fibre * fibre * .62 + .05) * (1. + .9 * prm.w);
        iris *= .6 + .8 * ss(ir, pupil, an);
        iris += c * ss(.035, 0., abs(an - ir + .03)) * 1.3;
        vec3 e = mix(white, iris, band);
        e = mix(e, vec3(0.), ss(pupil + .03, pupil - .01, an));
        e += vec3(1., .2, .25) * ss(.05, 0., an) * 2.4 * op;
        vec3 hl = normalize(vec3(-.45, -.55, .7));
        e += vec3(1.) * pow(max(0., dot(N, hl)), 70.) * 1.4;
        // Two plates that meet in the middle.
        float lid = op * .80 * sqrt(max(0., 1. - p.x * p.x / (R * R)));
        float closed = ss(-.012, .012, abs(p.y) - lid);
        vec2 g = vec2(p.x * 7., (abs(p.y) - lid) * 9.);
        vec3 plate = c * (.05 + .16 * max(0., dot(N, hl))) + c * fr * .7
                     + c * ss(.06, 0., abs(fract(g.x + floor(g.y) * .5) - .5)) * .12
                     + c * ss(.08, 0., abs(fract(g.y) - .5)) * .10;
        plate += mix(c, vec3(1.), .4) * ss(.03, 0., abs(abs(p.y) - lid)) * 1.7;
        e = mix(e, plate, closed);
        float crack = ss(.05, 0., abs(n11(th * 2.6 + n11(r * 11.) * 1.8 + 3.) - .5)) * ss(.25, .8, r) * ss(.05, .6, damage);
        e += mix(uCC.rgb, vec3(1., .3, .2), .5) * crack * 1.6;
        q = vec4(e + mix(c, vec3(1.), .4) * prm.w * .35, 1.) * ss(R, R - .02, r);
    }
    float a = atan(p.y, p.x);
    q.rgb += c * ss(.02, .004, abs(r - R)) * 1.5;
    q.rgb += c * .9 * (step(.55, fract(a * 5.7296 + T * .12)) * ss(.02, 0., abs(r - 1.))
                       + step(.8, fract(a * 2.8648 - T * .2)) * ss(.035, .02, abs(r - 1.12)));
    q.rgb += c * exp(-r * r * 1.4) * .10 * (1. - q.a);
    q.rgb *= ss(1.32, 1.2, r);
    return q;
}

float blend(float a, float b, float k) {
    float h = sat(.5 + .5 * (b - a) / k);
    return mix(b, a, h) - k * h * (1. - h);
}

/// HYDRA: scales that open on a beating heart.
vec4 drawHeart(vec2 uv, vec3 c, vec4 prm) {
    // prm: exposed, hit flash, damage, beat speed
    float T = uRes.z, bare = prm.x;
    vec2 p = uv * 1.55;
    float beat = pow(.5 + .5 * sin(T * prm.w), 6.), t = 1.6, d = 1., glow = 0.;
    mat3 R = rotation(vec3(.25 * sin(T * .5), T * .35, .2));
    vec3 at = vec3(0.);
    for (int i = 0; i < 34; i++) {
        at = vec3(p, t - 3.) * R;
        d = blend(length(at - vec3(0., .10, 0.)) - .62 - .05 * beat, length(at - vec3(.42, -.34, .1)) - .30 - .05 * beat, .22);
        d = blend(d, length(at - vec3(-.40, -.30, -.12)) - .33 - .03 * beat, .22);
        d = blend(d, length(at - vec3(.02, .62, 0.)) - .26, .22);
        vec3 s = sin(at * 7. + T * .3);
        d += .035 * (s.x * s.y + s.y * s.z + s.z * s.x);
        glow += exp(-abs(d) * 9.) * .03;
        if (d < .004 || t > 4.6) break;
        t += d * .75;
    }
    // Late, or its colour turns grey halfway to red.
    vec3 body = mix(c, vec3(1., .16, .34), ss(.4, .95, bare));
    vec4 q = vec4(0.);
    if (d < .02) {
        float w = abs(sin(at.x * 9. + 2. * sin(at.y * 6.)) * sin(at.y * 8. + 2. * sin(at.z * 7.)) * sin(at.z * 9.));
        float vein = ss(.10, 0., w), depth = sat((t - 1.9) / 1.4), near = 1. - depth;
        q.rgb = body * (.05 + .34 * near * near) + body * vein * (.35 + 1.5 * bare + .7 * beat)
              + vec3(1.) * vein * beat * bare * .5 + body * depth * depth * 1.1;
        vec2 g = vec2(atan(at.z, at.x) * 3.2, at.y * 6.);
        g.x += step(1., floorMod(g.y, 2.)) * .5;
        vec2 f = fract(g) - .5;
        float scale = ss(.36, .5, length(f * vec2(1., .9)));
        q.rgb = mix(q.rgb, c * (.05 + .30 * near * near) * (1. - scale * .8) + c * scale * .38 * near, (1. - bare) * .85);
        float crack = ss(.07, 0., abs(n11(at.x * 4. + n11(at.y * 6.) * 2. + 9.) - .5)) * ss(.02, .5, prm.z);
        q.rgb += uCC.rgb * crack * 1.3 + mix(body, vec3(1.), .4) * prm.y * .5;
        q.a = 1.;
    }
    q.rgb += body * glow * (.5 + .7 * bare) * (1. + beat * .6);
    q.rgb *= ss(1.55, 1.3, length(p));
    return q;
}

/// MIDAS: a vault door, with molten gold behind it.
vec4 drawDoor(vec2 uv, vec3 c, vec4 prm) {
    // prm: open, hit flash, damage, wheel angle
    float T = uRes.z, op = prm.x;
    vec2 p = uv * 1.3;
    float r = length(p), an = atan(p.y, p.x);
    vec2 mp = p * 2.6;
    mp += .55 * sin(mp.yx * 1.7 + vec2(T * .7, -T * .5));
    mp += .40 * sin(mp.yx * 3.1 + vec2(-T * .9, T * .8));
    float mg = .5 + .5 * sin(mp.x * 1.9 + mp.y * 2.3 + T * .6);
    float vein = ss(.72, 1., mg) + .5 * ss(.10, 0., abs(mg - .4));
    vec3 melt = (c * vec3(.75, .42, .25) * (.55 + .5 * mg) + vec3(1., .72, .28) * vein * .75) * (1.35 - .9 * r) * (1. + prm.y);
    float ins = ss(.80, .79, r);
    vec4 q = vec4(melt * ins * op, ins);

    // Two half discs that slide apart.
    float half_ = p.x < 0. ? -1. : 1.;
    vec2 dp = p - vec2(half_ * op * .82, 0.);
    float dr = length(dp), da = atan(dp.y, dp.x);
    float door = ss(.79, .78, dr) * step(0., dp.x * half_) * ins;
    float li = .5 + .5 * dot(normalize(dp + 1e-3), vec2(-.55, -.83));
    vec3 g = c * (.07 + .13 * li) + c * .05 * sin(dr * 150.);
    g += c * ss(.025, 0., abs(dr - .70)) * (.5 + 1.2 * li) + c * ss(.02, 0., abs(dr - .50)) * (.4 + .9 * li);
    float bolt = abs(fract(da * 1.90986) - .5);
    g += c * ss(.10, .06, length(vec2(bolt * .88 * dr, dr - .60)) * 1.6) * (.4 + 1.1 * li);
    // The wheel turns with every key.
    vec2 w = vec2(cos(an + prm.w), sin(an + prm.w)) * r;
    float spoke = min(min(abs(w.y), abs(dot(w, vec2(.866, .5)))), abs(dot(w, vec2(.866, -.5))));
    float wheel = min(min(max(spoke - .028, r - .40), abs(r - .33) - .034), r - .11);
    g = mix(g, c * (.25 + .75 * li) + vec3(1.) * ss(.02, 0., abs(wheel)) * .55, ss(.01, -.01, wheel) * (1. - op));
    g += vec3(1., .95, .7) * ss(.02, 0., abs(p.x)) * op * 3. * (1. - op);
    float crack = ss(.05, 0., abs(n11(da * 2.2 + n11(dr * 9.) * 2. + 3.) - .5)) * ss(.05, .7, prm.z) * ss(.1, .5, dr);
    g += vec3(1., .55, .2) * crack * 1.5 + mix(c, vec3(1.), .4) * prm.y * .4;
    q = mix(q, vec4(g, 1.), door);

    // A frame with bolts that pull back.
    float frame = ss(.79, .80, r) * ss(1.02, 1.01, r), seg = abs(fract(an * 1.27324 + .5) - .5);
    vec3 f = c * (.06 + .12 * (.5 + .5 * dot(p / max(r, 1e-3), vec2(-.55, -.83))));
    f += c * ss(.02, 0., abs(r - .81)) * 1.6 + c * ss(.02, 0., abs(r - 1.)) * 1.3;
    f += mix(c, vec3(1.), .3) * ss(.13, .10, seg) * ss(.055, .04, abs(r - .905 - .05 * op)) * .9;
    q = mix(q, vec4(f, 1.), frame);
    q.rgb += c * exp(-r * r * 1.3) * (.05 + .5 * op) * (1. - q.a) + c * exp(-abs(r - 1.) * 7.) * .16 * (1. + 2. * op) * step(1., r);
    q.rgb *= ss(1.3, 1.18, r);
    return q;
}

/// ZERO's body: long spikes on the axes, shorter ones between them, a faceted middle.
float starField(vec3 h, float length_) {
    vec3 b = abs(h), a = b;
    a = a.x < a.y ? a.yxz : a;
    a = a.x < a.z ? a.zyx : a;
    float s1 = (a.x / length_ + (a.y + a.z) * 2.6 - 1.) * .27;
    float s2 = (dot(b, vec3(S3)) + max(b.x, max(b.y, b.z)) * .35 - .72) * .8;
    float m = abs(h.x + h.y) * .7071, n = abs(h.x - h.y) * .7071;
    float s3 = (max(m, n) / (length_ * .74) + (min(m, n) + b.z) * 3.1 - 1.) * .23;
    return min(min(s1, s2), s3);
}

vec3 starNormal(vec3 at, float len, float reach) {
    vec2 e = vec2(.004, -.004), f = e * reach;
    return normalize(e.xyy * starField(at + f.xyy, len) + e.yyx * starField(at + f.yyx, len)
                     + e.yxy * starField(at + f.yxy, len) + e.xxx * starField(at + f.xxx, len));
}

/// ZERO: a star of ice that glows from the inside as you heat it up.
vec4 drawStar(vec2 uv, vec3 c, vec4 prm) {
    // prm: heat, hit flash, damage
    float T = uRes.z, heat = prm.x;
    vec2 p = uv * 1.75;
    float t = 1.5, d = 1., glow = 0., len = mix(1.46, 1.12, heat);
    mat3 R = rotation(vec3(.3 * sin(T * .4), T * (.22 + heat * .9), .25 * cos(T * .3)));
    vec3 at = vec3(0.);
    for (int i = 0; i < 40; i++) {
        at = vec3(p, t - 3.4) * R;
        d = starField(at, len);
        glow += exp(-max(d, 0.) * 7.) * .018;
        if (d < .003 || t > 5.4) break;
        t += d * .8;
    }
    vec3 hot = mix(vec3(1., .26, .05), vec3(1., .44, .10), heat), ice = c * vec3(.75, .95, 1.1);
    vec4 q = vec4(0.);
    if (d < .012) {
        vec3 n = starNormal(at, len, 1.), N = R * n;
        float r = length(at);
        float edge = ss(.02, .35, length(n - starNormal(at, len, 7.)));      // where two facets meet
        float fresnel = pow(max(0., 1. - abs(N.z)), 3.), li = max(0., dot(N, kLight));
        q.rgb = ice * (.03 + .20 * li * li) + ice * ice * .10 * ss(1.4, .3, r) + ice * fresnel * .55
              + vec3(1.) * pow(li, 22.) * .5 + mix(ice, vec3(1.), .35) * edge * .75 * (1. - .4 * heat);
        float inner = exp(-r * r * mix(4.2, 1.5, heat));
        q.rgb *= 1. - .8 * min(1., heat * 1.6) * inner;
        q.rgb += hot * inner * (.10 + .95 * heat) * (.55 + .75 * max(0., -N.z)) * (1. + .12 * sin(T * 9.));
        float crack = ss(.06, 0., abs(n11(at.x * 5. + n11(at.y * 6. + at.z * 5.) * 2.4 + 7.) - .5));
        q.rgb += mix(ice, hot, min(1., heat * 2.)) * crack * (heat * .8 + prm.z * .6);
        q.rgb += mix(ice, vec3(1.), .5) * prm.y * .4;
        q.a = .97;
    }
    q.rgb += mix(ice, hot, heat) * glow * (.35 + .7 * heat);
    q.rgb *= ss(1.75, 1.6, length(p));
    return q;
}

// MARK: Dispatch

/// Output is premultiplied: glow adds light (alpha 0), solids cover what is behind them.
void main() {
    int kind = int(vK.y + .5);
    vec2 uv = vUV, px = uv * vHS;
    vec3 c = vC.rgb;
    float T = uRes.z;
    vec4 q = vec4(0.);
    switch (kind) {
#ifdef PLAIN
    case 0: q = drawSocket(uv, px, vHS, c, vP, T) * vC.a; break;
#endif
    case 1: {                                                                               // a node, or a campaign piece
#ifdef CAMPAIGN
        int shape = int(vP.x + .5);
        if (shape > 7 && shape < 100) {
            q = drawPiece(shape, uv, vK.z, c, vP) * vC.a;
            break;
        }
#endif
#if defined(PLAIN) || defined(DRESSED)
        q = drawNode(uv, vHS, vK.z, c, vP, vK.w) * vC.a;
#endif
        break;
    }
    case 2: q.rgb = c * vC.a * pow(max(0., 1. - length(uv)), 2.2); break;                 // glow
    case 3: {                                                                               // spark
        float x = 1. - abs(uv.x);
        q.rgb = c * vC.a * (ss(1., 0., abs(uv.y)) * x * x * 1.6 + pow(max(0., 1. - length(uv)), 6.) * 2.);
        break;
    }
    case 4: {                                                                               // ring
        float d = abs(length(uv) - vP.x);
        q.rgb = c * vC.a * (ss(vP.y, 0., d) * 1.3 + ss(vP.y * 5., 0., d) * .25) * ss(1., .96, length(uv));
        break;
    }
    case 5: {                                                                               // the line, in one of its styles
        int style = int(vP.z + .5);
#ifdef PLAIN
        if (style == 0) q.rgb = drawWire(uv, px, vHS, vK.z, c, vC.a, vP, T);
#endif
#ifdef STYLED
        if (style > 0) q = drawStyledWire(style, uv, px, vHS, vK.z, c, vP, T, uCB.rgb) * vC.a;
#endif
        break;
    }
#ifdef PLAIN
    case 6: q = drawCore(uv, c, vC.a, vP); break;
    case 7: q.rgb = drawSweep(uv, px, vP, T); break;
    case 8: q.rgb = drawDial(px, vHS, c, vP); break;
#endif
#ifdef CAMPAIGN
    case 10: q = drawEye(uv, vK.z, c, vP) * vC.a; break;
    case 11: q.rgb = drawLight(uv, c, vP, T) * vC.a; break;
    case 12: q.rgb = drawPort(uv, c, vP, T) * vC.a; break;
    case 13: q = drawHeart(uv, c, vP) * vC.a; break;
    case 14: q = drawDoor(uv, c, vP) * vC.a; break;
    case 15: q = drawStar(uv, c, vP) * vC.a; break;
    case 16: q = drawFrost(uv, c, vP) * vC.a; break;
#endif
#ifdef PLAIN
    default: q = crystal(0, .50, rotation(vP.xyz), uv * .9, c, .09, .4) * vC.a; break;   // shard
#endif
#ifdef STYLED
    case 17: q = drawSingularity(uv, c, vP) * vC.a; break;
#endif
    }
    oColor = vec4(max(q.rgb, 0.), sat(q.a));
}
