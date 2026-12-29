shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_never;

uniform float dark = 0.5;

void fragment() {
	ALBEDO = vec3(0.0);
	float away = length(UV - 0.5) * 2.0;
	ALPHA = dark * smoothstep(1.0, 0.15, away);
}
