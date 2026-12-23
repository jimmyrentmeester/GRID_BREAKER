// What the campaign adds to the BREACH stage: four bosses, searchlights, ports, frost, and
// the keys, gold and ice that lie on the grid. Included by BreachShaders.metal, which holds
// the helpers used here. Ported from prototypes/takedown/gfx.js.

static float floorMod(float x, float y) { return x - y * floor(x / y); }

// MARK: Pieces on the grid

/// 8 key, 9 gold bar, 10 ice. The same raw values as BreachKind.
static float4 drawPiece(int shape, float2 uv, float seed, float3 c, float4 prm, constant Uniforms &u) {
    // prm: shape, state (key: lit, ice: whole), linked, appear
    float T = u.res.z;
    float state = prm.y, linked = prm.z, appear = prm.w;
    float2 p = uv * 1.10 / max(appear * (1 + .12 * linked), .02);
    float3 cc = c * (1 + linked * .35);
    float4 q = float4(0);

    if (shape == 8) {
        float2 e = abs(p);
        float dm = (e.x + e.y) * .7071, lit = max(state, linked), d = dm - .62;
        float in = ss(.02, -.02, d);
        float hole = min(length(p - float2(0, -.12)) - .13, max(abs(p.x) - .055 - .05 * p.y, abs(p.y - .12) - .2));
        float shade = .5 + .5 * dot(normalize(p + .001), float2(-.6, -.8));
        float3 g = cc * (.10 + .22 * shade * ss(.2, .62, dm) + .55 * lit);
        g += cc * ss(.05, 0, abs(d + .03)) * (1.1 + 1.5 * lit) + cc * ss(.03, 0, abs(d + .14)) * .5
           + float3(1) * ss(.03, 0, abs(d + .03)) * lit;
        g = mix(g, cc * .02 + float3(1) * lit * .9, ss(.02, -.02, hole));
        q = float4(g * in, in);
    } else if (shape == 9) {
        float3x3 R = rotation(float3(.62 + .08 * sin(T * .9 + seed), .55 + .35 * sin(T * .7 + seed), 0));
        float3 squash = float3(1, 1.9, 1.35);
        float3 l = (float3(p, -3) * R) * squash, d = (float3(0, 0, 1) * R) * squash;
        Hit hit = hitSolid(1, .62, l, d);
        if (hit.ok) {
            float3 pa = l + d * hit.a, N = normalize(R * (hit.n * squash));
            float edge = edgeSolid(1, .62, pa);
            float li = max(0., dot(N, normalize(float3(-.4, -.8, -.45))));
            float gleam = ss(.10, 0, abs(fract((pa.x + pa.y * .4) * .35 - T * .35 + seed * .1) - .5) * 2);
            q = float4(cc * (.12 + .75 * li) + cc * ss(.08, .01, edge) * 1.5 + float3(1) * ss(.035, 0, edge) * .6
                       + float3(1, .9, .6) * gleam * .35, 1);
        }
    } else {
        float2 e = abs(p);
        float d = max(max(e.x, e.y), (e.x + e.y) * .76) - .70, in = ss(.02, -.02, d);
        float2 g = p * 2.3 + seed, ip = floor(g), fp = fract(g);
        float m1 = 9, m2 = 9, id = 0;
        for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
            float2 o = float2(x, y);
            float3 h = h33(float3(ip + o, seed));
            float dd = length(o + h.xy - fp);
            if (dd < m1) { m2 = m1; m1 = dd; id = h.z; } else { m2 = min(m2, dd); }
        }
        float facet = ss(.10, 0, m2 - m1), broken = 1 - state;
        float3 g3 = cc * (.10 + .30 * id + .22 * max(0., -p.y + .2)) + cc * facet * (.25 + 1.6 * broken)
                  + float3(1) * facet * broken * .7;
        g3 += mix(cc, float3(1), .5) * ss(.06, 0, abs(d + .035)) * 1.1
            + float3(1) * ss(.12, 0, abs(p.x + p.y * .8 + .42)) * .22;
        q = float4(g3 * in, in * .93);
    }
    q.rgb += c * exp(-dot(uv, uv) * 4) * .12 * appear;
    q.rgb += c * exp(-dot(uv, uv) * 3.2) * (.08 + .10 * linked) * appear * ss(1, .75, length(uv));
    return q * smoothstep(0, .1, appear);
}

