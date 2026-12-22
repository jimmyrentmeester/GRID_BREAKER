in vec2 vUV;
out vec4 oColor;
uniform sampler2D uScene;
uniform sampler2D uBloom;

/// Textures have their origin at the bottom, the board at the top.
vec3 at(sampler2D image, vec2 q) { return texture(image, vec2(q.x, 1. - q.y)).rgb; }

vec3 aces(vec3 x) {
    x *= .92;
    return sat((x * (2.51 * x + .03)) / (x * (2.43 * x + .59) + .14));
}

void main() {
    vec2 px = vUV * uRes.xy, off = vec2(0.);
    float slow = uRes.w;
    float ca = uFx.x + slow * .7;
    for (int i = 0; i < 4; i++) {     // shockwaves bend the picture
        if (uWaves[i].w <= 0.) continue;
        vec2 d = px - uWaves[i].xy;
        float r = length(d), k = (r - uWaves[i].z) / 34.;
        float f = exp(-k * k) * uWaves[i].w;
        off -= d / max(r, 1.) * f * 15.;
        ca += f * 1.2;
    }
    vec2 q = (px + off) / uRes.xy, c = q - .5;
    vec2 e = c * (.0016 + .007 * ca) * (.4 + dot(c, c) * 3.);
    vec3 col = vec3(at(uScene, q + e).r, at(uScene, q).g,
                        at(uScene, q - e).b);
    col += .60 * vec3(at(uBloom, q + e * 1.5).r, at(uBloom, q).g,
                        at(uBloom, q - e * 1.5).b);
    float luma = dot(col, vec3(.3, .6, .1));
    col = mix(col, luma * vec3(1., .55, .6), uFx.w);
    col *= 1. - (.55 + .35 * slow) * smoothstep(.35 - .12 * slow, .95, length(c * vec2(.95, 1.05)));
    col = aces(col + uFlash.rgb * uFx.y);
    col += (h21(px + fract(uFx.z) * 91.) - .5) * .022;
    oColor = vec4(pow(sat(col), vec3(.94)), 1.);
}
