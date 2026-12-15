shader_type spatial;
render_mode cull_front, unshaded, shadows_disabled, fog_disabled;

// Expand a closed silhouette in clip space. Width is in pixels so the
// inspection camera and the third-person camera share a single material.
uniform vec3 line : source_color = vec3(0.23,0.23,0.33);
uniform float width = 1.15;

void vertex() {
    vec4 clip = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX,1.0);
    vec3 n = normalize(MODELVIEW_NORMAL_MATRIX * NORMAL);
    vec2 outward = n.xy / max(0.42, length(n.xy));
    clip.xy += outward * (2.0 * width / VIEWPORT_SIZE) * clip.w;
    // Godot's reverse-Z depth. Recede at grazing angles rather than
    // outlining both sides of every interior crease and every small fold.
    clip.z -= 0.000055 * clip.w;
    POSITION = clip;
}

void fragment() {
    ALBEDO = line;
}
