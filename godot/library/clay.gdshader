shader_type spatial;
render_mode cull_disabled, specular_disabled;

// Matte modelling clay. Preserve a clear silhouette on bright outdoor backgrounds.
uniform vec4 tone : source_color = vec4(0.795, 0.798, 0.822, 1.);
uniform float edge = 0.62;
uniform sampler2D relief : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D scale_tint : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float strength = 0.0;
uniform float engraving = 0.0;

void fragment() {
    if (!FRONT_FACING) {
        NORMAL = -NORMAL;
    }
    float line = 1.0 - smoothstep(0.025, 0.245, abs(dot(NORMAL, VIEW)));
    vec3 clay = tone.rgb;
    if (strength > 0.0) {
        NORMAL_MAP = texture(relief, UV).rgb;
        NORMAL_MAP_DEPTH = strength;
        if (engraving > 0.0) {
            clay *= mix(vec3(1.0), texture(scale_tint, UV).rgb, engraving);
        }
    }
    ALBEDO = clay * (1.0 - edge * line);
    ROUGHNESS = 1.0;
    EMISSION = ALBEDO * vec3(0.08, 0.067, 0.10);
}

void light() {
    float nl = dot(NORMAL, LIGHT);
    float ramp = 0.14 * smoothstep(-0.46, 0.05, nl)
        + 0.42 * smoothstep(0.005, 0.135, nl)
        + 0.39 * smoothstep(0.18, 0.95, nl);
    DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * ATTENUATION * (ramp / PI);
}
