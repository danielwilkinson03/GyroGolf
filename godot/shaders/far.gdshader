// Distant countryside: wooded hills (tree-canopy texture at a large scale), fading into the haze.
shader_type spatial;
uniform sampler2D forest_a : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
varying vec3 w;
void vertex() { w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 p = w.xz;
	float n = texture(macro_noise, p * 0.0015).r;
	float n2 = texture(macro_noise, p * 0.011).g;
	vec3 canopy = mix(vec3(0.07, 0.13, 0.06), vec3(0.17, 0.25, 0.1), n2) * mix(0.75, 1.15, n);
	vec3 fields = vec3(0.3, 0.4, 0.17) * mix(0.8, 1.1, n2);
	float field = smoothstep(0.58, 0.62, texture(macro_noise, p * 0.0007 + 0.3).r);
	ALBEDO = mix(canopy, fields, field) * (0.9 + 0.2 * texture(forest_a, p * 0.02).g);
	ROUGHNESS = 0.95;
	SPECULAR = 0.1;
}
