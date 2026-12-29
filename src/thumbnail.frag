#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 tileSize;
    vec2 sourceDimensions;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    // Crop the small image texture directly. No separate offscreen layer per tile.
    vec2 centered = qt_TexCoord0 - 0.5;
    vec2 scale = tileSize / max(sourceDimensions, vec2(1.0));
    vec2 uv = centered * scale / max(scale.x, scale.y) + 0.5;
    vec2 q = abs(centered) * tileSize - tileSize * 0.5 + 9.0;
    float mask = 1.0 - smoothstep(8.0, 9.0, length(max(q, vec2(0.0))));
    float footer = 1.0 - 0.8 * smoothstep(0.43, 0.8, qt_TexCoord0.y);
    fragColor = vec4(texture(source, uv).rgb * footer, 1.0) * mask * qt_Opacity;
}
