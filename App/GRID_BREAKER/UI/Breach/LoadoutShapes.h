// What the Loadout puts on the BREACH stage: eleven more styles for the line, four sets of
// daemons, and a black hole for a core. Included by BreachShaders.metal, which holds the
// helpers used here. Whatever is equipped, a firewall is red, every kind keeps its own
// silhouette, an armored one shows its two clamps, and the colour of a line shows its heat.

// MARK: Daemon sets

constexpr sampler glyphSampler(filter::linear, address::clamp_to_edge);

/// One sign from the atlas that GlyphAtlas.swift draws: a column per kind, a row per set. `p` runs from -1 to 1.
static float glyph(texture2d<float> signs, int set, int shape, float2 p) {
    float2 at = (float2(shape, set - 2) + .5 + clamp(p, -1., 1.) * .5) / float2(5, 2);
    return signs.sample(glyphSampler, at, level(0)).r;
}

/// The two clamps around an armored daemon, one for each link your line needs.
static void clamps(thread float4 &q, float2 p, float3 c, float extra, float linked) {
    float side = p.x < 0 ? 0 : 1;
    float lit = ss(0, .5, extra - .5 * side);
    float away = .10 * max(ss(.6, 1, extra), linked);
    float2 pp = p + float2(side < .5 ? away : -away, 0);
    float ra = abs(length(pp) - .86);
    float grip = ss(.075, .05, ra) * ss(.62, .70, abs(pp.x) / max(length(pp), .01));
    q.rgb = mix(q.rgb, mix(float3(.30, .32, .38), c * 2.2, max(lit, linked)) * (.75 + .5 * ss(.05, 0, ra)), grip);
    q.a = max(q.a, grip);
}

/// Sprites on a pixel grid of 11, two frames each.
static float4 lcdSprite(int shape, float2 p, float3 c, float seed, float open, float linked, float T) {
    float2 g = p * 5.64, id = floor(g + .5), f = abs(fract(g + .5) - .5), e = abs(id);
    float far = max(e.x, e.y), near = min(e.x, e.y), sum = e.x + e.y;
    float frame = step(.5, fract(T * 1.6 + seed * .37)), on;
    if (shape == 0) {
        on = max(step(abs(sum - 4), .1), step(sum, frame));
    } else if (shape == 1) {        // the box opens in the middle of its sides
        on = max(step(abs(far - 4), .1) * step(open * 2.6 - .5, near), step(sum, 2.1) * step(.1, sum));
    } else if (shape == 2) {
        on = step(far, 4.1) * step(sum, 6.1) * (1 - step(abs(sum - 3), .1)) * (1 - step(abs(sum - 1), .1) * frame);
    } else if (shape == 3) {
        on = max(step(abs(far - near), .1) * step(far, 4.1), step(near, .1) * step(far, 3.1 + frame));
    } else {
        float phase = fmod(id.x + frame * 2 + 8, 4.), row = phase < 2 ? -1 : 1;
        on = step(e.x, 5.1) * max(step(abs(id.y - row), .1), step(e.y, 1.1) * step(abs(phase - 1) * abs(phase - 3), .1));
    }
    float lamp = ss(.47, .38, max(f.x, f.y));
    float4 q = float4((c * (1.35 + linked * .5) + float3(1) * .22) * lamp * on, on * .9);
    q.rgb += c * lamp * (1 - on) * step(far, 5.1) * .05;
    return q;
}