// MARK: Things on the board

static float3 drawLight(float2 uv, float3 c, float4 p, float T) {
    // p: how close it is to catching you
    float r = length(uv) * 1.12, in = ss(1, .93, r);
    float3 h = mix(c, float3(1, .2, .25), p.x);
    float dust = n11(uv.x * 9 + T * .7) * n11(uv.y * 11 - T * .9);
    float3 q = h * (in * (.16 + .22 * (1 - r) + .16 * dust + .25 * p.x) + ss(.035, 0, abs(r - .95)) * (1.2 + p.x * 2)
                    + ss(.12, 0, abs(r - .95)) * .25);
    float an = atan2(uv.y, uv.x);
    q += h * ss(.02, 0, abs(r - 1.05)) * step(.5, fract(an * 3.8197 + T * .4)) * .8;
    q += h * ss(.04, 0, abs(r - .80)) * step(an / 6.28318 + .5, p.x) * 2;
    return q * ss(1.12, 1.08, r);
}

static float3 drawPort(float2 uv, float3 c, float4 p, float T) {
    // p: +1 out or -1 in, how awake
    float r = length(uv) * 1.1, an = atan2(uv.y, uv.x), w = .02 + .02 * p.y;
    float3 q = float3(0);
    for (int i = 0; i < 3; i++) {
        float f = fract(float(i) / 3 - p.x * T * .55);
        q += c * ss(w, 0, abs(r - mix(.32, .98, f))) * sin(f * M_PI_F) * (.5 + 1.3 * p.y);
    }
    q += c * ss(.05, .02, abs(r - .92)) * step(.35, fract(an * .95493 + T * .15 * p.x)) * (.8 + p.y);
    q += c * exp(-r * r * 5) * (.15 + .5 * p.y);
    return q * ss(1.1, 1.02, r);
}

static float4 drawFrost(float2 uv, float3 c, float4 p) {
    // p: how far it has crept in, frozen
    float2 e = abs(uv);
    float d = max(e.x, e.y);
    float grain = n11(uv.x * 7 + 3 * n11(uv.y * 9)) * .5 + n11(uv.y * 13 + 2 * n11(uv.x * 17)) * .35
                + n11((uv.x - uv.y) * 41) * .25;
    float edge = .85 - p.x * .62 + grain * .42;
    float f = ss(edge, edge + .22, d);
    float vein = ss(.09, 0, abs(grain - .52)) * ss(edge - .12, edge + .1, d);
    return float4(c * (f * .26 + vein * .5 + p.y * .10) + float3(1) * vein * f * .3, f * .18) * ss(1, .985, d);
}

// MARK: Bosses

