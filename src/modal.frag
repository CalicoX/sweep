#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 viewport;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    // A small weighted kernel on the mip chain softens text and bright edges
    // without allocating full-window horizontal and vertical blur targets.
    vec2 stepUV = vec2(12.0) / max(viewport, vec2(1.0));
    vec3 sum = vec3(0.0);
    for (int y = -1; y <= 1; ++y) {
        for (int x = -1; x <= 1; ++x) {
            float weight = (x == 0 ? 2.0 : 1.0) * (y == 0 ? 2.0 : 1.0);
            sum += weight * textureLod(source, qt_TexCoord0 + stepUV * vec2(x, y), 2.4).rgb;
        }
    }
    fragColor = vec4(sum / 16.0, 1.0) * qt_Opacity;
}