/// A street sign: one outline per kind, a scanning tube, and now and then a flicker.
static float4 neonSign(int shape, float2 p, float3 c, float seed, float open, float linked, float y, float T,
                       texture2d<float> signs) {
    float swing = cos(T * 1.1 + seed) * .22;
    float2 h = float2(p.x / (1 - abs(swing) * .6), p.y * (1 + p.x * swing * .5)), e = abs(h);
    float d = shape == 0 ? max(e.x, e.y) - .56
            : shape == 1 ? max(e.x * .866 + e.y * .5, e.y) - .60
            : shape == 2 ? length(h) - .64
            : shape == 3 ? max(e.x * .866 - h.y * .5, h.y) - .42
            : max(e.x - .40, e.y - .70);
    float in = ss(.02, -.02, d), scan = .72 + .28 * sin(y * 1.9 - T * 9);
    float flicker = 1 - .35 * step(.965, h11(floor(T * 14) + floor(seed * 7)));
    float tube = abs(d + .02);
    float4 q = float4(c * in * (.06 + .11 * scan + .05 * linked) + c * ss(.055, 0, tube) * 2 * flicker
                      + float3(1) * ss(.022, 0, tube) * .8 + c * ss(.03, 0, abs(d + .13)) * .5 * scan, in * .75);
    float size = shape == 3 ? .46 : .60;
    float ink = glyph(signs, 3, shape, (h - float2(0, shape == 3 ? .08 : 0)) / size);
    q.rgb = mix(q.rgb, mix(c, float3(1), .75) * (1.1 + .5 * open + .3 * linked) * flicker, ink);
    q.a = max(q.a, ink);
    return q;
}

/// Carved stone (material 2) or a cage with a light in it (material 4), on the solids of the crystals.
static float4 carved(int material, int s, float h, float3x3 R, float2 p, float3 c, float lw, float heat, float seed, float T) {
    float3 ro = float3(p, -3), rd = normalize(float3(p * .10, 1));
    float3 l = ro * R, d = rd * R;
    Hit hit = hitSolid(s, h, l, d);
    if (!hit.ok) return float4(0);
    float3 pa = l + d * hit.a, pb = l + d * hit.b;
    float front = ss(lw, lw * .25, edgeSolid(s, h, pa)), back = ss(lw * 1.3, 0, edgeSolid(s, h, pb));
    if (material == 4) {
        float3 middle = (pa + pb) * .5;
        float m = dot(middle, middle), breath = .75 + .25 * sin(T * 3 + seed);
        return float4(c * (front * .75 + back * .35 + exp(-m * 9) * 1.3 * breath * (1 + heat))
                      + float3(1) * exp(-m * 70) * 2.4 * breath, .3 * front + .25);
    }
    float3 N = R * hit.n;
    float fr = pow(max(0., 1 - abs(N.z)), 2.5), li = max(0., dot(N, kLight));
    float grain = n11(dot(pa, float3(31, 17, 23))) * .5 + n11(dot(pa, float3(-13, 41, 19))) * .5;
    float3 stone = mix(float3(.10, .11, .14), c, .12) * (.35 + 1.9 * li * li + .5 * fr) * (.6 + .6 * grain);
    return float4(stone + c * front * .55 + c * ss(.05, 0, abs(grain - .5)) * .25 + c * heat * .25, 1);
}