/// ARGUS: an eye that follows you, behind two shutters.
static float4 drawEye(float2 uv, float damage, float3 c, float4 prm, constant Uniforms &u) {
    // prm: gaze x, gaze y, open, hit flash
    float T = u.res.z, op = prm.z;
    const float R = .86;
    float2 p = uv * 1.32;
    float r = length(p);
    float4 q = float4(0);
    float3 D = normalize(float3(prm.xy * .95, 1));
    if (r < R) {
        float3 N = float3(p, sqrt(R * R - r * r)) / R;
        float an = acos(clamp(dot(N, D), -1., 1.));
        float3 X = normalize(cross(float3(0, 1, 0), D)), Y = cross(D, X);
        float th = atan2(dot(N, Y), dot(N, X));
        float fr = pow(max(0., 1 - N.z), 2.), pupil = .17 + .10 * prm.w + .02 * sin(T * 2.3);
        const float ir = .60;
        float fibre = .55 + .45 * n11(th * 14 + 2 * n11(an * 9)) + .35 * n11(th * 37);
        float band = ss(ir, ir - .05, an) * ss(pupil - .02, pupil + .05, an);
        float3 white = c * (.015 + .03 * N.z) + c * fr * .75;
        float vein = ss(.06, 0, abs(n11(th * 5 + an * 3) - .5)) * ss(.5, 1.3, an);
        white += mix(c, float3(1, .15, .2), .8) * vein * (.25 + damage);
        float3 iris = mix(mix(u.cC.rgb, float3(1, .35, .15), damage), c * c, ss(pupil, ir * .8, an))
                    * (fibre * fibre * .62 + .05) * (1 + .9 * prm.w);
        iris *= .6 + .8 * ss(ir, pupil, an);
        iris += c * ss(.035, 0, abs(an - ir + .03)) * 1.3;
        float3 e = mix(white, iris, band);
        e = mix(e, float3(0), ss(pupil + .03, pupil - .01, an));
        e += float3(1, .2, .25) * ss(.05, 0, an) * 2.4 * op;
        float3 hl = normalize(float3(-.45, -.55, .7));
        e += float3(1) * pow(max(0., dot(N, hl)), 70.) * 1.4;
        // Two plates that meet in the middle.
        float lid = op * .80 * sqrt(max(0., 1 - p.x * p.x / (R * R)));
        float closed = ss(-.012, .012, abs(p.y) - lid);
        float2 g = float2(p.x * 7, (abs(p.y) - lid) * 9);
        float3 plate = c * (.05 + .16 * max(0., dot(N, hl))) + c * fr * .7
                     + c * ss(.06, 0, abs(fract(g.x + floor(g.y) * .5) - .5)) * .12
                     + c * ss(.08, 0, abs(fract(g.y) - .5)) * .10;
        plate += mix(c, float3(1), .4) * ss(.03, 0, abs(abs(p.y) - lid)) * 1.7;
        e = mix(e, plate, closed);
        float crack = ss(.05, 0, abs(n11(th * 2.6 + n11(r * 11) * 1.8 + 3) - .5)) * ss(.25, .8, r) * ss(.05, .6, damage);
        e += mix(u.cC.rgb, float3(1, .3, .2), .5) * crack * 1.6;
        q = float4(e + mix(c, float3(1), .4) * prm.w * .35, 1) * ss(R, R - .02, r);
    }
    float a = atan2(p.y, p.x);
    q.rgb += c * ss(.02, .004, abs(r - R)) * 1.5;
    q.rgb += c * .9 * (step(.55, fract(a * 5.7296 + T * .12)) * ss(.02, 0, abs(r - 1))
                       + step(.8, fract(a * 2.8648 - T * .2)) * ss(.035, .02, abs(r - 1.12)));
    q.rgb += c * exp(-r * r * 1.4) * .10 * (1 - q.a);
    q.rgb *= ss(1.32, 1.2, r);
    return q;
}

static float blend(float a, float b, float k) {
    float h = saturate(.5 + .5 * (b - a) / k);
    return mix(b, a, h) - k * h * (1 - h);
}

/// HYDRA: scales that open on a beating heart.
static float4 drawHeart(float2 uv, float3 c, float4 prm, constant Uniforms &u) {
    // prm: exposed, hit flash, damage, beat speed
    float T = u.res.z, bare = prm.x;
    float2 p = uv * 1.55;
    float beat = pow(.5 + .5 * sin(T * prm.w), 6.), t = 1.6, d = 1, glow = 0;
    float3x3 R = rotation(float3(.25 * sin(T * .5), T * .35, .2));
    float3 at = float3(0);
    for (int i = 0; i < 34; i++) {
        at = float3(p, t - 3) * R;
        d = blend(length(at - float3(0, .10, 0)) - .62 - .05 * beat, length(at - float3(.42, -.34, .1)) - .30 - .05 * beat, .22);
        d = blend(d, length(at - float3(-.40, -.30, -.12)) - .33 - .03 * beat, .22);
        d = blend(d, length(at - float3(.02, .62, 0)) - .26, .22);
        float3 s = sin(at * 7 + T * .3);
        d += .035 * (s.x * s.y + s.y * s.z + s.z * s.x);
        glow += exp(-abs(d) * 9) * .03;
        if (d < .004 || t > 4.6) break;
        t += d * .75;
    }
    // Late, or its colour turns grey halfway to red.
    float3 body = mix(c, float3(1, .16, .34), ss(.4, .95, bare));
    float4 q = float4(0);
    if (d < .02) {
        float w = abs(sin(at.x * 9 + 2 * sin(at.y * 6)) * sin(at.y * 8 + 2 * sin(at.z * 7)) * sin(at.z * 9));
        float vein = ss(.10, 0, w), depth = saturate((t - 1.9) / 1.4), near = 1 - depth;
        q.rgb = body * (.05 + .34 * near * near) + body * vein * (.35 + 1.5 * bare + .7 * beat)
              + float3(1) * vein * beat * bare * .5 + body * depth * depth * 1.1;
        float2 g = float2(atan2(at.z, at.x) * 3.2, at.y * 6);
        g.x += step(1, floorMod(g.y, 2)) * .5;
        float2 f = fract(g) - .5;
        float scale = ss(.36, .5, length(f * float2(1, .9)));
        q.rgb = mix(q.rgb, c * (.05 + .30 * near * near) * (1 - scale * .8) + c * scale * .38 * near, (1 - bare) * .85);
        float crack = ss(.07, 0, abs(n11(at.x * 4 + n11(at.y * 6) * 2 + 9) - .5)) * ss(.02, .5, prm.z);
        q.rgb += u.cC.rgb * crack * 1.3 + mix(body, float3(1), .4) * prm.y * .5;
        q.a = 1;
    }
    q.rgb += body * glow * (.5 + .7 * bare) * (1 + beat * .6);
    q.rgb *= ss(1.55, 1.3, length(p));
    return q;
}

