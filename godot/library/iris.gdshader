shader_type spatial;
render_mode unshaded, cull_back;

// Adapted from Francesco149/AnimuEyes (Unlicense), in assets/animueyes.
// Use only the iris, pupil and highlight layers. The lids, sclera boundary
// and eyebrows are real skinned surfaces, so no face mask / depth offset.
uniform vec4 iris_color : source_color = vec4(.51, .49, .63, 1.);
uniform vec4 deep_color : source_color = vec4(.178, .156, .253, 1.);
uniform vec4 white_color : source_color = vec4(.92, .91, .96, 1.);
uniform vec4 glint_color : source_color = vec4(1., 1., 1., 1.);
uniform vec2 iris_scale = vec2(.94,1.);
uniform vec2 pupil_scale = vec2(.33,.47);

float ellipse(vec2 c, vec2 r, vec2 uv) {
    float small_dim = min(r.x, r.y);
    return length((c - uv) / r) * small_dim - small_dim;
}

float edge(float d) {
    float aa = max(.003, .64*fwidth(d));
    return 1.-smoothstep(-aa,aa,d);
}

void fragment() {
    vec2 uv = (UV-.5)*vec2(2.,-2.);
    float disk = ellipse(vec2(0.),iris_scale,uv);
    float iris = edge(disk);
    float rim = edge(disk+.115);
    float pupil = edge(ellipse(vec2(0.,.01),pupil_scale,uv));
    float shade = smoothstep(-.85,.49,uv.y);
    vec3 tone = mix(iris_color.rgb*1.43,deep_color.rgb,shade*.95);
    vec3 interior = mix(deep_color.rgb,tone,rim);
    interior = mix(interior,deep_color.rgb*.55,pupil);
    vec3 white = white_color.rgb*mix(1.,.67,smoothstep(.08,.74,uv.y));
    vec3 result = mix(white,interior,iris);
    float large = edge(ellipse(vec2(-.36,.32),vec2(.15,.17),uv));
    float small = edge(ellipse(vec2(.42,-.32),vec2(.082,.068),uv));
    result = mix(result,glint_color.rgb,max(large,small*.76));
    ALBEDO = result;
}