/// A daemon in one of the sets: 1 Retro LCD, 2 Runes, 3 Neo-Tokyo, 4 Fireflies. `extra` as in drawNode.
static float4 drawDressed(int set, int shape, float2 p, float3 c, float seed, float linked, float extra, float y,
                          texture2d<float> signs, float T) {
    bool isWorm = shape == 4;
    if (isWorm) p *= 1 + .22 * extra;                       // coils up before it hops
    float open = shape == 1 ? max(extra, linked) : 0;
    float4 q = float4(0);
    if (set == 1) {
        q = lcdSprite(shape, shape == 1 ? p * 1.18 : p, c, seed, open, linked, T);
    } else if (set == 3) {
        q = neonSign(shape, shape == 1 ? p * 1.10 : p, c, seed, open, linked, y, T, signs);
    } else {
        float spin = (set == 2 ? .25 : .7) + linked * 3.2;
        float3 A = float3(.5 + .25 * sin(T * .9 + seed), T * spin + seed * 3, .35 * sin(T * .6 + seed));
        if (shape == 0) {
            q = carved(set, 0, .50, rotation(A), p, c, .075, linked, seed, T);
        } else if (shape == 1) {
            q = carved(set, 1, .45, rotation(float3(.62, T * .35 + seed, 0)), p, c, .075, open, seed, T);
        } else if (shape == 2) {
            q = carved(set, 2, .62, rotation(A * float3(1, 1.5, 1)), p, c, .06, .7 + .3 * sin(T * 9), seed, T);
        } else if (shape == 3) {
            float3x3 R = rotation(float3(T * .8 + seed, T * 1.1, T * .5));
            float3 l = float3(p / (1 + .07 * sin(T * 8 + seed)), -3) * R, d = float3(0, 0, 1) * R;
            float sg;
            Hit hit = hitStar(.34, l, d, sg);
            if (hit.ok) {
                float3 pa = l + d * hit.a;
                float E = ss(.085, .02, edgeTetra(sg, .34, pa)), fr = 1 - abs((R * hit.n).z);
                q = set == 2
                    ? float4(float3(.16, .05, .05) * (.3 + fr) + c * E * 1.5 + c * .5 * exp(-dot(pa, pa) * 7), 1)
                    : float4(c * E * 1.2 + float3(1, .6, .5) * E * E * .2 + c * exp(-dot(p, p) * 7) * 1.1
                             + float3(1, .7, .6) * exp(-dot(p, p) * 60) * 2, .35);
            }
        } else {
            for (int i = 0; i < 4; i++) {
                float f = float(i);
                float2 at = float2((f - 1.5) * .36, .20 * sin(T * 7 - f * 1.25 + seed));
                float4 bead = carved(set, 0, .27 - .03 * f, rotation(float3(T * 2 + f, T * 1.4 + f, 0)), p - at, c, .055, .4, seed, T);
                q.rgb = q.rgb * (1 - bead.a) + bead.rgb;
                q.a = max(q.a, bead.a);
            }
        }
        if (set == 2) {                                     // the sign stands still in front of the stone
            float size = shape == 3 ? .46 : .60;
            float ink = glyph(signs, 2, shape, p / size), around = glyph(signs, 2, shape, p / (size * 1.06));
            q.rgb *= 1 - .75 * max(ink, around);
            q.rgb += mix(c, float3(1), .40) * ink * (1.5 + .8 * linked + .5 * open);
            q.a = max(q.a, ink);
        }
    }
    if (shape == 1) clamps(q, p, c, extra, linked);
    return q;
}

// MARK: The line

