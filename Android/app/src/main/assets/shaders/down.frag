in vec2 vUV;
out vec4 oColor;
uniform sampler2D uSource;
uniform vec4 uStep;

void main() {
    vec2 e = uStep.xy, v = vec2(vUV.x, 1. - vUV.y);
    vec3 m = texture(uSource, v + e * vec2(-1., -1.)).rgb + texture(uSource, v + e * vec2(1., -1.)).rgb
           + texture(uSource, v + e * vec2(-1., 1.)).rgb + texture(uSource, v + e).rgb;
    m *= .25;
    if (uStep.z > 0.) {   // first step only: keep what is bright enough to bloom
        m = min(m * smoothstep(.38, 1.2, max(m.r, max(m.g, m.b))), 7.);
    }
    oColor = vec4(m, 1.);
}
