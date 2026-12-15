shader_type spatial;
render_mode specular_disabled;
varying vec3 p;
void vertex() {
    p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
float stripe(float d, float width) {
    float fw = max(fwidth(d) * 0.7, 0.0001);
    return 1.0 - smoothstep(width - fw, width + fw, abs(d));
}
void fragment() {
    vec2 g = p.xz;
    vec2 tile = abs(fract(g / 2.0 + 0.5) - 0.5) * 2.0;
    float seam = stripe(min(tile.x,tile.y), 0.009);
    float rad = length(g);
    float lane = max(stripe(rad - 17.1, 0.064), stripe(rad - 17.55, 0.023));
    float start = length(g - vec2(0.0,6.5));
    float marker = max(stripe(start - 1.56, 0.028),stripe(start - 1.74,0.012));
    vec3 stone = mix(vec3(0.31,0.40,0.48),vec3(0.44,0.54,0.59),0.5+0.5*sin(g.x*.2+g.y*.23));
    stone = mix(stone,vec3(.28,.42,.49), smoothstep(17.5,17.65,rad));
    stone = mix(stone,vec3(.14,.30,.36),seam*.50);
    stone = mix(stone,vec3(.025,.41,.45),max(marker,lane));
    stone = mix(stone,vec3(.055,.21,.24),stripe(rad-20.35,.09));
    ALBEDO = stone;
    ROUGHNESS=0.94;
}
