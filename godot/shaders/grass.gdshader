// Grass tufts near the camera: blades sway in the wind; shrink away with distance (no hard edge).
shader_type spatial;
render_mode cull_disabled, diffuse_burley;
uniform sampler2D blades : source_color, filter_linear_mipmap, repeat_disable;
uniform float fade_start = 18.0;
uniform float fade_end = 34.0;
uniform vec3 base_col : source_color = vec3(0.2, 0.27, 0.09);
uniform vec3 tip_col : source_color = vec3(0.36, 0.44, 0.17);

void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz;
	float d = length(o - (INV_VIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz);
	float k = 1.0 - smoothstep(fade_start, fade_end, d);
	float h = VERTEX.y;
	VERTEX.y *= k;
	float ph = fract(sin(dot(o.xz, vec2(12.9898, 78.233))) * 43758.5453);
	VERTEX.x += sin(TIME * 1.7 + o.x * 0.3 + o.z * 0.2) * 0.06 * h;
	VERTEX.z += cos(TIME * 1.3 + o.z * 0.25) * 0.04 * h;
	COLOR = vec4(mix(0.85, 1.15, ph), h, 0.0, 1.0);
}

void fragment() {
	vec4 t = texture(blades, UV);
	if (t.a < 0.5) discard;
	ALBEDO = mix(base_col, tip_col, COLOR.g * 2.2) * COLOR.r;
	ROUGHNESS = 0.85;
	BACKLIGHT = vec3(0.25, 0.3, 0.1);
}