/// p: width, arc strength, style (0 is Comet, drawn by drawWire).
static float4 drawStyledWire(int style, float2 uv, float2 px, float2 hs, float seed, float3 c, float4 p, float T, float3 second) {
    const float3 W = float3(1);
    float x = px.x + hs.x, y = px.y, ay = abs(y), w = p.x, heat = p.y, L = hs.x * 2;
    float ends = smoothstep(0, 3, x) * smoothstep(0, 3, L - x);
    float4 q = float4(0);
    switch (style) {
    case 1:                                                                                 // Bare
        q.rgb = c * (ss(w * 1.3, w * .5, ay) * 1.3 + exp(-ay / 5) * .18);
        break;
    case 2: {                                                                               // Pixel Dust
        const float cell = 6;
        float2 g = float2((x - T * 70) / cell, y / cell + .5), id = floor(g), f = abs(fract(g) - .5);
        float r = abs(id.y), some = h21(id + seed);
        float on = r < .5 ? 1 : step(.45 + .17 * r - heat * .12, some) * step(r, 2.5);
        q.rgb = (c * 1.5 + W * step(.8, some) * .8) * on * ss(.46, .36, max(f.x, f.y)) * (r < .5 ? 1 : .75);
        break;
    }
    case 3: {                                                                               // Spark
        float held = smoothstep(0, 26, x) * smoothstep(0, 26, L - x);
        for (int i = 0; i < 3; i++) {
            float f = float(i), take = floor(T * 22 + f * 7);
            float way = (n11(x * .045 + take * 13.1 + f * 31) - .5) * 30 + (n11(x * .21 + take * 7.7) - .5) * 9;
            float d = abs(y - way * held * (.45 + .4 * f + .3 * heat));
            q.rgb += (c * exp(-d * .55) * .9 + W * ss(1.3, .1, d) * 1.3) * (i == 0 ? 1.3 : .55);
        }
        q.rgb += c * exp(-ay / 7) * .25;
        break;
    }
    case 4: {                                                                               // Plasma
        float wide = 5.5 + 2.5 * heat;
        for (int i = 0; i < 2; i++) {
            float phase = x * .115 - T * 7 + float(i) * M_PI_F;
            float d = abs(y - sin(phase) * wide), front = .55 + .45 * cos(phase);
            q.rgb += mix(c, second, float(i) * .75) * (ss(3.4, 1, d) * 1.5 + exp(-d * .28) * .35) * front
                   + W * ss(1.3, .2, d) * front * .9;
        }
        q.rgb += c * exp(-ay * .16) * .28;
        break;
    }
    case 5:                                                                                 // Laser
        q.rgb = W * ss(1.7, .5, ay) * 2.2 + c * exp(-ay * .42) * 1.5
              + c * ss(1.2, .2, abs(ay - 6.5)) * (.25 + .75 * ss(.12, 0, abs(fract(x / 90 - T * 3) - .5)));
        break;
    case 6: {                                                                               // Hexbits
        const float cell = 17;
        float along = (x - T * 26) / cell, fx = (fract(along) - .5) * cell;
        float d = max(abs(fx) * .866 + ay * .5, ay) - 7;
        float lit = .55 + .8 * step(.7, h11(floor(along) + seed));
        q.rgb = c * (ss(1.7, .4, abs(d)) * 1.7 * lit + ss(1, -1, d) * .28 * lit + exp(-ay * .2) * .15)
              + W * ss(1.6, .4, length(float2(fx, y))) * lit * .8;
        break;
    }
    case 7: {                                                                               // Voidstream
        float r = 5.5 + 2.8 * (n11(x * .06 - T * 5) - .5) + 2 * heat, rim = abs(ay - r);
        float inside = ss(r, r - 1.5, ay);
        q.rgb = c * (exp(-max(ay - r, 0.) * .3) * .9 * step(r, ay) + ss(1.7, .2, rim) * 2) + W * ss(.9, .1, rim) * .7;
        q.rgb *= 1 - inside * .98;
        q.rgb += W * inside * step(.985, h21(floor(float2(x - T * 50, y) / 2))) * .9;
        q.a = inside * .97;
        break;
    }
    case 8: {                                                                               // Chrome
        float r = 5.2 + 1.5 * heat, n = clamp(y / r, -1., 1.), body = ss(r + .6, r - .6, ay);
        float horizon = ss(.10, 0, abs(n + .42)) * 1.6 + ss(.22, 0, abs(n - .12)) * .25;
        float sky = ss(.1, -1, n) * .55 + smoothstep(.2, 1, n) * .28;
        float glint = ss(.16, 0, abs(fract((x + y * 2) / 130 - T * .9) - .5));
        q.rgb = (float3(.86, .92, 1) * (sky + horizon) + W * glint * .9 * (1 - n * n)) * body
              + c * exp(-max(ay - r, 0.) * .3) * .55 * (1 - body);
        q.a = body;
        break;
    }
    case 9: {                                                                               // Daybreak
        float k = fract(x / 190 - T * .35);
        const float3 dawn = float3(1, .28, .42), day = float3(1, .62, .18), noon = float3(1, .93, .62);
        float3 sun = k < .4 ? mix(dawn, day, k / .4) : k < .6 ? mix(day, noon, (k - .4) / .2) : mix(noon, dawn, (k - .6) / .4);
        float top = ss(.25, 0, abs(k - .55)), r = 4.5 + 4 * top + 1.5 * heat;
        q.rgb = sun * ss(r, r * .3, ay) * 1.7 + mix(sun, c, .5) * exp(-ay * .13) * .5
              + W * ss(r * .4, 0, ay) * .8 * ss(.3, 0, abs(k - .55));
        break;
    }
    case 11: {                                                                              // Police tape
        float r = 5.4 + 1.6 * heat, body = ss(r + .6, r - .6, ay);
        float wave = sin(x * .05 - T * 3) * .5 * (1 - abs(uv.y));
        float stripe = abs(fract((x + y * 1.1 - T * 24) / 22) - .5) * 2, lit = ss(.42, .52, stripe);
        const float3 yellow = float3(1, .86, .10);
        q.rgb = (yellow * lit * (1.25 + wave) + W * ss(.9, .1, abs(ay - r + .8)) * .45) * body
              + mix(yellow, c, .6) * exp(-max(ay - r, 0.) * .26) * .55 * (1 - body);
        q.a = body * .95;
        break;
    }
    default: {                                                                              // Tracer
        float k = fract(x / 46 - T * 4.6), head = smoothstep(0, .55, k) * ss(1, .93, k), r = .8 + 2.6 * head;
        q.rgb = c * exp(-ay * .5) * .22 + (c * ss(r + 1.2, r * .3, ay) * 2 + W * ss(r * .7, 0, ay) * 1.5 * head) * head
              + c * exp(-ay * .16) * head * .4;
        break;
    }
    }
    return q * ends * ss(1, .7, abs(uv.y));
}