/// MIDAS: a vault door, with molten gold behind it.
static float4 drawDoor(float2 uv, float3 c, float4 prm, constant Uniforms &u) {
    // prm: open, hit flash, damage, wheel angle
    float T = u.res.z, op = prm.x;
    float2 p = uv * 1.3;
    float r = length(p), an = atan2(p.y, p.x);
    float2 mp = p * 2.6;
    mp += .55 * sin(mp.yx * 1.7 + float2(T * .7, -T * .5));
    mp += .40 * sin(mp.yx * 3.1 + float2(-T * .9, T * .8));
    float mg = .5 + .5 * sin(mp.x * 1.9 + mp.y * 2.3 + T * .6);
    float vein = ss(.72, 1, mg) + .5 * ss(.10, 0, abs(mg - .4));
    float3 melt = (c * float3(.75, .42, .25) * (.55 + .5 * mg) + float3(1, .72, .28) * vein * .75) * (1.35 - .9 * r) * (1 + prm.y);
    float in = ss(.80, .79, r);
    float4 q = float4(melt * in * op, in);

    // Two half discs that slide apart.
    float half_ = p.x < 0 ? -1 : 1;
    float2 dp = p - float2(half_ * op * .82, 0);
    float dr = length(dp), da = atan2(dp.y, dp.x);
    float door = ss(.79, .78, dr) * step(0, dp.x * half_) * in;
    float li = .5 + .5 * dot(normalize(dp + 1e-3), float2(-.55, -.83));
    float3 g = c * (.07 + .13 * li) + c * .05 * sin(dr * 150);
    g += c * ss(.025, 0, abs(dr - .70)) * (.5 + 1.2 * li) + c * ss(.02, 0, abs(dr - .50)) * (.4 + .9 * li);
    float bolt = abs(fract(da * 1.90986) - .5);
    g += c * ss(.10, .06, length(float2(bolt * .88 * dr, dr - .60)) * 1.6) * (.4 + 1.1 * li);
    // The wheel turns with every key.
    float2 w = float2(cos(an + prm.w), sin(an + prm.w)) * r;
    float spoke = min(min(abs(w.y), abs(dot(w, float2(.866, .5)))), abs(dot(w, float2(.866, -.5))));
    float wheel = min(min(max(spoke - .028, r - .40), abs(r - .33) - .034), r - .11);
    g = mix(g, c * (.25 + .75 * li) + float3(1) * ss(.02, 0, abs(wheel)) * .55, ss(.01, -.01, wheel) * (1 - op));
    g += float3(1, .95, .7) * ss(.02, 0, abs(p.x)) * op * 3 * (1 - op);
    float crack = ss(.05, 0, abs(n11(da * 2.2 + n11(dr * 9) * 2 + 3) - .5)) * ss(.05, .7, prm.z) * ss(.1, .5, dr);
    g += float3(1, .55, .2) * crack * 1.5 + mix(c, float3(1), .4) * prm.y * .4;
    q = mix(q, float4(g, 1), door);

    // A frame with bolts that pull back.
    float frame = ss(.79, .80, r) * ss(1.02, 1.01, r), seg = abs(fract(an * 1.27324 + .5) - .5);
    float3 f = c * (.06 + .12 * (.5 + .5 * dot(p / max(r, 1e-3), float2(-.55, -.83))));
    f += c * ss(.02, 0, abs(r - .81)) * 1.6 + c * ss(.02, 0, abs(r - 1)) * 1.3;
    f += mix(c, float3(1), .3) * ss(.13, .10, seg) * ss(.055, .04, abs(r - .905 - .05 * op)) * .9;
    q = mix(q, float4(f, 1), frame);
    q.rgb += c * exp(-r * r * 1.3) * (.05 + .5 * op) * (1 - q.a) + c * exp(-abs(r - 1) * 7) * .16 * (1 + 2 * op) * step(1, r);
    q.rgb *= ss(1.3, 1.18, r);
    return q;
}

