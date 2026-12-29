#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float corner;
    vec2 cardSize;
    vec4 region;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    // Clip the shared wallpaper in local coordinates. Even a long scrolling
    // list needs no card-sized texture or separate alpha mask.
    vec2 q = abs((qt_TexCoord0 - 0.5) * cardSize) - cardSize * 0.5 + corner;
    float distanceToEdge = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - corner;
    float coverage = 1.0 - smoothstep(-1.0, 0.0, distanceToEdge);
    vec2 center = region.xy + qt_TexCoord0 * region.zw;
    vec2 delta = region.zw / cardSize * 12.0;
    vec3 blur = (textureLod(source, center + delta, 2.6).rgb
               + textureLod(source, center - delta, 2.6).rgb
               + textureLod(source, center + vec2(delta.x, -delta.y), 2.6).rgb
               + textureLod(source, center - vec2(delta.x, -delta.y), 2.6).rgb) * 0.25;
    float luma = dot(blur, vec3(0.2126, 0.7152, 0.0722));
    fragColor = vec4(mix(vec3(luma), blur, 1.22) + 0.04, 1.0) * coverage * qt_Opacity;
}
