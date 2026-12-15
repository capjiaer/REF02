shader_type spatial;
render_mode specular_disabled, ambient_light_disabled;

uniform vec2 center;
uniform float radius = 1.0;
uniform float softness = 1.0;
varying vec2 ground;

void vertex() {
    ground = ((MODEL_MATRIX * vec4(VERTEX, 1.0)).xz - center) / radius;
}

void fragment() {
    float r = length(ground);
    float rim = 1.0 - smoothstep(0.001, max(fwidth(r), 0.003) + 0.001, abs(r - 1.0));
    float plate = 1.0 - smoothstep(0.98, 1.01, r);
    float shade = exp(-r * r * 6.0) * 0.16 * softness;
    vec3 stone = mix(vec3(0.38, 0.46, 0.49), vec3(0.245, 0.315, 0.35), SCREEN_UV.y);
    ALBEDO = stone * (1.0 + 0.048 * plate + 0.40 * rim - shade);
    ROUGHNESS = 1.0;
}

void light() {
    DIFFUSE_LIGHT += vec3(0.3333333) * ATTENUATION;
}