/// ZERO's body: long spikes on the axes, shorter ones between them, a faceted middle.
static float starField(float3 h, float length_) {
    float3 b = abs(h), a = b;
    a = a.x < a.y ? a.yxz : a;
    a = a.x < a.z ? a.zyx : a;
    float s1 = (a.x / length_ + (a.y + a.z) * 2.6 - 1) * .27;
    float s2 = (dot(b, float3(S3)) + max(b.x, max(b.y, b.z)) * .35 - .72) * .8;
    float m = abs(h.x + h.y) * .7071, n = abs(h.x - h.y) * .7071;
    float s3 = (max(m, n) / (length_ * .74) + (min(m, n) + b.z) * 3.1 - 1) * .23;
    return min(min(s1, s2), s3);
}

static float3 starNormal(float3 at, float len, float reach) {
    float2 e = float2(.004, -.004), f = e * reach;
    return normalize(e.xyy * starField(at + f.xyy, len) + e.yyx * starField(at + f.yyx, len)
                     + e.yxy * starField(at + f.yxy, len) + e.xxx * starField(at + f.xxx, len));
}

/// ZERO: a star of ice that glows from the inside as you heat it up.
static float4 drawStar(float2 uv, float3 c, float4 prm, constant Uniforms &u) {
    // prm: heat, hit flash, damage
    float T = u.res.z, heat = prm.x;
    float2 p = uv * 1.75;
    float t = 1.5, d = 1, glow = 0, len = mix(1.46, 1.12, heat);
    float3x3 R = rotation(float3(.3 * sin(T * .4), T * (.22 + heat * .9), .25 * cos(T * .3)));
    float3 at = float3(0);
    for (int i = 0; i < 40; i++) {
        at = float3(p, t - 3.4) * R;
        d = starField(at, len);
        glow += exp(-max(d, 0.) * 7) * .018;
        if (d < .003 || t > 5.4) break;
        t += d * .8;
    }
    float3 hot = mix(float3(1, .26, .05), float3(1, .44, .10), heat), ice = c * float3(.75, .95, 1.1);
    float4 q = float4(0);
    if (d < .012) {
        float3 n = starNormal(at, len, 1), N = R * n;
        float r = length(at);
        float edge = ss(.02, .35, length(n - starNormal(at, len, 7)));      // where two facets meet
        float fresnel = pow(max(0., 1 - abs(N.z)), 3.), li = max(0., dot(N, kLight));
        q.rgb = ice * (.03 + .20 * li * li) + ice * ice * .10 * ss(1.4, .3, r) + ice * fresnel * .55
              + float3(1) * pow(li, 22.) * .5 + mix(ice, float3(1), .35) * edge * .75 * (1 - .4 * heat);
        float inner = exp(-r * r * mix(4.2, 1.5, heat));
        q.rgb *= 1 - .8 * min(1., heat * 1.6) * inner;
        q.rgb += hot * inner * (.10 + .95 * heat) * (.55 + .75 * max(0., -N.z)) * (1 + .12 * sin(T * 9));
        float crack = ss(.06, 0, abs(n11(at.x * 5 + n11(at.y * 6 + at.z * 5) * 2.4 + 7) - .5));
        q.rgb += mix(ice, hot, min(1., heat * 2)) * crack * (heat * .8 + prm.z * .6);
        q.rgb += mix(ice, float3(1), .5) * prm.y * .4;
        q.a = .97;
    }
    q.rgb += mix(ice, hot, heat) * glow * (.35 + .7 * heat);
    q.rgb *= ss(1.75, 1.6, length(p));
    return q;
}
