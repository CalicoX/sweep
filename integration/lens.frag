#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 extent;
    float curvature;
    float margin;
};
float distanceToSheet(vec2 p) {
    vec2 q = abs(p) - extent * .5 + curvature;
    return length(max(q,vec2(0))) + min(max(q.x,q.y),0.) - curvature;
}
void main() {
    vec2 p = (qt_TexCoord0-.5)*(extent+2.*margin);
    float d = distanceToSheet(p);
    float aa = max(.25,.5*fwidth(d));
    float inside = 1.-smoothstep(-aa,aa,d);
    float falloff = max(0.,distanceToSheet(p-vec2(0.,12.)))/20.;
    float shadow = .38*exp(-.5*falloff*falloff);
    vec2 normal = normalize(max(abs(p)-extent*.5+curvature,vec2(.0001))*sign(p+vec2(.00001)));
    float facing = dot(normal,vec2(-.707107));
    float key = max(facing,-.65*facing);
    float rim = 1.-smoothstep(.0,1.22+aa,-d);
    float edge = 1.-smoothstep(.5-aa,.5+aa,-d);
    float shine = .105*edge + .19*key*rim;
    vec3 base = vec3(.15686,.15686,.169);
    float alpha = .62 + .38*shine;
    vec4 surface = vec4(mix(.62*base,vec3(1.),shine),alpha);
    fragColor = qt_Opacity*mix(vec4(0.,0.,0.,shadow),surface,inside);
}
