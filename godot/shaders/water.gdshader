// Ponds: sky reflections with a Fresnel falloff, wind ripples, and depth tint near the banks.
shader_type spatial;
render_mode cull_back, specular_schlick_ggx;
uniform sampler2D ripple_n : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear_mipmap;
uniform vec3 deep_col : source_color = vec3(0.04, 0.12, 0.13);
uniform vec3 shallow_col : source_color = vec3(0.18, 0.28, 0.2);
varying vec3 v_world;
void vertex() { v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 p = v_world.xz;
	vec3 n1 = texture(ripple_n, p * 0.08 + vec2(TIME * 0.012, TIME * 0.008)).rgb;
	vec3 n2 = texture(ripple_n, p * 0.21 - vec2(TIME * 0.02, -TIME * 0.011)).rgb;
	NORMAL_MAP = normalize(n1 + n2 - 1.0) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.35;
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 ndc = vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	vec4 view = INV_PROJECTION_MATRIX * ndc; view.xyz /= view.w;
	float thick = clamp((VERTEX.z - view.z) * 0.6, 0.0, 1.0);
	ALBEDO = mix(shallow_col, deep_col, thick);
	ROUGHNESS = 0.04;
	METALLIC = 0.0;
	SPECULAR = 0.6;
}
