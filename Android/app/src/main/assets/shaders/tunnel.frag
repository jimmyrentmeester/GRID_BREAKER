in vec2 vUV;
out vec4 oColor;

/// The corridor: a box you fly through, ending in the light of the core.
void main() {
    vec2 res = uRes.xy;
    vec2 px = uCore.xy + (vUV * res - uCore.xy) / (1. + uCore.w);
    float time = uMotion.x, cam = uMotion.y, warp = uMotion.z, fever = uMotion.w;
    float seed = uState.y;

    vec2 d = (px - uCore.xy) / res.y;
    float a = warp * .55 * length(d) + .06 * sin(time * .13);
    d = mat2(vec2(cos(a), -sin(a)), vec2(sin(a), cos(a))) * d;
    vec3 rd = vec3(d * 1.2, 1.);
    vec2 q = vec2(.52, .86) / max(abs(rd.xy), 1e-4);
    bool side = q.x < q.y;
    float dist = min(q.x, q.y);
    vec3 p = rd * dist;
    float z = dist + cam;
    float along = (side ? p.y : p.x) / .172;
    float wall = side ? (rd.x > 0. ? 0. : 1.) : (rd.y > 0. ? 2. : 3.);

    vec2 g = vec2(along + .5, z * 1.6);
    vec2 id = floor(g), f = fract(g) - .5;
    vec2 w = vec2(fwidth(along), (fwidth(dist) + abs(warp) * .03) * 1.6);
    vec2 line = ss(w * 1.4 + .012, vec2(0.), .5 - abs(f)) / (1. + w * 7.);
    float fade = exp(-dist * .17) * smoothstep(.55, 2.2, dist);
    float r = h21(id + wall * 57. + seed * 13.);

    vec3 col = uCBG.rgb * .55;
    vec3 tint = mix(uWallTint.rgb, uCoreTint.rgb, .5 + .5 * sin(z * .22 + wall * 1.7 + seed));
    tint = mix(tint, uCC.rgb, fever * .75);
    col += tint * (line.x * .20 + line.y * .26) * fade;

    // Lit server panels.
    float panel = ss(.5, .36, max(abs(f.x), abs(f.y)));
    float on = step(.80, r) * (.5 + .5 * sin(time * (1. + r * 5.) + r * 60.));
    float bars = step(.45, fract(f.y * (4. + floor(r * 5.)) + .2)) * step(h21(id + floor(f.y * 6.)), .7);
    col += mix(tint, uCoreTint.rgb, r) * panel * on * bars * .55 * fade;

    // Packets racing down the lanes toward the core.
    float lane = floor(g.x * 2.), lr = h21(vec2(lane, wall + 3.));
    float phase = fract(z * .09 - time * (.10 + .22 * lr) + lr * 7.);
    float packet = pow(phase, 22.) * ss(.34, 0., abs(fract(g.x * 2.) - .5)) * step(.5, lr);
    col += mix(uCoreTint.rgb, uCC.rgb, step(.86, lr)) * packet * 2.6 * fade;

    // The light at the end.
    float r0 = length((px - uCore.xy) / uCore.z);
    col += mix(uCoreTint.rgb, mix(uWallTint.rgb, uCC.rgb, fever), .35)
         * (.07 * exp(-r0 * 1.2) + .10 * exp(-r0 * r0 * 1.1)) * (1. + warp * 1.5) * uCoreTint.w;
    col *= 1. + warp * 1.3;

    // Slow motion drains the world of colour and lets rings of light hang in the air.
    float slow = uRes.w;
    col = mix(col, dot(col, vec3(.3, .6, .1)) * vec3(.55, .78, 1.1), slow * .65) * (1. - .30 * slow);
    float echo = pow(.5 + .5 * sin(length(px - uBoard.xy) * .040 + time * 5.), 22.);
    col += mix(uCA.rgb, vec3(1.), .4) * echo * slow * .16;

    // A quiet stage behind the board, so nodes always read first.
    vec2 bd = abs(px - uBoard.xy) - uBoard.zw;
    float outside = length(max(bd, 0.)) + min(max(bd.x, bd.y), 0.);
    col *= mix(.20, 1., smoothstep(-30., 40., outside));
    col += vec3(1., .06, .10) * uState.x * .30 * pow(length((vUV - .5) * vec2(1.5, 1.1)), 2.2);
    oColor = vec4(col, 1.);
}
