layout(location = 0) in vec4 aFrame;    // x, y, half width, half height
layout(location = 1) in vec4 aInfo;     // rotation, kind, seed, per-kind extra
layout(location = 2) in vec4 aColor;    // rgb, alpha
layout(location = 3) in vec4 aParams;   // per-kind parameters
out vec2 vUV;
flat out vec2 vHS;
flat out vec4 vK;
flat out vec4 vC;
flat out vec4 vP;

void main() {
    vec2 corner = vec2(gl_VertexID & 1, (gl_VertexID >> 1) & 1) * 2. - 1.;
    vec2 q = corner * aFrame.zw;
    float s = sin(aInfo.x), c = cos(aInfo.x);
    q = vec2(q.x * c - q.y * s, q.x * s + q.y * c) + aFrame.xy + uState.zw;
    q = uCore.xy + (q - uCore.xy) * (1. + uCore.w);
    gl_Position = vec4(q.x / uRes.x * 2. - 1., 1. - q.y / uRes.y * 2., 0., 1.);
    vUV = corner;
    vHS = aFrame.zw;
    vK = aInfo;
    vC = aColor;
    vP = aParams;
}
