in vec2 vUV;
out vec4 oColor;
uniform sampler2D uSource;
uniform vec4 uStep;

void main() {
    vec2 e = uStep.xy, v = vec2(vUV.x, 1. - vUV.y);
    vec3 m = texture(uSource, v).rgb * 4.;
    m += (texture(uSource, v + vec2(e.x, 0.)).rgb + texture(uSource, v - vec2(e.x, 0.)).rgb
        + texture(uSource, v + vec2(0., e.y)).rgb + texture(uSource, v - vec2(0., e.y)).rgb) * 2.;
    m += texture(uSource, v + e).rgb + texture(uSource, v - e).rgb
       + texture(uSource, v + vec2(e.x, -e.y)).rgb + texture(uSource, v + vec2(-e.x, e.y)).rgb;
    oColor = vec4(m / 16. * uStep.z, 1.);
}
