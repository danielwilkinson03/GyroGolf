// Tree leaf cards: alpha-tested CC0 leaf clusters, light passing through (backlight), gentle wind.
shader_type spatial;
render_mode cull_disabled, diffuse_burley;

uniform sampler2D leaves : source_color, filter_linear_mipmap, repeat_disable;
uniform vec3 tint = vec3(1.0);
uniform float wind = 1.0;

void vertex() {
	// Per-instance colour/phase variation from the instance's position.
	vec3 o = MODEL_MATRIX[3].xyz;
	float ph = fract(sin(dot(o.xz, vec2(12.9898, 78.233))) * 43758.5453);
	float h = clamp(VERTEX.y, 0.0, 1.0);
	float s = sin(TIME * (1.1 + ph) + o.x * 0.05 + VERTEX.x * 2.0) * 0.012 * wind * h * h;
	VERTEX.x += s; VERTEX.z += s * 0.6;
	// Mesh colour = baked crown occlusion (inner/lower leaves darker); times a per-tree hue shift.
	COLOR = vec4(COLOR.rgb * mix(vec3(0.82, 0.88, 0.7), vec3(1.08, 1.04, 0.86), ph), 1.0);
}

void fragment() {
	vec4 t = texture(leaves, UV);
	if (t.a < 0.45) discard;
	ALBEDO = t.rgb * tint * COLOR.rgb * 0.9;
	// Leaves are matte: a strong sky reflection made white/grey patches on crown tops.
	ROUGHNESS = 0.95;
	SPECULAR = 0.04;
	BACKLIGHT = vec3(0.25, 0.35, 0.1) * t.rgb * 2.0;
}
