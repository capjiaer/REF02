shader_type spatial;
render_mode cull_back, diffuse_burley, specular_disabled;

varying vec3 ground_pos;
varying vec3 up_normal;

float hash(vec2 p) {
    vec3 v = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    v += dot(v, v.yzx + 33.33);
    return fract((v.x + v.y) * v.z);
}

float mottling(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x),
               mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void vertex() {
    ground_pos = VERTEX;
    up_normal = NORMAL;
}

void fragment() {
    vec2 p = ground_pos.xz;
    float broad = mottling(p * 0.28);
    float fine = mottling(p * 4.6);
    float grit = mottling(p * 37.0);
    float grass = 0.56 * broad + 0.30 * mottling(p * 1.1) + 0.14 * fine;
    float rock = smoothstep(0.016, 0.12, (1.0 - up_normal.y) + 0.09 * (grass - 0.40));
    vec3 meadow = mix(vec3(0.040, 0.128, 0.10), vec3(0.368, 0.477, 0.157), grass);
    vec3 shale = mix(vec3(0.105, 0.14, 0.15), vec3(0.413, 0.389, 0.314), broad * 0.66 + 0.34 * fine);
    vec3 earth = mix(meadow, shale, rock);
    // A winding footpath through the centre, worn through to the stone.
    float track = p.x + 3.0 + 0.87 * sin(p.y * 0.34) + 0.28 * sin(p.y * 0.83);
    float path = 1.0 - smoothstep(0.66, 1.7, abs(track) + 1.10 * (grass - 0.50));
    vec3 soil = mix(vec3(0.285, 0.153, 0.075), vec3(0.639, 0.462, 0.271), grass);
    earth = mix(earth, soil, path * 0.93);
    float patio = smoothstep(11.9, 13.3, p.x);
    earth = mix(earth, mix(vec3(0.25,0.29,0.294),vec3(0.43,0.45,0.424), grass), patio);
    earth *= 0.82 + 0.20 * fine + 0.20 * grit;
    // Flush paint. Nothing here changes the height or covers a foot.
    vec2 line = abs(fract(p + 0.5) - 0.5) / max(fwidth(p), vec2(0.001));
    float grid = 1.0 - smoothstep(0.3, 1.0, min(line.x, line.y));
    earth = mix(earth, vec3(0.65, 0.78, 0.77), grid * (0.035 + 0.24 * patio));
    float edge = max(abs(p.x), abs(p.y));
    earth = mix(earth, vec3(0.93, 0.51, 0.09), (1.0-smoothstep(0.01,0.08,abs(edge-25.6))) * 0.92);
    ALBEDO = earth;
    ROUGHNESS = 0.97;
}
