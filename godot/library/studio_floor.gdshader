shader_type spatial;
render_mode ambient_light_disabled, specular_disabled, cull_disabled;

// Fade metric lines in world space and filter at grazing angles. Keep
// the edge of the plane indistinguishable from the camera backdrop.
uniform vec3 horizon : source_color = vec3(0.161, 0.231, 0.333);
uniform vec2 center;
varying vec2 xz;

void vertex() {
    xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

float grid(vec2 p) {
    vec2 width = max(fwidth(p), vec2(0.00001));
    vec2 d = abs(fract(p - 0.5) - 0.5) / width;
    vec2 edge = (1.0 - smoothstep(vec2(0.15), vec2(0.85), d))
              * (1.0 - smoothstep(vec2(0.08), vec2(0.45), width));
    return max(edge.x, edge.y);
}

void fragment() {
    float radius = length(xz-center);
    float weight = 1.0 - smoothstep(0.7, 3.65, radius);
    float line = 0.012 * grid(xz * 4.0) + 0.021 * grid(xz);
    EMISSION = horizon + vec3(line * weight);
    ALBEDO = vec3(0.037, 0.048, 0.063) * weight;
}

void light() {
    DIFFUSE_LIGHT += ALBEDO * ATTENUATION * LIGHT_COLOR / PI;
}
