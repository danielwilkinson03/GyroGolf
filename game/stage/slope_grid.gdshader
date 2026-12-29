shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;
// Lines on the green with beads that run downhill, faster on steeper ground.
// UV = along and across the line, UV2.x = bead speed, UV2.y = steepness 0..1, COLOR.a = edge fade.

#include "res://render/shaders/paint.gdshaderinc"

uniform float strength = 1.0;

void fragment() {
	vec3 tint = mix(vec3(0.55, 0.85, 1.0), mix(vec3(1.0, 0.85, 0.25), vec3(1.0, 0.25, 0.1), smoothstep(0.5, 1.0, UV2.y)), smoothstep(0.1, 0.5, UV2.y));
	float across = abs(UV.y);
	float line = 0.3 * (1.0 - smoothstep(0.15, 0.45, across));
	float bead = fract(UV.x - TIME * UV2.x);
	float shape = length(vec2((bead - 0.5) * 5.0, across));
	line = max(line, step(0.02, abs(UV2.x)) * (1.0 - smoothstep(0.55, 1.0, shape)));
	ALBEDO = paint(tint);
	ALPHA = line * COLOR.a * strength;
}