// MARK: The core

/// A black hole, with the light of its disk bent over the top. prm: damage, hit.
static float4 drawSingularity(float2 uv, float3 c, float4 prm, constant Uniforms &u) {
    float T = u.res.z, damage = prm.x, flash = prm.y;
    float2 p = uv * 2;
    float r = length(p), R = .50 + .05 * flash;
    float3 hot = mix(u.cC.rgb, float3(1), .35);
    const float tilt = .30;
    float2 d = float2(p.x * cos(tilt) + p.y * sin(tilt), -p.x * sin(tilt) + p.y * cos(tilt));
    float2 e = float2(d.x, d.y / (.23 + .03 * sin(T * .5)));
    float er = length(e), ea = atan2(e.y, e.x);
    float swirl = n11(ea * 3 + er * 7 - T * 4.4 / max(er, .4) + 9) * .6 + n11(er * 26 - T * 1.3) * .5;
    float disk = smoothstep(.70, .86, er) * ss(1.72, 1.05, er) * (.35 + swirl);
    float doppler = 1 - .75 * d.x / max(er, .1);            // the side that comes at you is brighter
    float3 light = mix(c, hot, ss(1.5, .75, er)) * (1.4 + damage * 1.6);
    float hole = ss(R + .012, R - .012, r), an = atan2(p.y, p.x);
    float halo = ss(.17, 0, abs(r - R - .09)) * (.55 + .6 * n11(an * 4 - T * 2.5 + 20)) + ss(.025, 0, abs(r - R - .015)) * 1.7;
    float4 q = float4(light * halo * (1 + .4 * doppler) * .8 * (1 - hole), hole);
    float back = step(d.y, 0), lit = disk * doppler;
    q.rgb += light * lit * back * (1 - hole);
    q.rgb = mix(q.rgb, q.rgb * (1 - .7 * min(1., disk)), 1 - back) + light * lit * (1 - back) * 1.15;
    float crack = ss(.05, 0, abs(n11(an * 3 + n11(r * 8 + T) * 2) - .5)) * ss(1.3, .5, r) * (1 - hole) * damage;
    q.rgb += mix(c, float3(1), .5) * crack * 1.3;
    q.rgb += c * exp(-r * r * 1.2) * (.10 + .35 * flash) * (1 - hole) + mix(c, float3(1), .4) * flash * .25 * halo;
    q.rgb *= ss(2, 1.7, r);
    return q;
}
