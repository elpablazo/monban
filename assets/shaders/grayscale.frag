#version 300 es
// Monban: the world goes gray — except his vermilion (#D0331F) and
// anything close to it, which keeps its colour.
precision highp float;
in vec2 v_texcoord;
uniform sampler2D tex;
out vec4 fragColor;
void main() {
    vec4 c = texture(tex, v_texcoord);
    float l = dot(c.rgb, vec3(0.2126, 0.7152, 0.0722));
    vec3 gray = vec3(l);
    // redness: strong red over green and blue
    float red = c.r - max(c.g, c.b);
    float keep = smoothstep(0.30, 0.45, red) * step(0.45, c.r);
    fragColor = vec4(mix(gray, c.rgb, keep), c.a);
}
